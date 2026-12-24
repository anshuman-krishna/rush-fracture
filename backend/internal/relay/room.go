package relay

import (
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"encoding/base64"
	"encoding/binary"
	"math/big"
	"net/netip"
	"sync"
	"sync/atomic"
	"time"
)

const (
	hostID   = int32(1)
	maxSeats = 5 // the host and four players, the game's own limit

	// what is kept for a seat in case it has to be sent again: up to maxKept,
	// and when all seats together hold more than maxKeptTotal, no more than a
	// fair share each. a healthy connection acknowledges long before that.
	maxKept      = 1 << 20
	maxKeptTotal = 128 << 20
	fairShare    = 64 << 10

	// an ack goes out at once after this many numbered messages
	ackEvery = 256

	maxRemembered = 16
)

type passHash [sha256.Size]byte

func newPass() (string, passHash) {
	raw := make([]byte, 24)
	rand.Read(raw)
	pass := base64.RawURLEncoding.EncodeToString(raw)
	return pass, sha256.Sum256([]byte(pass))
}

// room is a host and their players. mu guards everything in it, seats too.
type room struct {
	mu     sync.Mutex
	code   string
	game   string
	host   string // the host's name, for the list
	owner  netip.Prefix
	public bool
	about  About
	locked bool
	closed bool
	seats  map[int32]*seat
	left   []passHash // of players who are gone, and may come back to a locked room
	opened time.Time

	kept  *atomic.Int64 // bytes held for all seats of all rooms
	grace time.Duration
	empty func(*room, string) // called once, when the room closes, and why
}

// seat is one player's place. it stays theirs while the connection is away.
type seat struct {
	id   int32
	pass passHash
	conn *conn // nil while away
	wait *time.Timer

	sent, got uint32  // numbered messages: to them, and from them
	told      uint32  // how much of got they have been told about
	kept      []frame // sent, but not acknowledged
	size      int
}

func (rm *room) addSeat(id int32, c *conn) (*seat, string) {
	pass, hash := newPass()
	s := &seat{id: id, pass: hash, conn: c}
	rm.seats[id] = s
	return s, pass
}

func (rm *room) newID() int32 {
	for {
		n, _ := rand.Int(rand.Reader, big.NewInt(1<<31-3))
		if id := int32(n.Int64()) + 2; rm.seats[id] == nil {
			return id
		}
	}
}

func (rm *room) seatOf(pass string) *seat {
	hash := sha256.Sum256([]byte(pass))
	for _, s := range rm.seats {
		if subtle.ConstantTimeCompare(s.pass[:], hash[:]) == 1 {
			return s
		}
	}
	return nil
}

func (rm *room) remembers(pass string) bool {
	hash := sha256.Sum256([]byte(pass))
	for _, left := range rm.left {
		if subtle.ConstantTimeCompare(left[:], hash[:]) == 1 {
			return true
		}
	}
	return false
}

// numbers a frame for this seat, keeps it, and sends it if they are here.
func (rm *room) deliver(s *seat, f frame) {
	if f.number != 0 {
		s.kept = append(s.kept, f)
		s.size += f.size()
		if total := rm.kept.Add(int64(f.size())); s.size > maxKept || (total > maxKeptTotal && s.size > fairShare) {
			rm.remove(s, whyTooSlow)
			return
		}
	}
	if s.conn != nil {
		s.conn.push(f)
	}
}

func (rm *room) tell(s *seat, m message) {
	s.sent++
	m.N = s.sent
	rm.deliver(s, textFrame(m))
}

func (rm *room) tellHost(m message) {
	if host := rm.seats[hostID]; host != nil {
		rm.tell(host, m)
	}
}

func (rm *room) tellPlayers(m message) {
	for _, s := range rm.seats {
		if s.id != hostID {
			rm.tell(s, m)
		}
	}
}

// the other side has everything up to got.
func (rm *room) acknowledged(s *seat, got uint32) bool {
	if got > s.sent || got < s.sent-uint32(len(s.kept)) {
		return false
	}
	for len(s.kept) > 0 && s.kept[0].number <= got {
		rm.kept.Add(-int64(s.kept[0].size()))
		s.size -= s.kept[0].size()
		s.kept[0] = frame{}
		s.kept = s.kept[1:]
	}
	return true
}

// counts a numbered message from this seat. new is false for one that came
// before (sent again after a resume), ok is false when some are missing.
func (s *seat) count(n uint32) (isNew, ok bool) {
	if n <= s.got {
		return false, true
	}
	if n != s.got+1 {
		return false, false
	}
	s.got++
	if s.got-s.told >= ackEvery {
		s.ack()
	}
	return true, true
}

func (s *seat) ack() {
	s.told = s.got
	if s.conn != nil {
		s.conn.push(textFrame(message{Op: "ack", Got: s.got}))
	}
}

func (rm *room) forward(from *seat, raw []byte) {
	target := int32(binary.LittleEndian.Uint32(raw[:4]))
	f := frame{body: raw[headerSize:]}
	binary.LittleEndian.PutUint32(f.head[:4], uint32(from.id))
	f.head[4], f.head[5] = raw[4], raw[5]
	reliable := binary.LittleEndian.Uint32(raw[6:10]) != 0

	for id, s := range rm.seats {
		switch {
		case from.id != hostID:
			if id != hostID {
				continue
			}
		case id == hostID, target > 0 && id != target, target < 0 && id == -target:
			continue
		}
		if reliable {
			s.sent++
			f.number = s.sent
			binary.LittleEndian.PutUint32(f.head[6:10], f.number)
		} else if s.conn == nil {
			continue
		}
		rm.deliver(s, f)
	}
}

// the connection of this seat broke. the seat waits for another.
func (rm *room) goneAway(s *seat) {
	s.conn = nil
	s.wait = time.AfterFunc(rm.grace, func() {
		rm.mu.Lock()
		defer rm.mu.Unlock()
		if s.conn == nil && rm.seats[s.id] == s {
			rm.remove(s, whyGone)
		}
	})
	if s.id == hostID {
		rm.tellPlayers(message{Op: "host_away"})
	} else {
		rm.tellHost(message{Op: "peer_away", ID: s.id})
	}
}

// back on another connection, which has everything up to got.
func (rm *room) comeBack(s *seat, c *conn, got uint32) bool {
	if !rm.acknowledged(s, got) {
		return false
	}
	wasAway := s.conn == nil
	if wasAway {
		s.wait.Stop()
	} else {
		s.conn.finish() // they noticed the break before we did
	}
	s.conn = c
	s.told = s.got
	c.push(textFrame(message{Op: "resumed", Got: s.got}))
	c.push(s.kept...)
	if wasAway && s.id == hostID {
		rm.tellPlayers(message{Op: "host_back"})
	} else if wasAway {
		rm.tellHost(message{Op: "peer_back", ID: s.id})
	}
	return true
}

// takes a seat away. without its host the whole room closes.
func (rm *room) remove(s *seat, why string) {
	if rm.seats[s.id] != s {
		return
	}
	delete(rm.seats, s.id)
	if s.wait != nil {
		s.wait.Stop()
	}
	rm.kept.Add(-int64(s.size))
	s.kept, s.size = nil, 0
	if s.conn != nil {
		s.sent++
		s.conn.push(textFrame(message{Op: "closed", Why: why, N: s.sent}))
		s.conn.finish()
		s.conn = nil
	}
	if s.id == hostID {
		switch why {
		case whyLeft:
			why = whyHostLeft
		case whyGone, whyTooSlow, whyFlood:
			why = whyHostLost
		}
		rm.close(why)
		return
	}
	if why != whyKicked && why != whyFlood && len(rm.left) < maxRemembered {
		rm.left = append(rm.left, s.pass)
	}
	rm.tellHost(message{Op: "peer_left", ID: s.id})
}

func (rm *room) close(why string) {
	if rm.closed {
		return
	}
	rm.closed = true
	for _, s := range rm.seats {
		if s.id != hostID {
			rm.remove(s, why)
		}
	}
	if host := rm.seats[hostID]; host != nil {
		rm.remove(host, why)
	}
	rm.empty(rm, why)
}
