// the online side of rush fracture: names and leaderboards, and the relay
// that co-op games run through. see the readme for how to run it.
package main

import (
	"context"
	"errors"
	"flag"
	"fmt"
	"log/slog"
	"net"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"rush-fracture/backend/internal/api"
	"rush-fracture/backend/internal/config"
	"rush-fracture/backend/internal/relay"
	"rush-fracture/backend/internal/store"
)

func main() {
	health := flag.Bool("health", false, "ask the server running here whether it is well, and exit")
	remove := flag.String("remove-player", "", "remove the player with this `name` and all their scores, and exit")
	flag.Parse()

	cfg, err := config.Load(os.Getenv)
	switch {
	case err != nil:
	case *health:
		err = askHealth(cfg.Address)
	case *remove != "":
		err = removePlayer(cfg.DatabasePath, *remove)
	default:
		ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
		defer stop()
		var listener net.Listener
		if listener, err = net.Listen("tcp", cfg.Address); err == nil {
			err = serve(ctx, cfg, listener)
		}
	}
	if err != nil {
		slog.Error(err.Error())
		os.Exit(1)
	}
}

// serve answers on the listener until ctx is over.
func serve(ctx context.Context, cfg config.Config, listener net.Listener) error {
	st, err := store.Open(cfg.DatabasePath)
	if err != nil {
		return err
	}
	defer st.Close()
	if cfg.APIKey == "" {
		slog.Warn("API_KEY is not set: anyone who can reach this server can use it")
	}
	rl := relay.New()
	srv := &http.Server{
		Handler: api.New(cfg, st, rl),
		// a client that opens a connection and then sends or reads nothing is
		// not waited for. relay connections keep their own deadlines.
		ReadHeaderTimeout: 5 * time.Second,
		ReadTimeout:       10 * time.Second,
		WriteTimeout:      20 * time.Second,
		IdleTimeout:       90 * time.Second,
		MaxHeaderBytes:    16 << 10,
	}
	ended := make(chan error, 1)
	go func() { ended <- srv.Serve(listener) }()
	slog.Info("listening", "address", listener.Addr().String())
	select {
	case err := <-ended:
		return err
	case <-ctx.Done():
	}
	slog.Info("stopping")
	rl.Stop()
	// docker waits ten seconds in all before it pulls the plug
	late, cancel := context.WithTimeout(context.Background(), 7*time.Second)
	defer cancel()
	return srv.Shutdown(late)
}

// the container has no shell and no curl to check on the server with.
func askHealth(address string) error {
	host, port, err := net.SplitHostPort(address)
	if err != nil {
		return err
	}
	if host == "" || host == "0.0.0.0" || host == "::" {
		host = "127.0.0.1" // listening everywhere, so here too
	}
	client := http.Client{Timeout: 3 * time.Second}
	res, err := client.Get("http://" + net.JoinHostPort(host, port) + "/health")
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode != http.StatusOK {
		return fmt.Errorf("the server answered %s", res.Status)
	}
	return nil
}

func removePlayer(database, name string) error {
	if _, err := os.Stat(database); err != nil {
		return err
	}
	st, err := store.Open(database)
	if err != nil {
		return err
	}
	defer st.Close()
	if err := st.ForgetName(context.Background(), name); errors.Is(err, store.ErrNoPlayer) {
		return fmt.Errorf("nobody here is called %q", name)
	} else if err != nil {
		return err
	}
	fmt.Printf("%q is gone, with every score under that name\n", name)
	return nil
}
