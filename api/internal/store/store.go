package store

import (
	"context"
	"errors"
	"time"

	"github.com/google/uuid"
)

var ErrNotFound = errors.New("not found")

// Domain models

type Account struct {
	ID             uuid.UUID
	IdentifierHash string
	RegistrationID int
	CreatedAt      time.Time
	LastSeen       *time.Time
}

type SignedPrekey struct {
	AccountID   uuid.UUID
	KeyID       int
	ECPublicKey []byte
	ECSignature []byte
}

type PQSignedPrekey struct {
	AccountID    uuid.UUID
	KeyID        int
	KEMPublicKey []byte
	Signature    []byte
}

type ECOneTimePrekey struct {
	ID          int64
	AccountID   uuid.UUID
	KeyID       int
	ECPublicKey []byte
}

type PQOneTimePrekey struct {
	ID           int64
	AccountID    uuid.UUID
	KeyID        int
	KEMPublicKey []byte
}

type PrekeyBundle struct {
	RegistrationID  int
	IdentityKey     []byte
	ECSignedPrekey  *SignedPrekey
	ECOneTimePrekey *ECOneTimePrekey // nil when exhausted
	PQPrekey        *PQOneTimePrekey // nil when exhausted
}

type Message struct {
	ID          uuid.UUID
	RecipientID uuid.UUID
	SenderID    *uuid.UUID
	Envelope    []byte
	MsgType     int
	Delivered   bool
	CreatedAt   time.Time
}

type PendingVerification struct {
	IdentifierHash string
	Code           string
	Transport      string
	ExpiresAt      time.Time
}

type Device struct {
	ID          int
	AccountID   uuid.UUID
	Name        string
	IdentityKey []byte
	CreatedAt   time.Time
	LastSeen    *time.Time
}

// Store interfaces

type AccountStore interface {
	CreatePendingVerification(ctx context.Context, v *PendingVerification) error
	GetPendingVerification(ctx context.Context, identifierHash string) (*PendingVerification, error)
	DeletePendingVerification(ctx context.Context, identifierHash string) error
	CreateAccount(ctx context.Context, identifierHash string, registrationID int) (*Account, error)
	GetAccountByID(ctx context.Context, id uuid.UUID) (*Account, error)
	GetAccountByIdentifierHash(ctx context.Context, hash string) (*Account, error)
	BatchGetByIdentifierHashes(ctx context.Context, hashes []string) (map[string]*Account, error)
	DeleteAccount(ctx context.Context, id uuid.UUID) error
	UpdateLastSeen(ctx context.Context, id uuid.UUID, at time.Time) error
	CreateRefreshToken(ctx context.Context, accountID uuid.UUID, tokenHash string, expiresAt time.Time) error
	GetRefreshToken(ctx context.Context, tokenHash string) (accountID uuid.UUID, expiresAt time.Time, err error)
	DeleteRefreshToken(ctx context.Context, tokenHash string) error
}

type KeyStore interface {
	UpsertIdentityKey(ctx context.Context, accountID uuid.UUID, publicKey []byte) error
	UpsertSignedPrekey(ctx context.Context, k *SignedPrekey) error
	UpsertPQSignedPrekey(ctx context.Context, k *PQSignedPrekey) error
	AddECOneTimePrekeys(ctx context.Context, keys []ECOneTimePrekey) error
	AddPQOneTimePrekeys(ctx context.Context, keys []PQOneTimePrekey) error
	GetPrekeyBundle(ctx context.Context, accountID uuid.UUID) (*PrekeyBundle, error)
	CountOneTimePrekeys(ctx context.Context, accountID uuid.UUID) (ec int, pq int, err error)
}

type MessageStore interface {
	EnqueueMessage(ctx context.Context, msg *Message) (*Message, error)
	GetPendingMessages(ctx context.Context, recipientID uuid.UUID, limit int) ([]*Message, error)
	MarkDelivered(ctx context.Context, messageID uuid.UUID) error
	EnqueueReceipt(ctx context.Context, recipientID uuid.UUID, senderID *uuid.UUID, envelope []byte) error
}

type DeviceStore interface {
	CreateDevice(ctx context.Context, accountID uuid.UUID, name string, identityKey []byte) (*Device, error)
	GetDevices(ctx context.Context, accountID uuid.UUID) ([]*Device, error)
	DeleteDevice(ctx context.Context, accountID uuid.UUID, deviceID int) error
	UpdateDeviceLastSeen(ctx context.Context, deviceID int, at time.Time) error
}
