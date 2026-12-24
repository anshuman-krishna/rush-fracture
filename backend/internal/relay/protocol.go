// package relay carries a game between a host and its players by room code, so
// nobody has to share an address or open a port: everyone makes an ordinary
// outgoing websocket connection to this server.
//
// the first message on a connection is text and says what it is for:
//
//	{"op":"host","v":2,"game":"1.4.0"}
//	  -> {"op":"hosted","code":"K7Q2MX","id":1,"pass":"..."}
//	{"op":"join","v":2,"game":"1.4.0","code":"K7Q2MX"}
//	  -> {"op":"joined","code":"K7Q2MX","id":48213,"pass":"..."}
//	{"op":"resume","v":2,"code":"K7Q2MX","pass":"...","got":118}
//	  -> {"op":"resumed","got":97}
//
// or the connection is closed. whenever the server means to end one it says why,
// as the reason in the websocket close frame: "no_room", "kicked", "restart",
// all of them below. it is not a message of its own, because the game's engine
// drops messages that arrive together with the close. an end without a reason
// is a broken connection.
//
// after that, game packets are binary: the peer they are for (a 4-byte
// little-endian id), the transfer mode, the channel, a 4-byte number, and the
// payload. a player's packets go to the host whatever id they carry. the host
// addresses one player (id > 1), all of them (0), or all but one (minus that
// id). on the way out the server puts the real sender in place of the id, so
// nobody can pretend to be someone else.
//
// the server tells the host about peer_joined, peer_left, peer_away and
// peer_back, and the players about host_away and host_back. the host may ask
// for kick, lock, unlock and about (see About).
//
// joined and peer_joined carry the name of the host or of the player, when
// they proved one is theirs. a name anybody only says is theirs is not passed
// on.
//
// # a seat outlives its connection
//
// whatever has to arrive is numbered, from 1 up, on its own count for each
// direction: reliable packets in their header, text messages in "n". either
// side says every few seconds how far it has got with {"op":"ack","got":118},
// and keeps what the other has not acknowledged. when a connection breaks its
// seat is kept for a while. a resume with the seat's pass picks up where it
// stopped: each side sends again what the other is missing, and the game
// never learns more than that it had to wait.
package relay

import (
	"encoding/json"

	"rush-fracture/backend/internal/play"
)

// Version is the protocol's. both ends of a room must speak the same one.
const Version = 2

// message is every text message, in both directions.
type message struct {
	Op     string `json:"op"`
	V      int    `json:"v,omitempty"`
	Game   string `json:"game,omitempty"` // the version of the game
	Code   string `json:"code,omitempty"`
	ID     int32  `json:"id,omitempty"`
	Pass   string `json:"pass,omitempty"`
	Name   string `json:"name,omitempty"`
	Got    uint32 `json:"got,omitempty"`
	N      uint32 `json:"n,omitempty"`
	Why    string `json:"why,omitempty"`
	About  *About `json:"about,omitempty"`
	Public bool   `json:"public,omitempty"`
}

// why a hello is refused, or a room is over for somebody
const (
	whyBadHello = "bad_hello"
	whyVersion  = "version"   // of the protocol. "version 1.4.0": the host plays that one, not yours
	whyNoRoom   = "no_room"   // no such code
	whyFull     = "full"      // the room is
	whyStarted  = "started"   // the host let nobody else in
	whySlowDown = "slow_down" // too many wrong codes
	whyBusy     = "busy"      // no more rooms, here or for this address
	whyNoName   = "no_name"   // a public room needs a name claimed on this server
	whyGone     = "gone"      // the seat was given up
	whyRestart  = "restart"   // the server is stopping
	whyLeft     = "left"      // said goodbye themselves
	whyHostLeft = "host_left"
	whyHostLost = "host_lost" // the host dropped out and did not come back
	whyKicked   = "kicked"
	whyFlood    = "flood"    // sent more than a game ever does
	whyTooSlow  = "too_slow" // could not keep up with what was sent to them
)

// About is what the list of public rooms says of one. nothing in it is free
// text: a stranger reads it.
type About struct {
	Together   string `json:"together"`
	Mode       string `json:"mode"`
	Difficulty string `json:"difficulty"`
	Ascension  int    `json:"ascension"`
}

func (a About) valid() bool {
	switch a.Together {
	case "coop", "race", "versus":
	default:
		return false
	}
	return play.IsMode(a.Mode) && play.IsDifficulty(a.Difficulty) && a.Ascension >= 0 && a.Ascension <= play.MaxAscension
}

// Listing is a public room as the list shows it.
type Listing struct {
	Code    string `json:"code"`
	Host    string `json:"host"`
	Game    string `json:"game"`
	Players int    `json:"players"`
	Seats   int    `json:"seats"`
	About
}

const headerSize = 10

// frame is one websocket message on its way to somebody.
type frame struct {
	text   bool
	head   [headerSize]byte // binary only. the body is shared by everyone it goes to
	body   []byte
	number uint32 // 0: this one may get lost
}

func (f *frame) size() int { return len(f.body) + headerSize }

func textFrame(m message) frame {
	raw, err := json.Marshal(m)
	if err != nil {
		panic(err) // a struct of strings and numbers always encodes
	}
	return frame{text: true, body: raw, number: m.N}
}
