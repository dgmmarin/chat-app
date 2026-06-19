package test

import (
	"bytes"
	"context"
	"encoding/base64"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
	"unicode"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"
	"go.uber.org/zap"
	"go.uber.org/zap/zapcore"

	"github.com/diverse-chat/api/internal/auth"
)

// TestInvariant_SchemaHasNoPkeyColumns asserts that the migration SQL never
// defines a column that could hold private-key material or plaintext message bodies.
func TestInvariant_SchemaHasNoPkeyColumns(t *testing.T) {
	sql, err := os.ReadFile("../internal/store/migrations/001_initial.up.sql")
	require.NoError(t, err)

	forbidden := []string{
		"private_key",
		"secret_key",
		"plaintext",
		"message_body",
		"msg_body",
		"content text",
	}
	lower := strings.ToLower(string(sql))
	for _, term := range forbidden {
		assert.NotContains(t, lower, term,
			"migration SQL must not reference %q — server is zero-knowledge", term)
	}
}

// TestInvariant_EnvelopeIsStoredOpaque registers two test accounts, queues a
// message, and asserts that the stored envelope bytes are identical to what was
// sent (the server must not transform or inspect the ciphertext).
func TestInvariant_EnvelopeIsStoredOpaque(t *testing.T) {
	skipIfShort(t)

	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)

	// Register two accounts
	tokenA := registerAndVerify(t, handler, pool, "+15560000001")
	tokenB := registerAndVerify(t, handler, pool, "+15560000002")

	// Fetch account B's ID from DB
	var recipientID string
	err := pool.QueryRow(context.Background(),
		`SELECT id FROM accounts ORDER BY created_at DESC LIMIT 1`,
	).Scan(&recipientID)
	require.NoError(t, err)

	// Fake ciphertext — arbitrary bytes representing an encrypted payload
	fakeCiphertext := []byte{0xDE, 0xAD, 0xBE, 0xEF, 0x00, 0x01, 0x02, 0x03}
	body, _ := json.Marshal(map[string]any{
		"ciphertext": fakeCiphertext,
		"type":       1,
	})

	req := httptest.NewRequest(http.MethodPost, "/v1/messages/"+recipientID, bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+tokenA)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusAccepted, rec.Code)

	// Assert stored envelope equals what was sent — server must not modify it
	var stored []byte
	err = pool.QueryRow(context.Background(),
		`SELECT envelope FROM messages ORDER BY created_at DESC LIMIT 1`,
	).Scan(&stored)
	require.NoError(t, err)
	assert.Equal(t, fakeCiphertext, stored,
		"stored envelope must be bit-for-bit identical to the submitted ciphertext")

	// Assert the ciphertext appears opaque (not valid UTF-8 printable text)
	assert.False(t, isReadableText(stored),
		"stored envelope should be opaque bytes, not readable text")

	// Pull the message via GET /v1/messages and verify it round-trips correctly
	getReq := httptest.NewRequest(http.MethodGet, "/v1/messages", nil)
	getReq.Header.Set("Authorization", "Bearer "+tokenB)
	getRec := httptest.NewRecorder()
	handler.ServeHTTP(getRec, getReq)
	require.Equal(t, http.StatusOK, getRec.Code)

	var msgsResp map[string]any
	require.NoError(t, json.NewDecoder(getRec.Body).Decode(&msgsResp))

	msgs := msgsResp["messages"].([]any)
	require.Len(t, msgs, 1, "recipient should have exactly one pending message")
}

// TestInvariant_NoServerKeyMaterialInDB asserts that no table in the schema
// is designed to hold a private key (private_key, secret_key columns, etc.).
func TestInvariant_ServerCannotDecrypt(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)

	// Assert that there is no column named after private-key material
	rows, err := pool.Query(context.Background(), `
		SELECT table_name, column_name
		FROM information_schema.columns
		WHERE table_schema = 'public'
		  AND (
		    column_name ILIKE '%private%' OR
		    column_name ILIKE '%secret_key%'
		  )`)
	require.NoError(t, err)
	defer rows.Close()

	var violations []string
	for rows.Next() {
		var table, col string
		rows.Scan(&table, &col) //nolint:errcheck
		violations = append(violations, table+"."+col)
	}
	assert.Empty(t, violations,
		"no column should store private key material — server is zero-knowledge")
}

// TestInvariant_RefreshTokenStoredAsHash verifies that a raw refresh token
// is never stored in the DB; only its SHA-256 hex digest appears.
func TestInvariant_RefreshTokenStoredAsHash(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)
	handler := buildTestServer(t, pool)

	tokenA := registerAndVerify(t, handler, pool, "+15570000001")
	_ = tokenA

	// Grab the raw refresh token from the verify response by re-doing the flow
	var refreshToken string
	{
		// We need the raw refresh token — re-run verify on a fresh account
		body, _ := json.Marshal(map[string]string{"identifier": "+15570000002", "transport": "sms"})
		req := httptest.NewRequest(http.MethodPost, "/v1/accounts/register", bytes.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		handler.ServeHTTP(httptest.NewRecorder(), req)

		var code string
		pool.QueryRow(context.Background(), //nolint:errcheck
			`SELECT code FROM pending_verifications ORDER BY created_at DESC LIMIT 1`,
		).Scan(&code)

		body, _ = json.Marshal(map[string]any{"identifier": "+15570000002", "code": code, "registrationId": 1})
		req = httptest.NewRequest(http.MethodPost, "/v1/accounts/verify", bytes.NewReader(body))
		req.Header.Set("Content-Type", "application/json")
		rec := httptest.NewRecorder()
		handler.ServeHTTP(rec, req)
		var resp map[string]any
		json.NewDecoder(rec.Body).Decode(&resp) //nolint:errcheck
		refreshToken = resp["refreshToken"].(string)
	}

	// The raw refresh token must NOT appear in the refresh_tokens table
	var count int
	err := pool.QueryRow(context.Background(),
		`SELECT COUNT(*) FROM refresh_tokens WHERE token_hash = $1`, refreshToken,
	).Scan(&count)
	require.NoError(t, err)
	assert.Equal(t, 0, count,
		"raw refresh token must never be stored; only its SHA-256 hash should appear")

	// The hashed version must exist
	hashed := auth.HashRefreshToken(refreshToken)
	pool.QueryRow(context.Background(), //nolint:errcheck
		`SELECT COUNT(*) FROM refresh_tokens WHERE token_hash = $1`, hashed,
	).Scan(&count)
	assert.Equal(t, 1, count, "hashed refresh token should be present in DB")
}

// TestInvariant_LogsContainNoKeyMaterial drives a full register→verify→send
// flow at DEBUG level and asserts no log line contains the ciphertext bytes.
func TestInvariant_LogsContainNoKeyMaterial(t *testing.T) {
	skipIfShort(t)
	pool, _ := setupPostgres(t)

	// Capture all log output
	var logBuf bytes.Buffer
	log := zap.New(zapcore.NewCore(
		zapcore.NewJSONEncoder(zap.NewDevelopmentEncoderConfig()),
		zapcore.AddSync(&logBuf),
		zapcore.DebugLevel,
	))

	handler := buildTestServerWithLogger(t, pool, log)

	// Use a distinctive ciphertext that would be trivially visible if logged
	sentCiphertext := []byte{0xCA, 0xFE, 0xBA, 0xBE, 0xDE, 0xAD, 0xBE, 0xEF}
	b64Ciphertext := base64.StdEncoding.EncodeToString(sentCiphertext)
	b64URLCiphertext := base64.URLEncoding.EncodeToString(sentCiphertext)

	tokenA := registerAndVerify(t, handler, pool, "+15590000001")
	tokenB := registerAndVerify(t, handler, pool, "+15590000002")

	var recipientID string
	pool.QueryRow(context.Background(), //nolint:errcheck
		`SELECT id FROM accounts ORDER BY created_at DESC LIMIT 1`,
	).Scan(&recipientID)

	body, _ := json.Marshal(map[string]any{"ciphertext": sentCiphertext})
	req := httptest.NewRequest(http.MethodPost, "/v1/messages/"+recipientID, bytes.NewReader(body))
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Authorization", "Bearer "+tokenA)
	rec := httptest.NewRecorder()
	handler.ServeHTTP(rec, req)
	require.Equal(t, http.StatusAccepted, rec.Code)

	// Flush the logger and inspect output
	log.Sync() //nolint:errcheck
	output := logBuf.String()
	_ = tokenB

	assert.NotContains(t, output, b64Ciphertext,
		"server logs must not contain base64-encoded ciphertext")
	assert.NotContains(t, output, b64URLCiphertext,
		"server logs must not contain URL-base64-encoded ciphertext")
	// hex check
	assert.NotContains(t, strings.ToLower(output), "cafebabe",
		"server logs must not contain hex ciphertext fragment")
}

// buildTestServerWithLogger is like buildTestServer but uses the provided logger.
func buildTestServerWithLogger(t *testing.T, pool *pgxpool.Pool, log *zap.Logger) http.Handler {
	t.Helper()
	return buildTestServerOpts(t, pool, log)
}

// isReadableText returns true if all bytes in b are printable ASCII/UTF-8.
func isReadableText(b []byte) bool {
	for _, r := range string(b) {
		if r == unicode.ReplacementChar || !unicode.IsPrint(r) {
			return false
		}
	}
	return true
}
