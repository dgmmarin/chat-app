package api_test

import (
	"bytes"
	"net/http"
	"net/http/httptest"
	"testing"

	"go.uber.org/zap"

	"github.com/diverse-chat/api/internal/api"
)

// stubHandler builds a server with no services wired (all 501/401 responses).
func stubHandler() http.Handler {
	srv := api.NewServer(api.Options{Log: zap.NewNop()})
	return api.NewRouter(srv, func(h http.Handler) http.Handler { return h })
}

// FuzzEnvelopeEndpoint sends random bytes to the message send endpoint.
// The goal is to ensure no panic occurs for any input.
// Run the seed corpus with: go test ./internal/api/
// Run full fuzzing with:    go test -fuzz=FuzzEnvelopeEndpoint ./internal/api/
func FuzzEnvelopeEndpoint(f *testing.F) {
	f.Add([]byte(`{"ciphertext":"aGVsbG8="}`))
	f.Add([]byte(`{}`))
	f.Add([]byte(`null`))
	f.Add([]byte(`[]`))
	f.Add([]byte(`{"ciphertext":null}`))
	f.Add([]byte(`{"ciphertext":""}`))
	f.Add(make([]byte, 1024))

	h := stubHandler()
	f.Fuzz(func(t *testing.T, data []byte) {
		req := httptest.NewRequest(http.MethodPost,
			"/v1/messages/00000000-0000-0000-0000-000000000000",
			bytes.NewReader(data))
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code == http.StatusInternalServerError {
			t.Errorf("envelope endpoint panicked or errored 500 for input len=%d", len(data))
		}
	})
}

// FuzzRegisterEndpoint fuzzes the registration endpoint.
func FuzzRegisterEndpoint(f *testing.F) {
	f.Add([]byte(`{"identifier":"+15551234567","transport":"sms"}`))
	f.Add([]byte(`{}`))
	f.Add([]byte(`null`))
	f.Add([]byte(`{"identifier":"","transport":""}`))
	f.Add(make([]byte, 512))

	h := stubHandler()
	f.Fuzz(func(t *testing.T, data []byte) {
		req := httptest.NewRequest(http.MethodPost, "/v1/accounts/register", bytes.NewReader(data))
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code == http.StatusInternalServerError {
			t.Errorf("register endpoint returned 500 for input len=%d", len(data))
		}
	})
}

// FuzzKeyUploadEndpoint fuzzes the key upload endpoint.
func FuzzKeyUploadEndpoint(f *testing.F) {
	f.Add([]byte(`{"identityKey":"AAEC","ecSignedPrekey":{"keyId":1,"publicKey":"AAEC","signature":"AAEC"},"pqSignedPrekey":{"keyId":1,"kemPublicKey":"AAEC","signature":"AAEC"}}`))
	f.Add([]byte(`{}`))
	f.Add([]byte(`null`))
	f.Add(make([]byte, 2048))

	h := stubHandler()
	f.Fuzz(func(t *testing.T, data []byte) {
		req := httptest.NewRequest(http.MethodPut, "/v1/keys", bytes.NewReader(data))
		req.Header.Set("Content-Type", "application/json")
		// No auth header — expect 401 or 400, never 500
		rec := httptest.NewRecorder()
		h.ServeHTTP(rec, req)
		if rec.Code == http.StatusInternalServerError {
			t.Errorf("key upload endpoint returned 500 for input len=%d", len(data))
		}
	})
}
