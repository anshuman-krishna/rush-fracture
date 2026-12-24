package api

import (
	"context"
	"errors"
	"net/http"

	"rush-fracture/backend/internal/play"
	"rush-fracture/backend/internal/store"
)

func (s *server) health(w http.ResponseWriter, r *http.Request) error {
	if err := s.store.Ping(r.Context()); err != nil {
		return err
	}
	answer(w, http.StatusOK, map[string]string{"status": "ok"})
	return nil
}

// claim gives a name to whoever asks first. the secret in the answer is sent
// this once, and is the only thing that proves whose name it is.
func (s *server) claim(w http.ResponseWriter, r *http.Request) error {
	var req struct {
		Name string `json:"name"`
		// what the first version of the server called this player, if it did
		OldID string `json:"old_id"`
	}
	if err := read(w, r, &req); err != nil {
		return err
	}
	if !s.claims.Take(s.from(r)) {
		return errSlowDown
	}
	name, secret, err := s.newPlayer(r.Context(), req.Name, req.OldID)
	if err != nil {
		s.claims.GiveBack(s.from(r)) // a name that is taken costs nothing
		return err
	}
	answer(w, http.StatusCreated, map[string]string{"name": name, "secret": secret})
	return nil
}

func (s *server) newPlayer(ctx context.Context, asked, oldID string) (name, secret string, err error) {
	if oldID != "" {
		name, secret, err = s.store.ComeBack(ctx, oldID)
		if !errors.Is(err, store.ErrNoPlayer) {
			return name, secret, err
		}
	}
	parsed, err := play.ParseName(asked)
	if err != nil {
		return "", "", err
	}
	secret, err = s.store.Claim(ctx, parsed)
	return parsed.Text, secret, err
}

func (s *server) me(w http.ResponseWriter, r *http.Request) error {
	p, err := s.player(r)
	if err != nil {
		return err
	}
	answer(w, http.StatusOK, map[string]string{"name": p.Name})
	return nil
}

func (s *server) rename(w http.ResponseWriter, r *http.Request) error {
	var req struct {
		Name string `json:"name"`
	}
	p, err := s.player(r)
	if err != nil {
		return err
	}
	if err := read(w, r, &req); err != nil {
		return err
	}
	name, err := play.ParseName(req.Name)
	if err != nil {
		return err
	}
	if !s.claims.Take(s.from(r)) {
		return errSlowDown
	}
	if err := s.store.Rename(r.Context(), p.ID, name); err != nil {
		s.claims.GiveBack(s.from(r))
		return err
	}
	answer(w, http.StatusOK, map[string]string{"name": name.Text})
	return nil
}

func (s *server) forget(w http.ResponseWriter, r *http.Request) error {
	p, err := s.player(r)
	if err != nil {
		return err
	}
	if err := s.store.Forget(r.Context(), p.ID); err != nil {
		return err
	}
	w.WriteHeader(http.StatusNoContent)
	return nil
}
