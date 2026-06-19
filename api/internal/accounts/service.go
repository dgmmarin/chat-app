package accounts

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"math/rand"
	"time"

	"github.com/google/uuid"

	"github.com/diverse-chat/api/internal/auth"
	"github.com/diverse-chat/api/internal/platform"
	"github.com/diverse-chat/api/internal/store"
)

var (
	ErrInvalidCode  = errors.New("invalid or expired verification code")
	ErrNotFound     = errors.New("account not found")
)

// LookupResult is returned by discovery endpoints.
type LookupResult struct {
	AccountID string `json:"accountId"`
}

// Service handles registration, verification, and account lifecycle.
type Service interface {
	Register(ctx context.Context, identifier, transport string) error
	Verify(ctx context.Context, identifier, code string, registrationID int) (*auth.TokenPair, error)
	Delete(ctx context.Context, accountID uuid.UUID) error
	Refresh(ctx context.Context, refreshToken string) (*auth.TokenPair, error)
	GetByID(ctx context.Context, id uuid.UUID) (*store.Account, error)
	LookupByHash(ctx context.Context, hash string) (*LookupResult, error)
	BatchLookup(ctx context.Context, hashes []string) (map[string]*LookupResult, error)
}

type service struct {
	accounts  store.AccountStore
	jwtSecret []byte
	clock     platform.Clock
}

func New(accounts store.AccountStore, jwtSecret []byte, clock platform.Clock) Service {
	return &service{
		accounts:  accounts,
		jwtSecret: jwtSecret,
		clock:     clock,
	}
}

func (s *service) Register(ctx context.Context, identifier, transport string) error {
	hash := hashIdentifier(identifier)
	code := generateCode()
	v := &store.PendingVerification{
		IdentifierHash: hash,
		Code:           code,
		Transport:      transport,
		ExpiresAt:      s.clock.Now().Add(10 * time.Minute),
	}
	if err := s.accounts.CreatePendingVerification(ctx, v); err != nil {
		return fmt.Errorf("store pending verification: %w", err)
	}
	// In production: dispatch code via transport (SMS/email). For now, log it.
	// Never log in production — this is here only for local development.
	_ = code
	return nil
}

func (s *service) Verify(ctx context.Context, identifier, code string, registrationID int) (*auth.TokenPair, error) {
	hash := hashIdentifier(identifier)

	v, err := s.accounts.GetPendingVerification(ctx, hash)
	if errors.Is(err, store.ErrNotFound) {
		return nil, ErrInvalidCode
	}
	if err != nil {
		return nil, err
	}
	if v.Code != code || s.clock.Now().After(v.ExpiresAt) {
		return nil, ErrInvalidCode
	}

	account, err := s.accounts.CreateAccount(ctx, hash, registrationID)
	if err != nil {
		return nil, fmt.Errorf("create account: %w", err)
	}
	_ = s.accounts.DeletePendingVerification(ctx, hash) // best-effort cleanup

	pair, err := auth.IssueTokens(account.ID, s.jwtSecret, s.clock)
	if err != nil {
		return nil, err
	}

	tokenHash := auth.HashRefreshToken(pair.RefreshToken)
	expiresAt := s.clock.Now().Add(auth.RefreshTokenTTL())
	if err := s.accounts.CreateRefreshToken(ctx, account.ID, tokenHash, expiresAt); err != nil {
		return nil, fmt.Errorf("store refresh token: %w", err)
	}
	return pair, nil
}

func (s *service) Delete(ctx context.Context, accountID uuid.UUID) error {
	if err := s.accounts.DeleteAccount(ctx, accountID); err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return ErrNotFound
		}
		return err
	}
	return nil
}

func (s *service) Refresh(ctx context.Context, rawToken string) (*auth.TokenPair, error) {
	tokenHash := auth.HashRefreshToken(rawToken)

	accountID, expiresAt, err := s.accounts.GetRefreshToken(ctx, tokenHash)
	if errors.Is(err, store.ErrNotFound) {
		return nil, ErrInvalidCode
	}
	if err != nil {
		return nil, err
	}
	if s.clock.Now().After(expiresAt) {
		_ = s.accounts.DeleteRefreshToken(ctx, tokenHash)
		return nil, ErrInvalidCode
	}

	// Rotate: delete old, issue new
	_ = s.accounts.DeleteRefreshToken(ctx, tokenHash)

	pair, err := auth.IssueTokens(accountID, s.jwtSecret, s.clock)
	if err != nil {
		return nil, err
	}
	newHash := auth.HashRefreshToken(pair.RefreshToken)
	newExpiry := s.clock.Now().Add(auth.RefreshTokenTTL())
	if err := s.accounts.CreateRefreshToken(ctx, accountID, newHash, newExpiry); err != nil {
		return nil, fmt.Errorf("store rotated refresh token: %w", err)
	}
	return pair, nil
}

func (s *service) GetByID(ctx context.Context, id uuid.UUID) (*store.Account, error) {
	return s.accounts.GetAccountByID(ctx, id)
}

func (s *service) LookupByHash(ctx context.Context, hash string) (*LookupResult, error) {
	a, err := s.accounts.GetAccountByIdentifierHash(ctx, hash)
	if errors.Is(err, store.ErrNotFound) {
		return nil, ErrNotFound
	}
	if err != nil {
		return nil, err
	}
	return &LookupResult{AccountID: a.ID.String()}, nil
}

func (s *service) BatchLookup(ctx context.Context, hashes []string) (map[string]*LookupResult, error) {
	if len(hashes) > 500 {
		hashes = hashes[:500] // cap batch size
	}
	accounts, err := s.accounts.BatchGetByIdentifierHashes(ctx, hashes)
	if err != nil {
		return nil, err
	}
	results := make(map[string]*LookupResult, len(accounts))
	for hash, a := range accounts {
		results[hash] = &LookupResult{AccountID: a.ID.String()}
	}
	return results, nil
}

func hashIdentifier(identifier string) string {
	h := sha256.Sum256([]byte(identifier))
	return hex.EncodeToString(h[:])
}

func generateCode() string {
	return fmt.Sprintf("%06d", rand.Intn(1_000_000)) //nolint:gosec
}
