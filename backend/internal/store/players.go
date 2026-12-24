package store

import (
	"context"
	"database/sql"
	"errors"
	"time"

	"rush-fracture/backend/internal/play"
)

// a name whose owner never finished a run is free again after this
const idleName = 90 * 24 * time.Hour

type Player struct {
	ID   int64
	Name string
}

// Claim gives a name to whoever asks first, with the secret that proves it is
// theirs from then on. the secret is not kept: losing it loses the name.
func (s *Store) Claim(ctx context.Context, name play.Name) (secret string, err error) {
	now := s.Now()
	if _, err := s.db.ExecContext(ctx, `DELETE FROM players WHERE seen_at < ?
		AND NOT EXISTS (SELECT 1 FROM runs WHERE player_id = players.id AND ended_at IS NOT NULL)`,
		now.Add(-idleName).UnixMilli()); err != nil {
		return "", err
	}
	secret, hash := newSecret("rfp_")
	_, err = s.db.ExecContext(ctx, "INSERT INTO players (name, name_key, secret_hash, seen_at) VALUES (?, ?, ?, ?)",
		name.Text, name.Key, hash, now.UnixMilli())
	if isUnique(err) {
		return "", ErrNameTaken
	}
	return secret, err
}

// ComeBack hands a player of the first version their name and their scores.
// the id they had then works once, in place of a secret they never got.
func (s *Store) ComeBack(ctx context.Context, oldID string) (name, secret string, err error) {
	secret, hash := newSecret("rfp_")
	err = s.db.QueryRowContext(ctx, "UPDATE players SET secret_hash = ?, old_id = NULL, seen_at = ? WHERE old_id = ? RETURNING name",
		hash, s.Now().UnixMilli(), oldID).Scan(&name)
	if errors.Is(err, sql.ErrNoRows) {
		return "", "", ErrNoPlayer
	}
	return name, secret, err
}

// PlayerBySecret finds who a secret belongs to.
func (s *Store) PlayerBySecret(ctx context.Context, secret string) (Player, error) {
	var p Player
	var seen int64
	err := s.db.QueryRowContext(ctx, "SELECT id, name, seen_at FROM players WHERE secret_hash = ?", hashOf(secret)).Scan(&p.ID, &p.Name, &seen)
	if errors.Is(err, sql.ErrNoRows) {
		return p, ErrNoPlayer
	}
	if now := s.Now(); err == nil && now.Sub(time.UnixMilli(seen)) > 24*time.Hour {
		_, err = s.db.ExecContext(ctx, "UPDATE players SET seen_at = ? WHERE id = ?", now.UnixMilli(), p.ID)
	}
	return p, err
}

// Rename moves a player to another free name. their scores go with them.
func (s *Store) Rename(ctx context.Context, player int64, name play.Name) error {
	_, err := s.db.ExecContext(ctx, "UPDATE players SET name = ?, name_key = ? WHERE id = ?", name.Text, name.Key, player)
	if isUnique(err) {
		return ErrNameTaken
	}
	return err
}

// Forget removes a player with everything they ever sent.
func (s *Store) Forget(ctx context.Context, player int64) error {
	_, err := s.db.ExecContext(ctx, "DELETE FROM players WHERE id = ?", player)
	return err
}

// ForgetName is Forget for whoever runs the server, who only sees the name.
func (s *Store) ForgetName(ctx context.Context, name string) error {
	key := ""
	if n, err := play.ParseName(name); err == nil {
		key = n.Key
	}
	res, err := s.db.ExecContext(ctx, "DELETE FROM players WHERE name = ? OR name_key = ?", name, key)
	if err != nil {
		return err
	}
	if n, err := res.RowsAffected(); err != nil || n == 0 {
		return errors.Join(ErrNoPlayer, err)
	}
	return nil
}
