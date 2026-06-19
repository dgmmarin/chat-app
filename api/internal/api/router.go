package api

import (
	"net/http"
	"strconv"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/go-chi/chi/v5/middleware"
	"go.uber.org/zap"

	appMiddleware "github.com/diverse-chat/api/internal/middleware"
)

// RouterOptions carries optional dependencies for request-level hardening.
type RouterOptions struct {
	// RateLimiter enables rate limiting when non-nil.
	RateLimiter appMiddleware.Limiter
	Log         *zap.Logger
}

// NewRouter wires all routes onto a chi router.
// authMiddleware is the JWT bearer validator from the auth package.
func NewRouter(srv ServerInterface, authMiddleware func(http.Handler) http.Handler, opts ...RouterOptions) http.Handler {
	var o RouterOptions
	if len(opts) > 0 {
		o = opts[0]
	}
	if o.Log == nil {
		o.Log, _ = zap.NewProduction()
	}

	r := chi.NewRouter()

	r.Use(middleware.RequestID)
	r.Use(middleware.RealIP)
	r.Use(middleware.Recoverer)
	r.Use(appMiddleware.RequestLogger(o.Log))
	// Global body size cap — prevents trivially large payloads from exhausting memory.
	// Key upload (ML-KEM prekeys ~1.2 KB × batch) needs up to ~5 MB.
	r.Use(middleware.RequestSize(5 * 1024 * 1024))

	// Health probe — no auth, no rate limit
	r.Get("/healthz", srv.GetHealthz)

	// Registration rate limit: 10 attempts per IP per minute
	regRateLimit := appMiddleware.RateLimit(
		o.RateLimiter, appMiddleware.ByIP, 10, time.Minute, o.Log,
	)

	// Public routes (no auth required)
	r.Group(func(r chi.Router) {
		r.With(regRateLimit).Post("/v1/accounts/register", srv.PostV1AccountsRegister)
		r.With(regRateLimit).Post("/v1/accounts/verify", srv.PostV1AccountsVerify)
		r.Post("/v1/auth/refresh", srv.PostV1AuthRefresh)
	})

	// Authenticated routes
	r.Group(func(r chi.Router) {
		r.Use(authMiddleware)

		r.Delete("/v1/accounts", srv.DeleteV1Accounts)
		r.Get("/v1/accounts/me", srv.GetV1AccountsMe)
		r.Get("/v1/accounts/lookup", srv.GetV1AccountsLookup)
		r.Post("/v1/accounts/lookup/batch", srv.PostV1AccountsLookupBatch)

		r.Put("/v1/keys", srv.PutV1Keys)
		r.Get("/v1/keys/count", srv.GetV1KeysCount)
		r.Get("/v1/keys/{userId}", func(w http.ResponseWriter, r *http.Request) {
			srv.GetV1KeysUserId(w, r, chi.URLParam(r, "userId"))
		})

		r.Post("/v1/messages/{recipientId}", func(w http.ResponseWriter, r *http.Request) {
			srv.PostV1MessagesRecipientId(w, r, chi.URLParam(r, "recipientId"))
		})
		r.Get("/v1/messages", func(w http.ResponseWriter, r *http.Request) {
			limit := 100
			if l := r.URL.Query().Get("limit"); l != "" {
				if v, err := strconv.Atoi(l); err == nil && v > 0 && v <= 500 {
					limit = v
				}
			}
			srv.GetV1Messages(w, r, GetMessagesParams{Limit: limit})
		})
		r.Post("/v1/receipts", srv.PostV1Receipts)

		r.Get("/v1/devices", srv.GetV1Devices)
		r.Post("/v1/devices", srv.PostV1Devices)
		r.Delete("/v1/devices/{id}", func(w http.ResponseWriter, r *http.Request) {
			id, err := strconv.Atoi(chi.URLParam(r, "id"))
			if err != nil {
				writeJSONError(w, http.StatusBadRequest, "bad_request", "invalid device ID")
				return
			}
			srv.DeleteV1DevicesId(w, r, id)
		})

		r.Get("/v1/ws", srv.GetV1Ws)
	})

	return r
}
