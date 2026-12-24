package relay

import (
	"cmp"
	"crypto/rand"
	"encoding/binary"
	"encoding/json"
	"errors"
	"log/slog"
	"math/big"
	"net/http"
	"net/netip"
	"slices"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"github.com/gorilla/websocket"

	"rush-fracture/backend/internal/limit"
)

const (
	maxRooms           = 256
	maxConns           = 1024
	maxRoomsPerAddress = 8
	maxConnsPerAddress = 24 // a few households behind one address

	codeLength   = 6
	codeAlphabet = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"

	// how long a seat waits for its player's connection to come back
	defaultGrace = 45 * time.Second
	// wrong codes an address may try in a minute. there are a billion codes
	maxGuesses = 10
)

// Relay holds the open rooms. one value serves the whole process.
type Relay struct {
	grace   time.Duration
	guesses *limit.Limit
	held    atomic.Int64 // bytes kept or waiting for anybody, see maxHeld

	mu       sync.Mutex
	rooms    map[string]*room
	conns    map[*conn]struct{}
	perFrom  map[netip.Prefix]int
	stopping bool
}

func New() *Relay {
	return &Relay{
		grace:   defaultGrace,
		guesses: limit.New(maxGuesses, time.Minute),
		rooms:   map[string]*room{},
		conns:   map[*conn]struct{}{},
		perFrom: map[netip.Prefix]int{},
	}
}

// the game is not a web page: a request that says it comes from one is some
// other site using a visitor's browser.
var upgrader = websocket.Upgrader{
	ReadBufferSize:  4096,
	WriteBufferSize: 4096,
	CheckOrigin:     func(r *http.Request) bool { return r.Header.Get("Origin") == "" },
}

// Serve turns the request into a connection and serves it until it ends. from
// is who is asking, and name is theirs on this server, or empty. false means
// this address has too many connections open, and nothing was answered.
func (r *Relay) Serve(w http.ResponseWriter, req *http.Request, from netip.Addr, name string) bool {
	network := limit.Network(from)
	c := newConn(nil, network, name, &r.held)
	r.mu.Lock()
	if len(r.conns) >= maxConns || r.perFrom[network] >= maxConnsPerAddress {
		r.mu.Unlock()
		return false
	}
	r.conns[c] = struct{}{}
	r.perFrom[network]++
	r.mu.Unlock()
	defer func() {
		r.mu.Lock()
		defer r.mu.Unlock()
		delete(r.conns, c)
		if r.perFrom[network]--; r.perFrom[network] == 0 {
			delete(r.perFrom, network)
		}
	}()

	ws, err := upgrader.Upgrade(w, req, nil)
	if err != nil {
		return true // the upgrader has answered
	}
	c.ws = ws
	rm, s := r.greet(c, from)
	if s == nil {
		c.finish()
		c.write(func() {})
		return true
	}
	written := make(chan struct{})
	go func() {
		c.write(func() {
			rm.mu.Lock()
			defer rm.mu.Unlock()
			if s.conn == c {
				s.ack()
			}
		})
		close(written)
	}()
	why := r.read(c, rm, s)
	rm.mu.Lock()
	switch {
	case s.conn != c: // removed, or on another connection already
	case why == "":
		rm.goneAway(s)
	default:
		rm.remove(s, why)
	}
	rm.mu.Unlock()
	c.finish()
	<-written
	return true
}

// reads the hello and finds the seat it asks for, or says why not.
func (r *Relay) greet(c *conn, from netip.Addr) (*room, *seat) {
	c.ws.SetReadLimit(maxHello)
	c.ws.SetReadDeadline(time.Now().Add(helloTimeout))
	kind, raw, err := c.ws.ReadMessage()
	if err != nil {
		return nil, nil
	}
	var hello message
	if kind != websocket.TextMessage || json.Unmarshal(raw, &hello) != nil {
		hello.Op = ""
	}
	refuse := func(why, game string) (*room, *seat) {
		c.push(textFrame(message{Op: "error", Why: why, Game: game}))
		return nil, nil
	}
	switch {
	case hello.Op != "host" && hello.Op != "join" && hello.Op != "resume":
		return refuse(whyBadHello, "")
	case hello.V != Version:
		return refuse(whyVersion, "")
	case hello.Op != "resume" && !isVersion(hello.Game):
		return refuse(whyBadHello, "")
	case hello.Op == "host":
		if hello.About != nil && !hello.About.valid() {
			return refuse(whyBadHello, "")
		}
		if hello.Public && c.name == "" {
			return refuse(whyNoName, "")
		}
		rm, s, why := r.openRoom(c, hello)
		if why != "" {
			return refuse(why, "")
		}
		return rm, s
	}
	// a wrong code costs a guess, and so does a wrong pass
	if r.guesses.Empty(from) {
		return refuse(whySlowDown, "")
	}
	hello.Code = strings.ToUpper(strings.TrimSpace(hello.Code))
	r.mu.Lock()
	rm := r.rooms[hello.Code]
	r.mu.Unlock()
	if rm == nil {
		r.guesses.Take(from)
		if hello.Op == "resume" {
			return refuse(whyGone, "")
		}
		return refuse(whyNoRoom, "")
	}
	rm.mu.Lock()
	defer rm.mu.Unlock()
	s, why := (*seat)(nil), whyNoRoom
	switch {
	case rm.closed:
	case hello.Op == "resume":
		if s = rm.seatOf(hello.Pass); s == nil || !rm.comeBack(s, c, hello.Got) {
			r.guesses.Take(from)
			s, why = nil, whyGone
		}
	default:
		s, why = rm.join(c, hello)
	}
	if s == nil {
		return refuse(why, rm.game)
	}
	return rm, s
}

func (r *Relay) openRoom(c *conn, hello message) (*room, *seat, string) {
	r.mu.Lock()
	defer r.mu.Unlock()
	if r.stopping {
		return nil, nil, whyRestart
	}
	mine := 0
	for _, rm := range r.rooms {
		if rm.owner == c.from {
			mine++
		}
	}
	if len(r.rooms) >= maxRooms || mine >= maxRoomsPerAddress {
		return nil, nil, whyBusy
	}
	code := newCode()
	for r.rooms[code] != nil {
		code = newCode()
	}
	rm := &room{
		code: code, game: hello.Game, host: c.name, owner: c.from,
		public: hello.Public, seats: map[int32]*seat{}, opened: time.Now(),
		held: &r.held, grace: r.grace, empty: r.forget,
	}
	if hello.About != nil {
		rm.about = *hello.About
	}
	s, pass := rm.addSeat(hostID, c)
	r.rooms[code] = rm
	slog.Info("room opened", "rooms", len(r.rooms))
	c.push(textFrame(message{Op: "hosted", Code: code, ID: hostID, Pass: pass}))
	return rm, s, ""
}

func (rm *room) join(c *conn, hello message) (*seat, string) {
	if hello.Game != rm.game {
		return nil, whyVersion
	}
	known := false
	if hello.Pass != "" {
		// a player whose game stopped and started again: their old seat may
		// still be waiting for them
		if old := rm.seatOf(hello.Pass); old != nil && old.id != hostID {
			rm.remove(old, whyGone)
		}
		known = rm.remembers(hello.Pass)
	}
	switch {
	case rm.locked && !known:
		return nil, whyStarted
	case len(rm.seats) >= maxSeats:
		return nil, whyFull
	}
	s, pass := rm.addSeat(rm.newID(), c)
	c.push(textFrame(message{Op: "joined", Code: rm.code, ID: s.id, Pass: pass, Name: rm.host}))
	rm.tellHost(message{Op: "peer_joined", ID: s.id, Name: c.name})
	return s, ""
}

// a room that closed. it still holds its own lock.
func (r *Relay) forget(rm *room, why string) {
	go func() {
		r.mu.Lock()
		defer r.mu.Unlock()
		delete(r.rooms, rm.code)
		slog.Info("room closed", "why", why, "after", time.Since(rm.opened).Round(time.Second), "rooms", len(r.rooms))
	}()
}

// reads until the connection ends. an empty answer means it broke and the seat
// should wait; anything else is why the seat is over.
func (r *Relay) read(c *conn, rm *room, s *seat) string {
	c.ws.SetReadLimit(maxFrame)
	for {
		c.ws.SetReadDeadline(time.Now().Add(deadline))
		kind, raw, err := c.ws.ReadMessage()
		now := time.Now()
		switch {
		case websocket.IsCloseError(err, websocket.CloseNormalClosure):
			return whyLeft
		case err != nil && !errors.Is(err, websocket.ErrReadLimit):
			return ""
		case err != nil || !c.bytes.spend(len(raw), now) || !c.messages.spend(1, now):
			slog.Warn("a connection sent more than a game does and was closed")
			return whyFlood
		}
		rm.mu.Lock()
		ok := s.conn == c && rm.take(s, kind, raw)
		rm.mu.Unlock()
		if !ok {
			return ""
		}
	}
}

// one message from a seat. false when it makes no sense and the connection
// should be dropped.
func (rm *room) take(s *seat, kind int, raw []byte) bool {
	if kind == websocket.BinaryMessage {
		if len(raw) < headerSize {
			return false
		}
		if n := binary.LittleEndian.Uint32(raw[6:10]); n != 0 {
			if isNew, ok := s.count(n); !isNew {
				return ok
			}
		}
		rm.forward(s, raw)
		return true
	}
	var m message
	if json.Unmarshal(raw, &m) != nil {
		return false
	}
	if m.Op == "ack" {
		return rm.acknowledged(s, m.Got)
	}
	if isNew, ok := s.count(m.N); !isNew {
		return ok
	}
	if s.id != hostID {
		return true
	}
	switch m.Op {
	case "lock":
		rm.locked = true
	case "unlock":
		rm.locked = false
	case "kick":
		if p := rm.seats[m.ID]; p != nil && p.id != hostID {
			why := whyKicked
			if m.Why == whyStarted {
				why = whyStarted // they got in as the door closed
			}
			rm.remove(p, why)
		}
	case "about":
		if m.About != nil && m.About.valid() {
			rm.about = *m.About
		}
		rm.public = m.Public && rm.host != ""
	}
	return true
}

// Public lists the rooms anyone may join right now, the newest first.
func (r *Relay) Public() []Listing {
	r.mu.Lock()
	rooms := make([]*room, 0, len(r.rooms))
	for _, rm := range r.rooms {
		rooms = append(rooms, rm)
	}
	r.mu.Unlock()
	slices.SortFunc(rooms, func(a, b *room) int { return cmp.Or(b.opened.Compare(a.opened), cmp.Compare(a.code, b.code)) })
	list := []Listing{}
	for _, rm := range rooms {
		rm.mu.Lock()
		host := rm.seats[hostID]
		if rm.public && !rm.locked && host != nil && host.conn != nil && len(rm.seats) < maxSeats {
			list = append(list, Listing{Code: rm.code, Host: rm.host, Game: rm.game, Players: len(rm.seats), Seats: maxSeats, About: rm.about})
		}
		rm.mu.Unlock()
	}
	return list
}

// Stop closes every room, telling everyone why, and waits a moment for the
// news to go out.
func (r *Relay) Stop() {
	r.mu.Lock()
	r.stopping = true
	rooms := make([]*room, 0, len(r.rooms))
	for _, rm := range r.rooms {
		rooms = append(rooms, rm)
	}
	r.mu.Unlock()
	for _, rm := range rooms {
		rm.mu.Lock()
		rm.close(whyRestart)
		rm.mu.Unlock()
	}
	for range 40 {
		r.mu.Lock()
		left := len(r.conns)
		r.mu.Unlock()
		if left == 0 {
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
}

func isVersion(s string) bool {
	return s != "" && len(s) <= 16 && strings.Trim(s, "0123456789abcdefghijklmnopqrstuvwxyz.-") == ""
}

func newCode() string {
	var b strings.Builder
	for range codeLength {
		n, _ := rand.Int(rand.Reader, big.NewInt(int64(len(codeAlphabet))))
		b.WriteByte(codeAlphabet[n.Int64()])
	}
	return b.String()
}
