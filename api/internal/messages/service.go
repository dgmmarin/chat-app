package messages

import (
	"context"
	"encoding/json"
	"errors"
	"time"

	"github.com/google/uuid"

	"github.com/diverse-chat/api/internal/push"
	"github.com/diverse-chat/api/internal/store"
	"github.com/diverse-chat/api/internal/ws"
)

// SendRequest carries a single encrypted envelope to be delivered.
type SendRequest struct {
	SenderID    *uuid.UUID // nil for sealed-sender
	RecipientID uuid.UUID
	Envelope    []byte
	MsgType     int
}

// pushFrame is the JSON structure pushed over WebSocket to online clients.
// The server never reads Payload — it forwards ciphertext as-is.
type pushFrame struct {
	ID      uuid.UUID  `json:"id"`
	From    *uuid.UUID `json:"from,omitempty"`
	Payload []byte     `json:"payload"`
	Type    int        `json:"t,omitempty"`
	At      time.Time  `json:"at"`
}

func encodePush(m *store.Message) []byte {
	b, _ := json.Marshal(&pushFrame{ //nolint:errcheck
		ID:      m.ID,
		From:    m.SenderID,
		Payload: m.Envelope,
		Type:    m.MsgType,
		At:      m.CreatedAt,
	})
	return b
}

// Service handles message queueing and WebSocket fan-out.
type Service interface {
	Send(ctx context.Context, req *SendRequest) (*store.Message, error)
	GetPending(ctx context.Context, accountID uuid.UUID, limit int) ([]*store.Message, error)
	MarkDelivered(ctx context.Context, messageID uuid.UUID) error
	SubmitReceipt(ctx context.Context, senderID *uuid.UUID, recipientID uuid.UUID, envelope []byte) error
}

type service struct {
	msgs     store.MessageStore
	accs     store.AccountStore
	hub      *ws.Hub
	notifier push.Notifier
}

func New(msgs store.MessageStore, accs store.AccountStore, hub *ws.Hub, notifier push.Notifier) Service {
	if notifier == nil {
		notifier = push.Noop{}
	}
	return &service{msgs: msgs, accs: accs, hub: hub, notifier: notifier}
}

func (s *service) Send(ctx context.Context, req *SendRequest) (*store.Message, error) {
	// Verify recipient exists
	if _, err := s.accs.GetAccountByID(ctx, req.RecipientID); err != nil {
		if errors.Is(err, store.ErrNotFound) {
			return nil, store.ErrNotFound
		}
		return nil, err
	}

	msg := &store.Message{
		RecipientID: req.RecipientID,
		SenderID:    req.SenderID,
		Envelope:    req.Envelope,
		MsgType:     req.MsgType,
	}
	stored, err := s.msgs.EnqueueMessage(ctx, msg)
	if err != nil {
		return nil, err
	}

	// Attempt real-time delivery. The push frame wraps routing metadata around the
	// opaque ciphertext; the server never reads Payload itself.
	delivered := s.hub != nil && s.hub.Deliver(req.RecipientID, encodePush(stored))
	if !delivered {
		// Recipient is offline — send a contentless push notification to wake them.
		// The notifier MUST NOT include any message content.
		s.notifier.Notify(ctx, req.RecipientID) //nolint:errcheck
	}

	return stored, nil
}

func (s *service) GetPending(ctx context.Context, accountID uuid.UUID, limit int) ([]*store.Message, error) {
	if limit <= 0 || limit > 500 {
		limit = 100
	}
	return s.msgs.GetPendingMessages(ctx, accountID, limit)
}

func (s *service) MarkDelivered(ctx context.Context, messageID uuid.UUID) error {
	return s.msgs.MarkDelivered(ctx, messageID)
}

func (s *service) SubmitReceipt(ctx context.Context, senderID *uuid.UUID, recipientID uuid.UUID, envelope []byte) error {
	return s.msgs.EnqueueReceipt(ctx, recipientID, senderID, envelope)
}
