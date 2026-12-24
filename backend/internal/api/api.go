// package api is the server's http side: who may ask for what, how often, and
// how they are answered.
package api

import (
	"crypto/sha256"
	"crypto/subtle"
	"errors"
	"log/slog"
	"net/http"
	"net/netip"
	"runtime/debug"
	"strings"
	"time"

	"rush-fracture/backend/internal/config"
	"rush-fracture/backend/internal/limit"
	"rush-fracture/backend/internal/play"
	"rush-fracture/backend/internal/relay"
	"rush-fracture/backend/internal/store"
)

// names one address may claim or change in an hour
const claimsPerHour = 6

type server struct {
	mux     *http.ServeMux
	store   *store.Store
	relay   *relay.Relay
	key     [sha256.Size]byte
	open    bool // no key was set
	proxies []netip.Prefix
	asks    *limit.Limit
	claims  *limit.Limit
}

func New(cfg config.Config, st *store.Store, rl *relay.Relay) http.Handler {
	s := &server{
		mux: http.NewServeMux(), store: st, relay: rl,
		key: sha256.Sum256([]byte(cfg.APIKey)), open: cfg.APIKey == "",
		proxies: cfg.TrustedProxies,
		asks:    limit.New(cfg.RateLimitPerMin, time.Minute),
		claims:  limit.New(claimsPerHour, time.Hour),
	}
	for route, answer := range map[string]handler{
		"GET /health":           s.health,
		"POST /api/players":     s.claim,
		"GET /api/me":           s.me,
		"PATCH /api/me":         s.rename,
		"DELETE /api/me":        s.forget,
		"POST /api/runs":        s.startRun,
		"POST /api/runs/rooms":  s.addRoom,
		"POST /api/runs/finish": s.finishRun,
		"GET /api/leaderboard":  s.leaderboard,
		"GET /api/rooms":        s.publicRooms,
		"GET /relay":            s.connect,
	} {
		s.mux.Handle(route, answer)
	}
	return s
}

func (s *server) from(r *http.Request) netip.Addr { return limit.Address(r, s.proxies) }

// every request goes through here. the limit comes first, so that wrong
// guesses at the key, or at anything else, use it up like any other request.
func (s *server) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	began := time.Now()
	sent := &watched{ResponseWriter: w}
	defer func() {
		if p := recover(); p != nil {
			slog.Error("panic", "route", r.Pattern, "error", p, "stack", string(debug.Stack()))
			if sent.status == 0 {
				answerError(sent, problem{http.StatusInternalServerError, "broken"})
			}
		}
		// the route rather than the address asked for: nothing a client typed
		// ends up in the log, and neither does who they are
		if r.Pattern != "GET /health" {
			slog.Info("request", "route", r.Pattern, "status", sent.status, "took", time.Since(began).Round(time.Millisecond))
		}
	}()
	switch {
	case !s.asks.Take(s.from(r)):
		answerError(sent, errSlowDown)
	case r.URL.Path != "/health" && !s.hasKey(r):
		answerError(sent, errWrongKey)
	default:
		s.mux.ServeHTTP(sent, r)
	}
}

// both sides are hashed first, so neither the time this takes nor anything
// else says how long the key is.
func (s *server) hasKey(r *http.Request) bool {
	given := sha256.Sum256([]byte(r.Header.Get("X-API-Key")))
	return s.open || subtle.ConstantTimeCompare(given[:], s.key[:]) == 1
}

func bearer(r *http.Request) string {
	kind, token, _ := strings.Cut(r.Header.Get("Authorization"), " ")
	if !strings.EqualFold(kind, "bearer") {
		return ""
	}
	return strings.TrimSpace(token)
}

func (s *server) player(r *http.Request) (store.Player, error) {
	return s.store.PlayerBySecret(r.Context(), bearer(r))
}

// problem is what a client is told when something is refused: a code the game
// has its own words for.
type problem struct {
	status int
	code   string
}

func (p problem) Error() string { return p.code }

var (
	errSlowDown  = problem{http.StatusTooManyRequests, "slow_down"}
	errBusy      = problem{http.StatusServiceUnavailable, "busy"}
	errWrongKey  = problem{http.StatusUnauthorized, "wrong_key"}
	errBadBody   = problem{http.StatusBadRequest, "bad_request"}
	errTooLarge  = problem{http.StatusRequestEntityTooLarge, "too_large"}
	errLateStart = problem{http.StatusConflict, "late_start"}
	errWrongDay  = problem{http.StatusConflict, "wrong_day"}
)

func problemOf(err error) (problem, bool) {
	var p problem
	switch {
	case errors.As(err, &p):
	case errors.Is(err, store.ErrNoPlayer):
		p = problem{http.StatusUnauthorized, "unknown_player"}
	case errors.Is(err, store.ErrNameTaken):
		p = problem{http.StatusConflict, "name_taken"}
	case errors.Is(err, play.ErrBadName):
		p = problem{http.StatusBadRequest, "bad_name"}
	case errors.Is(err, play.ErrUnknownMode), errors.Is(err, play.ErrBadSetup):
		p = problem{http.StatusBadRequest, "bad_setup"}
	case errors.Is(err, play.ErrImpossible):
		p = problem{http.StatusUnprocessableEntity, "impossible"}
	case errors.Is(err, store.ErrNoRun), errors.Is(err, store.ErrRunOver):
		p = problem{http.StatusGone, "run_over"}
	case errors.Is(err, store.ErrRoomChanged):
		p = problem{http.StatusConflict, "room_changed"}
	default:
		return problem{http.StatusInternalServerError, "broken"}, false
	}
	return p, true
}

// handler answers a request, or returns why it cannot.
type handler func(w http.ResponseWriter, r *http.Request) error

func (h handler) ServeHTTP(w http.ResponseWriter, r *http.Request) {
	err := h(w, r)
	if err == nil {
		return
	}
	p, known := problemOf(err)
	switch {
	case !known && r.Context().Err() == nil:
		slog.Error("request failed", "route", r.Pattern, "error", err)
	case errors.Is(err, play.ErrImpossible):
		// an honest game ends up here only when it and the rules disagree
		slog.Warn("a run was refused", "why", err)
	}
	answerError(w, p)
}

func answerError(w http.ResponseWriter, p problem) {
	if p.status == http.StatusTooManyRequests {
		w.Header().Set("Retry-After", "60")
	}
	answer(w, p.status, map[string]string{"error": p.code})
}
