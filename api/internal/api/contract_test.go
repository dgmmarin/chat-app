package api_test

import (
	"testing"

	"go.uber.org/zap"

	"github.com/diverse-chat/api/internal/api"
)

// TestServerImplementsInterface is the Phase 0 contract test.
// It fails to compile — not at runtime — if Server no longer satisfies ServerInterface.
func TestServerImplementsInterface(t *testing.T) {
	var _ api.ServerInterface = api.NewServer(api.Options{Log: zap.NewNop()})
}
