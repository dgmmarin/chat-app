package api

import (
	"context"
	"net/http"
)

// GetHealthz handles GET /healthz. Returns 200 + {"status":"ok"} if all
// injected health checks pass, or 503 on failure. Used by Docker/k8s probes.
func (s *Server) GetHealthz(w http.ResponseWriter, r *http.Request) {
	if s.healthFn != nil {
		if err := s.healthFn(r.Context()); err != nil {
			writeJSONError(w, http.StatusServiceUnavailable, "unhealthy", err.Error())
			return
		}
	}
	writeJSON(w, http.StatusOK, map[string]string{"status": "ok"})
}

// HealthFn is a function that checks the health of a dependency.
type HealthFn func(ctx context.Context) error
