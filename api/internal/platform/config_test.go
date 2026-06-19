package platform_test

import (
	"os"
	"testing"

	"github.com/stretchr/testify/require"

	"github.com/diverse-chat/api/internal/platform"
)

func TestLoadConfig_MissingDatabaseURL(t *testing.T) {
	t.Setenv("DATABASE_URL", "")
	t.Setenv("JWT_SECRET", "secret")
	_, err := platform.LoadConfig()
	require.ErrorContains(t, err, "DATABASE_URL")
}

func TestLoadConfig_MissingJWTSecret(t *testing.T) {
	t.Setenv("DATABASE_URL", "postgres://x")
	t.Setenv("JWT_SECRET", "")
	_, err := platform.LoadConfig()
	require.ErrorContains(t, err, "JWT_SECRET")
}

func TestLoadConfig_Defaults(t *testing.T) {
	t.Setenv("DATABASE_URL", "postgres://x")
	t.Setenv("JWT_SECRET", "secret")
	os.Unsetenv("PORT")
	cfg, err := platform.LoadConfig()
	require.NoError(t, err)
	require.Equal(t, "8080", cfg.Port)
}
