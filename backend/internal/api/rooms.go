package api

import (
	"net/http"

	"github.com/gorilla/websocket"
)

// connect hands the connection to the relay. a player who proves who they are
// may open rooms that are listed under their name.
func (s *server) connect(w http.ResponseWriter, r *http.Request) error {
	if !websocket.IsWebSocketUpgrade(r) {
		return errBadBody
	}
	name := ""
	if bearer(r) != "" {
		p, err := s.player(r)
		if err != nil {
			return err
		}
		name = p.Name
	}
	if !s.relay.Serve(w, r, s.from(r), name) {
		return errBusy
	}
	return nil
}

func (s *server) publicRooms(w http.ResponseWriter, r *http.Request) error {
	answer(w, http.StatusOK, map[string]any{"rooms": s.relay.Public()})
	return nil
}
