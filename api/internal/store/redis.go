package store

import (
	"context"
	"fmt"
	"time"

	"github.com/google/uuid"
	"github.com/redis/go-redis/v9"
)

// RedisStore handles presence tracking and pub/sub for real-time delivery.
type RedisStore struct {
	client *redis.Client
}

func NewRedisStore(client *redis.Client) *RedisStore {
	return &RedisStore{client: client}
}

const presenceTTL = 5 * time.Minute

func presenceKey(accountID uuid.UUID) string {
	return fmt.Sprintf("presence:%s", accountID)
}

// SetOnline marks an account as online with a rolling TTL.
func (s *RedisStore) SetOnline(ctx context.Context, accountID uuid.UUID) error {
	return s.client.Set(ctx, presenceKey(accountID), "1", presenceTTL).Err()
}

// SetOffline removes the presence record for an account.
func (s *RedisStore) SetOffline(ctx context.Context, accountID uuid.UUID) error {
	return s.client.Del(ctx, presenceKey(accountID)).Err()
}

// IsOnline returns true if the account has an active presence record.
func (s *RedisStore) IsOnline(ctx context.Context, accountID uuid.UUID) (bool, error) {
	n, err := s.client.Exists(ctx, presenceKey(accountID)).Result()
	return n > 0, err
}

// PublishEnvelope publishes an envelope to a per-account delivery channel.
// WebSocket workers subscribe to these channels to push messages to connected clients.
func (s *RedisStore) PublishEnvelope(ctx context.Context, recipientID uuid.UUID, payload []byte) error {
	channel := fmt.Sprintf("delivery:%s", recipientID)
	return s.client.Publish(ctx, channel, payload).Err()
}

// SubscribeDelivery returns a pubsub subscription for a recipient's delivery channel.
func (s *RedisStore) SubscribeDelivery(ctx context.Context, accountID uuid.UUID) *redis.PubSub {
	channel := fmt.Sprintf("delivery:%s", accountID)
	return s.client.Subscribe(ctx, channel)
}

// RefreshPresence extends the presence TTL (call periodically for connected clients).
func (s *RedisStore) RefreshPresence(ctx context.Context, accountID uuid.UUID) error {
	return s.client.Expire(ctx, presenceKey(accountID), presenceTTL).Err()
}

// DeleteExpiredVerifications is a best-effort cleanup (Postgres TTL handled by expires_at).
// In production consider a cron job; this is provided for completeness.
func (s *RedisStore) Ping(ctx context.Context) error {
	return s.client.Ping(ctx).Err()
}

// RateLimit checks and increments a sliding-window counter. Returns (allowed, err).
func (s *RedisStore) RateLimit(ctx context.Context, key string, limit int, window time.Duration) (bool, error) {
	pipe := s.client.Pipeline()
	now := time.Now()
	windowStart := now.Add(-window).UnixMilli()

	// Remove old entries outside the window
	pipe.ZRemRangeByScore(ctx, key, "-inf", fmt.Sprintf("%d", windowStart))
	// Count remaining
	countCmd := pipe.ZCard(ctx, key)
	// Add current request
	pipe.ZAdd(ctx, key, redis.Z{Score: float64(now.UnixMilli()), Member: now.UnixNano()})
	// Set key expiry
	pipe.Expire(ctx, key, window)

	if _, err := pipe.Exec(ctx); err != nil {
		return false, err
	}
	return countCmd.Val() < int64(limit), nil
}
