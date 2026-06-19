package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
)

// ─── DeviceStore ──────────────────────────────────────────────────────────────

func (s *PostgresStore) CreateDevice(ctx context.Context, accountID uuid.UUID, name string, identityKey []byte) (*Device, error) {
	d := &Device{}
	err := s.db.QueryRow(ctx, `
		INSERT INTO devices (account_id, name, identity_key)
		VALUES ($1, $2, $3)
		RETURNING id, account_id, name, identity_key, created_at, last_seen`,
		accountID, name, identityKey,
	).Scan(&d.ID, &d.AccountID, &d.Name, &d.IdentityKey, &d.CreatedAt, &d.LastSeen)
	if err != nil {
		return nil, err
	}
	return d, nil
}

func (s *PostgresStore) GetDevices(ctx context.Context, accountID uuid.UUID) ([]*Device, error) {
	rows, err := s.db.Query(ctx, `
		SELECT id, account_id, name, identity_key, created_at, last_seen
		FROM devices WHERE account_id = $1 ORDER BY created_at ASC`, accountID)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var out []*Device
	for rows.Next() {
		d := &Device{}
		if err := rows.Scan(&d.ID, &d.AccountID, &d.Name, &d.IdentityKey, &d.CreatedAt, &d.LastSeen); err != nil {
			return nil, err
		}
		out = append(out, d)
	}
	return out, rows.Err()
}

func (s *PostgresStore) DeleteDevice(ctx context.Context, accountID uuid.UUID, deviceID int) error {
	tag, err := s.db.Exec(ctx, `DELETE FROM devices WHERE id = $1 AND account_id = $2`, deviceID, accountID)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}

func (s *PostgresStore) UpdateDeviceLastSeen(ctx context.Context, deviceID int, at time.Time) error {
	_, err := s.db.Exec(ctx, `UPDATE devices SET last_seen = $1 WHERE id = $2`, at, deviceID)
	return err
}

// GetSignedPrekeyByID fetches a specific signed prekey (used to validate rotation tests).
func (s *PostgresStore) GetLatestSignedPrekey(ctx context.Context, accountID uuid.UUID) (*SignedPrekey, error) {
	sp := &SignedPrekey{AccountID: accountID}
	err := s.db.QueryRow(ctx, `
		SELECT key_id, ec_public_key, ec_signature FROM signed_prekeys
		WHERE account_id = $1 ORDER BY key_id DESC LIMIT 1`, accountID,
	).Scan(&sp.KeyID, &sp.ECPublicKey, &sp.ECSignature)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrNotFound
	}
	return sp, err
}
