package relay

import (
	"bytes"
	"encoding/binary"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"runtime"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

const reliable, unreliable = true, false

// a relay with a short grace. X-From and X-Name stand in for what the api
// works out about whoever connects.
func serve(t *testing.T, grace time.Duration) (*Relay, string) {
	t.Helper()
	before := runtime.NumGoroutine()
	r := New()
	r.grace = grace
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, req *http.Request) {
		from, err := netip.ParseAddr(req.Header.Get("X-From"))
		if err != nil {
			from = netip.MustParseAddr("203.0.113.7")
		}
		if !r.Serve(w, req, from, req.Header.Get("X-Name")) {
			http.Error(w, "busy", http.StatusTooManyRequests)
		}
	}))
	t.Cleanup(func() {
		r.Stop()
		srv.CloseClientConnections()
		srv.Close()
		eventually(t, "every room and byte to be let go", func() bool {
			r.mu.Lock()
			defer r.mu.Unlock()
			return len(r.rooms) == 0 && len(r.conns) == 0 && len(r.perFrom) == 0 && r.held.Load() == 0
		})
		eventually(t, "every goroutine to end", func() bool { return runtime.NumGoroutine() <= before+2 })
	})
	return r, "ws" + strings.TrimPrefix(srv.URL, "http")
}

func eventually(t *testing.T, what string, done func() bool) {
	t.Helper()
	for range 200 {
		if done() {
			return
		}
		time.Sleep(10 * time.Millisecond)
	}
	t.Errorf("still waiting for %s", what)
}

// client speaks the protocol the way the game does.
type client struct {
	t         *testing.T
	ws        *websocket.Conn
	url       string
	header    http.Header
	code      string
	pass      string
	id        int32
	sent, got uint32
	acked     uint32 // the last ack from the server
}

func connect(t *testing.T, url string, header http.Header) *client {
	t.Helper()
	c := &client{t: t, url: url, header: header}
	c.dial()
	return c
}

func (c *client) dial() {
	c.t.Helper()
	ws, _, err := websocket.DefaultDialer.Dial(c.url, c.header)
	if err != nil {
		c.t.Fatalf("dial: %v", err)
	}
	c.t.Cleanup(func() { ws.Close() })
	c.ws = ws
}

func (c *client) write(kind int, raw []byte) {
	c.t.Helper()
	c.ws.SetWriteDeadline(time.Now().Add(2 * time.Second))
	if err := c.ws.WriteMessage(kind, raw); err != nil {
		c.t.Fatalf("write: %v", err)
	}
}

func (c *client) say(m message) {
	c.t.Helper()
	raw, _ := json.Marshal(m)
	c.write(websocket.TextMessage, raw)
}

// a request of the host's, which is numbered
func (c *client) ask(m message) {
	c.t.Helper()
	c.sent++
	m.N = c.sent
	c.say(m)
}

func packet(target int32, n uint32, body string) []byte {
	raw := make([]byte, headerSize, headerSize+len(body))
	binary.LittleEndian.PutUint32(raw, uint32(target))
	if n != 0 {
		raw[4] = 2
	}
	raw[5] = 3
	binary.LittleEndian.PutUint32(raw[6:], n)
	return append(raw, body...)
}

func (c *client) send(target int32, isReliable bool, body string) {
	c.t.Helper()
	n := uint32(0)
	if isReliable {
		c.sent++
		n = c.sent
	}
	c.write(websocket.BinaryMessage, packet(target, n, body))
}

// the next message that is not an ack: "op ..." for text, "from: body" for a
// packet. it checks the numbers on the way.
func (c *client) read() string {
	c.t.Helper()
	for {
		c.ws.SetReadDeadline(time.Now().Add(3 * time.Second))
		kind, raw, err := c.ws.ReadMessage()
		if closed := (*websocket.CloseError)(nil); errors.As(err, &closed) && closed.Text != "" {
			return "end: " + closed.Text
		} else if err != nil {
			return "end"
		}
		if kind == websocket.BinaryMessage {
			if raw[5] != 3 {
				c.t.Errorf("the channel changed on the way: %d", raw[5])
			}
			if n := binary.LittleEndian.Uint32(raw[6:]); n != 0 {
				c.count(n)
			}
			return fmt.Sprintf("%d: %s", int32(binary.LittleEndian.Uint32(raw)), raw[headerSize:])
		}
		var m message
		if err := json.Unmarshal(raw, &m); err != nil {
			c.t.Fatalf("bad text %q: %v", raw, err)
		}
		if m.Op == "ack" {
			c.acked = m.Got
			continue
		}
		if m.N != 0 {
			c.count(m.N)
		}
		switch m.Op {
		case "hosted", "joined":
			c.code, c.pass, c.id = m.Code, m.Pass, m.ID
		}
		out := m.Op
		if m.ID != 0 {
			out += fmt.Sprintf(" %d", m.ID)
		}
		if m.Name != "" {
			out += " " + m.Name
		}
		if m.Why != "" {
			out += " " + m.Why
		}
		if m.Op == "resumed" {
			out += fmt.Sprintf(" at %d", m.Got)
		}
		return out
	}
}

func (c *client) count(n uint32) {
	c.t.Helper()
	if n != c.got+1 {
		c.t.Errorf("number %d after %d", n, c.got)
	}
	c.got = n
}

func (c *client) want(want string) {
	c.t.Helper()
	if got := c.read(); got != want {
		c.t.Fatalf("got %q, want %q", got, want)
	}
}

// proves nothing else is on its way to c: a marker from the host arrives next
func (c *client) wantNothingBefore(host *client) {
	c.t.Helper()
	host.send(c.id, reliable, "marker")
	c.want("1: marker")
}

// the connection breaks, with no goodbye
func (c *client) drop() { c.ws.NetConn().Close() }

func (c *client) resume() {
	c.t.Helper()
	c.dial()
	c.say(message{Op: "resume", V: Version, Code: c.code, Pass: c.pass, Got: c.got})
}

func host(t *testing.T, url string) *client {
	t.Helper()
	h := connect(t, url, nil)
	h.say(message{Op: "host", V: Version, Game: "1.0.0"})
	h.want("hosted 1")
	if len(h.code) != codeLength || strings.Trim(h.code, codeAlphabet) != "" || len(h.pass) < 30 {
		t.Fatalf("a room with code %q and pass %q", h.code, h.pass)
	}
	return h
}

func join(t *testing.T, h *client) *client {
	t.Helper()
	c := connect(t, h.url, nil)
	c.say(message{Op: "join", V: Version, Game: "1.0.0", Code: " " + strings.ToLower(h.code)})
	if got := c.read(); !strings.HasPrefix(got, "joined ") || c.id <= hostID || c.code != h.code {
		t.Fatalf("got %q", got)
	}
	h.want(fmt.Sprintf("peer_joined %d", c.id))
	return c
}

// what a hello is answered with, and that the connection then ends
func refusal(t *testing.T, url string, header http.Header, hello message) string {
	t.Helper()
	c := connect(t, url, header)
	c.say(hello)
	return c.read()
}

func TestPacketsGoWhereTheyShould(t *testing.T) {
	_, url := serve(t, time.Second)
	h := host(t, url)
	a, b := join(t, h), join(t, h)

	// whatever id a player writes, the host gets it, from who really sent it
	a.send(b.id, reliable, "from a")
	h.want(fmt.Sprintf("%d: from a", a.id))
	b.wantNothingBefore(h)

	h.send(b.id, reliable, "to b")
	b.want("1: to b")
	a.wantNothingBefore(h)

	for _, kind := range []bool{reliable, unreliable} {
		h.send(0, kind, "all")
		a.want("1: all")
		b.want("1: all")
	}
	h.send(-a.id, unreliable, "not a")
	b.want("1: not a")
	a.wantNothingBefore(h)
	h.send(hostID, reliable, "to myself")
	h.send(99, reliable, "to nobody")
	a.wantNothingBefore(h)
	a.send(0, unreliable, "")
	h.want(fmt.Sprintf("%d: ", a.id))
}

func TestHellosThatAreRefused(t *testing.T) {
	_, url := serve(t, time.Second)
	h := host(t, url)
	about := &About{Together: "coop", Mode: "standard", Difficulty: "standard"}
	for _, c := range []struct {
		hello message
		want  string
	}{
		{message{Op: "dance", V: Version}, "end: bad_hello"},
		{message{Op: "host", V: 1, Game: "1.0.0"}, "end: version"},
		{message{Op: "host", V: Version}, "end: bad_hello"},
		{message{Op: "host", V: Version, Game: "<script>"}, "end: bad_hello"},
		{message{Op: "host", V: Version, Game: "1.0.0", Public: true, About: about}, "end: no_name"},
		{message{Op: "host", V: Version, Game: "1.0.0", About: &About{Together: "coop", Mode: "come and see", Difficulty: "standard"}}, "end: bad_hello"},
		{message{Op: "join", V: Version, Game: "1.0.0", Code: "ZZZZZZ"}, "end: no_room"},
		{message{Op: "join", V: Version, Game: "1.0.0", Code: ""}, "end: no_room"},
		{message{Op: "join", V: Version, Game: "1.1.0", Code: h.code}, "end: version 1.0.0"},
		{message{Op: "resume", V: Version, Code: h.code, Pass: "guess"}, "end: gone"},
		{message{Op: "resume", V: Version, Code: "ZZZZZZ", Pass: h.pass}, "end: gone"},
		{message{Op: "resume", V: Version, Code: h.code}, "end: gone"},
	} {
		if got := refusal(t, url, nil, c.hello); got != c.want {
			t.Errorf("%+v: got %q, want %q", c.hello, got, c.want)
		}
	}
	for what, raw := range map[string]struct {
		kind int
		body []byte
		want string
	}{
		"junk":             {websocket.TextMessage, []byte("hello?"), "end: bad_hello"},
		"a packet":         {websocket.BinaryMessage, packet(1, 0, "hi"), "end: bad_hello"},
		"an endless hello": {websocket.TextMessage, []byte(`{"op":"host","v":2,"game":"1.4.0"}` + strings.Repeat(" ", maxHello)), "end"},
	} {
		c := connect(t, url, nil)
		c.write(raw.kind, raw.body)
		if got := c.read(); got != raw.want {
			t.Errorf("%s: got %q, want %q", what, got, raw.want)
		}
	}
	// the room is none the worse for it
	h.send(0, reliable, "x")
	join(t, h)
}

func TestAWebPageCannotConnect(t *testing.T) {
	_, url := serve(t, time.Second)
	_, res, err := websocket.DefaultDialer.Dial(url, http.Header{"Origin": {"https://evil.example"}})
	if err == nil || res == nil || res.StatusCode != http.StatusForbidden {
		t.Fatalf("got %v (%v)", res, err)
	}
}

func TestFullLockedAndKicked(t *testing.T) {
	_, url := serve(t, time.Second)
	h := host(t, url)
	var players []*client
	for range maxSeats - 1 {
		players = append(players, join(t, h))
	}
	knock := message{Op: "join", V: Version, Game: "1.0.0", Code: h.code}
	if got := refusal(t, url, nil, knock); got != "end: full" {
		t.Errorf("a full room: got %q", got)
	}

	// only the host may send someone away
	players[1].ask(message{Op: "kick", ID: players[2].id})
	players[1].ask(message{Op: "lock"})
	players[1].send(0, reliable, "done")
	h.want(fmt.Sprintf("%d: done", players[1].id))
	h.ask(message{Op: "kick", ID: hostID})
	h.ask(message{Op: "kick", ID: players[0].id})
	players[0].want("end: kicked")
	h.want(fmt.Sprintf("peer_left %d", players[0].id))
	players[2].wantNothingBefore(h)

	h.ask(message{Op: "lock"})
	players[2].wantNothingBefore(h)
	if got := refusal(t, url, nil, knock); got != "end: started" {
		t.Errorf("a locked room: got %q", got)
	}
	h.ask(message{Op: "kick", ID: players[1].id, Why: "started"})
	players[1].want("end: started")
	h.want(fmt.Sprintf("peer_left %d", players[1].id))
	h.ask(message{Op: "kick", ID: players[3].id, Why: "because"})
	players[3].want("end: kicked")
	h.want(fmt.Sprintf("peer_left %d", players[3].id))
	for _, sent := range []*client{players[0], players[1]} {
		knock.Pass = sent.pass
		if got := refusal(t, url, nil, knock); got != "end: started" {
			t.Errorf("a player who was sent away: got %q", got)
		}
	}
	h.ask(message{Op: "unlock"})
	players[2].wantNothingBefore(h)
	join(t, h)
}

// a game does not stop sending because the host has had enough of it. closing
// on what is still coming in would reset the connection, and lose the reason.
func TestTheReasonArrivesWhateverIsStillBeingSent(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	a := join(t, h)
	stop, stopped := make(chan bool), make(chan bool)
	go func() {
		defer close(stopped)
		for {
			select {
			case <-stop:
				return
			case <-time.After(time.Millisecond):
				a.ws.WriteMessage(websocket.BinaryMessage, packet(0, 0, strings.Repeat("x", 500)))
			}
		}
	}()
	h.ask(message{Op: "kick", ID: a.id})
	time.Sleep(200 * time.Millisecond) // the news is there, and not read yet
	a.want("end: kicked")
	close(stop)
	<-stopped
}

func TestOnlyProvenNamesArePassedOn(t *testing.T) {
	_, url := serve(t, time.Second)
	named := func(name string) http.Header { return http.Header{"X-Name": {name}} }
	h := connect(t, url, named("rook"))
	h.say(message{Op: "host", V: Version, Game: "1.0.0"})
	h.want("hosted 1")
	knock := message{Op: "join", V: Version, Game: "1.0.0", Code: h.code, Name: "rook"}
	fern := connect(t, url, named("fern"))
	fern.say(knock)
	fern.read()
	h.want(fmt.Sprintf("peer_joined %d fern", fern.id))
	nobody := connect(t, url, nil)
	nobody.say(knock) // says it is rook
	if got := nobody.read(); got != fmt.Sprintf("joined %d rook", nobody.id) {
		t.Errorf("who the host is: got %q", got)
	}
	h.want(fmt.Sprintf("peer_joined %d", nobody.id))
}

func TestSayingGoodbye(t *testing.T) {
	r, url := serve(t, time.Minute)
	h := host(t, url)
	a, b := join(t, h), join(t, h)
	bye := websocket.FormatCloseMessage(websocket.CloseNormalClosure, "")
	a.write(websocket.CloseMessage, bye)
	h.want(fmt.Sprintf("peer_left %d", a.id))
	b.wantNothingBefore(h)
	h.write(websocket.CloseMessage, bye)
	b.want("end: host_left")
	eventually(t, "the room to go", func() bool { r.mu.Lock(); defer r.mu.Unlock(); return len(r.rooms) == 0 })
	if got := refusal(t, url, nil, message{Op: "join", V: Version, Game: "1.0.0", Code: h.code}); got != "end: no_room" {
		t.Errorf("got %q", got)
	}
}

func TestAPlayerDropsAndComesBack(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	a, b := join(t, h), join(t, h)
	h.send(a.id, reliable, "one")
	a.want("1: one")
	a.send(0, reliable, "first")
	h.want(fmt.Sprintf("%d: first", a.id))

	a.drop()
	h.want(fmt.Sprintf("peer_away %d", a.id))
	h.send(0, reliable, "two")
	h.send(0, unreliable, "old news")
	h.send(a.id, reliable, "three")
	b.want("1: two")
	b.want("1: old news")
	b.send(0, reliable, "still here")
	h.want(fmt.Sprintf("%d: still here", b.id))

	id, pass := a.id, a.pass
	a.resume()
	a.want("resumed at 1")
	a.want("1: two")
	a.want("1: three")
	h.want(fmt.Sprintf("peer_back %d", a.id))
	a.wantNothingBefore(h)
	a.send(0, reliable, "second")
	h.want(fmt.Sprintf("%d: second", a.id))
	if a.id != id || a.pass != pass {
		t.Error("the seat changed")
	}

	// a packet the server already had, sent again to be safe
	a.write(websocket.BinaryMessage, packet(0, 2, "second"))
	a.send(0, unreliable, "after")
	h.want(fmt.Sprintf("%d: after", a.id))
}

func TestTheHostDropsAndComesBack(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	a, b := join(t, h), join(t, h)
	h.drop()
	a.want("host_away")
	b.want("host_away")
	a.send(0, reliable, "are you there")
	a.send(0, unreliable, "i am at 3, 4")
	b.send(0, reliable, "me too")
	time.Sleep(50 * time.Millisecond)

	h.resume()
	h.want("resumed at 0")
	got := map[string]bool{h.read(): true, h.read(): true}
	if !got[fmt.Sprintf("%d: are you there", a.id)] || !got[fmt.Sprintf("%d: me too", b.id)] {
		t.Errorf("the host got %v", got)
	}
	a.want("host_back")
	b.want("host_back")
	h.send(0, reliable, "carry on")
	a.want("1: carry on")
	b.want("1: carry on")
}

// the game often knows its connection is dead before the server does
func TestComingBackBeforeTheBreakIsNoticed(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	a := join(t, h)
	first := a.ws
	a.resume()
	a.want("resumed at 0")
	h.send(0, reliable, "hello again")
	a.want("1: hello again")
	first.SetReadDeadline(time.Now().Add(2 * time.Second))
	if _, _, err := first.ReadMessage(); err == nil {
		t.Error("the first connection should be closed")
	}
	a.wantNothingBefore(h)
}

func TestASeatIsGivenUpInTheEnd(t *testing.T) {
	_, url := serve(t, 100*time.Millisecond)
	h := host(t, url)
	a, b := join(t, h), join(t, h)
	h.ask(message{Op: "lock"})
	a.drop()
	h.want(fmt.Sprintf("peer_away %d", a.id))
	h.want(fmt.Sprintf("peer_left %d", a.id))
	if got := refusal(t, url, nil, message{Op: "resume", V: Version, Code: h.code, Pass: a.pass, Got: a.got}); got != "end: gone" {
		t.Errorf("too late: got %q", got)
	}

	// but the room still knows them, and lets them in past the lock
	back := connect(t, url, nil)
	back.say(message{Op: "join", V: Version, Game: "1.0.0", Code: h.code, Pass: a.pass})
	if got := back.read(); got != fmt.Sprintf("joined %d", back.id) || back.id == a.id {
		t.Fatalf("got %q", got)
	}
	h.want(fmt.Sprintf("peer_joined %d", back.id))

	h.drop()
	for _, p := range []*client{b, back} {
		p.want("host_away")
		p.want("end: host_lost")
	}
}

func TestEveryAbsenceIsTimedOnItsOwn(t *testing.T) {
	const grace = time.Second
	_, url := serve(t, grace)
	h := host(t, url)
	a := join(t, h)
	a.drop()
	h.want(fmt.Sprintf("peer_away %d", a.id))
	a.resume()
	a.want("resumed at 0")
	h.want(fmt.Sprintf("peer_back %d", a.id))
	time.Sleep(grace / 2)
	again := time.Now()
	a.drop()
	h.want(fmt.Sprintf("peer_away %d", a.id))
	h.want(fmt.Sprintf("peer_left %d", a.id))
	if waited := time.Since(again); waited < grace {
		t.Errorf("given up after %v: that was the first absence's time", waited)
	}
}

// the game itself stopped and was started again, sooner than anyone noticed
func TestTheOldSeatMakesRoomForItsPlayer(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	a := join(t, h)
	h.ask(message{Op: "lock"})
	a.wantNothingBefore(h)
	again := connect(t, url, nil)
	again.say(message{Op: "join", V: Version, Game: "1.0.0", Code: h.code, Pass: a.pass})
	h.want(fmt.Sprintf("peer_left %d", a.id))
	if got := again.read(); !strings.HasPrefix(got, "joined") {
		t.Fatalf("got %q", got)
	}
	h.want(fmt.Sprintf("peer_joined %d", again.id))
	if got := refusal(t, url, nil, message{Op: "join", V: Version, Game: "1.0.0", Code: h.code, Pass: h.pass}); got != "end: started" {
		t.Errorf("the host's pass is not a player's: got %q", got)
	}
}

func TestNonsenseEndsTheConnectionNotTheSeat(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	for what, raw := range map[string]struct {
		kind int
		body []byte
	}{
		"a packet with no header":       {websocket.BinaryMessage, []byte{1, 0, 0}},
		"a number out of turn":          {websocket.BinaryMessage, packet(0, 7, "x")},
		"text that is not json":         {websocket.TextMessage, []byte("{")},
		"an ack for what was not sent":  {websocket.TextMessage, []byte(`{"op":"ack","got":400}`)},
		"an ack from before the last":   {websocket.TextMessage, []byte(`{"op":"ack","got":0}`)},
		"a request with a wrong number": {websocket.TextMessage, []byte(`{"op":"lock","n":9}`)},
	} {
		a := join(t, h)
		h.send(a.id, reliable, "x")
		a.want("1: x")
		a.say(message{Op: "ack", Got: 1})
		a.write(raw.kind, raw.body)
		if got := h.read(); got != fmt.Sprintf("peer_away %d", a.id) {
			t.Fatalf("%s: the host got %q", what, got)
		}
		a.resume()
		if got := a.read(); got != "resumed at 0" {
			t.Fatalf("%s: got %q", what, got)
		}
		h.want(fmt.Sprintf("peer_back %d", a.id))
		h.ask(message{Op: "kick", ID: a.id})
		h.want(fmt.Sprintf("peer_left %d", a.id))
	}
}

func TestAnOversizedPacketEndsTheSeat(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	a := join(t, h)
	a.send(0, reliable, strings.Repeat("x", maxFrame-headerSize))
	if got := h.read(); len(got) < maxFrame-headerSize {
		t.Fatal("the largest packet allowed should pass")
	}
	a.send(0, reliable, strings.Repeat("x", maxFrame-headerSize+1))
	h.want(fmt.Sprintf("peer_left %d", a.id))
}

func TestAFloodEndsTheSeat(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	a := join(t, h)
	// written in one piece, so that only the relay has to be quick. a frame is
	// two bytes for "binary, this long", a mask of zeros, and the packet
	tiny := append([]byte{0x82, 0x80 | headerSize, 0, 0, 0, 0}, packet(0, 0, "")...)
	a.ws.SetWriteDeadline(time.Now().Add(2 * time.Second))
	if _, err := a.ws.NetConn().Write(bytes.Repeat(tiny, 2*int(guestPace.messagesAtOnce))); err != nil {
		t.Fatal(err)
	}
	for got := h.read(); got != fmt.Sprintf("peer_left %d", a.id); got = h.read() {
		if got != fmt.Sprintf("%d: ", a.id) {
			t.Fatalf("got %q", got)
		}
	}

	const body = 60000
	large := append([]byte{0x82, 0x80 | 126, (body + headerSize) >> 8, (body + headerSize) & 0xff, 0, 0, 0, 0}, packet(0, 0, strings.Repeat("x", body))...)
	h.ws.SetWriteDeadline(time.Now().Add(5 * time.Second))
	h.ws.NetConn().Write(bytes.Repeat(large, 6*int(hostPace.bytesAtOnce)/body)) // cut off at some point
	if got := h.read(); !strings.HasPrefix(got, "end") {
		t.Errorf("got %q", got)
	}
	if got := refusal(t, url, nil, message{Op: "join", V: Version, Game: "1.0.0", Code: h.code}); got != "end: no_room" {
		t.Errorf("the host's room should be gone: got %q", got)
	}
}

func TestGuestsTogetherCannotCostTheHostItsLine(t *testing.T) {
	_, url := serve(t, time.Minute)
	h := host(t, url)
	var guests []*client
	for range maxSeats - 1 {
		guests = append(guests, join(t, h))
	}
	large := packet(0, 0, strings.Repeat("x", 32<<10))
	perGuest := int(guestPace.bytesAtOnce) / len(large)
	for _, g := range guests {
		for range perGuest {
			if err := g.ws.WriteMessage(websocket.BinaryMessage, large); err != nil {
				t.Fatal(err)
			}
		}
	}
	// the host has not read a byte of it so far
	for n := range perGuest * len(guests) {
		if got := h.read(); !strings.HasSuffix(got, "xxx") {
			t.Fatalf("after %d of their packets: %.60q", n, got)
		}
	}
}

func TestBudget(t *testing.T) {
	now := time.Now()
	b := budget{left: 100, burst: 100, rate: 10, at: now}
	if !b.spend(100, now) || b.spend(1, now) {
		t.Error("the burst, and no more")
	}
	b = budget{left: 0, burst: 100, rate: 10, at: now}
	if !b.spend(10, now.Add(time.Second)) || b.spend(1, now.Add(time.Second)) {
		t.Error("a second gives back what the rate says")
	}
	if b.spend(101, now.Add(time.Hour)) {
		t.Error("an hour saves up no more than the burst")
	}
}

// one player's line is so bad that nothing gets through
func TestASlowReaderHoldsNobodyUp(t *testing.T) {
	r, url := serve(t, time.Minute)
	h := host(t, url)
	slow, quick := join(t, h), join(t, h)
	// the server's side of the slow line: what the sockets take is little
	r.mu.Lock()
	rm := r.rooms[h.code]
	r.mu.Unlock()
	body := strings.Repeat("x", 32<<10)
	const packets, atOnce = 5 * maxKept / 4 / (32 << 10), 8
	for range packets / atOnce {
		for range atOnce {
			h.send(0, reliable, body)
		}
		for range atOnce {
			if got := quick.read(); len(got) != len("1: ")+len(body) {
				t.Fatalf("got %.40q", got)
			}
		}
		quick.say(message{Op: "ack", Got: quick.got})
		eventually(t, "the server to hear that the quick one has it", func() bool {
			rm.mu.Lock()
			defer rm.mu.Unlock()
			return rm.seats[quick.id].size == 0
		})
	}
	h.want(fmt.Sprintf("peer_left %d", slow.id))
	rm.mu.Lock()
	defer rm.mu.Unlock()
	if len(rm.seats) != 2 {
		t.Errorf("%d seats left", len(rm.seats))
	}
}

func TestManySlowReadersTogether(t *testing.T) {
	r, url := serve(t, time.Second)
	// nothing is written for these two, as if both lines were stuck
	open := func() *conn { return newConn(connect(t, url, nil).ws, netip.Prefix{}, "", &r.held) }
	behind, fine := open(), open()
	part := frame{body: make([]byte, fairShare/2)}
	for range 3 {
		behind.push(part)
	}
	fine.push(part)
	if behind.ending || fine.ending {
		t.Fatal("let go while there was room for all of them")
	}
	r.held.Add(maxHeld) // everybody else
	behind.push(part)
	fine.push(part)
	if !behind.ending || fine.ending {
		t.Errorf("let go: %t with more than a fair share waiting, %t with less", behind.ending, fine.ending)
	}
	r.held.Add(-maxHeld)
	fine.finish("")
	for _, c := range []*conn{behind, fine} {
		c.write(func() {})
		c.push(part)
	}
	if left := r.held.Load(); left != 0 {
		t.Errorf("%d bytes still counted for connections that are over", left)
	}
}

func TestAcks(t *testing.T) {
	r, url := serve(t, time.Minute)
	h := host(t, url)
	a := join(t, h)
	for range ackEvery {
		a.send(0, reliable, "x")
	}
	h.send(a.id, reliable, "marker")
	a.want("1: marker")
	eventually(t, "the server to say it has them all", func() bool {
		h.send(a.id, unreliable, "more")
		a.read()
		return a.acked == ackEvery
	})
	for range ackEvery {
		h.read()
	}
	h.say(message{Op: "ack", Got: h.got})
	a.say(message{Op: "ack", Got: a.got})
	eventually(t, "nothing to be kept any more", func() bool { return r.held.Load() == 0 })
}

func TestGuessingCodes(t *testing.T) {
	_, url := serve(t, time.Second)
	h := host(t, url)
	from := func(a string) http.Header { return http.Header{"X-From": {a}} }
	guess := message{Op: "join", V: Version, Game: "1.0.0", Code: "AAAAAA"}
	for i := range maxGuesses {
		if got := refusal(t, url, from("198.51.100.1"), guess); got != "end: no_room" {
			t.Fatalf("guess %d: got %q", i+1, got)
		}
	}
	// out of guesses, even the right code is not answered
	guess.Code = h.code
	if got := refusal(t, url, from("198.51.100.1"), guess); got != "end: slow_down" {
		t.Errorf("got %q", got)
	}
	if got := refusal(t, url, from("198.51.100.2"), guess); !strings.HasPrefix(got, "joined") {
		t.Errorf("somebody else should still get in: %q", got)
	}
}

func TestGuessingCodesAllAtOnce(t *testing.T) {
	r, url := serve(t, time.Second)
	var guessers []*client
	for range 2 * maxGuesses {
		guessers = append(guessers, connect(t, url, nil))
	}
	r.mu.Lock() // nobody gets an answer before everybody has asked
	for _, c := range guessers {
		c.say(message{Op: "join", V: Version, Game: "1.0.0", Code: "AAAAAA"})
	}
	time.Sleep(200 * time.Millisecond)
	r.mu.Unlock()
	got := map[string]int{}
	for _, c := range guessers {
		got[c.read()]++
	}
	if got["end: no_room"] != maxGuesses || got["end: slow_down"] != maxGuesses {
		t.Errorf("got %v, want %d answers", got, maxGuesses)
	}
}

func TestLimitsForOneAddress(t *testing.T) {
	_, url := serve(t, time.Second)
	from := http.Header{"X-From": {"198.51.100.1"}}
	open := message{Op: "host", V: Version, Game: "1.0.0"}
	for range maxRoomsPerAddress {
		c := connect(t, url, from)
		c.say(open)
		c.want("hosted 1")
	}
	if got := refusal(t, url, from, open); got != "end: busy" {
		t.Errorf("a room too many: got %q", got)
	}
	for range maxConnsPerAddress - maxRoomsPerAddress - 1 {
		connect(t, url, from)
	}
	eventually(t, "the refused connection to be gone and the rest to count", func() bool {
		ws, res, err := websocket.DefaultDialer.Dial(url, from)
		if err == nil {
			t.Cleanup(func() { ws.Close() })
			return false
		}
		return res != nil && res.StatusCode == http.StatusTooManyRequests
	})
	c := connect(t, url, http.Header{"X-From": {"198.51.100.2"}})
	c.say(open)
	c.want("hosted 1")
}

func TestThePublicList(t *testing.T) {
	r, url := serve(t, time.Minute)
	host(t, url) // not public: never listed
	about := About{Together: "coop", Mode: "sprint", Difficulty: "brutal", Ascension: 3}
	h := connect(t, url, http.Header{"X-Name": {"rook"}})
	h.say(message{Op: "host", V: Version, Game: "1.0.0", Public: true, About: &about})
	h.want("hosted 1")
	listed := func(want ...Listing) {
		t.Helper()
		eventually(t, fmt.Sprintf("the list to be %+v", want), func() bool { return fmt.Sprint(r.Public()) == fmt.Sprint(want) })
	}
	row := Listing{Code: h.code, Host: "rook", Game: "1.0.0", Players: 1, Seats: 5, About: about}
	listed(row)

	a := join(t, h)
	row.Players = 2
	listed(row)
	row.Mode = "hunt"
	h.ask(message{Op: "about", Public: true, About: &row.About})
	listed(row)
	// what a list must never say
	h.ask(message{Op: "about", Public: true, About: &About{Together: "coop", Mode: "visit evil.example", Difficulty: "standard"}})
	a.wantNothingBefore(h)
	listed(row)

	h.drop()
	listed()
	h.resume()
	h.want("resumed at 3")
	listed(row)
	h.ask(message{Op: "lock"})
	listed()
	h.ask(message{Op: "unlock"})
	listed(row)
	h.ask(message{Op: "about"})
	listed()
}

func TestStopping(t *testing.T) {
	r, url := serve(t, time.Minute)
	h := host(t, url)
	a := join(t, h)
	waiting := connect(t, url, nil)
	r.Stop()
	a.want("end: restart")
	h.want(fmt.Sprintf("peer_left %d", a.id))
	h.want("end: restart")
	waiting.say(message{Op: "host", V: Version, Game: "1.0.0"})
	waiting.want("end: restart")
}

func TestCodesAndIDs(t *testing.T) {
	seen := map[string]bool{}
	rm := &room{seats: map[int32]*seat{}}
	for range 500 {
		code := newCode()
		if len(code) != codeLength || strings.Trim(code, codeAlphabet) != "" {
			t.Fatalf("bad code %q", code)
		}
		seen[code] = true
		if id := rm.newID(); id <= hostID {
			t.Fatalf("a player must never get the host's id: %d", id)
		}
	}
	if len(seen) < 495 {
		t.Fatalf("codes repeat too often: %d distinct of 500", len(seen))
	}
}
