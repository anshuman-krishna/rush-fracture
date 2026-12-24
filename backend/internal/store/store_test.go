package store

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"testing"
	"time"

	"rush-fracture/backend/internal/play"
)

var ctx = context.Background()

func open(t *testing.T, path string) *Store {
	t.Helper()
	s, err := Open(path)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	return s
}

func name(t *testing.T, raw string) play.Name {
	t.Helper()
	n, err := play.ParseName(raw)
	if err != nil {
		t.Fatalf("%q: %v", raw, err)
	}
	return n
}

// a new player: their id and their secret
func claim(t *testing.T, s *Store, raw string) (int64, string) {
	t.Helper()
	secret, err := s.Claim(ctx, name(t, raw))
	if err != nil {
		t.Fatalf("claiming %q: %v", raw, err)
	}
	p, err := s.PlayerBySecret(ctx, secret)
	if err != nil {
		t.Fatal(err)
	}
	return p.ID, secret
}

func start(t *testing.T, s *Store, player int64, setup play.Setup, day string) string {
	t.Helper()
	token, err := s.Start(ctx, player, setup, day, s.Now())
	if err != nil {
		t.Fatal(err)
	}
	return token
}

var sprint = play.Setup{Mode: "sprint", Seed: 7, Difficulty: "standard", Players: 1}

// plays a sprint of so many rooms, twenty seconds and ten kills each, and
// moves the clock along with it
func playOut(t *testing.T, s *Store, token string, rooms int, extraKills int) *Run {
	t.Helper()
	kinds := []string{"combat", "swarm", "elite", "hazard", "shop", "boss"}
	kills := extraKills
	for i := range rooms {
		later(s, 20*time.Second)
		r := play.Room{Index: i, Kind: kinds[i], Took: 20 * time.Second, At: time.Duration(i+1) * 20 * time.Second}
		if kinds[i] != "shop" {
			r.Kills = 10
			kills += 10
		}
		if err := s.AddRoom(ctx, token, r); err != nil {
			t.Fatal(err)
		}
	}
	run, err := s.Finish(ctx, token, play.Result{Completed: rooms == len(kinds), Time: time.Duration(rooms) * 20 * time.Second, Kills: kills, BestCombo: 5})
	if err != nil {
		t.Fatal(err)
	}
	return run
}

func later(s *Store, d time.Duration) {
	now := s.Now().Add(d)
	s.Now = func() time.Time { return now }
}

func board(t *testing.T, s *Store, b Board) string {
	t.Helper()
	rows, _, err := s.Top(ctx, b, 100, 0)
	if err != nil {
		t.Fatal(err)
	}
	var out []string
	for i, r := range rows {
		if r.Rank != i+1 {
			t.Errorf("row %d has rank %d", i+1, r.Rank)
		}
		out = append(out, fmt.Sprintf("%s %d", r.Name, r.Score))
	}
	return strings.Join(out, ", ")
}

func count(t *testing.T, s *Store, query string, args ...any) int {
	t.Helper()
	var n int
	if err := s.db.QueryRow(query, args...).Scan(&n); err != nil {
		t.Fatal(err)
	}
	return n
}

func TestANameBelongsToWhoeverClaimedIt(t *testing.T) {
	s := open(t, ":memory:")
	id, secret := claim(t, s, "Rook")
	if !strings.HasPrefix(secret, "rfp_") || len(secret) < 40 {
		t.Errorf("that is not much of a secret: %q", secret)
	}
	for _, same := range []string{"rook", "R_ook", "r00k"} {
		if _, err := s.Claim(ctx, name(t, same)); !errors.Is(err, ErrNameTaken) {
			t.Errorf("%q: got %v", same, err)
		}
	}
	if p, err := s.PlayerBySecret(ctx, secret); err != nil || p.ID != id || p.Name != "Rook" {
		t.Errorf("got %+v (%v)", p, err)
	}
	for _, wrong := range []string{"", "rfp_", secret + "x", secret[:len(secret)-1], strings.ToUpper(secret)} {
		if _, err := s.PlayerBySecret(ctx, wrong); !errors.Is(err, ErrNoPlayer) {
			t.Errorf("%q: got %v", wrong, err)
		}
	}
	if n := count(t, s, "SELECT COUNT(*) FROM players WHERE instr(CAST(secret_hash AS TEXT), ?) OR instr(name, ?)", secret, secret); n != 0 {
		t.Error("the secret itself is in the database")
	}
}

func TestRename(t *testing.T) {
	s := open(t, ":memory:")
	rook, _ := claim(t, s, "rook")
	claim(t, s, "wren")
	playOut(t, s, start(t, s, rook, sprint, ""), 2, 0)
	if err := s.Rename(ctx, rook, name(t, "WREN")); !errors.Is(err, ErrNameTaken) {
		t.Errorf("a taken name: got %v", err)
	}
	if err := s.Rename(ctx, rook, name(t, "Rook")); err != nil {
		t.Errorf("writing your own name differently: %v", err)
	}
	if err := s.Rename(ctx, rook, name(t, "moth")); err != nil {
		t.Fatal(err)
	}
	if got := board(t, s, Board{Mode: "sprint"}); got != "moth 425" {
		t.Errorf("the scores should follow the name, got %q", got)
	}
	claim(t, s, "rook")
}

func TestForgettingAPlayer(t *testing.T) {
	s := open(t, filepath.Join(t.TempDir(), "players.db"))
	// a connection for every query: what one of them was told, such as to mind
	// the foreign keys, the next one has to be told too
	s.db.SetMaxIdleConns(0)
	rook, secret := claim(t, s, "rook")
	playOut(t, s, start(t, s, rook, sprint, ""), 3, 0)
	if err := s.Forget(ctx, rook); err != nil {
		t.Fatal(err)
	}
	for _, table := range []string{"players", "runs", "run_rooms"} {
		if n := count(t, s, "SELECT COUNT(*) FROM "+table); n != 0 {
			t.Errorf("%d rows left in %s", n, table)
		}
	}
	if _, err := s.PlayerBySecret(ctx, secret); !errors.Is(err, ErrNoPlayer) {
		t.Errorf("the secret still works: %v", err)
	}
	claim(t, s, "rook")
	if err := s.ForgetName(ctx, "R-ook"); err != nil {
		t.Error(err)
	}
	if err := s.ForgetName(ctx, "rook"); !errors.Is(err, ErrNoPlayer) {
		t.Errorf("nobody by that name: got %v", err)
	}
}

func TestIdleNamesAreFreedButScoresAreKept(t *testing.T) {
	s := open(t, ":memory:")
	claim(t, s, "idle")
	scorer, _ := claim(t, s, "scorer")
	_, secret := claim(t, s, "visitor")
	playOut(t, s, start(t, s, scorer, sprint, ""), 1, 0)

	later(s, 60*24*time.Hour)
	if _, err := s.PlayerBySecret(ctx, secret); err != nil {
		t.Fatal(err)
	}
	later(s, 60*24*time.Hour)
	claim(t, s, "idle")
	for _, kept := range []string{"scorer", "visitor"} {
		if _, err := s.Claim(ctx, name(t, kept)); !errors.Is(err, ErrNameTaken) {
			t.Errorf("%s should still be taken, got %v", kept, err)
		}
	}
}

func TestARunFromStartToBoard(t *testing.T) {
	s := open(t, ":memory:")
	rook, _ := claim(t, s, "rook")
	run := playOut(t, s, start(t, s, rook, sprint, ""), 6, 2)
	// six rooms, 52 kills, a boss, a combo of five, and 120 seconds
	if want := 600 + 520 + 500 + 25 + 1000 + 2*(900-120); run.Score != want {
		t.Errorf("got %d, want %d", run.Score, want)
	}
	own, err := s.Standing(ctx, run)
	if err != nil || own == nil || own.Rank != 1 || own.Rooms != 6 || own.Kills != 52 || !own.Completed || !own.Checked || own.TimeMS != 120_000 {
		t.Errorf("got %+v (%v)", own, err)
	}
}

func TestTheSameReportTwiceIsOneReport(t *testing.T) {
	s := open(t, ":memory:")
	rook, _ := claim(t, s, "rook")
	token := start(t, s, rook, sprint, "")
	later(s, time.Minute)
	first := play.Room{Index: 0, Kind: "combat", Took: 20 * time.Second, At: 21 * time.Second, Kills: 9}
	for range 3 {
		if err := s.AddRoom(ctx, token, first); err != nil {
			t.Fatal(err)
		}
	}
	changed := first
	changed.Kills = 30
	if err := s.AddRoom(ctx, token, changed); !errors.Is(err, ErrRoomChanged) {
		t.Errorf("another story about the same room: got %v", err)
	}
	res := play.Result{Time: 30 * time.Second, Kills: 12, BestCombo: 3}
	run, err := s.Finish(ctx, token, res)
	if err != nil {
		t.Fatal(err)
	}
	again, err := s.Finish(ctx, token, play.Result{Time: 40 * time.Second, Kills: 30, BestCombo: 30})
	if err != nil || again.Score != run.Score {
		t.Errorf("a second result changed the first: %d and %d (%v)", run.Score, again.Score, err)
	}
	if err := s.AddRoom(ctx, token, first); err != nil {
		t.Errorf("a late copy of a room already known: %v", err)
	}
	if err := s.AddRoom(ctx, token, play.Room{Index: 1, Kind: "swarm", Took: 20 * time.Second, At: 50 * time.Second}); !errors.Is(err, ErrRunOver) {
		t.Errorf("a new room after the end: got %v", err)
	}
	if _, err := s.Finish(ctx, "rfr_nonsense", res); !errors.Is(err, ErrNoRun) {
		t.Errorf("a token nobody was given: got %v", err)
	}
}

func TestAnImpossibleReportEndsTheRun(t *testing.T) {
	s := open(t, ":memory:")
	rook, _ := claim(t, s, "rook")
	token := start(t, s, rook, sprint, "")
	// a room that took twenty seconds, two seconds into the run
	later(s, 2*time.Second)
	room := play.Room{Index: 0, Kind: "combat", Took: 20 * time.Second, At: 20 * time.Second, Kills: 9}
	if err := s.AddRoom(ctx, token, room); !errors.Is(err, play.ErrImpossible) {
		t.Fatalf("got %v", err)
	}
	later(s, time.Hour)
	if err := s.AddRoom(ctx, token, room); !errors.Is(err, ErrNoRun) {
		t.Errorf("the token should be spent, got %v", err)
	}
	token = start(t, s, rook, sprint, "")
	later(s, time.Hour)
	if _, err := s.Finish(ctx, token, play.Result{Completed: true, Time: time.Minute}); !errors.Is(err, play.ErrImpossible) {
		t.Fatalf("finished without a room: got %v", err)
	}
	if n := count(t, s, "SELECT COUNT(*) FROM runs"); n != 0 {
		t.Errorf("%d runs left behind", n)
	}
}

func TestOneRunAtATime(t *testing.T) {
	s := open(t, ":memory:")
	rook, _ := claim(t, s, "rook")
	wren, _ := claim(t, s, "wren")
	first := start(t, s, rook, sprint, "")
	other := start(t, s, wren, sprint, "")
	second := start(t, s, rook, sprint, "")
	later(s, time.Minute)
	if _, err := s.Finish(ctx, first, play.Result{Time: time.Second}); !errors.Is(err, ErrNoRun) {
		t.Errorf("the run that was given up: got %v", err)
	}
	for _, token := range []string{second, other} {
		if _, err := s.Finish(ctx, token, play.Result{Time: time.Second}); err != nil {
			t.Error(err)
		}
	}
	// somebody else's start clears away what was left open for a day
	left := start(t, s, rook, sprint, "")
	later(s, 25*time.Hour)
	start(t, s, wren, sprint, "")
	if _, err := s.Finish(ctx, left, play.Result{Time: time.Second}); !errors.Is(err, ErrNoRun) {
		t.Errorf("a run left open for a day: got %v", err)
	}
}

// two answers racing to end the same run: one result counts, and both are
// told the same thing.
func TestEndingARunTwiceAtOnce(t *testing.T) {
	s := open(t, ":memory:")
	rook, _ := claim(t, s, "rook")
	token := start(t, s, rook, sprint, "")
	later(s, time.Minute)
	scores := make([]int, 16)
	var wg sync.WaitGroup
	for i := range scores {
		wg.Go(func() {
			run, err := s.Finish(ctx, token, play.Result{Time: 30 * time.Second, Kills: i + 1})
			if err != nil {
				t.Error(err)
				return
			}
			scores[i] = run.Score
		})
	}
	wg.Wait()
	for _, got := range scores {
		if got != scores[0] || got == 0 {
			t.Fatalf("different answers: %v", scores)
		}
	}
	if n := count(t, s, "SELECT COUNT(*) FROM runs"); n != 1 {
		t.Errorf("%d runs", n)
	}
}

func TestBoards(t *testing.T) {
	s := open(t, ":memory:")
	rook, _ := claim(t, s, "rook")
	wren, _ := claim(t, s, "wren")
	moth, _ := claim(t, s, "moth")
	hard := sprint
	hard.Difficulty = "nightmare"
	together := sprint
	together.Players = 3
	today := play.Setup{Mode: "daily", Seed: 20261224, Difficulty: "standard", Players: 1}

	playOut(t, s, start(t, s, rook, sprint, ""), 2, 0)
	playOut(t, s, start(t, s, rook, sprint, ""), 4, 0) // rook's best
	playOut(t, s, start(t, s, rook, sprint, ""), 3, 0)
	playOut(t, s, start(t, s, wren, sprint, ""), 1, 0)
	playOut(t, s, start(t, s, wren, together, ""), 3, 0)
	playOut(t, s, start(t, s, moth, hard, ""), 4, 0)
	playOut(t, s, start(t, s, moth, today, "2026-12-24"), 1, 0)
	playOut(t, s, start(t, s, wren, today, "2026-12-23"), 2, 0)
	start(t, s, wren, sprint, "") // never finished

	for _, c := range []struct {
		b    Board
		want string
	}{
		{Board{Mode: "sprint"}, "moth 1320, rook 825, wren 225"},
		{Board{Mode: "sprint", Team: true}, "wren 625"},
		{Board{Mode: "daily", Day: "2026-12-24"}, "moth 225"},
		{Board{Mode: "daily", Day: "2026-12-23"}, "wren 425"},
		{Board{Mode: "endless"}, ""},
		{Board{}, "moth 1320, rook 825, wren 425"},
	} {
		if got := board(t, s, c.b); got != c.want {
			t.Errorf("%+v: got %q, want %q", c.b, got, c.want)
		}
	}

	top, own, err := s.Top(ctx, Board{Mode: "sprint"}, 1, wren)
	if err != nil || len(top) != 1 || top[0].Name != "moth" || own == nil || own.Rank != 3 {
		t.Errorf("a short board and my own place on it: %+v, %+v (%v)", top, own, err)
	}
	// starting another run clears away the ones that are not on any board
	start(t, s, rook, sprint, "")
	if n := count(t, s, "SELECT COUNT(*) FROM runs WHERE player_id = ? AND ended_at IS NOT NULL", rook); n != 1 {
		t.Errorf("only the best of a player's runs should be kept, %d are", n)
	}
	if got := board(t, s, Board{Mode: "sprint"}); got != "moth 1320, rook 825, wren 225" {
		t.Errorf("tidying changed the board: %q", got)
	}
}

func TestTiesGoToTheFasterRun(t *testing.T) {
	s := open(t, ":memory:")
	ids := map[string]int64{}
	for _, c := range []struct {
		who     string
		seconds int
	}{{"slow", 50}, {"fast", 30}, {"late", 30}} {
		id, _ := claim(t, s, c.who)
		token := start(t, s, id, sprint, "")
		later(s, time.Minute)
		if _, err := s.Finish(ctx, token, play.Result{Time: time.Duration(c.seconds) * time.Second, Kills: 7}); err != nil {
			t.Fatal(err)
		}
		ids[c.who] = id
	}
	if got := board(t, s, Board{Mode: "sprint"}); got != "fast 70, late 70, slow 70" {
		t.Errorf("got %q", got)
	}
	for who, rank := range map[string]int{"fast": 1, "late": 2, "slow": 3} {
		if _, own, err := s.Top(ctx, Board{Mode: "sprint"}, 1, ids[who]); err != nil || own.Rank != rank {
			t.Errorf("%s: got %+v (%v), want rank %d", who, own, err, rank)
		}
	}
}

// a copy of a file the old code wrote, opened by the new
func openOld(t *testing.T, fixture string) (*Store, string) {
	t.Helper()
	raw, err := os.ReadFile(filepath.Join("testdata", fixture))
	if err != nil {
		t.Fatal(err)
	}
	path := filepath.Join(t.TempDir(), "rush-fracture.db")
	if err := os.WriteFile(path, raw, 0o600); err != nil {
		t.Fatal(err)
	}
	return open(t, path), path
}

func TestTheFirstVersionsFileKeepsItsBoards(t *testing.T) {
	s, path := openOld(t, "v1.db")
	long := strings.Repeat("x", 32)
	for _, c := range []struct {
		b    Board
		want string
	}{
		{Board{Mode: "sprint"}, "wren 1500, rook 1500, Rook 1100, moth 400"},
		{Board{Mode: "boss_rush"}, "moth 5000"},
		{Board{Mode: "boss_rush_custom"}, "wren 1200"},
		{Board{Mode: "daily", Day: "2026-12-24"}, "wren 2600"},
		{Board{Mode: "endless"}, long + " 7000"},
		{Board{Mode: "hunt"}, "\u0412\u043e\u0440\u043e\u043d 800, \u2620 rook \u2620 700"},
		{Board{}, long + " 7000, moth 5000, wren 2600, rook 1500, Rook 1100, \u0412\u043e\u0440\u043e\u043d 800, \u2620 rook \u2620 700"},
	} {
		if got := board(t, s, c.b); got != c.want {
			t.Errorf("%+v: got %q, want %q", c.b, got, c.want)
		}
	}
	if n := count(t, s, "SELECT COUNT(*) FROM runs WHERE NOT checked"); n != 11 {
		t.Errorf("%d finished runs came over, the file has 11", n)
	}
	top, _, err := s.Top(ctx, Board{Mode: "sprint"}, 1, 0)
	if err != nil || top[0].Checked || top[0].Rooms != 6 || top[0].Kills != 39 || top[0].TimeMS != 180_000 {
		t.Errorf("got %+v (%v)", top, err)
	}

	// everything the new tables have no place for is still in the copy
	kept, err := sql.Open("sqlite", path+".v1")
	if err != nil {
		t.Fatal(err)
	}
	defer kept.Close()
	for table, want := range map[string]int{"users": 8, "runs": 12, "room_events": 22} {
		var n int
		if err := kept.QueryRow("SELECT COUNT(*) FROM " + table).Scan(&n); err != nil || n != want {
			t.Errorf("the copy has %d rows in %s (%v), want %d", n, table, err, want)
		}
	}

	// opened again, nothing moves twice
	s.Close()
	s = open(t, path)
	if n := count(t, s, "SELECT COUNT(*) FROM runs"); n != 11 {
		t.Errorf("%d runs after opening it again", n)
	}
}

func TestPlayersOfTheFirstVersionComeBack(t *testing.T) {
	s, path := openOld(t, "v1.db")
	copied, err := sql.Open("sqlite", path+".v1")
	if err != nil {
		t.Fatal(err)
	}
	defer copied.Close()
	oldID := func(username string) (id string) {
		if err := copied.QueryRow("SELECT id FROM users WHERE username = ?", username).Scan(&id); err != nil {
			t.Fatal(err)
		}
		return id
	}

	if _, err := s.Claim(ctx, name(t, "rook")); !errors.Is(err, ErrNameTaken) {
		t.Errorf("a stranger claimed a name with scores on it: %v", err)
	}
	was, secret, err := s.ComeBack(ctx, oldID("rook"))
	if err != nil || was != "rook" {
		t.Fatalf("got %q (%v)", was, err)
	}
	if _, _, err := s.ComeBack(ctx, oldID("rook")); !errors.Is(err, ErrNoPlayer) {
		t.Errorf("the old id worked twice: %v", err)
	}
	for _, nobody := range []string{"", "nobody"} {
		if _, _, err := s.ComeBack(ctx, nobody); !errors.Is(err, ErrNoPlayer) {
			t.Errorf("%q: got %v", nobody, err)
		}
	}
	p, err := s.PlayerBySecret(ctx, secret)
	if err != nil || p.Name != "rook" {
		t.Fatalf("got %+v (%v)", p, err)
	}
	// a run under the new rules does not push the old ones out of the file
	playOut(t, s, start(t, s, p.ID, sprint, ""), 1, 0)
	start(t, s, p.ID, sprint, "")
	if n := count(t, s, "SELECT COUNT(*) FROM runs WHERE player_id = ? AND NOT checked", p.ID); n != 2 {
		t.Errorf("%d of rook's two old runs are left", n)
	}

	// names that nobody could claim now, or that read like another's
	for _, odd := range []string{"Rook", strings.Repeat("x", 32), "\u2620 rook \u2620"} {
		if was, _, err := s.ComeBack(ctx, oldID(odd)); err != nil || was != odd {
			t.Errorf("%q came back as %q (%v)", odd, was, err)
		}
	}
	if err := s.ForgetName(ctx, strings.Repeat("x", 32)); err != nil {
		t.Errorf("the operator cannot remove a name of the first version: %v", err)
	}
}

func TestTheVeryFirstFileHadNoModes(t *testing.T) {
	s, _ := openOld(t, "v1-first.db")
	if got := board(t, s, Board{}); got != "wren 1500, rook 900" {
		t.Errorf("got %q", got)
	}
}

func TestAMigrationThatFailsLeavesTheFileAlone(t *testing.T) {
	path := filepath.Join(t.TempDir(), "odd.db")
	db, err := sql.Open("sqlite", path)
	if err != nil {
		t.Fatal(err)
	}
	// somebody else's file: it has users, but not ours
	if _, err := db.Exec("CREATE TABLE users (who TEXT); INSERT INTO users VALUES ('them')"); err != nil {
		t.Fatal(err)
	}
	db.Close()
	if s, err := Open(path); err == nil {
		s.Close()
		t.Fatal("that is not our database")
	}
	db, err = sql.Open("sqlite", path)
	if err != nil {
		t.Fatal(err)
	}
	defer db.Close()
	var who string
	if err := db.QueryRow("SELECT who FROM users").Scan(&who); err != nil || who != "them" {
		t.Errorf("got %q (%v)", who, err)
	}
}

func TestAFileFromANewerServerIsNotTouched(t *testing.T) {
	path := filepath.Join(t.TempDir(), "future.db")
	s := open(t, path)
	if _, err := s.db.Exec("PRAGMA user_version = 3"); err != nil {
		t.Fatal(err)
	}
	s.Close()
	if _, err := Open(path); err == nil || !strings.Contains(err.Error(), "a newer server") {
		t.Errorf("got %v", err)
	}
}
