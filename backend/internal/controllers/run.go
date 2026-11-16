package controllers

import (
	"net/http"
	"strconv"

	"rush-fracture/backend/internal/services"
	"rush-fracture/backend/internal/validate"
)

type RunController struct {
	service *services.RunService
}

func NewRunController(service *services.RunService) *RunController {
	return &RunController{service: service}
}

func (c *RunController) Start(w http.ResponseWriter, r *http.Request) {
	var req struct {
		UserID string `json:"user_id"`
	}
	if !readJSON(w, r, &req) {
		return
	}

	if err := validate.NonEmpty("user_id", req.UserID, validate.MaxIDLen); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}

	run, err := c.service.Start(req.UserID)
	if err != nil {
		writeError(w, r, err)
		return
	}
	writeJSON(w, http.StatusCreated, run)
}

func (c *RunController) End(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Score           int    `json:"score"`
		Level           int    `json:"level"`
		EnemiesKilled   int    `json:"enemies_killed"`
		Duration        int    `json:"duration"`
		BestCombo       int    `json:"best_combo"`
		WeaponUsed      string `json:"weapon_used"`
		Mutations       string `json:"mutations"`
		RunTags         string `json:"run_tags"`
		Mode            string `json:"mode"`
		BossEncountered bool   `json:"boss_encountered"`
		BossDefeated    bool   `json:"boss_defeated"`
	}
	if !readJSON(w, r, &req) {
		return
	}

	if err := validateRunEnd(req.Score, req.Level, req.EnemiesKilled, req.Duration, req.BestCombo, req.WeaponUsed, req.Mutations, req.RunTags); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	if err := validate.Slug("mode", req.Mode, validate.MaxShortStrLen); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}

	run, err := c.service.End(r.PathValue("id"), req.Score, req.Level, req.EnemiesKilled, req.Duration, req.BestCombo, req.WeaponUsed, req.Mutations, req.RunTags, req.Mode, req.BossEncountered, req.BossDefeated)
	if err != nil {
		writeError(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, run)
}

func validateRunEnd(score, level, enemiesKilled, duration, bestCombo int, weaponUsed, mutations, runTags string) error {
	if err := validate.Range("score", score, 0, validate.MaxScore); err != nil {
		return err
	}
	if err := validate.Range("level", level, 0, validate.MaxLevel); err != nil {
		return err
	}
	if err := validate.Range("enemies_killed", enemiesKilled, 0, validate.MaxKills); err != nil {
		return err
	}
	if err := validate.Range("duration", duration, 0, validate.MaxDuration); err != nil {
		return err
	}
	if err := validate.Range("best_combo", bestCombo, 0, validate.MaxCombo); err != nil {
		return err
	}
	if err := validate.MaxLen("weapon_used", weaponUsed, validate.MaxShortStrLen); err != nil {
		return err
	}
	if err := validate.MaxLen("mutations", mutations, validate.MaxTagsLen); err != nil {
		return err
	}
	if err := validate.MaxLen("run_tags", runTags, validate.MaxTagsLen); err != nil {
		return err
	}
	return nil
}

// Leaderboard answers GET /api/leaderboard?mode=sprint&limit=20. both are
// optional: no mode means every mode, the limit defaults to 20 (1 to 100).
func (c *RunController) Leaderboard(w http.ResponseWriter, r *http.Request) {
	q := r.URL.Query()
	mode := q.Get("mode")
	if err := validate.Slug("mode", mode, validate.MaxShortStrLen); err != nil {
		http.Error(w, err.Error(), http.StatusBadRequest)
		return
	}
	limit := 20
	if raw := q.Get("limit"); raw != "" {
		n, err := strconv.Atoi(raw)
		if err != nil {
			http.Error(w, "limit must be a whole number", http.StatusBadRequest)
			return
		}
		if err := validate.Range("limit", n, 1, validate.MaxBoardRows); err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		limit = n
	}
	rows, err := c.service.Leaderboard(mode, limit)
	if err != nil {
		writeError(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, rows)
}

func (c *RunController) Get(w http.ResponseWriter, r *http.Request) {
	run, err := c.service.GetByID(r.PathValue("id"))
	if err != nil {
		writeError(w, r, err)
		return
	}
	writeJSON(w, http.StatusOK, run)
}
