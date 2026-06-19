// Package api contains the HTTP handler layer. Types here mirror openapi.yaml.
//
//go:generate oapi-codegen --config ../../oapi-codegen.yaml ../../openapi.yaml
package api

import (
	"time"

	"github.com/google/uuid"
)

// ─── Request bodies ──────────────────────────────────────────────────────────

type RegisterRequest struct {
	Identifier string `json:"identifier"`
	Transport  string `json:"transport"` // "sms" | "email"
}

type VerifyRequest struct {
	Identifier     string `json:"identifier"`
	Code           string `json:"code"`
	RegistrationID int    `json:"registrationId"`
}

type RefreshRequest struct {
	RefreshToken string `json:"refreshToken"`
}

type EcPrekey struct {
	KeyID     int    `json:"keyId"`
	PublicKey []byte `json:"publicKey"`
}

type EcSignedPrekey struct {
	KeyID     int    `json:"keyId"`
	PublicKey []byte `json:"publicKey"`
	Signature []byte `json:"signature"`
}

type PqPrekey struct {
	KeyID        int    `json:"keyId"`
	KEMPublicKey []byte `json:"kemPublicKey"`
}

type PqSignedPrekey struct {
	KeyID        int    `json:"keyId"`
	KEMPublicKey []byte `json:"kemPublicKey"`
	Signature    []byte `json:"signature"`
}

type KeyUploadRequest struct {
	IdentityKey      []byte         `json:"identityKey"`
	ECSignedPrekey   EcSignedPrekey `json:"ecSignedPrekey"`
	PQSignedPrekey   PqSignedPrekey `json:"pqSignedPrekey"`
	ECOneTimePrekeys []EcPrekey     `json:"ecOneTimePrekeys,omitempty"`
	PQOneTimePrekeys []PqPrekey     `json:"pqOneTimePrekeys,omitempty"`
}

type EnvelopeRequest struct {
	Ciphertext []byte `json:"ciphertext"`
	Type       int    `json:"type,omitempty"`
}

type ReceiptRequest struct {
	RecipientID uuid.UUID `json:"recipientId"`
	Envelope    []byte    `json:"envelope"`
}

type DeviceLinkRequest struct {
	Name        string `json:"name"`
	IdentityKey []byte `json:"identityKey"`
}

// ─── Response bodies ─────────────────────────────────────────────────────────

type TokenPairResponse struct {
	AccessToken  string `json:"accessToken"`
	RefreshToken string `json:"refreshToken"`
	ExpiresIn    int    `json:"expiresIn"`
}

type PrekeyBundleResponse struct {
	RegistrationID  int             `json:"registrationId"`
	IdentityKey     []byte          `json:"identityKey"`
	ECSignedPrekey  EcSignedPrekey  `json:"ecSignedPrekey"`
	ECOneTimePrekey *EcPrekey       `json:"ecOneTimePrekey,omitempty"`
	PQPrekey        *PqPrekey       `json:"pqPrekey,omitempty"`
}

type SendMessageResponse struct {
	MessageID uuid.UUID `json:"messageId"`
}

type StoredEnvelope struct {
	MessageID  uuid.UUID  `json:"messageId"`
	SenderID   *uuid.UUID `json:"senderId,omitempty"`
	Ciphertext []byte     `json:"ciphertext"`
	Type       int        `json:"type,omitempty"`
	CreatedAt  time.Time  `json:"createdAt"`
}

type MessagesResponse struct {
	Messages []StoredEnvelope `json:"messages"`
}

type KeyCountResponse struct {
	ECOneTimePrekeys int  `json:"ecOneTimePrekeys"`
	PQOneTimePrekeys int  `json:"pqOneTimePrekeys"`
	LowPrekeys       bool `json:"lowPrekeys"` // true when either type < low-water mark; replenish now
}

type Device struct {
	ID        int        `json:"id"`
	Name      string     `json:"name"`
	CreatedAt time.Time  `json:"createdAt"`
	LastSeen  *time.Time `json:"lastSeen,omitempty"`
}

// ─── Discovery ────────────────────────────────────────────────────────────────

type MeResponse struct {
	AccountID      string `json:"accountId"`
	RegistrationID int    `json:"registrationId"`
}

type LookupResponse struct {
	AccountID string `json:"accountId"`
}

type BatchLookupRequest struct {
	Hashes []string `json:"hashes"`
}

type BatchLookupResponse struct {
	// Results maps identifier_hash → accountId for registered users.
	// Hashes with no match are absent from the map.
	Results map[string]string `json:"results"`
}

type ErrorResponse struct {
	Code    string `json:"code"`
	Message string `json:"message"`
}

// ─── Query params ─────────────────────────────────────────────────────────────

type GetMessagesParams struct {
	Limit int
}
