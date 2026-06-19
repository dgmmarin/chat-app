package test

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"github.com/testcontainers/testcontainers-go"
	"github.com/testcontainers/testcontainers-go/wait"
	"go.uber.org/zap"

	"github.com/diverse-chat/api/internal/accounts"
	"github.com/diverse-chat/api/internal/api"
	"github.com/diverse-chat/api/internal/auth"
	"github.com/diverse-chat/api/internal/devices"
	"github.com/diverse-chat/api/internal/keys"
	"github.com/diverse-chat/api/internal/messages"
	"github.com/diverse-chat/api/internal/platform"
	"github.com/diverse-chat/api/internal/store"
	"github.com/diverse-chat/api/internal/ws"
)

func skipIfShort(t *testing.T) {
	t.Helper()
	if testing.Short() {
		t.Skip("skipping integration test (omit -short to run)")
	}
}

// setupPostgres starts a throw-away Postgres container and returns a connection pool.
func setupPostgres(t *testing.T) (*pgxpool.Pool, string) {
	t.Helper()
	ctx := context.Background()

	pgContainer, err := testcontainers.GenericContainer(ctx, testcontainers.GenericContainerRequest{
		ContainerRequest: testcontainers.ContainerRequest{
			Image: "postgres:16-alpine",
			Env: map[string]string{
				"POSTGRES_DB":       "chatapp_test",
				"POSTGRES_USER":     "chatapp",
				"POSTGRES_PASSWORD": "chatapp",
			},
			ExposedPorts: []string{"5432/tcp"},
			WaitingFor: wait.ForLog("database system is ready to accept connections").
				WithOccurrence(2).
				WithStartupTimeout(60 * time.Second),
		},
		Started: true,
	})
	require.NoError(t, err)
	t.Cleanup(func() { pgContainer.Terminate(ctx) }) //nolint:errcheck

	host, err := pgContainer.Host(ctx)
	require.NoError(t, err)
	port, err := pgContainer.MappedPort(ctx, "5432")
	require.NoError(t, err)
	dsn := fmt.Sprintf("postgres://chatapp:chatapp@%s:%s/chatapp_test?sslmode=disable", host, port.Port())

	require.NoError(t, store.RunMigrations(dsn))

	pool, err := pgxpool.New(ctx, dsn)
	require.NoError(t, err)
	t.Cleanup(pool.Close)

	require.NoError(t, pool.Ping(ctx))
	return pool, dsn
}

// buildTestServer wires up a complete test HTTP server against real Postgres.
func buildTestServer(t *testing.T, pool *pgxpool.Pool) http.Handler {
	t.Helper()
	return buildTestServerOpts(t, pool, zap.NewNop())
}

// buildTestServerOpts is the underlying builder that accepts a custom logger.
func buildTestServerOpts(t *testing.T, pool *pgxpool.Pool, log *zap.Logger) http.Handler {
	t.Helper()
	const jwtSecret = "test-secret-at-least-32-bytes-long!!"

	pgStore := store.NewPostgresStore(pool)
	hub := ws.NewHub()
	go hub.Run()

	clock := platform.RealClock{}
	accountsSvc := accounts.New(pgStore, []byte(jwtSecret), clock)
	keysSvc := keys.New(pgStore)
	devsSvc := devices.New(pgStore)
	messagesSvc := messages.New(pgStore, pgStore, hub, nil)

	srv := api.NewServer(api.Options{
		Log:      log,
		Accounts: accountsSvc,
		Keys:     keysSvc,
		Messages: messagesSvc,
		Devices:  devsSvc,
		Hub:      hub,
		HealthFn: pool.Ping,
	})
	return api.NewRouter(srv, auth.Middleware([]byte(jwtSecret)))
}

// ─── Tests ────────────────────────────────────────────────────────────────────

func TestIntegration_MigrationsAndConnection(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)

	// Smoke: accounts table is present and empty
	var count int
	err := pool.QueryRow(context.Background(), `SELECT COUNT(*) FROM accounts`).Scan(&count)
	require.NoError(t, err)
	assert.Equal(t, 0, count)
}

func TestIntegration_RegisterAndVerify(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)

	// Step 1: register
	body, _ := json.Marshal(map[string]string{
		"identifier": "+15551234567",
		"transport":  "sms",
	})
	req := httptest.NewRequest(http.MethodPost, "/v1/accounts/register", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusAccepted, rec.Code)

	// Step 2: fetch the pending verification code from DB (dev only — no SMS in test)
	var code string
	err := pool.QueryRow(context.Background(),
		`SELECT code FROM pending_verifications LIMIT 1`,
	).Scan(&code)
	require.NoError(t, err)
	require.NotEmpty(t, code)

	// Step 3: verify
	body, _ = json.Marshal(map[string]any{
		"identifier":     "+15551234567",
		"code":           code,
		"registrationId": 12345,
	})
	req = httptest.NewRequest(http.MethodPost, "/v1/accounts/verify", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusOK, rec.Code)

	var tokenResp map[string]any
	require.NoError(t, json.NewDecoder(rec.Body).Decode(&tokenResp))
	assert.NotEmpty(t, tokenResp["accessToken"])
	assert.NotEmpty(t, tokenResp["refreshToken"])

	// Account row exists
	var acctCount int
	pool.QueryRow(context.Background(), `SELECT COUNT(*) FROM accounts`).Scan(&acctCount) //nolint:errcheck
	assert.Equal(t, 1, acctCount)
}

func TestIntegration_AuthMiddlewareRejectsNoToken(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)

	req := httptest.NewRequest(http.MethodGet, "/v1/keys/count", nil)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusUnauthorized, rec.Code)
}

func TestIntegration_SendMessageToNonexistentRecipient(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)

	// Register + verify sender to get a real JWT
	accessToken := registerAndVerify(t, handler, pool, "+15550000001")

	body, _ := json.Marshal(map[string]any{
		"ciphertext": []byte("fake-ciphertext"),
	})
	req := httptest.NewRequest(http.MethodPost,
		"/v1/messages/00000000-0000-0000-0000-000000000000",
		bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+accessToken)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusNotFound, rec.Code)
}

func TestIntegration_Devices_LinkListUnlink(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)
	token := registerAndVerify(t, handler, pool, "+15580000001")

	// Link a device
	body, _ := json.Marshal(map[string]any{
		"name":        "iPhone 15",
		"identityKey": []byte{0x01, 0x02, 0x03},
	})
	req := httptest.NewRequest(http.MethodPost, "/v1/devices", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusCreated, rec.Code, rec.Body.String())

	var created map[string]any
	require.NoError(t, json.NewDecoder(rec.Body).Decode(&created))
	deviceID := int(created["id"].(float64))
	assert.Equal(t, "iPhone 15", created["name"])

	// List devices
	req = httptest.NewRequest(http.MethodGet, "/v1/devices", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusOK, rec.Code)
	var listed []any
	require.NoError(t, json.NewDecoder(rec.Body).Decode(&listed))
	assert.Len(t, listed, 1)

	// Unlink device
	req = httptest.NewRequest(http.MethodDelete, fmt.Sprintf("/v1/devices/%d", deviceID), nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusNoContent, rec.Code)

	// List should be empty
	req = httptest.NewRequest(http.MethodGet, "/v1/devices", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusOK, rec.Code)
	var listed2 []any
	require.NoError(t, json.NewDecoder(rec.Body).Decode(&listed2))
	assert.Len(t, listed2, 0)
}

func TestIntegration_SignedPrekeyRotation(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)
	token := registerAndVerify(t, handler, pool, "+15581000001")

	pgStore := store.NewPostgresStore(pool)

	// Upload initial keys with signed prekey key_id=1
	uploadKeys := func(keyID int, pubKey []byte) {
		body, _ := json.Marshal(map[string]any{
			"identityKey": []byte{0x01, 0x02},
			"ecSignedPrekey": map[string]any{
				"keyId": keyID, "publicKey": pubKey, "signature": []byte{0xAA},
			},
			"pqSignedPrekey": map[string]any{
				"keyId": keyID, "kemPublicKey": make([]byte, 32), "signature": []byte{0xBB},
			},
		})
		req := httptest.NewRequest(http.MethodPut, "/v1/keys", bytes.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		req.Header.Set("Authorization", "Bearer "+token)
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())
	}

	uploadKeys(1, []byte{0x11, 0x22, 0x33})
	sp1, err := pgStore.GetLatestSignedPrekey(context.Background(), accountIDFromToken(t, token))
	require.NoError(t, err)
	assert.Equal(t, 1, sp1.KeyID)
	assert.Equal(t, []byte{0x11, 0x22, 0x33}, sp1.ECPublicKey)

	// Rotate to key_id=2
	uploadKeys(2, []byte{0x44, 0x55, 0x66})
	sp2, err := pgStore.GetLatestSignedPrekey(context.Background(), accountIDFromToken(t, token))
	require.NoError(t, err)
	assert.Equal(t, 2, sp2.KeyID, "bundle fetch should use new signed prekey after rotation")
	assert.Equal(t, []byte{0x44, 0x55, 0x66}, sp2.ECPublicKey)
}

func TestIntegration_HealthEndpoint(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)

	req := httptest.NewRequest(http.MethodGet, "/healthz", nil)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	assert.Equal(t, http.StatusOK, rec.Code)

	var resp map[string]string
	require.NoError(t, json.NewDecoder(rec.Body).Decode(&resp))
	assert.Equal(t, "ok", resp["status"])
}

func TestIntegration_LowWaterMarkFlag(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)
	token := registerAndVerify(t, handler, pool, "+15582000001")

	// Upload keys with 0 one-time prekeys — should trigger lowPrekeys=true
	body, _ := json.Marshal(map[string]any{
		"identityKey": []byte{0x01},
		"ecSignedPrekey": map[string]any{
			"keyId": 1, "publicKey": []byte{0x02}, "signature": []byte{0x03},
		},
		"pqSignedPrekey": map[string]any{
			"keyId": 1, "kemPublicKey": make([]byte, 32), "signature": []byte{0x04},
		},
	})
	req := httptest.NewRequest(http.MethodPut, "/v1/keys", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusNoContent, rec.Code)

	// Count should report lowPrekeys=true (0 < LowWaterMark=10)
	req = httptest.NewRequest(http.MethodGet, "/v1/keys/count", nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusOK, rec.Code)

	var countResp map[string]any
	require.NoError(t, json.NewDecoder(rec.Body).Decode(&countResp))
	assert.Equal(t, true, countResp["lowPrekeys"], "lowPrekeys should be true when no one-time prekeys exist")
}

func TestIntegration_MessageRoundTripDeliverOnce(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)

	aliceTok := registerAndVerify(t, handler, pool, "+15590000001")
	bobTok := registerAndVerify(t, handler, pool, "+15590000002")
	bobID := accountIDFromToken(t, bobTok)

	plaintext := "the-server-must-never-read-this"
	cipher := []byte("ENC{" + plaintext + "}ENC") // opaque to the server

	// Alice → Bob
	body, _ := json.Marshal(map[string]any{"ciphertext": cipher, "type": 1})
	req := httptest.NewRequest(http.MethodPost, "/v1/messages/"+bobID.String(), bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+aliceTok)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusAccepted, rec.Code, rec.Body.String())

	// Stored bytes are byte-identical to what Alice sent (server is a relay).
	var stored []byte
	require.NoError(t, pool.QueryRow(context.Background(),
		`SELECT envelope FROM messages WHERE recipient_id=$1`, bobID).Scan(&stored))
	assert.Equal(t, cipher, stored, "server must store the ciphertext verbatim")

	pull := func() []any {
		r := httptest.NewRequest(http.MethodGet, "/v1/messages", nil)
		r.Header.Set("Authorization", "Bearer "+bobTok)
		w := httptest.NewRecorder()
		handler.ServeHTTP(w, r)
		require.Equal(t, http.StatusOK, w.Code)
		var resp map[string]any
		require.NoError(t, json.NewDecoder(w.Body).Decode(&resp))
		msgs, _ := resp["messages"].([]any)
		return msgs
	}

	// First pull returns the message...
	first := pull()
	require.Len(t, first, 1, "Bob should receive exactly one queued message")
	got, _ := base64.StdEncoding.DecodeString(first[0].(map[string]any)["ciphertext"].(string))
	assert.Equal(t, cipher, got, "Bob must receive the exact ciphertext Alice sent")

	// ...the second pull is empty (deliver-once).
	assert.Len(t, pull(), 0, "a delivered message must not be returned on a second pull")
}

func TestIntegration_BundleFallsBackToPQSignedPrekey(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)
	token := registerAndVerify(t, handler, pool, "+15595000001")
	id := accountIDFromToken(t, token)

	// Upload signed prekeys only — NO one-time prekeys.
	body, _ := json.Marshal(map[string]any{
		"identityKey": []byte{0x01},
		"ecSignedPrekey": map[string]any{
			"keyId": 1, "publicKey": []byte{0x02}, "signature": []byte{0x03},
		},
		"pqSignedPrekey": map[string]any{
			"keyId": 7, "kemPublicKey": make([]byte, 1184), "signature": []byte{0x04},
		},
	})
	req := httptest.NewRequest(http.MethodPut, "/v1/keys", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+token)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusNoContent, rec.Code, rec.Body.String())

	// Fetch the bundle — pqPrekey must still be present (the signed PQ prekey).
	req = httptest.NewRequest(http.MethodGet, "/v1/keys/"+id.String(), nil)
	req.Header.Set("Authorization", "Bearer "+token)
	rec = httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusOK, rec.Code, rec.Body.String())

	var bundle map[string]any
	require.NoError(t, json.NewDecoder(rec.Body).Decode(&bundle))
	require.NotNil(t, bundle["pqPrekey"], "bundle must fall back to PQ signed prekey when no one-time PQ prekey exists")
	pq := bundle["pqPrekey"].(map[string]any)
	assert.Equal(t, float64(7), pq["keyId"], "fallback should be the signed PQ prekey (keyId 7)")
}

// accountIDFromToken parses the account ID from a JWT access token for test use.
func accountIDFromToken(t *testing.T, token string) uuid.UUID {
	t.Helper()
	parts := strings.Split(token, ".")
	require.Len(t, parts, 3, "expected 3 JWT parts")
	payload, err := base64.RawURLEncoding.DecodeString(parts[1])
	require.NoError(t, err)
	var claims map[string]any
	require.NoError(t, json.Unmarshal(payload, &claims))
	idStr, ok := claims["aid"].(string)
	require.True(t, ok, "aid claim missing from token")
	id, err := uuid.Parse(idStr)
	require.NoError(t, err)
	return id
}

// registerAndVerify is a test helper that runs the full register→verify flow
// and returns a valid access token.
func registerAndVerify(t *testing.T, handler http.Handler, pool *pgxpool.Pool, identifier string) string {
	t.Helper()
	body, _ := json.Marshal(map[string]string{"identifier": identifier, "transport": "sms"})
	req := httptest.NewRequest(http.MethodPost, "/v1/accounts/register", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	handler.ServeHTTP(httptest.NewRecorder(), req)

	var code string
	pool.QueryRow(context.Background(), //nolint:errcheck
		`SELECT code FROM pending_verifications ORDER BY created_at DESC LIMIT 1`,
	).Scan(&code)

	body, _ = json.Marshal(map[string]any{
		"identifier":     identifier,
		"code":           code,
		"registrationId": 1,
	})
	req = httptest.NewRequest(http.MethodPost, "/v1/accounts/verify", bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusOK, rec.Code, fmt.Sprintf("verify failed: %s", rec.Body.String()))

	var resp map[string]any
	json.NewDecoder(rec.Body).Decode(&resp) //nolint:errcheck
	return resp["accessToken"].(string)
}
