package api

import (
	"net/http"
	"strconv"
	"time"

	"rush-fracture/backend/internal/play"
	"rush-fracture/backend/internal/store"
)

// startRun opens a run for the player asking. the token in the answer is what
// the rest of the run is reported with.
func (s *server) startRun(w http.ResponseWriter, r *http.Request) error {
	var req struct {
		Mode       string `json:"mode"`
		Seed       int64  `json:"seed"`
		Difficulty string `json:"difficulty"`
		Ascension  int    `json:"ascension"`
		Players    int    `json:"players"`
		Fights     int    `json:"fights"`
		// how long the run has been going, if this message was slow to arrive
		ElapsedMS int64 `json:"elapsed_ms"`
	}
	p, err := s.player(r)
	if err != nil {
		return err
	}
	if err := read(w, r, &req); err != nil {
		return err
	}
	setup := play.Setup{
		Mode: req.Mode, Seed: req.Seed, Difficulty: req.Difficulty,
		Ascension: req.Ascension, Players: req.Players, Fights: req.Fights,
	}
	if _, err := setup.Shape(); err != nil {
		return err
	}
	elapsed := time.Duration(req.ElapsedMS) * time.Millisecond
	if req.ElapsedMS < 0 || req.ElapsedMS > play.MaxHeadStart.Milliseconds() {
		return errLateStart
	}
	now, day := s.store.Now(), ""
	if play.IsDaily(req.Mode) {
		var ok bool
		if day, ok = play.DailyDay(req.Seed, now); !ok {
			return errWrongDay
		}
	}
	token, err := s.store.Start(r.Context(), p.ID, setup, day, now.Add(-elapsed))
	if err != nil {
		return err
	}
	answer(w, http.StatusCreated, map[string]string{"token": token})
	return nil
}

// how long a run can be on the game's clock. longer ones would overflow
// nothing, but no run lasts a day.
const maxMS = 24 * 60 * 60 * 1000

func (s *server) addRoom(w http.ResponseWriter, r *http.Request) error {
	var req struct {
		Index  int    `json:"index"`
		Kind   string `json:"kind"`
		TookMS int64  `json:"took_ms"`
		AtMS   int64  `json:"at_ms"`
		Kills  int    `json:"kills"`
	}
	if err := read(w, r, &req); err != nil {
		return err
	}
	if req.TookMS < 0 || req.TookMS > maxMS || req.AtMS < 0 || req.AtMS > maxMS {
		return errBadBody
	}
	if err := s.store.AddRoom(r.Context(), bearer(r), play.Room{
		Index: req.Index, Kind: req.Kind, Kills: req.Kills,
		Took: time.Duration(req.TookMS) * time.Millisecond, At: time.Duration(req.AtMS) * time.Millisecond,
	}); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}

// finishRun closes a run and says what it was worth, and where its player now
// stands. the score is worked out here: the game never sends one.
func (s *server) finishRun(w http.ResponseWriter, r *http.Request) error {
	var req struct {
		Completed bool  `json:"completed"`
		TimeMS    int64 `json:"time_ms"`
		Kills     int   `json:"kills"`
		BestCombo int   `json:"best_combo"`
	}
	if err := read(w, r, &req); err != nil {
		return err
	}
	if req.TimeMS < 0 || req.TimeMS > maxMS {
		return errBadBody
	}
	run, err := s.store.Finish(r.Context(), bearer(r), play.Result{
		Completed: req.Completed, Time: time.Duration(req.TimeMS) * time.Millisecond,
		Kills: req.Kills, BestCombo: req.BestCombo,
	})
	if err != nil {
		return err
	}
	best, err := s.store.Standing(r.Context(), run)
	if err != nil {
		return err
	}
	answer(w, http.StatusOK, struct {
		Score int        `json:"score"`
		Best  *store.Row `json:"best"`
	}{run.Score, best})
	return nil
}

// leaderboard answers ?mode=&day=&team=&limit=, all of them optional: no mode
// means every mode, and the daily run's board is today's unless a day is
// given. with a player's secret it also says where that player is.
func (s *server) leaderboard(w http.ResponseWriter, r *http.Request) error {
	q := r.URL.Query()
	b := store.Board{Mode: q.Get("mode"), Day: q.Get("day"), Team: q.Get("team") == "1"}
	if b.Mode != "" && !play.IsMode(b.Mode) {
		return errBadBody
	}
	if !play.IsDaily(b.Mode) {
		b.Day = ""
	} else if b.Day == "" {
		b.Day = play.Day(s.store.Now())
	} else if _, err := time.Parse(time.DateOnly, b.Day); err != nil {
		return errBadBody
	}
	limit := 20
	if raw := q.Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil || n < 1 || n > 100 {
			return errBadBody
		}
		limit = n
	}
	var player int64
	if bearer(r) != "" {
		p, err := s.player(r)
		if err != nil {
			return err
		}
		player = p.ID
	}
	top, own, err := s.store.Top(r.Context(), b, limit, player)
	if err != nil {
		return err
	}
	answer(w, http.StatusOK, struct {
		Rows []store.Row `json:"rows"`
		You  *store.Row  `json:"you"`
		Day  string      `json:"day,omitempty"`
	}{top, own, b.Day})
	return nil
}
