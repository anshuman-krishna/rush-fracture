// package store keeps the players and their runs in one sqlite file.
package store

import (
	"context"
	"crypto/rand"
	"crypto/sha256"
	"database/sql"
	"encoding/base64"
	"errors"
	"fmt"
	"strings"
	"time"

	"modernc.org/sqlite"
	sqlite3 "modernc.org/sqlite/lib"
)

var (
	ErrNameTaken   = errors.New("name taken")
	ErrNoPlayer    = errors.New("no such player")
	ErrNoRun       = errors.New("no such run")
	ErrRunOver     = errors.New("the run is over")
	ErrRoomChanged = errors.New("that room was reported differently before")
)

type Store struct {
	db *sql.DB
	// Now is the clock. the tests move it.
	Now func() time.Time
}

// Open opens the database, or makes it, and brings its tables up to date.
func Open(path string) (*Store, error) {
	sep := "?"
	if strings.Contains(path, "?") {
		sep = "&"
	}
	db, err := sql.Open("sqlite", path+sep+"_pragma=foreign_keys(1)&_pragma=busy_timeout(5000)&_pragma=temp_store(memory)&_txlock=immediate")
	if err != nil {
		return nil, err
	}
	// sqlite has one writer at a time anyway, and an in-memory database lives
	// and dies with its connection
	db.SetMaxOpenConns(1)
	if err := migrate(db); err != nil {
		db.Close()
		return nil, fmt.Errorf("bringing %s up to date: %w", path, err)
	}
	return &Store{db: db, Now: time.Now}, nil
}

func (s *Store) Close() error { return s.db.Close() }

func (s *Store) Ping(ctx context.Context) error { return s.db.PingContext(ctx) }

// times are unix milliseconds. secrets and run tokens are only ever kept as
// their sha-256.
const schema = `
CREATE TABLE players (
	id INTEGER PRIMARY KEY,
	name TEXT NOT NULL,
	name_key TEXT NOT NULL UNIQUE,
	secret_hash BLOB UNIQUE,  -- null: from the first version, and not back yet
	old_id TEXT UNIQUE,       -- what the first version knew them by, until they are
	seen_at INTEGER NOT NULL
);
CREATE TABLE runs (
	id INTEGER PRIMARY KEY,
	player_id INTEGER NOT NULL REFERENCES players(id) ON DELETE CASCADE,
	token_hash BLOB UNIQUE,
	mode TEXT NOT NULL,
	day TEXT NOT NULL,        -- the daily run's date, empty for every other mode
	seed INTEGER NOT NULL,
	difficulty TEXT NOT NULL,
	ascension INTEGER NOT NULL,
	players INTEGER NOT NULL,
	team INTEGER GENERATED ALWAYS AS (players > 1) VIRTUAL,
	fights INTEGER NOT NULL,
	started_at INTEGER NOT NULL,
	ended_at INTEGER,
	score INTEGER NOT NULL DEFAULT 0,
	rooms INTEGER NOT NULL DEFAULT 0,
	kills INTEGER NOT NULL DEFAULT 0,
	best_combo INTEGER NOT NULL DEFAULT 0,
	time_ms INTEGER NOT NULL DEFAULT 0,
	completed INTEGER NOT NULL DEFAULT 0,
	checked INTEGER NOT NULL DEFAULT 1, -- 0: from the first version, which believed any score
	best INTEGER NOT NULL DEFAULT 0,    -- the player's best on its board (see markBest)
	best_ever INTEGER NOT NULL DEFAULT 0
);
CREATE UNIQUE INDEX one_open_run ON runs(player_id) WHERE ended_at IS NULL;
CREATE INDEX runs_player ON runs(player_id, mode, day, team);
CREATE INDEX runs_board ON runs(mode, day, team, score DESC, time_ms, id) WHERE best;
CREATE INDEX runs_ever ON runs(team, score DESC, time_ms, id) WHERE best_ever;
CREATE TABLE run_rooms (
	run_id INTEGER NOT NULL REFERENCES runs(id) ON DELETE CASCADE,
	idx INTEGER NOT NULL,
	kind TEXT NOT NULL,
	took_ms INTEGER NOT NULL,
	at_ms INTEGER NOT NULL,
	kills INTEGER NOT NULL,
	PRIMARY KEY (run_id, idx)
) WITHOUT ROWID;
PRAGMA user_version = 2;
`

func newSecret(prefix string) (text string, hash []byte) {
	raw := make([]byte, 32)
	rand.Read(raw) // never fails: the runtime stops the program first
	text = prefix + base64.RawURLEncoding.EncodeToString(raw)
	return text, hashOf(text)
}

func hashOf(secret string) []byte {
	sum := sha256.Sum256([]byte(secret))
	return sum[:]
}

func isUnique(err error) bool {
	var e *sqlite.Error
	return errors.As(err, &e) && e.Code() == sqlite3.SQLITE_CONSTRAINT_UNIQUE
}
