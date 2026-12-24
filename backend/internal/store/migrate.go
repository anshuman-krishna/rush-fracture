package store

import (
	"database/sql"
	"errors"
	"fmt"
	"log/slog"
	"os"
	"time"

	"rush-fracture/backend/internal/play"
)

func migrate(db *sql.DB) error {
	var version int
	if err := db.QueryRow("PRAGMA user_version").Scan(&version); err != nil {
		return err
	}
	switch {
	case version == 2:
		return nil
	case version > 2:
		return fmt.Errorf("the file was written by a newer server (version %d)", version)
	}
	var old bool
	if err := db.QueryRow("SELECT COUNT(*) FROM sqlite_master WHERE type = 'table' AND name = 'users'").Scan(&old); err != nil {
		return err
	}
	if old {
		if err := keepCopy(db); err != nil {
			return fmt.Errorf("copying the old file: %w", err)
		}
	}
	tx, err := db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if old {
		for _, table := range []string{"users", "runs", "room_events"} {
			if _, err := tx.Exec("ALTER TABLE " + table + " RENAME TO old_" + table); err != nil {
				return err
			}
		}
	}
	if _, err := tx.Exec(schema); err != nil {
		return err
	}
	if old {
		if err := carryOver(tx); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// a full copy of the file as it was, next to it. the new tables have no place
// for some of what the first version wrote down (weapons, tags, its log of
// rooms), and an operator may want to go back.
func keepCopy(db *sql.DB) error {
	var file string
	if err := db.QueryRow("SELECT file FROM pragma_database_list WHERE name = 'main'").Scan(&file); err != nil {
		return err
	}
	if file == "" {
		return nil // in memory
	}
	copied := file + ".v1"
	// left by a try that got no further: the original is still untouched
	if err := os.Remove(copied); err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	if _, err := db.Exec("VACUUM INTO ?", copied); err != nil {
		return err
	}
	slog.Info("the database is from the first version; a copy of it was kept", "file", copied)
	return nil
}

// moves the players and finished runs of the first version into the new
// tables. that version believed any score a game sent, so its runs are marked
// as unchecked, and stay on the boards.
func carryOver(tx *sql.Tx) error {
	now := time.Now().UnixMilli()
	rows, err := tx.Query("SELECT id, username FROM old_users ORDER BY unixepoch(created_at, 'subsec'), id")
	if err != nil {
		return err
	}
	defer rows.Close()
	type player struct{ id, name string }
	var players []player
	for rows.Next() {
		var p player
		if err := rows.Scan(&p.id, &p.name); err != nil {
			return err
		}
		players = append(players, p)
	}
	if err := rows.Err(); err != nil {
		return err
	}
	taken := map[string]bool{}
	for _, p := range players {
		// names were looser then. one that nobody could claim now, or that
		// reads like an earlier player's, keeps its text under a key no
		// claimed name can have.
		key := "old:" + p.id
		if name, err := play.ParseName(p.name); err == nil && !taken[name.Key] {
			key = name.Key
		}
		taken[key] = true
		if _, err := tx.Exec("INSERT INTO players (name, name_key, old_id, seen_at) VALUES (?, ?, ?, ?)", p.name, key, p.id, now); err != nil {
			return err
		}
	}

	// the first release had no modes yet
	mode := "''"
	var hasMode bool
	if err := tx.QueryRow("SELECT COUNT(*) FROM pragma_table_info('old_runs') WHERE name = 'mode'").Scan(&hasMode); err != nil {
		return err
	}
	if hasMode {
		mode = "r.mode"
	}
	if _, err := tx.Exec(`INSERT INTO runs (player_id, mode, day, seed, difficulty, ascension, players, fights,
			started_at, ended_at, score, rooms, kills, best_combo, time_ms, checked)
		SELECT player, mode, CASE mode WHEN 'daily' THEN date(created_at) ELSE '' END, 0, '', 0, 1, 0,
			began, began + duration * 1000, score, level, enemies_killed, best_combo, duration * 1000, 0
		FROM (SELECT r.*, ` + mode + ` AS mode, p.id AS player, CAST(unixepoch(r.created_at, 'subsec') * 1000 AS INTEGER) AS began
			FROM old_runs r JOIN players p ON p.old_id = r.user_id WHERE r.status = 'complete')
		ORDER BY began`); err != nil {
		return err
	}
	if _, err := tx.Exec(markBest + " WHERE ended_at IS NOT NULL"); err != nil {
		return err
	}
	for _, table := range []string{"old_room_events", "old_runs", "old_users"} {
		if _, err := tx.Exec("DROP TABLE " + table); err != nil {
			return err
		}
	}
	return nil
}
