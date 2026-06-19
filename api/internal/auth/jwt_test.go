package auth_test

import (
	"testing"
	"time"

	"github.com/google/uuid"
	"github.com/stretchr/testify/assert"
	"github.com/stretchr/testify/require"

	"github.com/diverse-chat/api/internal/auth"
	"github.com/diverse-chat/api/internal/platform"
)

var testSecret = []byte("test-secret-32-bytes-long-enough!")

func TestIssueAndVerifyAccessToken(t *testing.T) {
	clock := platform.FixedClock{T: time.Now()}
	accountID := uuid.New()

	pair, err := auth.IssueTokens(accountID, testSecret, clock)
	require.NoError(t, err)
	require.NotEmpty(t, pair.AccessToken)
	require.NotEmpty(t, pair.RefreshToken)
	assert.Equal(t, 900, pair.ExpiresIn)

	claims, err := auth.VerifyAccessToken(pair.AccessToken, testSecret)
	require.NoError(t, err)
	assert.Equal(t, accountID, claims.AccountID)
}

func TestExpiredAccessTokenRejected(t *testing.T) {
	clock := platform.FixedClock{T: time.Now().Add(-20 * time.Minute)}
	pair, err := auth.IssueTokens(uuid.New(), testSecret, clock)
	require.NoError(t, err)

	_, err = auth.VerifyAccessToken(pair.AccessToken, testSecret)
	require.Error(t, err)
}

func TestTamperedTokenRejected(t *testing.T) {
	clock := platform.FixedClock{T: time.Now()}
	pair, err := auth.IssueTokens(uuid.New(), testSecret, clock)
	require.NoError(t, err)

	tampered := pair.AccessToken[:len(pair.AccessToken)-4] + "XXXX"
	_, err = auth.VerifyAccessToken(tampered, testSecret)
	require.Error(t, err)
}

func TestHashRefreshToken_Deterministic(t *testing.T) {
	h1 := auth.HashRefreshToken("token")
	h2 := auth.HashRefreshToken("token")
	assert.Equal(t, h1, h2)
	assert.NotEqual(t, h1, auth.HashRefreshToken("different"))
}
