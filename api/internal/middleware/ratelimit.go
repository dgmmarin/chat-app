// Package middleware provides chi-compatible HTTP middleware.
package middleware

import (
	"context"
	"fmt"
	"net/http"
	"time"

	"go.uber.org/zap"
)

// Limiter is the interface satisfied by store.RedisStore.
type Limiter interface {
	RateLimit(ctx context.Context, key string, limit int, window time.Duration) (allowed bool, err error)
}

// RateLimit returns a middleware that enforces a sliding-window rate limit.
// key is a function from the request to a bucket identifier (e.g. client IP or account ID).
// If the limiter is nil, the middleware is a no-op (useful when Redis is unavailable).
func RateLimit(limiter Limiter, keyFn func(r *http.Request) string, limit int, window time.Duration, log *zap.Logger) func(http.Handler) http.Handler {
	return func(next http.Handler) http.Handler {
		return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			if limiter == nil {
				next.ServeHTTP(w, r)
				return
			}
			key := fmt.Sprintf("rl:%s", keyFn(r))
			allowed, err := limiter.RateLimit(r.Context(), key, limit, window)
			if err != nil {
				log.Warn("rate limit check failed, allowing request", zap.Error(err))
				next.ServeHTTP(w, r)
				return
			}
			if !allowed {
				w.Header().Set("Content-Type", "application/json")
				w.WriteHeader(http.StatusTooManyRequests)
				w.Write([]byte(`{"code":"rate_limited","message":"too many requests"}`)) //nolint:errcheck
				return
			}
			next.ServeHTTP(w, r)
		})
	}
}

// ByIP returns the real client IP, respecting X-Real-IP set by a trusted proxy.
func ByIP(r *http.Request) string {
	if ip := r.Header.Get("X-Real-IP"); ip != "" {
		return ip
	}
	return r.RemoteAddr
}
