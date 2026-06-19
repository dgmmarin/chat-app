package main

import (
	"context"
	"fmt"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	goredis "github.com/redis/go-redis/v9"
	"go.uber.org/zap"

	"github.com/diverse-chat/api/internal/accounts"
	"github.com/diverse-chat/api/internal/api"
	"github.com/diverse-chat/api/internal/auth"
	"github.com/diverse-chat/api/internal/devices"
	"github.com/diverse-chat/api/internal/keys"
	"github.com/diverse-chat/api/internal/messages"
	"github.com/diverse-chat/api/internal/platform"
	"github.com/diverse-chat/api/internal/push"
	"github.com/diverse-chat/api/internal/store"
	"github.com/diverse-chat/api/internal/ws"
)

func main() {
	log, _ := zap.NewProduction()
	defer log.Sync() //nolint:errcheck

	if err := run(log); err != nil {
		log.Fatal("startup failed", zap.Error(err))
		os.Exit(1)
	}
}

func run(log *zap.Logger) error {
	cfg, err := platform.LoadConfig()
	if err != nil {
		return fmt.Errorf("config: %w", err)
	}

	ctx := context.Background()

	// ── Database ──────────────────────────────────────────────────────────────
	pool, err := pgxpool.New(ctx, cfg.DatabaseURL)
	if err != nil {
		return fmt.Errorf("db connect: %w", err)
	}
	defer pool.Close()

	if err := pool.Ping(ctx); err != nil {
		return fmt.Errorf("db ping: %w", err)
	}
	log.Info("database connected")

	if err := store.RunMigrations(cfg.DatabaseURL); err != nil {
		return fmt.Errorf("migrations: %w", err)
	}
	log.Info("migrations applied")

	// ── Redis (optional) ──────────────────────────────────────────────────────
	var redisClient *goredis.Client
	if cfg.RedisURL != "" {
		opts, err := goredis.ParseURL(cfg.RedisURL)
		if err != nil {
			return fmt.Errorf("redis URL: %w", err)
		}
		redisClient = goredis.NewClient(opts)
		if err := redisClient.Ping(ctx).Err(); err != nil {
			log.Warn("redis unavailable, continuing without it", zap.Error(err))
			redisClient = nil
		} else {
			log.Info("redis connected")
			defer redisClient.Close()
		}
	}

	// ── Stores ────────────────────────────────────────────────────────────────
	pgStore := store.NewPostgresStore(pool)

	// ── WebSocket hub ─────────────────────────────────────────────────────────
	hub := ws.NewHub()
	go hub.Run()

	// ── Services ──────────────────────────────────────────────────────────────
	clock := platform.RealClock{}
	jwtSecret := []byte(cfg.JWTSecret)

	accountsSvc := accounts.New(pgStore, jwtSecret, clock)
	keysSvc := keys.New(pgStore)
	devicesSvc := devices.New(pgStore)
	messagesSvc := messages.New(pgStore, pgStore, hub, push.Noop{})

	// ── HTTP layer ────────────────────────────────────────────────────────────
	var redisStore *store.RedisStore
	if redisClient != nil {
		redisStore = store.NewRedisStore(redisClient)
	}

	srv := api.NewServer(api.Options{
		Log:      log,
		Accounts: accountsSvc,
		Keys:     keysSvc,
		Messages: messagesSvc,
		Devices:  devicesSvc,
		Hub:      hub,
		HealthFn: pool.Ping,
		Limiter:  redisStore,
	})
	router := api.NewRouter(srv, auth.Middleware(jwtSecret), api.RouterOptions{
		RateLimiter: redisStore,
		Log:         log,
	})

	httpSrv := &http.Server{
		Addr:        ":" + cfg.Port,
		Handler:     router,
		ReadTimeout: 15 * time.Second,
		// WriteTimeout must be 0 (no deadline) for long-lived WebSocket connections;
		// per-message deadlines are managed inside ws.Client.writePump.
		WriteTimeout: 0,
		IdleTimeout:  120 * time.Second,
	}

	// ── Serve ─────────────────────────────────────────────────────────────────
	go func() {
		log.Info("server listening", zap.String("addr", httpSrv.Addr))
		if err := httpSrv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatal("listen error", zap.Error(err))
		}
	}()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGINT, syscall.SIGTERM)
	<-quit

	log.Info("shutting down…")
	shutCtx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()

	if err := httpSrv.Shutdown(shutCtx); err != nil {
		log.Error("graceful shutdown error", zap.Error(err))
	}
	log.Info("server stopped")
	return nil
}
