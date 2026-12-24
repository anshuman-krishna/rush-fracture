// package play knows what a run of the game can and cannot look like: which
// rooms each mode has and in what order, how little time a room can take, and
// what a result is worth. the game is built from the same numbers, and
// testdata/rules.json is read by the tests of both so they cannot drift apart.
package play

import (
	"errors"
	"math"
	"strings"
	"time"
)

const (
	bossRush       = "boss_rush"        // the whole roster
	bossRushCustom = "boss_rush_custom" // a lineup the player picked
	daily          = "daily"

	roster     = 7 // bosses in the game
	rushRounds = 3 // times a boss rush can go through its lineup

	MaxAscension = 10
	MaxPlayers   = 5

	// from this ascension up, a run with a last act has one more boss after it
	coreAscension = 2
)

// a mode's map, one letter a floor: f a fight, r a room with nothing to
// fight, b a boss.
const act = "fffrb"

var shapes = map[string]string{
	"standard":  act + act + act,
	daily:       act + act + act,
	"tempest":   act + act,
	"endless":   strings.Repeat(act, 12),
	"sprint":    "ffffrb",
	"deadline":  "ffffrb",
	"onslaught": "ffffffffb",
	"hunt":      "fffrffb",
	"draft":     "rffffrb",
}

var hasCore = map[string]bool{"standard": true, daily: true, "tempest": true}

// what each difficulty multiplies a score by
var difficulties = map[string]float64{"gentle": 0.8, "standard": 1, "brutal": 1.3, "nightmare": 1.6}

var (
	ErrUnknownMode = errors.New("unknown mode")
	ErrBadSetup    = errors.New("no run is set up like that")
)

// Setup is what a player says about a run as it begins.
type Setup struct {
	Mode       string
	Seed       int64
	Difficulty string
	Ascension  int
	Players    int
	Fights     int // bosses a boss rush lines up, all rounds counted
}

// Shape is the map this setup is played on.
func (s Setup) Shape() (string, error) {
	if !IsMode(s.Mode) {
		return "", ErrUnknownMode
	}
	if !IsDifficulty(s.Difficulty) || s.Seed <= 0 ||
		s.Ascension < 0 || s.Ascension > MaxAscension ||
		s.Players < 1 || s.Players > MaxPlayers {
		return "", ErrBadSetup
	}
	switch s.Mode {
	case bossRush:
		if s.Fights < roster || s.Fights > roster*rushRounds || s.Fights%roster != 0 {
			return "", ErrBadSetup
		}
		return strings.Repeat("rb", s.Fights), nil
	case bossRushCustom:
		if s.Fights < 1 || s.Fights > (roster-1)*rushRounds {
			return "", ErrBadSetup
		}
		return strings.Repeat("rb", s.Fights), nil
	}
	if s.Fights != 0 {
		return "", ErrBadSetup
	}
	shape := shapes[s.Mode]
	if hasCore[s.Mode] && s.Ascension >= coreAscension {
		shape += "b"
	}
	return shape, nil
}

// IsMode reports whether there is a board for this mode.
func IsMode(mode string) bool {
	return shapes[mode] != "" || mode == bossRush || mode == bossRushCustom
}

// IsDaily reports whether this mode has a board for every day.
func IsDaily(mode string) bool { return mode == daily }

func IsDifficulty(name string) bool { return difficulties[name] != 0 }

// Day is the date t falls on in utc, as the boards write it.
func Day(t time.Time) string { return t.UTC().Format(time.DateOnly) }

// DailySeed is the seed everyone plays on that day.
func DailySeed(t time.Time) int64 {
	y, m, d := t.UTC().Date()
	return int64(y)*10000 + int64(m)*100 + int64(d)
}

// DailyDay says which day's run a seed belongs to: today's, or yesterday's
// for a run that began just before midnight.
func DailyDay(seed int64, now time.Time) (day string, ok bool) {
	for _, t := range []time.Time{now, now.Add(-2 * MaxHeadStart)} {
		if seed == DailySeed(t) {
			return Day(t), true
		}
	}
	return "", false
}

// Score is what a run is worth on the boards: rooms, kills, bosses and the
// best combo, and for a finished run a bonus that shrinks with the clock.
func Score(s Setup, rooms []Room, res Result) int {
	bosses := 0
	for _, r := range rooms {
		if floorOf[r.Kind] == 'b' {
			bosses++
		}
	}
	pts := float64(len(rooms)*100 + res.Kills*10 + bosses*500 + res.BestCombo*5)
	if res.Completed {
		pts += 1000 + math.Max(0, 900-res.Time.Seconds())*2
	}
	return int(math.Round(pts * (1 + 0.1*float64(s.Ascension)) * difficulties[s.Difficulty]))
}
