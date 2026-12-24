package store

import (
	"context"
	"database/sql"
	"errors"
	"time"

	"rush-fracture/backend/internal/play"
)

// a run nobody finished in this long is not going to be
const runLimit = 24 * time.Hour

// Run is a run as the server knows it.
type Run struct {
	Setup   play.Setup
	Day     string // the daily run only
	Started time.Time
	Over    bool
	Rooms   []play.Room
	Result  play.Result
	Score   int

	id, player int64
}

// Start opens a run and returns the token that speaks for it. a player has
// one run at a time, so a made-up one costs as long as a real one: a run they
// never finished ends here, and so do finished ones that are not their best.
func (s *Store) Start(ctx context.Context, player int64, setup play.Setup, day string, began time.Time) (token string, err error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return "", err
	}
	defer tx.Rollback()
	if _, err := tx.ExecContext(ctx, "DELETE FROM runs WHERE ended_at IS NULL AND (player_id = ? OR started_at < ?)",
		player, s.Now().Add(-runLimit).UnixMilli()); err != nil {
		return "", err
	}
	if _, err := tx.ExecContext(ctx, "DELETE FROM runs WHERE player_id = ? AND checked AND NOT best", player); err != nil {
		return "", err
	}
	token, hash := newSecret("rfr_")
	if _, err := tx.ExecContext(ctx, `INSERT INTO runs
		(player_id, token_hash, mode, day, seed, difficulty, ascension, players, fights, started_at)
		VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
		player, hash, setup.Mode, day, setup.Seed, setup.Difficulty, setup.Ascension, setup.Players, setup.Fights, began.UnixMilli()); err != nil {
		return "", err
	}
	return token, tx.Commit()
}

func runByToken(ctx context.Context, tx *sql.Tx, token string) (*Run, error) {
	r := &Run{}
	var started, timeMS int64
	err := tx.QueryRowContext(ctx, `SELECT id, player_id, mode, day, seed, difficulty, ascension, players, fights,
		started_at, ended_at IS NOT NULL, score, kills, best_combo, time_ms, completed FROM runs WHERE token_hash = ?`, hashOf(token)).
		Scan(&r.id, &r.player, &r.Setup.Mode, &r.Day, &r.Setup.Seed, &r.Setup.Difficulty, &r.Setup.Ascension, &r.Setup.Players, &r.Setup.Fights,
			&started, &r.Over, &r.Score, &r.Result.Kills, &r.Result.BestCombo, &timeMS, &r.Result.Completed)
	if errors.Is(err, sql.ErrNoRows) {
		return nil, ErrNoRun
	}
	if err != nil {
		return nil, err
	}
	r.Started, r.Result.Time = time.UnixMilli(started), millis(timeMS)

	rows, err := tx.QueryContext(ctx, "SELECT idx, kind, took_ms, at_ms, kills FROM run_rooms WHERE run_id = ? ORDER BY idx", r.id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var room play.Room
		var took, at int64
		if err := rows.Scan(&room.Index, &room.Kind, &took, &at, &room.Kills); err != nil {
			return nil, err
		}
		room.Took, room.At = millis(took), millis(at)
		r.Rooms = append(r.Rooms, room)
	}
	return r, rows.Err()
}

func millis(n int64) time.Duration { return time.Duration(n) * time.Millisecond }

// AddRoom writes down a cleared room, once: the same report again (its answer
// got lost) changes nothing. a room that could not have happened ends the run
// without a score, so a token is no good for feeling out the limits.
func (s *Store) AddRoom(ctx context.Context, token string, room play.Room) error {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	run, err := runByToken(ctx, tx, token)
	if err != nil {
		return err
	}
	if room.Index >= 0 && room.Index < len(run.Rooms) {
		if run.Rooms[room.Index] != room {
			return ErrRoomChanged
		}
		return nil
	}
	if run.Over {
		return ErrRunOver
	}
	shape, err := run.Setup.Shape()
	if err != nil {
		return err
	}
	if err := play.CheckRoom(shape, run.Rooms, room, s.Now().Sub(run.Started)); err != nil {
		return errors.Join(err, dropRun(ctx, tx, run))
	}
	if _, err := tx.ExecContext(ctx, "INSERT INTO run_rooms (run_id, idx, kind, took_ms, at_ms, kills) VALUES (?, ?, ?, ?, ?, ?)",
		run.id, room.Index, room.Kind, room.Took.Milliseconds(), room.At.Milliseconds(), room.Kills); err != nil {
		return err
	}
	return tx.Commit()
}

func dropRun(ctx context.Context, tx *sql.Tx, run *Run) error {
	if _, err := tx.ExecContext(ctx, "DELETE FROM runs WHERE id = ?", run.id); err != nil {
		return err
	}
	return tx.Commit()
}

// Finish closes a run and works out its score. asked again it gives the same
// answer, whatever it is told the second time: a token is good for one run
// and one result.
func (s *Store) Finish(ctx context.Context, token string, res play.Result) (*Run, error) {
	tx, err := s.db.BeginTx(ctx, nil)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback()
	run, err := runByToken(ctx, tx, token)
	if err != nil {
		return nil, err
	}
	if run.Over {
		return run, nil
	}
	shape, err := run.Setup.Shape()
	if err != nil {
		return nil, err
	}
	now := s.Now()
	if err := play.CheckResult(shape, run.Rooms, res, now.Sub(run.Started)); err != nil {
		return nil, errors.Join(err, dropRun(ctx, tx, run))
	}
	run.Result, run.Over, run.Score = res, true, play.Score(run.Setup, run.Rooms, res)
	if _, err := tx.ExecContext(ctx, `UPDATE runs SET ended_at = ?, score = ?, rooms = ?, kills = ?, best_combo = ?, time_ms = ?, completed = ?
		WHERE id = ?`, now.UnixMilli(), run.Score, len(run.Rooms), res.Kills, res.BestCombo, res.Time.Milliseconds(), res.Completed, run.id); err != nil {
		return nil, err
	}
	if _, err := tx.ExecContext(ctx, markBest+" WHERE player_id = ? AND ended_at IS NOT NULL", run.player); err != nil {
		return nil, err
	}
	return run, tx.Commit()
}

// a board shows each player once. which of their runs that is gets worked out
// when a run ends, so reading a board costs the same however long it is.
const markBest = `UPDATE runs SET
	best = (id = (SELECT id FROM runs b WHERE b.player_id = runs.player_id AND b.ended_at IS NOT NULL
		AND b.mode = runs.mode AND b.day = runs.day AND b.team = runs.team ORDER BY b.score DESC, b.time_ms, b.id LIMIT 1)),
	best_ever = (id = (SELECT id FROM runs b WHERE b.player_id = runs.player_id AND b.ended_at IS NOT NULL
		AND b.team = runs.team ORDER BY b.score DESC, b.time_ms, b.id LIMIT 1))`

// Board names one leaderboard.
type Board struct {
	Mode string // empty: each player's best in any mode
	Day  string // the daily run only
	Team bool   // runs played with other people, which never meet runs played alone
}

type Row struct {
	Rank       int    `json:"rank"`
	Name       string `json:"name"`
	Mode       string `json:"mode"`
	Score      int    `json:"score"`
	Rooms      int    `json:"rooms"`
	Kills      int    `json:"kills"`
	TimeMS     int64  `json:"time_ms"`
	Difficulty string `json:"difficulty"`
	Ascension  int    `json:"ascension"`
	Completed  bool   `json:"completed"`
	Checked    bool   `json:"checked"`
}

const boardColumns = "name, mode, score, rooms, kills, time_ms, difficulty, ascension, completed, checked"

func (r *Row) columns() []any {
	return []any{&r.Name, &r.Mode, &r.Score, &r.Rooms, &r.Kills, &r.TimeMS, &r.Difficulty, &r.Ascension, &r.Completed, &r.Checked}
}

// Top lists each player's best run on a board, and the asking player's own
// row wherever it is (nil when they have none, or when player is 0).
func (s *Store) Top(ctx context.Context, b Board, limit int, player int64) (top []Row, own *Row, err error) {
	on := "r.best AND r.mode = @mode AND r.day = @day AND r.team = @team"
	if b.Mode == "" {
		on = "r.best_ever AND r.team = @team"
	}
	args := []any{sql.Named("mode", b.Mode), sql.Named("day", b.Day), sql.Named("team", b.Team), sql.Named("limit", limit), sql.Named("player", player)}
	rows, err := s.db.QueryContext(ctx, "SELECT "+boardColumns+" FROM runs r JOIN players p ON p.id = r.player_id WHERE "+on+
		" ORDER BY r.score DESC, r.time_ms, r.id LIMIT @limit", args...)
	if err != nil {
		return nil, nil, err
	}
	defer rows.Close()
	top = []Row{}
	for rows.Next() {
		r := Row{Rank: len(top) + 1}
		if err := rows.Scan(r.columns()...); err != nil {
			return nil, nil, err
		}
		top = append(top, r)
	}
	if err := rows.Err(); err != nil || player == 0 {
		return top, nil, err
	}
	rows.Close()

	own = &Row{}
	err = s.db.QueryRowContext(ctx, `SELECT 1 + (SELECT COUNT(*) FROM runs r WHERE `+on+` AND r.score >= own.score
			AND (r.score > own.score OR (r.time_ms, r.id) < (own.time_ms, own.id))), `+boardColumns+`
		FROM (SELECT * FROM runs r INDEXED BY runs_player WHERE r.player_id = @player AND `+on+`) own JOIN players p ON p.id = own.player_id`, args...).
		Scan(append([]any{&own.Rank}, own.columns()...)...)
	if errors.Is(err, sql.ErrNoRows) {
		return top, nil, nil
	}
	return top, own, err
}

// Standing is where the player of a finished run is now on its board.
func (s *Store) Standing(ctx context.Context, run *Run) (*Row, error) {
	_, own, err := s.Top(ctx, Board{Mode: run.Setup.Mode, Day: run.Day, Team: run.Setup.Players > 1}, 0, run.player)
	return own, err
}
