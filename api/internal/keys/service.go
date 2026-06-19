package keys

import (
	"context"
	"errors"
	"fmt"

	"github.com/google/uuid"

	"github.com/diverse-chat/api/internal/store"
)

var ErrMissingPQKey = errors.New("pqSignedPrekey is required")

// LowWaterMark is the one-time-prekey count at which clients should replenish.
const LowWaterMark = 10

// UploadRequest carries a validated key upload from the HTTP layer.
type UploadRequest struct {
	IdentityKey      []byte
	ECSignedPrekey   store.SignedPrekey
	PQSignedPrekey   store.PQSignedPrekey
	ECOneTimePrekeys []store.ECOneTimePrekey
	PQOneTimePrekeys []store.PQOneTimePrekey
}

// CountResponse holds remaining one-time prekey counts.
type CountResponse struct {
	ECOneTimePrekeys int
	PQOneTimePrekeys int
	LowPrekeys       bool // true when either type is below LowWaterMark
}

// Service manages prekey storage and bundle assembly.
type Service interface {
	Upload(ctx context.Context, accountID uuid.UUID, req *UploadRequest) error
	GetBundle(ctx context.Context, accountID uuid.UUID) (*store.PrekeyBundle, error)
	Count(ctx context.Context, accountID uuid.UUID) (*CountResponse, error)
}

type service struct {
	keys store.KeyStore
}

func New(keys store.KeyStore) Service {
	return &service{keys: keys}
}

func (s *service) Upload(ctx context.Context, accountID uuid.UUID, req *UploadRequest) error {
	if len(req.PQSignedPrekey.KEMPublicKey) == 0 {
		return ErrMissingPQKey
	}

	req.ECSignedPrekey.AccountID = accountID
	req.PQSignedPrekey.AccountID = accountID
	for i := range req.ECOneTimePrekeys {
		req.ECOneTimePrekeys[i].AccountID = accountID
	}
	for i := range req.PQOneTimePrekeys {
		req.PQOneTimePrekeys[i].AccountID = accountID
	}

	if err := s.keys.UpsertIdentityKey(ctx, accountID, req.IdentityKey); err != nil {
		return fmt.Errorf("identity key: %w", err)
	}
	if err := s.keys.UpsertSignedPrekey(ctx, &req.ECSignedPrekey); err != nil {
		return fmt.Errorf("ec signed prekey: %w", err)
	}
	if err := s.keys.UpsertPQSignedPrekey(ctx, &req.PQSignedPrekey); err != nil {
		return fmt.Errorf("pq signed prekey: %w", err)
	}
	if len(req.ECOneTimePrekeys) > 0 {
		if err := s.keys.AddECOneTimePrekeys(ctx, req.ECOneTimePrekeys); err != nil {
			return fmt.Errorf("ec one-time prekeys: %w", err)
		}
	}
	if len(req.PQOneTimePrekeys) > 0 {
		if err := s.keys.AddPQOneTimePrekeys(ctx, req.PQOneTimePrekeys); err != nil {
			return fmt.Errorf("pq one-time prekeys: %w", err)
		}
	}
	return nil
}

func (s *service) GetBundle(ctx context.Context, accountID uuid.UUID) (*store.PrekeyBundle, error) {
	bundle, err := s.keys.GetPrekeyBundle(ctx, accountID)
	if errors.Is(err, store.ErrNotFound) {
		return nil, err
	}
	return bundle, err
}

func (s *service) Count(ctx context.Context, accountID uuid.UUID) (*CountResponse, error) {
	ec, pq, err := s.keys.CountOneTimePrekeys(ctx, accountID)
	if err != nil {
		return nil, err
	}
	return &CountResponse{
		ECOneTimePrekeys: ec,
		PQOneTimePrekeys: pq,
		LowPrekeys:       ec < LowWaterMark || pq < LowWaterMark,
	}, nil
}
