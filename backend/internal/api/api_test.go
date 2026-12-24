package api

import (
	"bytes"
	"encoding/json"
	"fmt"
	"log/slog"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"rush-fracture/backend/internal/config"
	"rush-fracture/backend/internal/play"
	"rush-fracture/backend/internal/relay"
	"rush-fracture/backend/internal/store"
)

const key = "test-key"

// site is the whole server on an in-memory database, with a clock the test
// moves by hand.
type site struct {
	t       *testing.T
	handler http.Handler
	store   *store.Store
	now     time.Time
	from    string
	key     string
}

func newSite(t *testing.T, change ...func(*config.Config)) *site {
	t.Helper()
	st, err := store.Open(":memory:")
	if err != nil {
		t.Fatal(err)
	}
	cfg := config.Config{APIKey: key, RateLimitPerMin: 100_000}
	for _, c := range change {
		c(&cfg)
	}
	rl := relay.New()
	t.Cleanup(func() { rl.Stop(); st.Close() })
	s := &site{t: t, store: st, handler: New(cfg, st, rl), from: "203.0.113.7", key: cfg.APIKey,
		now: time.Date(2026, 12, 24, 12, 0, 0, 0, time.UTC)}
	st.Now = func() time.Time { return s.now }
	return s
}

type reply struct {
	t      *testing.T
	status int
	header http.Header
	body   string
}

// ask sends a request. body is json, or a string sent as it is; token is a
// player's secret or a run's.
func (s *site) ask(method, path, token string, body any) reply {
	s.t.Helper()
	var payload []byte
	switch v := body.(type) {
	case nil:
	case string:
		payload = []byte(v)
	default:
		payload, _ = json.Marshal(v)
	}
	r := httptest.NewRequest(method, path, bytes.NewReader(payload))
	r.RemoteAddr = s.from + ":4000"
	if s.key != "" {
		r.Header.Set("X-API-Key", s.key)
	}
	if token != "" {
		r.Header.Set("Authorization", "Bearer "+token)
	}
	w := httptest.NewRecorder()
	s.handler.ServeHTTP(w, r)
	return reply{s.t, w.Code, w.Header(), w.Body.String()}
}

// wants a status, and for a refusal the code the game goes by
func (r reply) want(status int, code string) reply {
	r.t.Helper()
	var e struct{ Error string }
	if code != "" {
		json.Unmarshal([]byte(r.body), &e)
	}
	if r.status != status || e.Error != code {
		r.t.Errorf("got %d %s, want %d %s", r.status, strings.TrimSpace(r.body), status, code)
	}
	return r
}

func (r reply) into(v any) {
	r.t.Helper()
	if err := json.Unmarshal([]byte(r.body), v); err != nil {
		r.t.Fatalf("%v in %q", err, r.body)
	}
}

type fields = map[string]any

func (s *site) claim(name string) (secret string) {
	s.t.Helper()
	var got struct{ Name, Secret string }
	s.ask("POST", "/api/players", "", fields{"name": name}).want(201, "").into(&got)
	if got.Name != name || got.Secret == "" {
		s.t.Fatalf("got %+v", got)
	}
	return got.Secret
}

func sprint() fields {
	return fields{"mode": "sprint", "seed": 7, "difficulty": "standard", "players": 1}
}

func (s *site) start(secret string, setup fields) (token string) {
	s.t.Helper()
	var got struct{ Token string }
	s.ask("POST", "/api/runs", secret, setup).want(201, "").into(&got)
	return got.Token
}

// plays so many rooms of a sprint, twenty seconds and ten kills each, and ends it
func (s *site) play(token string, rooms int) (score, rank int) {
	s.t.Helper()
	kills := 0
	for i := range rooms {
		s.now = s.now.Add(20 * time.Second)
		room := fields{"index": i, "kind": []string{"combat", "swarm", "elite", "hazard", "shop", "boss"}[i], "took_ms": 20_000, "at_ms": 20_000 * (i + 1)}
		if i != 4 {
			room["kills"] = 10
			kills += 10
		}
		s.ask("POST", "/api/runs/rooms", token, room).want(204, "")
	}
	var got struct {
		Score int
		Best  struct{ Rank int }
	}
	s.ask("POST", "/api/runs/finish", token, fields{"completed": rooms == 6, "time_ms": 20_000 * rooms, "kills": kills, "best_combo": 5}).want(200, "").into(&got)
	return got.Score, got.Best.Rank
}

type board struct {
	Rows []store.Row
	You  *store.Row
	Day  string
}

func (b board) String() string {
	var out []string
	for _, r := range b.Rows {
		out = append(out, fmt.Sprintf("%d %s %d", r.Rank, r.Name, r.Score))
	}
	return strings.Join(out, ", ")
}

func (s *site) board(query, secret string) (b board) {
	s.t.Helper()
	s.ask("GET", "/api/leaderboard"+query, secret, nil).want(200, "").into(&b)
	return b
}

var routes = []string{
	"POST /api/players", "GET /api/me", "PATCH /api/me", "DELETE /api/me", "POST /api/runs", "POST /api/runs/rooms",
	"POST /api/runs/finish", "GET /api/leaderboard", "GET /api/rooms", "GET /relay", "GET /anything/else",
}

func TestTheKeyIsAskedForEverywhere(t *testing.T) {
	s := newSite(t)
	for _, wrong := range []string{"", "wrong", key + "x", key[1:], strings.ToUpper(key)} {
		s.key = wrong
		for _, route := range routes {
			method, path, _ := strings.Cut(route, " ")
			if got := s.ask(method, path, "", fields{}); got.status != 401 {
				t.Errorf("%s with the key %q: got %d", route, wrong, got.status)
			}
		}
		// what watches whether the server is up has no key
		s.ask("GET", "/health", "", nil).want(200, "")
	}
}

func TestWithoutAKeyTheServerIsOpen(t *testing.T) {
	s := newSite(t, func(c *config.Config) { c.APIKey = "" })
	s.ask("GET", "/api/leaderboard", "", nil).want(200, "")
	s.key = "a key the player still has from another server"
	s.ask("GET", "/api/leaderboard", "", nil).want(200, "")
}

func TestTheOldRoutesAreGone(t *testing.T) {
	s := newSite(t)
	for _, route := range []string{"GET /ws", "POST /api/users", "GET /api/users/x", "GET /api/runs/x", "POST /api/runs/x/end", "GET /api/stats/x", "GET /api/runs/x/events"} {
		method, path, _ := strings.Cut(route, " ")
		if got := s.ask(method, path, "", fields{}); got.status != 404 && got.status != 405 {
			t.Errorf("%s: got %d", route, got.status)
		}
	}
}

func TestNames(t *testing.T) {
	s := newSite(t)
	var got struct{ Name, Secret string }
	s.ask("POST", "/api/players", "", fields{"name": "  Rook \t"}).want(201, "").into(&got)
	if got.Name != "Rook" {
		t.Errorf("the name should be trimmed, got %q", got.Name)
	}
	var me struct{ Name string }
	s.ask("GET", "/api/me", got.Secret, nil).want(200, "").into(&me)
	if me.Name != "Rook" {
		t.Errorf("got %q", me.Name)
	}
	for _, taken := range []string{"Rook", "rook", "r0ok"} {
		if r := s.ask("POST", "/api/players", "", fields{"name": taken}).want(409, "name_taken"); strings.Contains(strings.ToLower(r.body), "constraint") {
			t.Errorf("the database's own words reached the client: %s", r.body)
		}
	}
	for _, bad := range []string{"", "   ", "x", "a\x00b", strings.Repeat("x", 21), "r\u043eok"} {
		s.ask("POST", "/api/players", "", fields{"name": bad}).want(400, "bad_name")
	}

	wren := s.claim("wren")
	s.ask("PATCH", "/api/me", wren, fields{"name": "rook"}).want(409, "name_taken")
	s.ask("PATCH", "/api/me", wren, fields{"name": "."}).want(400, "bad_name")
	s.ask("PATCH", "/api/me", wren, fields{"name": "moth"}).want(200, "")
	s.ask("GET", "/api/me", wren, nil).want(200, "").into(&me)
	if me.Name != "moth" {
		t.Errorf("got %q", me.Name)
	}
	s.ask("DELETE", "/api/me", wren, nil).want(204, "")
	s.ask("GET", "/api/me", wren, nil).want(401, "unknown_player")
	s.claim("moth")
}

func TestOnlyTheSecretProvesAName(t *testing.T) {
	s := newSite(t)
	rook := s.claim("rook")
	token := s.start(rook, sprint())
	for _, wrong := range []string{"", "rook", "rfp_", rook + "x", token} {
		for route, body := range map[string]any{"GET /api/me": nil, "PATCH /api/me": fields{"name": "mine now"}, "DELETE /api/me": nil, "POST /api/runs": sprint()} {
			method, path, _ := strings.Cut(route, " ")
			s.ask(method, path, wrong, body).want(401, "unknown_player")
		}
	}
	// and a player's secret does not speak for a run
	s.ask("POST", "/api/runs/finish", rook, fields{}).want(410, "run_over")
	s.ask("POST", "/api/runs/rooms", "", fields{}).want(410, "run_over")
}

func TestClaimingManyNames(t *testing.T) {
	s := newSite(t)
	first := s.claim("name a")
	s.claim("name b")
	for i := range claimsPerHour - 2 {
		// asking for one that is taken costs nothing
		s.ask("POST", "/api/players", "", fields{"name": "name b"}).want(409, "name_taken")
		s.ask("PATCH", "/api/me", first, fields{"name": "name b"}).want(409, "name_taken")
		s.claim("name " + string(rune('c'+i)))
	}
	s.ask("POST", "/api/players", "", fields{"name": "another"}).want(429, "slow_down")
	s.from = "198.51.100.9"
	s.claim("somebody else")
}

func TestAskingForNamesAllAtOnce(t *testing.T) {
	for _, what := range []string{"claims", "renames"} {
		s := newSite(t)
		method, path, secret, want := "POST", "/api/players", "", 201
		if what == "renames" {
			method, path, secret, want = "PATCH", "/api/me", s.claim("rook"), 200
			s.from = "198.51.100.9"
		}
		// nobody gets an answer before everybody has asked
		open := make(chan struct{})
		s.store.Now = func() time.Time { <-open; return s.now }
		const asking = 5 * claimsPerHour
		answers := make(chan int, asking)
		for i := range asking {
			go func() {
				answers <- s.ask(method, path, secret, fields{"name": fmt.Sprintf("name %d", i)}).status
			}()
		}
		time.Sleep(200 * time.Millisecond)
		close(open)
		got := map[int]int{}
		for range asking {
			got[<-answers]++
		}
		if got[want] != claimsPerHour || got[429] != asking-claimsPerHour {
			t.Errorf("%s: got %v, want %d of %d and the rest told to slow down", what, got, claimsPerHour, asking)
		}
	}
}

func TestARun(t *testing.T) {
	s := newSite(t)
	rook := s.claim("rook")
	score, rank := s.play(s.start(rook, sprint()), 6)
	if want := 600 + 500 + 500 + 25 + 1000 + 2*(900-120); score != want || rank != 1 {
		t.Errorf("got %d at rank %d, want %d", score, rank, want)
	}
	// worse than the last one: the board keeps the better
	if score, rank := s.play(s.start(rook, sprint()), 2); score != 425 || rank != 1 {
		t.Errorf("got %d at rank %d", score, rank)
	}
	if got := s.board("?mode=sprint", "").String(); got != "1 rook 4185" {
		t.Errorf("got %s", got)
	}
}

func TestARunIsReportedOnce(t *testing.T) {
	s := newSite(t)
	rook := s.claim("rook")
	token := s.start(rook, sprint())
	s.now = s.now.Add(time.Minute)
	room := fields{"index": 0, "kind": "combat", "took_ms": 20_000, "at_ms": 21_000, "kills": 9}
	s.ask("POST", "/api/runs/rooms", token, room).want(204, "")
	s.ask("POST", "/api/runs/rooms", token, room).want(204, "")
	room["kills"] = 12
	s.ask("POST", "/api/runs/rooms", token, room).want(409, "room_changed")
	end := fields{"time_ms": 30_000, "kills": 9, "best_combo": 3}
	first := s.ask("POST", "/api/runs/finish", token, end).want(200, "")
	end["kills"] = 40
	if again := s.ask("POST", "/api/runs/finish", token, end).want(200, ""); again.body != first.body {
		t.Errorf("the second result was taken too: %s", again.body)
	}
	s.ask("POST", "/api/runs/rooms", token, fields{"index": 1, "kind": "swarm", "took_ms": 20_000, "at_ms": 50_000}).want(410, "run_over")
}

func TestRunsThatCannotHaveHappened(t *testing.T) {
	s := newSite(t)
	rook := s.claim("rook")
	for what, change := range map[string]fields{
		"no such mode": {"mode": "versus"}, "a mode with quotes in it": {"mode": "x' OR '1'='1"}, "no difficulty": {"difficulty": ""},
		"ascension 99": {"ascension": 99}, "nobody": {"players": 0}, "no seed": {"seed": 0}, "fights in a sprint": {"fights": 7},
	} {
		setup := sprint()
		for k, v := range change {
			setup[k] = v
		}
		if got := s.ask("POST", "/api/runs", rook, setup); got.status != 400 {
			t.Errorf("%s: got %d %s", what, got.status, got.body)
		}
	}
	late := sprint()
	late["elapsed_ms"] = play.MaxHeadStart.Milliseconds() + 1
	s.ask("POST", "/api/runs", rook, late).want(409, "late_start")
	late["elapsed_ms"] = -1
	s.ask("POST", "/api/runs", rook, late).want(409, "late_start")

	// a whole sprint, a second after it began
	token := s.start(rook, sprint())
	s.now = s.now.Add(time.Second)
	s.ask("POST", "/api/runs/finish", token, fields{"completed": true, "time_ms": 1000, "kills": 40, "best_combo": 40}).want(422, "impossible")
	s.ask("POST", "/api/runs/finish", token, fields{"time_ms": 1000}).want(410, "run_over")

	token = s.start(rook, sprint())
	s.now = s.now.Add(time.Second)
	s.ask("POST", "/api/runs/rooms", token, fields{"index": 0, "kind": "combat", "took_ms": 60_000, "at_ms": 60_000, "kills": 9}).want(422, "impossible")
	for _, ms := range []int64{-1, maxMS + 1, 1 << 62} {
		token := s.start(rook, sprint())
		s.ask("POST", "/api/runs/rooms", token, fields{"index": 0, "kind": "combat", "took_ms": ms, "at_ms": 2000}).want(400, "bad_request")
		s.ask("POST", "/api/runs/rooms", token, fields{"index": 0, "kind": "combat", "took_ms": 2000, "at_ms": ms}).want(400, "bad_request")
		s.ask("POST", "/api/runs/finish", token, fields{"time_ms": ms}).want(400, "bad_request")
	}
	if got := s.board("", "").String(); got != "" {
		t.Errorf("something reached the board: %s", got)
	}
}

func TestALateStartStillCounts(t *testing.T) {
	s := newSite(t)
	setup := sprint()
	setup["elapsed_ms"] = 9000
	token := s.start(s.claim("rook"), setup)
	s.now = s.now.Add(12 * time.Second)
	s.ask("POST", "/api/runs/rooms", token, fields{"index": 0, "kind": "combat", "took_ms": 20_000, "at_ms": 20_500, "kills": 9}).want(204, "")
}

func TestLeaderboard(t *testing.T) {
	s := newSite(t)
	rook, wren := s.claim("rook"), s.claim("wren")
	s.play(s.start(rook, sprint()), 4)
	s.play(s.start(rook, sprint()), 2)
	s.play(s.start(wren, sprint()), 6)
	hunt := sprint()
	hunt["mode"] = "hunt"
	s.ask("POST", "/api/runs/finish", s.start(wren, hunt), fields{"time_ms": 0}).want(200, "")
	together := sprint()
	together["players"] = 2
	s.play(s.start(rook, together), 3)

	for query, want := range map[string]string{
		"":                     "1 wren 4185, 2 rook 825",
		"?mode=sprint":         "1 wren 4185, 2 rook 825",
		"?mode=sprint&limit=1": "1 wren 4185",
		"?mode=sprint&team=1":  "1 rook 625",
		"?mode=hunt":           "1 wren 0",
		"?mode=endless":        "",
	} {
		if got := s.board(query, "").String(); got != want {
			t.Errorf("%q: got %s, want %s", query, got, want)
		}
	}
	if r := s.ask("GET", "/api/leaderboard?mode=endless", "", nil); !strings.Contains(r.body, `"rows":[]`) {
		t.Errorf("an empty board should be an empty list: %s", r.body)
	}
	b := s.board("?mode=sprint&limit=1", rook)
	if b.You == nil || b.You.Rank != 2 || b.You.Name != "rook" {
		t.Errorf("rook is off the end of the list and should still be told: %+v", b.You)
	}
	for _, bad := range []string{"?limit=0", "?limit=101", "?limit=ten", "?mode=Sprint", "?mode=a%27b", "?mode=daily&day=yesterday"} {
		s.ask("GET", "/api/leaderboard"+bad, "", nil).want(400, "bad_request")
	}
	s.ask("GET", "/api/leaderboard", "rfp_nobody", nil).want(401, "unknown_player")
}

func TestTheDailyRun(t *testing.T) {
	s := newSite(t)
	rook := s.claim("rook")
	setup := sprint()
	setup["mode"] = "daily"
	for _, seed := range []int{7, 20261223, 20261225} {
		setup["seed"] = seed
		s.ask("POST", "/api/runs", rook, setup).want(409, "wrong_day")
	}
	setup["seed"] = 20261224
	token := s.start(rook, setup)
	s.now = s.now.Add(13 * time.Hour) // it is tomorrow by the time it ends
	s.ask("POST", "/api/runs/finish", token, fields{"time_ms": 60_000, "kills": 5}).want(200, "")
	if got := s.board("?mode=daily", ""); got.Day != "2026-12-25" || got.String() != "" {
		t.Errorf("today's board: got %+v", got)
	}
	if got := s.board("?mode=daily&day=2026-12-24", "").String(); got != "1 rook 50" {
		t.Errorf("the board of the day it began: got %q", got)
	}
}

func TestBodies(t *testing.T) {
	s := newSite(t)
	for what, c := range map[string]struct {
		body   string
		status int
		code   string
	}{
		"not json":          {"{name", 400, "bad_request"},
		"nothing":           {"", 400, "bad_request"},
		"a list":            {`["rook"]`, 400, "bad_request"},
		"a field too many":  {`{"name":"rook","admin":true}`, 400, "bad_request"},
		"two values":        {`{"name":"rook"}{"name":"wren"}`, 400, "bad_request"},
		"trailing junk":     {`{"name":"rook"} junk`, 400, "bad_request"},
		"too much":          {`{"name":"` + strings.Repeat("x", maxBody) + `"}`, 413, "too_large"},
		"too much after it": {`{"name":"rook"}` + strings.Repeat(" ", maxBody), 413, "too_large"},
	} {
		if r := s.ask("POST", "/api/players", "", c.body); r.status != c.status || !strings.Contains(r.body, c.code) {
			t.Errorf("%s: got %d %s", what, r.status, r.body)
		}
	}
	s.claim("rook") // none of it claimed the name
}

// a guess at the key costs as much as any other request, and so does asking
// with a method nothing answers.
func TestTheLimitComesFirst(t *testing.T) {
	s := newSite(t, func(c *config.Config) { c.RateLimitPerMin = 6 })
	s.key = "guess"
	for range 3 {
		s.ask("GET", "/api/me", "", nil).want(401, "wrong_key")
	}
	s.key = key
	for range 2 {
		if got := s.ask("OPTIONS", "/api/me", "", nil).status; got != 405 {
			t.Errorf("got %d", got)
		}
	}
	s.ask("GET", "/health", "", nil).want(200, "")
	if r := s.ask("GET", "/api/me", "", nil).want(429, "slow_down"); r.header.Get("Retry-After") == "" {
		t.Error("it does not say when to try again")
	}
	s.from = "203.0.113.8"
	s.ask("GET", "/health", "", nil).want(200, "")
}

func TestBehindAProxy(t *testing.T) {
	s := newSite(t, func(c *config.Config) {
		c.RateLimitPerMin = 1
		c.TrustedProxies = []netip.Prefix{netip.MustParsePrefix("10.0.0.1/32")}
	})
	through := func(proxy, client string) int {
		r := httptest.NewRequest("GET", "/health", nil)
		r.RemoteAddr = proxy + ":80"
		r.Header.Set("X-Forwarded-For", client)
		w := httptest.NewRecorder()
		s.handler.ServeHTTP(w, r)
		return w.Code
	}
	for _, c := range []struct {
		proxy, client string
		want          int
	}{
		{"10.0.0.1", "198.51.100.1", 200},
		{"10.0.0.1", "198.51.100.2", 200},
		{"10.0.0.1", "198.51.100.1", 429},
		{"192.0.2.1", "198.51.100.3", 200},
		{"192.0.2.1", "198.51.100.4", 429}, // not our proxy: its word counts for nothing
	} {
		if got := through(c.proxy, c.client); got != c.want {
			t.Errorf("%s through %s: got %d, want %d", c.client, c.proxy, got, c.want)
		}
	}
}

func TestNoWebPageIsLetIn(t *testing.T) {
	s := newSite(t)
	for _, method := range []string{"GET", "OPTIONS"} {
		r := httptest.NewRequest(method, "/api/leaderboard", nil)
		r.Header.Set("Origin", "https://evil.example")
		r.Header.Set("Access-Control-Request-Method", "GET")
		r.Header.Set("X-API-Key", key)
		w := httptest.NewRecorder()
		s.handler.ServeHTTP(w, r)
		for name := range w.Header() {
			if strings.HasPrefix(name, "Access-Control") {
				t.Errorf("%s: %s is sent", method, name)
			}
		}
	}
}

func TestNothingPrivateIsLogged(t *testing.T) {
	var log bytes.Buffer
	before := slog.Default()
	slog.SetDefault(slog.New(slog.NewTextHandler(&log, nil)))
	defer slog.SetDefault(before)

	s := newSite(t)
	rook := s.claim("rook")
	s.ask("POST", "/api/players", "", fields{"name": "rook"}).want(409, "name_taken")
	s.ask("PATCH", "/api/me", rook, fields{"name": "magpie"}).want(200, "")
	finished := s.start(rook, sprint())
	s.play(finished, 6)
	refused := s.start(rook, sprint())
	s.ask("POST", "/api/runs/finish", refused, fields{"completed": true}).want(422, "impossible")
	s.ask("GET", "/api/leaderboard?mode=sprint", rook, nil).want(200, "")
	s.ask("GET", "/somewhere/"+rook, rook, nil).want(404, "")
	s.ask("DELETE", "/api/me", rook, nil).want(204, "")
	guess := "a wrong guess"
	s.key = guess
	s.ask("GET", "/api/me", rook, nil).want(401, "wrong_key")

	if !strings.Contains(log.String(), "GET /api/leaderboard") || !strings.Contains(log.String(), "a run was refused") {
		t.Errorf("the log says too little:\n%s", log.String())
	}
	for what, private := range map[string]string{
		"the player's secret": rook, "a finished run's token": finished, "a refused run's token": refused,
		"the key": key, "a guess at the key": guess, "an address": s.from, "a name": "rook", "a new name": "magpie",
	} {
		if strings.Contains(log.String(), private) {
			t.Errorf("%s is in the log:\n%s", what, log.String())
		}
	}
}

func TestAPanicIsAnsweredAndTheServerGoesOn(t *testing.T) {
	s := newSite(t)
	clock := s.store.Now
	s.store.Now = func() time.Time { panic("the clock broke") }
	s.ask("GET", "/api/leaderboard?mode=daily", "", nil).want(500, "broken")
	s.store.Now = clock
	s.ask("GET", "/api/leaderboard?mode=daily", "", nil).want(200, "")
}

func TestRooms(t *testing.T) {
	s := newSite(t)
	srv := httptest.NewServer(s.handler)
	defer srv.Close()
	url := "ws" + strings.TrimPrefix(srv.URL, "http") + "/relay"
	dial := func(header http.Header) (*websocket.Conn, int) {
		ws, res, err := websocket.DefaultDialer.Dial(url, header)
		if err != nil {
			if res == nil {
				t.Fatal(err)
			}
			return nil, res.StatusCode
		}
		t.Cleanup(func() { ws.Close() })
		return ws, 0
	}
	rook := s.claim("rook")
	if _, status := dial(nil); status != 401 {
		t.Errorf("without the key: got %d", status)
	}
	if _, status := dial(http.Header{"X-Api-Key": {key}, "Authorization": {"Bearer nobody"}}); status != 401 {
		t.Errorf("with a secret nobody has: got %d", status)
	}
	s.ask("GET", "/relay", "", nil).want(400, "bad_request")

	ws, status := dial(http.Header{"X-Api-Key": {key}, "Authorization": {"Bearer " + rook}})
	if ws == nil {
		t.Fatalf("got %d", status)
	}
	ws.WriteMessage(websocket.TextMessage, []byte(`{"op":"host","v":2,"game":"1.0.0","public":true,"about":{"together":"coop","mode":"hunt","difficulty":"brutal","ascension":1}}`))
	if _, raw, err := ws.ReadMessage(); err != nil || !strings.Contains(string(raw), "hosted") {
		t.Fatalf("got %s (%v)", raw, err)
	}
	var list struct{ Rooms []relay.Listing }
	s.ask("GET", "/api/rooms", "", nil).want(200, "").into(&list)
	if len(list.Rooms) != 1 || list.Rooms[0].Host != "rook" || list.Rooms[0].Mode != "hunt" || len(list.Rooms[0].Code) != 6 {
		t.Errorf("got %+v", list)
	}
}
