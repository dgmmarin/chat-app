// Package push sends contentless wake-up notifications to offline devices.
// The server MUST NOT include any message content in notifications —
// the client wakes up and pulls via GET /v1/messages.
package push

import (
	"context"

	"github.com/google/uuid"
)

// Notifier delivers a contentless push notification to wake a device.
type Notifier interface {
	Notify(ctx context.Context, accountID uuid.UUID) error
}

// Noop discards all notifications. Use in development and tests.
type Noop struct{}

func (Noop) Notify(_ context.Context, _ uuid.UUID) error { return nil }
