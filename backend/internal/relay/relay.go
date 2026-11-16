// package relay carries game traffic between a host and its players by room
// code, so nobody has to share an ip address or open a port: everyone makes
// an ordinary outgoing websocket connection to this server.
//
// the protocol is small on purpose.
//
// the first message on a connection is text, within a few seconds:
//
//	{"op":"host"}                      -> {"op":"hosted","code":"K7Q2MX","id":1}
//	{"op":"join","code":"K7Q2MX"}      -> {"op":"joined","code":"K7Q2MX","id":48213}
//
// anything else, or a code that does not exist or is full, gets
// {"op":"error","reason":"..."} and the connection is closed.
//
// after that, game packets are binary: a 4-byte little-endian peer id, then
// the payload. a player's packets always go to the host whatever id they
// carry. the host addresses one player (id > 1), every player (0) or every
// player but one (minus that id). on the way out the server overwrites the
// id with the real sender's, so nobody can pretend to be someone else.
//
// the host is told {"op":"peer_joined","id":N} and {"op":"peer_left","id":N},
// and may send {"op":"kick","id":N} or {"op":"lock"} (no more joins). when
// the host goes, every player is sent {"op":"closed"} and dropped.
package relay

import (
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"log/slog"
	"math/big"
	"net/http"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/gorilla/websocket"
)

const (
	// the host and up to four players, the same as the game's own limit
	MaxPeersPerRoom = 5
	MaxRooms        = 256
	MaxConnections  = 1024
	// one websocket message, header included
	MaxFrame = 64 * 1024
	// sustained bytes a second one connection may send, and the burst on top
	ByteRate  = 2 * 1024 * 1024
	ByteBurst = 4 * 1024 * 1024

	CodeLength   = 6
	codeAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

	helloTimeout = 10 * time.Second
	readTimeout  = 45 * time.Second
	pingInterval = 15 * time.Second
	writeTimeout = 10 * time.Second
	sendQueue    = 1024
	hostID       = int32(1)
)

type control struct {
	Op     string `json:"op"`
	Code   string `json:"code,omitempty"`
	ID     int32  `json:"id,omitempty"`
	Reason string `json:"reason,omitempty"`
}

type message struct {
	kind int
	data []byte
}

type peer struct {
	id     int32
	room   *room
	conn   *websocket.Conn
	send   chan message
	done   chan struct{}
	once   sync.Once
	tokens float64
	last   time.Time
}

type room struct {
	code   string
	host   *peer
	peers  map[int32]*peer // players, not the host
	locked bool
}

// Relay holds the open rooms. one value serves the whole process.
type Relay struct {
	mu       sync.Mutex
	rooms    map[string]*room
	open     atomic.Int32
	upgrader websocket.Upgrader
}

// New makes a relay. allowedOrigins works as in the websocket hub: native
// clients send no Origin header and are always let in.
func New(allowedOrigins []string) *Relay {
	allowed := make(map[string]bool, len(allowedOrigins))
	for _, o := range allowedOrigins {
		allowed[o] = true
	}
	return &Relay{
		rooms: make(map[string]*room),
		upgrader: websocket.Upgrader{
			ReadBufferSize:  4096,
			WriteBufferSize: 4096,
			CheckOrigin: func(r *http.Request) bool {
				origin := r.Header.Get("Origin")
				return origin == "" || allowed[origin]
			},
		},
	}
}

// Stats is a snapshot for the health check.
func (r *Relay) Stats() (rooms int, connections int) {
	r.mu.Lock()
	defer r.mu.Unlock()
	return len(r.rooms), int(r.open.Load())
}

// Handle upgrades the request and serves one connection until it closes.
func (r *Relay) Handle(w http.ResponseWriter, req *http.Request) {
	if r.open.Add(1) > MaxConnections {
		r.open.Add(-1)
		http.Error(w, "too many connections", http.StatusServiceUnavailable)
		return
	}
	conn, err := r.upgrader.Upgrade(w, req, nil)
	if err != nil {
		r.open.Add(-1)
		return
	}
	p := &peer{conn: conn, send: make(chan message, sendQueue), done: make(chan struct{}), tokens: ByteBurst, last: time.Now()}
	go p.writeLoop()
	r.serve(p)
}

func (r *Relay) serve(p *peer) {
	defer func() {
		r.leave(p)
		// soon rather than now, so a queued error or goodbye still goes out
		p.closeSoon()
		r.open.Add(-1)
	}()
	p.conn.SetReadLimit(MaxFrame)

	// the hello
	p.conn.SetReadDeadline(time.Now().Add(helloTimeout))
	kind, raw, err := p.conn.ReadMessage()
	if err != nil || kind != websocket.TextMessage {
		return
	}
	var hello control
	if json.Unmarshal(raw, &hello) != nil {
		p.reject("the first message must be a host or join request")
		return
	}
	switch hello.Op {
	case "host":
		code, ok := r.openRoom(p)
		if !ok {
			p.reject("the server is full, try again later")
			return
		}
		p.sendControl(control{Op: "hosted", Code: code, ID: hostID})
	case "join":
		code := strings.ToUpper(strings.TrimSpace(hello.Code))
		reason := r.joinRoom(p, code)
		if reason != "" {
			p.reject(reason)
			return
		}
		p.sendControl(control{Op: "joined", Code: code, ID: p.id})
	default:
		p.reject("the first message must be a host or join request")
		return
	}

	p.conn.SetReadDeadline(time.Now().Add(readTimeout))
	p.conn.SetPongHandler(func(string) error {
		p.conn.SetReadDeadline(time.Now().Add(readTimeout))
		return nil
	})
	for {
		kind, raw, err := p.conn.ReadMessage()
		if err != nil {
			return
		}
		p.conn.SetReadDeadline(time.Now().Add(readTimeout))
		if !p.spend(len(raw)) {
			slog.Warn("relay connection over its traffic budget", "id", p.id)
			return
		}
		switch kind {
		case websocket.BinaryMessage:
			r.forward(p, raw)
		case websocket.TextMessage:
			var c control
			if json.Unmarshal(raw, &c) == nil {
				r.hostCommand(p, c)
			}
		}
	}
}

// token bucket: false when this connection has sent more than it may.
func (p *peer) spend(n int) bool {
	now := time.Now()
	p.tokens += now.Sub(p.last).Seconds() * ByteRate
	p.last = now
	if p.tokens > ByteBurst {
		p.tokens = ByteBurst
	}
	p.tokens -= float64(n)
	return p.tokens >= 0
}

func (r *Relay) openRoom(host *peer) (string, bool) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if len(r.rooms) >= MaxRooms {
		return "", false
	}
	for tries := 0; tries < 20; tries++ {
		code := newCode()
		if _, taken := r.rooms[code]; taken {
			continue
		}
		host.id = hostID
		rm := &room{code: code, host: host, peers: make(map[int32]*peer)}
		host.room = rm
		r.rooms[code] = rm
		return code, true
	}
	return "", false
}

// returns why the join failed, or "" when it worked.
func (r *Relay) joinRoom(p *peer, code string) string {
	if len(code) != CodeLength {
		return "that is not a room code"
	}
	r.mu.Lock()
	rm, ok := r.rooms[code]
	if !ok {
		r.mu.Unlock()
		return "no room with that code (it may have closed)"
	}
	if rm.locked {
		r.mu.Unlock()
		return "that room has already started"
	}
	if len(rm.peers)+1 >= MaxPeersPerRoom {
		r.mu.Unlock()
		return "that room is full"
	}
	id := newPeerID()
	for rm.peers[id] != nil {
		id = newPeerID()
	}
	p.id = id
	p.room = rm
	rm.peers[id] = p
	host := rm.host
	r.mu.Unlock()
	host.sendControl(control{Op: "peer_joined", ID: id})
	return ""
}

func (r *Relay) leave(p *peer) {
	r.mu.Lock()
	rm := p.room
	if rm == nil {
		r.mu.Unlock()
		return
	}
	p.room = nil
	if rm.host == p {
		delete(r.rooms, rm.code)
		players := make([]*peer, 0, len(rm.peers))
		for _, other := range rm.peers {
			other.room = nil
			players = append(players, other)
		}
		rm.peers = map[int32]*peer{}
		r.mu.Unlock()
		for _, other := range players {
			other.sendControl(control{Op: "closed", Reason: "the host left"})
			other.closeSoon()
		}
		return
	}
	delete(rm.peers, p.id)
	host := rm.host
	r.mu.Unlock()
	host.sendControl(control{Op: "peer_left", ID: p.id})
}

func (r *Relay) forward(from *peer, raw []byte) {
	if len(raw) < 4 {
		return
	}
	target := int32(binary.LittleEndian.Uint32(raw[:4]))
	out := make([]byte, len(raw))
	copy(out, raw)
	binary.LittleEndian.PutUint32(out[:4], uint32(from.id))

	r.mu.Lock()
	rm := from.room
	if rm == nil {
		r.mu.Unlock()
		return
	}
	var to []*peer
	if from != rm.host {
		to = []*peer{rm.host}
	} else {
		switch {
		case target > hostID:
			if p := rm.peers[target]; p != nil {
				to = []*peer{p}
			}
		case target == 0 || target < 0:
			for id, p := range rm.peers {
				if target < 0 && id == -target {
					continue
				}
				to = append(to, p)
			}
		}
	}
	r.mu.Unlock()
	for _, p := range to {
		p.enqueue(message{kind: websocket.BinaryMessage, data: out})
	}
}

func (r *Relay) hostCommand(from *peer, c control) {
	r.mu.Lock()
	rm := from.room
	if rm == nil || rm.host != from {
		r.mu.Unlock()
		return
	}
	var kicked *peer
	switch c.Op {
	case "lock":
		rm.locked = true
	case "unlock":
		rm.locked = false
	case "kick":
		kicked = rm.peers[c.ID]
	}
	r.mu.Unlock()
	if kicked != nil {
		kicked.sendControl(control{Op: "closed", Reason: "the host removed you"})
		kicked.closeSoon()
	}
}

func (p *peer) reject(reason string) {
	p.sendControl(control{Op: "error", Reason: reason})
	p.closeSoon()
}

func (p *peer) sendControl(c control) {
	raw, _ := json.Marshal(c)
	p.enqueue(message{kind: websocket.TextMessage, data: raw})
}

// never blocks: a peer that cannot keep up is dropped rather than stalling
// everyone sending to it.
func (p *peer) enqueue(m message) {
	select {
	case <-p.done:
	case p.send <- m:
	default:
		slog.Warn("relay peer not keeping up, dropping it", "id", p.id)
		p.close()
	}
}

// lets the write loop flush what is queued (an error or a goodbye) first.
func (p *peer) closeSoon() {
	go func() {
		time.Sleep(250 * time.Millisecond)
		p.close()
	}()
}

func (p *peer) close() {
	p.once.Do(func() {
		close(p.done)
		p.conn.Close()
	})
}

func (p *peer) writeLoop() {
	ticker := time.NewTicker(pingInterval)
	defer ticker.Stop()
	for {
		select {
		case <-p.done:
			return
		case m := <-p.send:
			p.conn.SetWriteDeadline(time.Now().Add(writeTimeout))
			if err := p.conn.WriteMessage(m.kind, m.data); err != nil {
				p.close()
				return
			}
		case <-ticker.C:
			p.conn.SetWriteDeadline(time.Now().Add(writeTimeout))
			if err := p.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				p.close()
				return
			}
		}
	}
}

func newCode() string {
	var b strings.Builder
	for i := 0; i < CodeLength; i++ {
		n, _ := rand.Int(rand.Reader, big.NewInt(int64(len(codeAlphabet))))
		b.WriteByte(codeAlphabet[n.Int64()])
	}
	return b.String()
}

// a player id: 2 .. 2^31-1, never 1 (the host).
func newPeerID() int32 {
	n, _ := rand.Int(rand.Reader, big.NewInt(1<<31-3))
	return int32(n.Int64()) + 2
}
