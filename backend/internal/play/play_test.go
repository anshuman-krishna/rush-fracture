package play

import (
	"encoding/json"
	"errors"
	"os"
	"strings"
	"testing"
	"time"
)

// the numbers the game's own tests check it against
type rules struct {
	Maps []struct {
		Mode      string
		Ascension int
		Fights    int
		Shape     string
	}
	Rooms        map[string]string
	QuickestMS   map[string]int64 `json:"quickest_ms"`
	KillsPerRoom int              `json:"kills_per_room"`
	MaxAscension int              `json:"max_ascension"`
	MaxPlayers   int              `json:"max_players"`
	MaxHeadStart int64            `json:"max_head_start_ms"`
	Scores       []scoreCase
}

type scoreCase struct {
	Rooms, Bosses, Kills int
	BestCombo            int `json:"best_combo"`
	Completed            bool
	TimeMS               int64 `json:"time_ms"`
	Ascension            int
	Difficulty           string
	Score                int
}

func readRules(t *testing.T) rules {
	t.Helper()
	raw, err := os.ReadFile("testdata/rules.json")
	if err != nil {
		t.Fatal(err)
	}
	var r rules
	if err := json.Unmarshal(raw, &r); err != nil {
		t.Fatal(err)
	}
	return r
}

func TestRulesMatchTheSharedFile(t *testing.T) {
	r := readRules(t)
	modes := map[string]bool{}
	for _, m := range r.Maps {
		got, err := Setup{Mode: m.Mode, Seed: 1, Difficulty: "standard", Ascension: m.Ascension, Players: 1, Fights: m.Fights}.Shape()
		if err != nil || got != m.Shape {
			t.Errorf("%s at ascension %d with %d fights: got %q (%v), want %q", m.Mode, m.Ascension, m.Fights, got, err, m.Shape)
		}
		modes[m.Mode] = true
	}
	if len(modes) != len(shapes)+2 {
		t.Errorf("the file covers %d modes, the server has %d", len(modes), len(shapes)+2)
	}
	if len(r.Rooms) != len(floorOf) {
		t.Errorf("the file has %d kinds of room, the server %d", len(r.Rooms), len(floorOf))
	}
	for kind, floor := range r.Rooms {
		if string(floorOf[kind]) != floor {
			t.Errorf("%s belongs on %q, the server says %q", kind, floor, floorOf[kind])
		}
	}
	for floor, ms := range r.QuickestMS {
		if quickest[floor[0]] != time.Duration(ms)*time.Millisecond {
			t.Errorf("quickest %s: %v, want %d ms", floor, quickest[floor[0]], ms)
		}
	}
	if r.KillsPerRoom != killsPerRoom || r.MaxAscension != MaxAscension || r.MaxPlayers != MaxPlayers ||
		time.Duration(r.MaxHeadStart)*time.Millisecond != MaxHeadStart {
		t.Errorf("the limits differ: %+v", r)
	}
}

func TestScore(t *testing.T) {
	for _, c := range readRules(t).Scores {
		var rooms []Room
		for i := range c.Rooms {
			kind := "combat"
			if i < c.Bosses {
				kind = "boss"
			}
			rooms = append(rooms, Room{Index: i, Kind: kind})
		}
		res := Result{Completed: c.Completed, Time: time.Duration(c.TimeMS) * time.Millisecond, Kills: c.Kills, BestCombo: c.BestCombo}
		if got := Score(Setup{Difficulty: c.Difficulty, Ascension: c.Ascension}, rooms, res); got != c.Score {
			t.Errorf("%+v: got %d", c, got)
		}
	}
}

func TestSetupsNobodyCanHave(t *testing.T) {
	good := Setup{Mode: "sprint", Seed: 7, Difficulty: "standard", Players: 1}
	if _, err := good.Shape(); err != nil {
		t.Fatal(err)
	}
	for name, change := range map[string]func(*Setup){
		"no mode":              func(s *Setup) { s.Mode = "" },
		"a mode with no board": func(s *Setup) { s.Mode = "versus" },
		"no seed":              func(s *Setup) { s.Seed = 0 },
		"a negative seed":      func(s *Setup) { s.Seed = -4 },
		"another difficulty":   func(s *Setup) { s.Difficulty = "story" },
		"ascension 11":         func(s *Setup) { s.Ascension = 11 },
		"ascension -1":         func(s *Setup) { s.Ascension = -1 },
		"nobody playing":       func(s *Setup) { s.Players = 0 },
		"six players":          func(s *Setup) { s.Players = 6 },
		"fights in a sprint":   func(s *Setup) { s.Fights = 7 },
		"a rush of nobody":     func(s *Setup) { s.Mode = "boss_rush" },
		"a rush of eight":      func(s *Setup) { s.Mode, s.Fights = "boss_rush", 8 },
		"a rush of 28":         func(s *Setup) { s.Mode, s.Fights = "boss_rush", 28 },
		"a custom rush of 19":  func(s *Setup) { s.Mode, s.Fights = "boss_rush_custom", 19 },
	} {
		s := good
		change(&s)
		if shape, err := s.Shape(); err == nil {
			t.Errorf("%s: accepted as %q", name, shape)
		}
	}
}

func TestDaily(t *testing.T) {
	noon := time.Date(2026, 12, 24, 12, 0, 0, 0, time.UTC)
	if DailySeed(noon) != 20261224 || Day(noon) != "2026-12-24" {
		t.Errorf("got %d on %s", DailySeed(noon), Day(noon))
	}
	// the day is utc's, wherever the server thinks it is
	if Day(noon.Add(11*time.Hour).In(time.FixedZone("ahead", 5*3600))) != "2026-12-24" {
		t.Error("the day must not depend on the server's own zone")
	}
	for _, c := range []struct {
		seed int64
		at   time.Time
		day  string
	}{
		{20261224, noon, "2026-12-24"},
		{20261223, noon, ""},
		{20261225, noon, ""},
		{20261224, noon.Add(12*time.Hour + 20*time.Second), "2026-12-24"}, // began at 23:59:59
		{20261224, noon.Add(12*time.Hour + 10*time.Minute), ""},
	} {
		if day, ok := DailyDay(c.seed, c.at); day != c.day || ok != (c.day != "") {
			t.Errorf("seed %d at %v: got %q", c.seed, c.at, day)
		}
	}
}

// a run of the sprint as the game would report it, every room a little slower
// than it has to be
func sprint(t *testing.T) (shape string, rooms []Room) {
	t.Helper()
	shape, err := Setup{Mode: "sprint", Seed: 7, Difficulty: "standard", Players: 1}.Shape()
	if err != nil {
		t.Fatal(err)
	}
	at := time.Duration(0)
	for i, kind := range []string{"combat", "swarm", "elite", "hazard", "shop", "boss"} {
		at += 21 * time.Second
		r := Room{Index: i, Kind: kind, Took: 20 * time.Second, At: at, Kills: 10}
		if kind == "shop" {
			r.Kills = 0
		}
		rooms = append(rooms, r)
	}
	return shape, rooms
}

func TestAnHonestRunPasses(t *testing.T) {
	shape, rooms := sprint(t)
	for i, r := range rooms {
		if err := CheckRoom(shape, rooms[:i], r, r.At+time.Second); err != nil {
			t.Fatal(err)
		}
	}
	end := rooms[5].At + time.Second
	if err := CheckResult(shape, rooms, Result{Completed: true, Time: end, Kills: 50, BestCombo: 12}, end); err != nil {
		t.Error(err)
	}
	// lost in the third room, with a few kills in it, after a long pause
	if err := CheckResult(shape, rooms[:2], Result{Time: 50 * time.Second, Kills: 25, BestCombo: 25}, time.Hour); err != nil {
		t.Error(err)
	}
}

func TestRoomsThatCouldNotHaveHappened(t *testing.T) {
	shape, rooms := sprint(t)
	for name, c := range map[string]struct {
		next   int
		change func(*Room)
		real   time.Duration
	}{
		"a room skipped":            {1, func(r *Room) { r.Index = 2 }, 0},
		"a room again":              {1, func(r *Room) { r.Index = 0 }, 0},
		"a room before the first":   {0, func(r *Room) { r.Index = -1 }, 0},
		"a shop where a fight is":   {1, func(r *Room) { r.Kind = "shop" }, 0},
		"a boss where a fight is":   {1, func(r *Room) { r.Kind = "boss" }, 0},
		"a fight where the shop is": {4, func(r *Room) { r.Kind = "combat" }, 0},
		"a kind there is not":       {1, func(r *Room) { r.Kind = "vault" }, 0},
		"a fight in a second":       {1, func(r *Room) { r.Took = time.Second }, 0},
		"a boss in two seconds":     {5, func(r *Room) { r.Took = 2 * time.Second }, 0},
		"no time at all":            {4, func(r *Room) { r.Took = 0 }, 0},
		"time running backwards":    {1, func(r *Room) { r.At = rooms[0].At }, 0},
		"overlapping rooms":         {1, func(r *Room) { r.Took = 22 * time.Second }, 0},
		"faster than the clock":     {2, func(*Room) {}, 50 * time.Second},
		"120 kills in 20 seconds":   {1, func(r *Room) { r.Kills = 120 }, 0},
		"fewer than no kills":       {1, func(r *Room) { r.Kills = -1 }, 0},
		"kills in the shop":         {4, func(r *Room) { r.Kills = 1 }, 0},
	} {
		r := rooms[c.next]
		c.change(&r)
		real := c.real
		if real == 0 {
			real = time.Hour
		}
		if err := CheckRoom(shape, rooms[:c.next], r, real); !errors.Is(err, ErrImpossible) {
			t.Errorf("%s: got %v", name, err)
		}
	}
	if err := CheckRoom(shape, rooms, Room{Index: 6, Kind: "combat", Took: time.Minute, At: time.Hour}, 2*time.Hour); !errors.Is(err, ErrImpossible) {
		t.Errorf("a room after the last one: got %v", err)
	}
}

func TestResultsThatCouldNotHaveHappened(t *testing.T) {
	shape, rooms := sprint(t)
	end := rooms[5].At + time.Second
	good := Result{Completed: true, Time: end, Kills: 50, BestCombo: 12}
	for name, c := range map[string]struct {
		rooms  int
		change func(*Result)
		real   time.Duration
	}{
		"finished without the boss":     {5, func(*Result) {}, time.Hour},
		"finished without a room":       {0, func(r *Result) { r.Kills = 0; r.BestCombo = 0 }, time.Hour},
		"ended before its last room":    {6, func(r *Result) { r.Time = rooms[5].At - time.Second }, time.Hour},
		"faster than the clock":         {6, func(*Result) {}, end - 10*time.Second},
		"fewer kills than in its rooms": {6, func(r *Result) { r.Kills = 49 }, time.Hour},
		"kills from nowhere":            {6, func(r *Result) { r.Kills = 200 }, time.Hour},
		"a combo longer than its kills": {6, func(r *Result) { r.BestCombo = 51 }, time.Hour},
		"a negative combo":              {6, func(r *Result) { r.BestCombo = -1 }, time.Hour},
		"a negative time":               {0, func(r *Result) { *r = Result{Time: -time.Second} }, time.Hour},
	} {
		res := good
		c.change(&res)
		if err := CheckResult(shape, rooms[:c.rooms], res, c.real); !errors.Is(err, ErrImpossible) {
			t.Errorf("%s: got %v", name, err)
		}
	}
}

func TestNames(t *testing.T) {
	for raw, text := range map[string]string{
		"rook":                           "rook",
		"  rook \t the  third ":          "rook the third",
		"J\u00f6rg":                      "J\u00f6rg",
		"Jo\u0308rg":                     "J\u00f6rg", // the same letter written as two
		"\u0412\u043e\u0440\u043e\u043d": "\u0412\u043e\u0440\u043e\u043d",
		"\u685c\u3055\u304f\u3089":       "\u685c\u3055\u304f\u3089",
		"o'neil-2":                       "o'neil-2",
		strings.Repeat("x", 20):          strings.Repeat("x", 20),
	} {
		if n, err := ParseName(raw); err != nil || n.Text != text {
			t.Errorf("%q: got %q (%v)", raw, n.Text, err)
		}
	}
	for what, raw := range map[string]string{
		"nothing":                    "",
		"blanks":                     " \t ",
		"one letter":                 "x",
		"21 letters":                 strings.Repeat("x", 21),
		"a megabyte":                 strings.Repeat("x", 1<<20),
		"only signs":                 "-_-.",
		"a control character":        "ro\x00ok",
		"a zero width space":         "ro\u200bok",
		"text written right to left": "\u202erook",
		"broken utf-8":               "ro\xffok",
		"a cyrillic letter in latin": "r\u043eok",
		"a greek letter in latin":    "ro\u03bfk",
		"an emoji":                   "rook \U0001F451",
		"a tower of accents":         "ro\u0300\u0301\u0302\u0303\u0304ok",
		"an accent on nothing":       "\u0301\u0301rook",
		"markup":                     "<b>rook</b>",
	} {
		if n, err := ParseName(raw); err == nil {
			t.Errorf("%s: accepted as %q", what, n.Text)
		}
	}
}

func TestNamesThatReadTheSame(t *testing.T) {
	want, err := ParseName("Will Rook")
	if err != nil {
		t.Fatal(err)
	}
	for _, raw := range []string{"will rook", "WILL_ROOK", "wi11.r00k", "W\u0131ll-Rook", "\uff37\uff29\uff2c\uff2c rook", "'willrook'"} {
		if n, err := ParseName(raw); err != nil || n.Key != want.Key {
			t.Errorf("%q should be the same name: %q and %q (%v)", raw, n.Key, want.Key, err)
		}
	}
	for _, raw := range []string{"will brook", "will r\u00f6ok", "will rook 2"} {
		if n, err := ParseName(raw); err != nil || n.Key == want.Key {
			t.Errorf("%q should be a name of its own (%v)", raw, err)
		}
	}
}
