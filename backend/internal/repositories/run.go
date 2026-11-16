package repositories

import (
	"database/sql"

	"rush-fracture/backend/internal/models"
)

type RunRepository struct {
	db *sql.DB
}

func NewRunRepository(db *sql.DB) *RunRepository {
	return &RunRepository{db: db}
}

func (r *RunRepository) Create(run *models.Run) error {
	_, err := r.db.Exec(
		"INSERT INTO runs (id, user_id, player_id, status, score, level, enemies_killed, duration, best_combo, weapon_used, mutations, run_tags, boss_encountered, boss_defeated, mode, created_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)",
		run.ID, run.UserID, run.PlayerID, run.Status, run.Score, run.Level, run.EnemiesKilled, run.Duration, run.BestCombo, run.WeaponUsed, run.Mutations, run.RunTags, run.BossEncountered, run.BossDefeated, run.Mode, run.CreatedAt,
	)
	return translate(err)
}

func (r *RunRepository) GetByID(id string) (*models.Run, error) {
	run := &models.Run{}
	err := r.db.QueryRow(
		"SELECT id, user_id, player_id, status, score, level, enemies_killed, duration, best_combo, weapon_used, mutations, run_tags, boss_encountered, boss_defeated, mode, created_at FROM runs WHERE id = ?", id,
	).Scan(&run.ID, &run.UserID, &run.PlayerID, &run.Status, &run.Score, &run.Level, &run.EnemiesKilled, &run.Duration, &run.BestCombo, &run.WeaponUsed, &run.Mutations, &run.RunTags, &run.BossEncountered, &run.BossDefeated, &run.Mode, &run.CreatedAt)
	if err != nil {
		return nil, err
	}
	return run, nil
}

// Finish writes a run's results and marks it complete, but only if it is
// still active. the check and the write are one statement, so two requests
// ending the same run cannot both succeed. reports whether it changed a row.
func (r *RunRepository) Finish(run *models.Run) (bool, error) {
	res, err := r.db.Exec(
		"UPDATE runs SET status = ?, score = ?, level = ?, enemies_killed = ?, duration = ?, best_combo = ?, weapon_used = ?, mutations = ?, run_tags = ?, boss_encountered = ?, boss_defeated = ?, mode = ? WHERE id = ? AND status = ?",
		models.RunStatusComplete, run.Score, run.Level, run.EnemiesKilled, run.Duration, run.BestCombo, run.WeaponUsed, run.Mutations, run.RunTags, run.BossEncountered, run.BossDefeated, run.Mode, run.ID, models.RunStatusActive,
	)
	if err != nil {
		return false, err
	}
	n, err := res.RowsAffected()
	return n > 0, err
}

// Leaderboard lists each player's best finished run in a mode (every mode
// when mode is empty), best score first; a tie goes to the faster run.
func (r *RunRepository) Leaderboard(mode string, limit int) ([]models.LeaderboardEntry, error) {
	rows, err := r.db.Query(`
		SELECT username, score, level, enemies_killed, duration, mode, created_at FROM (
			SELECT u.username, r.score, r.level, r.enemies_killed, r.duration, r.mode, r.created_at,
				ROW_NUMBER() OVER (PARTITION BY r.user_id ORDER BY r.score DESC, r.duration ASC, r.created_at ASC) AS nth
			FROM runs r JOIN users u ON u.id = r.user_id
			WHERE r.status = ? AND (? = '' OR r.mode = ?)
		) WHERE nth = 1
		ORDER BY score DESC, duration ASC, created_at ASC
		LIMIT ?`,
		models.RunStatusComplete, mode, mode, limit,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	out := []models.LeaderboardEntry{}
	for rows.Next() {
		var e models.LeaderboardEntry
		if err := rows.Scan(&e.Username, &e.Score, &e.Level, &e.EnemiesKilled, &e.Duration, &e.Mode, &e.CreatedAt); err != nil {
			return nil, err
		}
		e.Rank = len(out) + 1
		out = append(out, e)
	}
	return out, rows.Err()
}
