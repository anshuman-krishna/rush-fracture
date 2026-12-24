package main

import (
	"context"
	"io"
	"net"
	"net/http"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/gorilla/websocket"

	"rush-fracture/backend/internal/config"
)

// the server as it is really run: a file, a port, and a signal to stop.
func start(t *testing.T, database string) (address string, stop func() error) {
	t.Helper()
	listener, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	ended := make(chan error, 1)
	go func() {
		ended <- serve(ctx, config.Config{DatabasePath: database, RateLimitPerMin: 100}, listener)
	}()
	return listener.Addr().String(), func() error {
		cancel()
		select {
		case err := <-ended:
			return err
		case <-time.After(5 * time.Second):
			t.Fatal("it did not stop")
			return nil
		}
	}
}

func claim(t *testing.T, address, name string) int {
	t.Helper()
	res, err := http.Post("http://"+address+"/api/players", "application/json", strings.NewReader(`{"name":"`+name+`"}`))
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	io.Copy(io.Discard, res.Body)
	return res.StatusCode
}

func TestStartStopAndRemoveAPlayer(t *testing.T) {
	database := filepath.Join(t.TempDir(), "players.db")
	if err := removePlayer(database, "rook"); err == nil {
		t.Error("there is no database yet to remove anybody from")
	}
	address, stop := start(t, database)
	if err := askHealth(address); err != nil {
		t.Error(err)
	}
	if got := claim(t, address, "rook"); got != http.StatusCreated {
		t.Errorf("got %d", got)
	}
	ws, _, err := websocket.DefaultDialer.Dial("ws://"+address+"/relay", nil)
	if err != nil {
		t.Fatal(err)
	}
	defer ws.Close()
	ws.WriteMessage(websocket.TextMessage, []byte(`{"op":"host","v":2,"game":"1.0.0"}`))
	ws.ReadMessage()

	if err := stop(); err != nil {
		t.Error(err)
	}
	// somebody in a room is told, not just cut off
	for {
		_, raw, err := ws.ReadMessage()
		if err != nil {
			t.Fatal("the host never heard that the server was stopping")
		}
		if strings.Contains(string(raw), `"closed"`) && strings.Contains(string(raw), `"restart"`) {
			break
		}
	}
	if err := askHealth(address); err == nil {
		t.Error("it still answers")
	}

	address, stop = start(t, database)
	if got := claim(t, address, "Rook"); got != http.StatusConflict {
		t.Errorf("the name was forgotten: got %d", got)
	}
	if err := removePlayer(database, "Rook"); err != nil {
		t.Error(err)
	}
	if err := removePlayer(database, "rook"); err == nil {
		t.Error("removed twice")
	}
	if got := claim(t, address, "rook"); got != http.StatusCreated {
		t.Errorf("got %d", got)
	}
	if err := stop(); err != nil {
		t.Error(err)
	}
}
