# Deployment

The **API** and the **apps** are shipped independently:

- The API is deployed as a container (with Postgres + Redis) on a server you control.
- The mobile apps are built manually and point at the deployed API via a build-time URL.

All environment-specific values (URLs, ports, secrets) come from env files — nothing is hardcoded.

---

## 1. API (deployed separately)

### Configure

```sh
cp .env.example .env
```

Fill in `.env` (gitignored). At minimum set strong values for:

| Variable        | Notes                                                            |
|-----------------|-----------------------------------------------------------------|
| `JWT_SECRET`    | Min 32 chars — `openssl rand -base64 48`                         |
| `POSTGRES_PASSWORD` | Strong DB password                                          |
| `DATABASE_URL`  | Must match the DB creds; host is `postgres` for the bundled container, or a managed endpoint |
| `REDIS_URL`     | `redis://redis:6379` for the bundled container, or a managed endpoint |
| `API_IMAGE`     | Registry image to deploy, e.g. `ghcr.io/diverse-chat/api:1.0.0` |
| `API_PORT`      | Host port to publish the API on (container always listens on 8080) |

The API reads `PORT`, `DATABASE_URL`, `REDIS_URL`, `JWT_SECRET`, `LOG_LEVEL`
(`api/internal/platform/config.go`). Migrations run automatically on startup.

### Build & push the image

```sh
docker build -t "$API_IMAGE" ./api
docker push "$API_IMAGE"
```

### Deploy

```sh
docker compose -f docker-compose.prod.yml up -d
```

`docker-compose.prod.yml` has **no inline secret defaults** — a missing required
value fails fast. Postgres and Redis are internal-only (no published ports); if
you use managed services instead, point `DATABASE_URL`/`REDIS_URL` at them and
remove those service blocks.

### Local dev

`docker-compose.yml` keeps working defaults, so you can run the full stack with
no `.env`:

```sh
docker compose up --build      # or: mise run docker
mise run dev                   # API on host against dockerised Postgres/Redis
```

---

## 2. Apps (built manually)

The app reads its API URL from a build-time define `API_BASE_URL`
(`lib/main.dart`). Supply it from a config file:

```sh
cp app/config.example.json app/config.json   # gitignored
# edit app/config.json → set API_BASE_URL to your deployed API
```

Build (uses `--dart-define-from-file=config.json`):

```sh
mise run app-release-android      # APK
mise run app-release-appbundle    # Play Store .aab
mise run app-release-ios          # iOS (macOS only)
```

Or directly:

```sh
cd app && fvm flutter build apk --release --dart-define-from-file=config.json
```

For local dev against an emulator, `mise run app-run` defaults
`API_BASE_URL=http://10.0.2.2:8080` (Android emulator → host machine).
