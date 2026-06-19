package test

import (
	"net/http"
	"net/http/httptest"
	"testing"

	"github.com/stretchr/testify/assert"
	"go.uber.org/zap"

	"github.com/diverse-chat/api/internal/api"
)

// TestOpenAPIDrift_AllRoutesAreRegistered asserts that every path defined in
// openapi.yaml is actually registered in the chi router. A 404 response means
// the route is missing; 401/501/etc. are all acceptable (route exists).
//
// This runs without a database — stub server only, no services wired.
func TestOpenAPIDrift_AllRoutesAreRegistered(t *testing.T) {
	srv := api.NewServer(api.Options{Log: zap.NewNop()})
	handler := api.NewRouter(srv, func(h http.Handler) http.Handler { return h })

	routes := []struct {
		method string
		path   string
	}{
		// Accounts + auth (public)
		{"POST", "/v1/accounts/register"},
		{"POST", "/v1/accounts/verify"},
		{"POST", "/v1/auth/refresh"},
		// Accounts (authenticated)
		{"DELETE", "/v1/accounts"},
		// Keys
		{"PUT", "/v1/keys"},
		{"GET", "/v1/keys/count"},
		{"GET", "/v1/keys/00000000-0000-0000-0000-000000000001"},
		// Messages
		{"POST", "/v1/messages/00000000-0000-0000-0000-000000000001"},
		{"GET", "/v1/messages"},
		{"POST", "/v1/receipts"},
		// Devices
		{"GET", "/v1/devices"},
		{"POST", "/v1/devices"},
		{"DELETE", "/v1/devices/1"},
		// WebSocket
		{"GET", "/v1/ws"},
		// Health (not in openapi.yaml but required for ops)
		{"GET", "/healthz"},
	}

	for _, route := range routes {
		t.Run(route.method+" "+route.path, func(t *testing.T) {
			req := httptest.NewRequest(route.method, route.path, nil)
			rec := httptest.NewRecorder()
			handler.ServeHTTP(rec, req)
			assert.NotEqual(t, http.StatusNotFound, rec.Code,
				"route %s %s must be registered (got 404 — add it to the router)", route.method, route.path)
			assert.NotEqual(t, http.StatusMethodNotAllowed, rec.Code,
				"route %s %s has wrong method registered", route.method, route.path)
		})
	}
}
