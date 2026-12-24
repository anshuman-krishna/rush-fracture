package play

import (
	"errors"
	"fmt"
	"time"
)

// the kind of floor each kind of room is found on
var floorOf = map[string]byte{
	"combat": 'f', "swarm": 'f', "elite": 'f', "hazard": 'f', "gauntlet": 'f', "elite_chamber": 'f',
	"recovery": 'r', "shop": 'r', "event": 'r',
	"boss": 'b',
}

// the least time a room can take, whatever the player carries: the wait
// before anything appears, and the moment it cannot be hurt after that.
var quickest = map[byte]time.Duration{
	'f': 1250 * time.Millisecond,
	'r': 1200 * time.Millisecond,
	'b': 2500 * time.Millisecond,
}

const (
	// a room opens with 26 enemies at most. broodmothers and some bosses keep
	// making more for as long as they live, hence the second number.
	killsPerRoom   = 40
	killsPerSecond = 3

	// how far the game's clock may be ahead of ours: the news that a run began
	// takes a moment to arrive, and two clocks never quite agree
	clockSlack = 5 * time.Second
	clockDrift = 0.01

	// a run already going for longer than this is not taken on
	MaxHeadStart = 15 * time.Second
)

// ErrImpossible is wrapped by every refusal, with the reason for our own log.
var ErrImpossible = errors.New("impossible")

func impossible(format string, args ...any) error {
	return fmt.Errorf("%w: %s", ErrImpossible, fmt.Sprintf(format, args...))
}

// Room is a cleared room as the game reported it. both times are on the
// game's own clock, which stands still while the game is paused.
type Room struct {
	Index int
	Kind  string
	Took  time.Duration
	At    time.Duration // when it was cleared, from the start of the run
	Kills int
}

// Result is the end of a run as the game reported it.
type Result struct {
	Completed bool
	Time      time.Duration
	Kills     int
	BestCombo int
}

// CheckRoom decides whether r can be the next room of a run on this map.
// before holds the rooms already accepted, and real is how long ago the run
// began by our own clock.
func CheckRoom(shape string, before []Room, r Room, real time.Duration) error {
	if r.Index != len(before) || r.Index >= len(shape) {
		return impossible("room %d after %d rooms", r.Index, len(before))
	}
	floor := shape[r.Index]
	if floorOf[r.Kind] != floor {
		return impossible("a %q on floor %d", r.Kind, r.Index)
	}
	if r.Took < quickest[floor] {
		return impossible("floor %d in %v", r.Index, r.Took)
	}
	var opened time.Duration
	if len(before) > 0 {
		opened = before[len(before)-1].At
	}
	if r.At-r.Took < opened {
		return impossible("floor %d began before the last one was cleared", r.Index)
	}
	if err := checkClock(r.At, real); err != nil {
		return err
	}
	if r.Kills < 0 || r.Kills > killsIn(r.Took) || (floor == 'r' && r.Kills > 0) {
		return impossible("%d kills on floor %d in %v", r.Kills, r.Index, r.Took)
	}
	return nil
}

// CheckResult decides whether a run with these rooms can have ended like this.
func CheckResult(shape string, rooms []Room, res Result, real time.Duration) error {
	var last time.Duration
	kills := 0
	for _, r := range rooms {
		last = r.At
		kills += r.Kills
	}
	if res.Completed && len(rooms) != len(shape) {
		return impossible("finished with %d of %d rooms", len(rooms), len(shape))
	}
	if res.Time < last {
		return impossible("ended at %v, after a room cleared at %v", res.Time, last)
	}
	if err := checkClock(res.Time, real); err != nil {
		return err
	}
	// what died in the room the run ended in is in no report
	if res.Kills < kills || res.Kills > kills+killsIn(res.Time-last) {
		return impossible("%d kills with %d in cleared rooms", res.Kills, kills)
	}
	if res.BestCombo < 0 || res.BestCombo > res.Kills {
		return impossible("a combo of %d from %d kills", res.BestCombo, res.Kills)
	}
	return nil
}

func checkClock(game, real time.Duration) error {
	if game < 0 || game > real+clockSlack+time.Duration(float64(real)*clockDrift) {
		return impossible("%v of play in %v", game, real)
	}
	return nil
}

func killsIn(d time.Duration) int { return killsPerRoom + int(d.Seconds()*killsPerSecond) }
