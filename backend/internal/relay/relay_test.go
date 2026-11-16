package relay

import (
	"encoding/binary"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"
)

func newServer(t *testing.T) (*Relay, string) {
	t.Helper()
	r := New(nil)
	srv := httptest.NewServer(http.HandlerFunc(r.Handle))
	t.Cleanup(srv.Close)
	return r, "ws" + strings.TrimPrefix(srv.URL, "http")
}

func dial(t *testing.T, url string) *websocket.Conn {
	t.Helper()
	c, _, err := websocket.DefaultDialer.Dial(url, nil)
	if err != nil {
		t.Fatalf("dial: %v", err)
	}
	t.Cleanup(func() { c.Close() })
	return c
}

func sendJSON(t *testing.T, c *websocket.Conn, v any) {
	t.Helper()
	raw, _ := json.Marshal(v)
	c.SetWriteDeadline(time.Now().Add(2 * time.Second))
	if err := c.WriteMessage(websocket.TextMessage, raw); err != nil {
		t.Fatalf("write: %v", err)
	}
}

func readControl(t *testing.T, c *websocket.Conn) control {
	t.Helper()
	c.SetReadDeadline(time.Now().Add(2 * time.Second))
	kind, raw, err := c.ReadMessage()
	if err != nil {
		t.Fatalf("read control: %v", err)
	}
	if kind != websocket.TextMessage {
		t.Fatalf("expected a text message, got binary %v", raw)
	}
	var m control
	if err := json.Unmarshal(raw, &m); err != nil {
		t.Fatalf("bad control %q: %v", raw, err)
	}
	return m
}

func sendData(t *testing.T, c *websocket.Conn, target int32, payload string) {
	t.Helper()
	buf := make([]byte, 4+len(payload))
	binary.LittleEndian.PutUint32(buf, uint32(target))
	copy(buf[4:], payload)
	c.SetWriteDeadline(time.Now().Add(2 * time.Second))
	if err := c.WriteMessage(websocket.BinaryMessage, buf); err != nil {
		t.Fatalf("write data: %v", err)
	}
}

func readData(t *testing.T, c *websocket.Conn) (int32, string) {
	t.Helper()
	c.SetReadDeadline(time.Now().Add(2 * time.Second))
	kind, raw, err := c.ReadMessage()
	if err != nil {
		t.Fatalf("read data: %v", err)
	}
	if kind != websocket.BinaryMessage || len(raw) < 4 {
		t.Fatalf("expected a data packet, got %d %q", kind, raw)
	}
	return int32(binary.LittleEndian.Uint32(raw[:4])), string(raw[4:])
}

// proves c was sent nothing since the last read: the host sends c a marker,
// and the marker must be the next thing c gets. (a timed-out read would
// leave the gorilla connection unusable, so silence is checked this way.)
func expectSilence(t *testing.T, c *websocket.Conn, h *websocket.Conn, id int32, what string) {
	t.Helper()
	sendData(t, h, id, "marker")
	if _, body := readData(t, c); body != "marker" {
		t.Fatalf("%s: expected nothing before the marker, got %q", what, body)
	}
}

func host(t *testing.T, url string) (*websocket.Conn, string) {
	t.Helper()
	h := dial(t, url)
	sendJSON(t, h, control{Op: "host"})
	m := readControl(t, h)
	if m.Op != "hosted" || len(m.Code) != CodeLength || m.ID != 1 {
		t.Fatalf("unexpected host reply %+v", m)
	}
	return h, m.Code
}

func join(t *testing.T, url, code string, h *websocket.Conn) (*websocket.Conn, int32) {
	t.Helper()
	c := dial(t, url)
	sendJSON(t, c, control{Op: "join", Code: strings.ToLower(code)})
	m := readControl(t, c)
	if m.Op != "joined" || m.ID <= 1 {
		t.Fatalf("unexpected join reply %+v", m)
	}
	if n := readControl(t, h); n.Op != "peer_joined" || n.ID != m.ID {
		t.Fatalf("host was not told about the join: %+v", n)
	}
	return c, m.ID
}

func TestHostJoinAndForwarding(t *testing.T) {
	_, url := newServer(t)
	h, code := host(t, url)
	a, aID := join(t, url, code, h)
	b, bID := join(t, url, code, h)

	// a player's packet reaches the host stamped with the player's id,
	// whatever id the player wrote (no pretending to be someone else)
	sendData(t, a, bID, "from a")
	if from, body := readData(t, h); from != aID || body != "from a" {
		t.Fatalf("host got %d %q", from, body)
	}
	expectSilence(t, b, h, bID, "a player cannot send straight to another player")

	// host to one player
	sendData(t, h, bID, "to b")
	if from, body := readData(t, b); from != 1 || body != "to b" {
		t.Fatalf("b got %d %q", from, body)
	}
	expectSilence(t, a, h, aID, "a packet for b only")

	// host to everyone
	sendData(t, h, 0, "all")
	for _, c := range []*websocket.Conn{a, b} {
		if from, body := readData(t, c); from != 1 || body != "all" {
			t.Fatalf("broadcast got %d %q", from, body)
		}
	}

	// host to everyone but a
	sendData(t, h, -aID, "not a")
	if _, body := readData(t, b); body != "not a" {
		t.Fatalf("exclude: b got %q", body)
	}
	expectSilence(t, a, h, aID, "the excluded player")
}

func TestBadHellosAndCodes(t *testing.T) {
	_, url := newServer(t)
	for _, hello := range []any{"junk", control{Op: "dance"}, control{Op: "join", Code: "ZZZZZZ"}, control{Op: "join", Code: "SHORT"}} {
		c := dial(t, url)
		if s, ok := hello.(string); ok {
			c.WriteMessage(websocket.TextMessage, []byte(s))
		} else {
			sendJSON(t, c, hello)
		}
		if m := readControl(t, c); m.Op != "error" || m.Reason == "" {
			t.Fatalf("hello %v: expected an error, got %+v", hello, m)
		}
		c.SetReadDeadline(time.Now().Add(2 * time.Second))
		if _, _, err := c.ReadMessage(); err == nil {
			t.Fatalf("hello %v: expected the connection to close", hello)
		}
	}
	// binary before the hello
	c := dial(t, url)
	c.WriteMessage(websocket.BinaryMessage, []byte{1, 0, 0, 0, 9})
	c.SetReadDeadline(time.Now().Add(2 * time.Second))
	if _, _, err := c.ReadMessage(); err == nil {
		t.Fatal("binary before the hello should close the connection")
	}
}

func TestRoomFullLockAndKick(t *testing.T) {
	_, url := newServer(t)
	h, code := host(t, url)
	var players []*websocket.Conn
	var ids []int32
	for i := 0; i < MaxPeersPerRoom-1; i++ {
		c, id := join(t, url, code, h)
		players = append(players, c)
		ids = append(ids, id)
	}
	extra := dial(t, url)
	sendJSON(t, extra, control{Op: "join", Code: code})
	if m := readControl(t, extra); m.Op != "error" || !strings.Contains(m.Reason, "full") {
		t.Fatalf("expected a full room, got %+v", m)
	}

	// a kicked player is told and dropped; the host hears it left
	sendJSON(t, h, control{Op: "kick", ID: ids[0]})
	if m := readControl(t, players[0]); m.Op != "closed" {
		t.Fatalf("kicked player got %+v", m)
	}
	if m := readControl(t, h); m.Op != "peer_left" || m.ID != ids[0] {
		t.Fatalf("host after the kick got %+v", m)
	}

	// a player cannot kick or lock
	sendJSON(t, players[1], control{Op: "kick", ID: ids[2]})
	expectSilence(t, players[2], h, ids[2], "a player trying to kick another")

	// locked: nobody new, even with a free place
	sendJSON(t, h, control{Op: "lock"})
	time.Sleep(50 * time.Millisecond)
	late := dial(t, url)
	sendJSON(t, late, control{Op: "join", Code: code})
	if m := readControl(t, late); m.Op != "error" || !strings.Contains(m.Reason, "started") {
		t.Fatalf("expected a locked room, got %+v", m)
	}
}

func TestHostLeavingClosesTheRoom(t *testing.T) {
	r, url := newServer(t)
	h, code := host(t, url)
	a, aID := join(t, url, code, h)
	b, _ := join(t, url, code, h)

	// a player leaving: the host is told, the room stays
	a.Close()
	if m := readControl(t, h); m.Op != "peer_left" || m.ID != aID {
		t.Fatalf("expected peer_left for a, got %+v", m)
	}

	h.Close()
	if m := readControl(t, b); m.Op != "closed" {
		t.Fatalf("expected closed, got %+v", m)
	}
	time.Sleep(400 * time.Millisecond)
	if rooms, _ := r.Stats(); rooms != 0 {
		t.Fatalf("expected the room to be gone, %d left", rooms)
	}
	late := dial(t, url)
	sendJSON(t, late, control{Op: "join", Code: code})
	if m := readControl(t, late); m.Op != "error" {
		t.Fatalf("joining a closed room should fail, got %+v", m)
	}
}

func TestOversizeFrameDropsTheSender(t *testing.T) {
	_, url := newServer(t)
	h, code := host(t, url)
	a, _ := join(t, url, code, h)
	big := make([]byte, MaxFrame+10)
	a.SetWriteDeadline(time.Now().Add(2 * time.Second))
	a.WriteMessage(websocket.BinaryMessage, big)
	if m := readControl(t, h); m.Op != "peer_left" {
		t.Fatalf("expected the sender to be dropped, got %+v", m)
	}
}

func TestTrafficBudget(t *testing.T) {
	p := &peer{tokens: ByteBurst, last: time.Now()}
	if !p.spend(ByteBurst / 2) {
		t.Fatal("half the burst should be allowed")
	}
	if p.spend(ByteBurst) {
		t.Fatal("more than the burst at once should not be")
	}
	p = &peer{tokens: 0, last: time.Now().Add(-time.Second)}
	if !p.spend(ByteRate / 2) {
		t.Fatal("a second later the rate should have refilled")
	}
}

func TestCodesAndIDs(t *testing.T) {
	seen := map[string]bool{}
	for i := 0; i < 500; i++ {
		c := newCode()
		if len(c) != CodeLength || strings.Trim(c, codeAlphabet) != "" {
			t.Fatalf("bad code %q", c)
		}
		seen[c] = true
		if id := newPeerID(); id <= 1 {
			t.Fatalf("a player id must never be the host's: %d", id)
		}
	}
	if len(seen) < 495 {
		t.Fatalf("codes repeat too often: %d distinct of 500", len(seen))
	}
}
