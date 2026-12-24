package api

import (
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
	name, err := play.ParseName(req.Name)
	if err != nil && req.OldID == "" {
		return err
	}
	if s.claims.Empty(s.from(r)) {
		return errSlowDown
	}
	reply := struct {
		Name   string `json:"name"`
		Secret string `json:"secret"`
	}{Name: name.Text}
	if req.OldID != "" {
		was, secret, comeErr := s.store.ComeBack(r.Context(), req.OldID)
		if comeErr == nil {
			s.claims.Take(s.from(r))
			reply.Name, reply.Secret = was, secret
			answer(w, http.StatusCreated, reply)
			return nil
		}
		if !errors.Is(comeErr, store.ErrNoPlayer) {
			return comeErr
		}
		if err != nil {
			return err
		}
	}
	if reply.Secret, err = s.store.Claim(r.Context(), name); err != nil {
		return err
	}
	s.claims.Take(s.from(r))
	answer(w, http.StatusCreated, reply)
	return nil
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
	if s.claims.Empty(s.from(r)) {
		return errSlowDown
	}
	if err := s.store.Rename(r.Context(), p.ID, name); err != nil {
		return err
	}
	s.claims.Take(s.from(r))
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
