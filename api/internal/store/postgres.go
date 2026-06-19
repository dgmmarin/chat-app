package store

import (
	"context"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgxpool"
)

// PostgresStore implements AccountStore, KeyStore, and MessageStore.
type PostgresStore struct {
	db *pgxpool.Pool
}

func NewPostgresStore(pool *pgxpool.Pool) *PostgresStore {
	return &PostgresStore{db: pool}
}

// ─── AccountStore ────────────────────────────────────────────────────────────

func (s *PostgresStore) CreatePendingVerification(ctx context.Context, v *PendingVerification) error {
	_, err := s.db.Exec(ctx, `
		INSERT INTO pending_verifications (identifier_hash, code, transport, expires_at)
		VALUES ($1, $2, $3, $4)
		ON CONFLICT (identifier_hash) DO UPDATE
		  SET code = EXCLUDED.code,
		      transport = EXCLUDED.transport,
		      expires_at = EXCLUDED.expires_at,
		      created_at = NOW()`,
		v.IdentifierHash, v.Code, v.Transport, v.ExpiresAt,
	)
	return err
}

func (s *PostgresStore) GetPendingVerification(ctx context.Context, identifierHash string) (*PendingVerification, error) {
	row := s.db.QueryRow(ctx, `
		SELECT identifier_hash, code, transport, expires_at
		FROM pending_verifications
		WHERE identifier_hash = $1 AND expires_at > NOW()`,
		identifierHash,
	)
	v := &PendingVerification{}
	err := row.Scan(&v.IdentifierHash, &v.Code, &v.Transport, &v.ExpiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrNotFound
	}
	return v, err
}

func (s *PostgresStore) DeletePendingVerification(ctx context.Context, identifierHash string) error {
	_, err := s.db.Exec(ctx, `DELETE FROM pending_verifications WHERE identifier_hash = $1`, identifierHash)
	return err
}

func (s *PostgresStore) CreateAccount(ctx context.Context, identifierHash string, registrationID int) (*Account, error) {
	a := &Account{}
	err := s.db.QueryRow(ctx, `
		INSERT INTO accounts (identifier_hash, registration_id)
		VALUES ($1, $2)
		RETURNING id, identifier_hash, registration_id, created_at, last_seen`,
		identifierHash, registrationID,
	).Scan(&a.ID, &a.IdentifierHash, &a.RegistrationID, &a.CreatedAt, &a.LastSeen)
	if err != nil {
		return nil, fmt.Errorf("create account: %w", err)
	}
	return a, nil
}

func (s *PostgresStore) GetAccountByID(ctx context.Context, id uuid.UUID) (*Account, error) {
	a := &Account{}
	err := s.db.QueryRow(ctx, `
		SELECT id, identifier_hash, registration_id, created_at, last_seen
		FROM accounts WHERE id = $1`, id,
	).Scan(&a.ID, &a.IdentifierHash, &a.RegistrationID, &a.CreatedAt, &a.LastSeen)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrNotFound
	}
	return a, err
}

func (s *PostgresStore) GetAccountByIdentifierHash(ctx context.Context, hash string) (*Account, error) {
	a := &Account{}
	err := s.db.QueryRow(ctx, `
		SELECT id, identifier_hash, registration_id, created_at, last_seen
		FROM accounts WHERE identifier_hash = $1`, hash,
	).Scan(&a.ID, &a.IdentifierHash, &a.RegistrationID, &a.CreatedAt, &a.LastSeen)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrNotFound
	}
	return a, err
}

func (s *PostgresStore) BatchGetByIdentifierHashes(ctx context.Context, hashes []string) (map[string]*Account, error) {
	if len(hashes) == 0 {
		return map[string]*Account{}, nil
	}
	// Build $1,$2,... placeholders
	args := make([]any, len(hashes))
	placeholders := make([]string, len(hashes))
	for i, h := range hashes {
		args[i] = h
		placeholders[i] = fmt.Sprintf("$%d", i+1)
	}
	query := fmt.Sprintf(`SELECT id, identifier_hash, registration_id, created_at, last_seen
		FROM accounts WHERE identifier_hash IN (%s)`,
		strings.Join(placeholders, ","))

	rows, err := s.db.Query(ctx, query, args...)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	result := make(map[string]*Account)
	for rows.Next() {
		a := &Account{}
		if err := rows.Scan(&a.ID, &a.IdentifierHash, &a.RegistrationID, &a.CreatedAt, &a.LastSeen); err != nil {
			return nil, err
		}
		result[a.IdentifierHash] = a
	}
	return result, rows.Err()
}

func (s *PostgresStore) DeleteAccount(ctx context.Context, id uuid.UUID) error {
	tag, err := s.db.Exec(ctx, `DELETE FROM accounts WHERE id = $1`, id)
	if err != nil {
		return err
	}
	if tag.RowsAffected() == 0 {
		return ErrNotFound
	}
	return nil
}

func (s *PostgresStore) UpdateLastSeen(ctx context.Context, id uuid.UUID, at time.Time) error {
	_, err := s.db.Exec(ctx, `UPDATE accounts SET last_seen = $1 WHERE id = $2`, at, id)
	return err
}

func (s *PostgresStore) CreateRefreshToken(ctx context.Context, accountID uuid.UUID, tokenHash string, expiresAt time.Time) error {
	_, err := s.db.Exec(ctx, `
		INSERT INTO refresh_tokens (token_hash, account_id, expires_at) VALUES ($1, $2, $3)`,
		tokenHash, accountID, expiresAt,
	)
	return err
}

func (s *PostgresStore) GetRefreshToken(ctx context.Context, tokenHash string) (uuid.UUID, time.Time, error) {
	var accountID uuid.UUID
	var expiresAt time.Time
	err := s.db.QueryRow(ctx, `
		SELECT account_id, expires_at FROM refresh_tokens WHERE token_hash = $1`, tokenHash,
	).Scan(&accountID, &expiresAt)
	if errors.Is(err, pgx.ErrNoRows) {
		return uuid.Nil, time.Time{}, ErrNotFound
	}
	return accountID, expiresAt, err
}

func (s *PostgresStore) DeleteRefreshToken(ctx context.Context, tokenHash string) error {
	_, err := s.db.Exec(ctx, `DELETE FROM refresh_tokens WHERE token_hash = $1`, tokenHash)
	return err
}

// ─── KeyStore ────────────────────────────────────────────────────────────────

func (s *PostgresStore) UpsertIdentityKey(ctx context.Context, accountID uuid.UUID, publicKey []byte) error {
	_, err := s.db.Exec(ctx, `
		INSERT INTO identity_keys (account_id, public_key) VALUES ($1, $2)
		ON CONFLICT (account_id) DO UPDATE SET public_key = EXCLUDED.public_key`,
		accountID, publicKey,
	)
	return err
}

func (s *PostgresStore) UpsertSignedPrekey(ctx context.Context, k *SignedPrekey) error {
	_, err := s.db.Exec(ctx, `
		INSERT INTO signed_prekeys (account_id, key_id, ec_public_key, ec_signature)
		VALUES ($1, $2, $3, $4)
		ON CONFLICT (account_id, key_id) DO UPDATE
		  SET ec_public_key = EXCLUDED.ec_public_key,
		      ec_signature  = EXCLUDED.ec_signature,
		      created_at    = NOW()`,
		k.AccountID, k.KeyID, k.ECPublicKey, k.ECSignature,
	)
	return err
}

func (s *PostgresStore) UpsertPQSignedPrekey(ctx context.Context, k *PQSignedPrekey) error {
	_, err := s.db.Exec(ctx, `
		INSERT INTO pq_signed_prekeys (account_id, key_id, kem_public_key, signature)
		VALUES ($1, $2, $3, $4)
		ON CONFLICT (account_id, key_id) DO UPDATE
		  SET kem_public_key = EXCLUDED.kem_public_key,
		      signature      = EXCLUDED.signature,
		      created_at     = NOW()`,
		k.AccountID, k.KeyID, k.KEMPublicKey, k.Signature,
	)
	return err
}

func (s *PostgresStore) AddECOneTimePrekeys(ctx context.Context, keys []ECOneTimePrekey) error {
	batch := &pgx.Batch{}
	for _, k := range keys {
		batch.Queue(`
			INSERT INTO one_time_prekeys (account_id, key_id, ec_public_key)
			VALUES ($1, $2, $3)
			ON CONFLICT (account_id, key_id) DO NOTHING`,
			k.AccountID, k.KeyID, k.ECPublicKey,
		)
	}
	return s.db.SendBatch(ctx, batch).Close()
}

func (s *PostgresStore) AddPQOneTimePrekeys(ctx context.Context, keys []PQOneTimePrekey) error {
	batch := &pgx.Batch{}
	for _, k := range keys {
		batch.Queue(`
			INSERT INTO pq_one_time_prekeys (account_id, key_id, kem_public_key)
			VALUES ($1, $2, $3)
			ON CONFLICT (account_id, key_id) DO NOTHING`,
			k.AccountID, k.KeyID, k.KEMPublicKey,
		)
	}
	return s.db.SendBatch(ctx, batch).Close()
}

// GetPrekeyBundle atomically consumes one EC and one PQ one-time prekey.
// Uses FOR UPDATE SKIP LOCKED to prevent concurrent fetches returning the same key.
func (s *PostgresStore) GetPrekeyBundle(ctx context.Context, accountID uuid.UUID) (*PrekeyBundle, error) {
	tx, err := s.db.Begin(ctx)
	if err != nil {
		return nil, err
	}
	defer tx.Rollback(ctx) //nolint:errcheck

	bundle := &PrekeyBundle{}

	// registration ID + identity key
	err = tx.QueryRow(ctx, `
		SELECT a.registration_id, ik.public_key
		FROM accounts a
		JOIN identity_keys ik ON ik.account_id = a.id
		WHERE a.id = $1`, accountID,
	).Scan(&bundle.RegistrationID, &bundle.IdentityKey)
	if errors.Is(err, pgx.ErrNoRows) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}

	// latest EC signed prekey
	sp := &SignedPrekey{AccountID: accountID}
	err = tx.QueryRow(ctx, `
		SELECT key_id, ec_public_key, ec_signature FROM signed_prekeys
		WHERE account_id = $1 ORDER BY key_id DESC LIMIT 1`, accountID,
	).Scan(&sp.KeyID, &sp.ECPublicKey, &sp.ECSignature)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	if err == nil {
		bundle.ECSignedPrekey = sp
	}

	// consume one EC one-time prekey
	ec := &ECOneTimePrekey{}
	err = tx.QueryRow(ctx, `
		UPDATE one_time_prekeys SET consumed = TRUE
		WHERE id = (
			SELECT id FROM one_time_prekeys
			WHERE account_id = $1 AND consumed = FALSE
			ORDER BY key_id ASC LIMIT 1
			FOR UPDATE SKIP LOCKED
		)
		RETURNING id, key_id, ec_public_key`, accountID,
	).Scan(&ec.ID, &ec.KeyID, &ec.ECPublicKey)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	if err == nil {
		bundle.ECOneTimePrekey = ec
	}

	// consume one PQ one-time prekey
	pq := &PQOneTimePrekey{}
	err = tx.QueryRow(ctx, `
		UPDATE pq_one_time_prekeys SET consumed = TRUE
		WHERE id = (
			SELECT id FROM pq_one_time_prekeys
			WHERE account_id = $1 AND consumed = FALSE
			ORDER BY key_id ASC LIMIT 1
			FOR UPDATE SKIP LOCKED
		)
		RETURNING id, key_id, kem_public_key`, accountID,
	).Scan(&pq.ID, &pq.KeyID, &pq.KEMPublicKey)
	if err != nil && !errors.Is(err, pgx.ErrNoRows) {
		return nil, err
	}
	if err == nil {
		bundle.PQPrekey = pq
	} else {
		// Graceful fallback: no one-time PQ prekey left — hand out the PQ signed
		// prekey so every session still gets a post-quantum component.
		fallback := &PQOneTimePrekey{}
		err = tx.QueryRow(ctx, `
			SELECT key_id, kem_public_key FROM pq_signed_prekeys
			WHERE account_id = $1 ORDER BY key_id DESC LIMIT 1`, accountID,
		).Scan(&fallback.KeyID, &fallback.KEMPublicKey)
		if err != nil && !errors.Is(err, pgx.ErrNoRows) {
			return nil, err
		}
		if err == nil {
			bundle.PQPrekey = fallback
		}
	}

	return bundle, tx.Commit(ctx)
}

func (s *PostgresStore) CountOneTimePrekeys(ctx context.Context, accountID uuid.UUID) (ec int, pq int, err error) {
	err = s.db.QueryRow(ctx, `
		SELECT
			COUNT(*) FILTER (WHERE consumed = FALSE)
		FROM one_time_prekeys WHERE account_id = $1`, accountID,
	).Scan(&ec)
	if err != nil {
		return
	}
	err = s.db.QueryRow(ctx, `
		SELECT COUNT(*) FILTER (WHERE consumed = FALSE)
		FROM pq_one_time_prekeys WHERE account_id = $1`, accountID,
	).Scan(&pq)
	return
}

// ─── MessageStore ─────────────────────────────────────────────────────────────

func (s *PostgresStore) EnqueueMessage(ctx context.Context, msg *Message) (*Message, error) {
	out := &Message{}
	err := s.db.QueryRow(ctx, `
		INSERT INTO messages (recipient_id, sender_id, envelope, msg_type)
		VALUES ($1, $2, $3, $4)
		RETURNING id, recipient_id, sender_id, envelope, msg_type, delivered, created_at`,
		msg.RecipientID, msg.SenderID, msg.Envelope, msg.MsgType,
	).Scan(&out.ID, &out.RecipientID, &out.SenderID, &out.Envelope, &out.MsgType, &out.Delivered, &out.CreatedAt)
	if err != nil {
		return nil, fmt.Errorf("enqueue message: %w", err)
	}
	return out, nil
}

// GetPendingMessages atomically returns up to `limit` undelivered messages for
// the recipient (oldest first) and marks exactly those messages delivered in the
// same statement, so a subsequent pull never returns them again. FOR UPDATE SKIP
// LOCKED keeps concurrent pulls (e.g. two devices) from racing on the same rows.
func (s *PostgresStore) GetPendingMessages(ctx context.Context, recipientID uuid.UUID, limit int) ([]*Message, error) {
	rows, err := s.db.Query(ctx, `
		WITH pending AS (
			SELECT id FROM messages
			WHERE recipient_id = $1 AND delivered = FALSE
			ORDER BY created_at ASC
			LIMIT $2
			FOR UPDATE SKIP LOCKED
		), delivered AS (
			UPDATE messages m SET delivered = TRUE
			FROM pending
			WHERE m.id = pending.id
			RETURNING m.id, m.recipient_id, m.sender_id, m.envelope, m.msg_type, m.delivered, m.created_at
		)
		SELECT id, recipient_id, sender_id, envelope, msg_type, delivered, created_at
		FROM delivered
		ORDER BY created_at ASC`,
		recipientID, limit,
	)
	if err != nil {
		return nil, err
	}
	defer rows.Close()

	var msgs []*Message
	for rows.Next() {
		m := &Message{}
		if err := rows.Scan(&m.ID, &m.RecipientID, &m.SenderID, &m.Envelope, &m.MsgType, &m.Delivered, &m.CreatedAt); err != nil {
			return nil, err
		}
		msgs = append(msgs, m)
	}
	return msgs, rows.Err()
}

func (s *PostgresStore) MarkDelivered(ctx context.Context, messageID uuid.UUID) error {
	_, err := s.db.Exec(ctx, `UPDATE messages SET delivered = TRUE WHERE id = $1`, messageID)
	return err
}

func (s *PostgresStore) EnqueueReceipt(ctx context.Context, recipientID uuid.UUID, senderID *uuid.UUID, envelope []byte) error {
	_, err := s.db.Exec(ctx, `
		INSERT INTO messages (recipient_id, sender_id, envelope, msg_type)
		VALUES ($1, $2, $3, 100)`, // msg_type 100 = receipt
		recipientID, senderID, envelope,
	)
	return err
}
