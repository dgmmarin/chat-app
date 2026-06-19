# Backend Implementation Plan (TDD) — Go API

A test-driven build plan for the zero-knowledge messaging backend. Every feature follows the **Red → Green → Refactor** loop: write a failing test that encodes the requirement, write the minimum code to pass it, then clean up. The non-negotiable invariant across the whole codebase is that **the server can never decrypt an envelope** — so that property gets its own test suite that runs in CI.

## 1. Testing Philosophy & Tooling

- **Framework:** standard library `testing` + `testify` (`require`/`assert`) for readability.
- **Layers tested:**
  - *Unit* — handlers, services, and key/store logic in isolation with mocked dependencies.
  - *Integration* — real Postgres + Redis via `testcontainers-go`, exercising HTTP endpoints end to end.
  - *Contract* — generated types from the OpenAPI spec; a test asserts handlers satisfy the generated server interface.
  - *Invariant* — the zero-knowledge guarantee (see §9).
- **HTTP testing:** `net/http/httptest` for handler tests; a spun-up server for integration.
- **Coverage gate:** fail CI under an agreed threshold (e.g. 80%) on the service and store packages.
- **Test data builders:** helper constructors (`newTestAccount`, `newPrekeyBundle`) so tests stay declarative.
- **Determinism:** inject a clock and an ID generator interface so time- and UUID-dependent logic is testable.

## 2. Project Layout

```
/cmd/server          main, wiring, config
/internal/api        HTTP handlers (implement generated interface)
/internal/auth       JWT issue/verify, middleware
/internal/accounts   registration, verification
/internal/keys       prekey storage and bundle assembly
/internal/messages   envelope queue, delivery
/internal/ws         WebSocket hub
/internal/store      Postgres + Redis adapters (interfaces + impls)
/internal/platform   clock, idgen, config, logging
/test                integration + invariant suites, fixtures
openapi.yaml         source of truth; codegen target
```

Each `internal/*` package exposes an interface so callers can be tested against fakes.

## 3. Phase 0 — Harness & Contract

Build the test scaffolding before any feature.

1. **Test:** a contract test that imports the `oapi-codegen`-generated `ServerInterface` and asserts the `api` package's router type implements it. *Red* until handlers are stubbed.
2. **Test:** `testcontainers-go` spins up Postgres, runs migrations, and a smoke test confirms a connection and an empty `accounts` table.
3. **Test:** config loader rejects missing required env vars.
4. Implement stubs returning `501 Not Implemented` so the contract test goes *Green*. Every endpoint now exists and is wired, but empty.

Exit criteria: `go test ./...` runs, containers boot, all endpoints return 501.

## 4. Phase 1 — Auth Foundation

JWT is a dependency of nearly everything, so it comes first.

- **Test:** issuing a token pair returns a signed access token whose claims (subject, expiry from the injected clock) verify.
- **Test:** an expired access token is rejected by the verifier.
- **Test:** a tampered token (modified payload) fails signature verification.
- **Test:** auth middleware returns 401 with no/invalid bearer, and passes the account ID into context when valid.
- **Test:** `/v1/auth/refresh` issues a new pair for a valid refresh token and rejects a revoked one.

Implement `auth.IssueTokens`, `auth.Verify`, and the middleware to pass each. Refactor the middleware into a reusable decorator.

## 5. Phase 2 — Accounts & Registration

- **Test:** `POST /v1/accounts/register` with a valid identifier stores only a **hash** of the identifier (assert the raw value never appears in the row) and dispatches a code via a mocked transport.
- **Test:** rate limiting — N rapid registrations from the same identifier return 429.
- **Test:** `POST /v1/accounts/verify` with the correct code creates the account and returns a token pair.
- **Test:** wrong/expired code returns 401 and creates no account.
- **Test:** `DELETE /v1/accounts` cascades — after deletion, the account, its keys, and its queued messages are all gone (query each table, expect zero rows).

Implement the accounts service against a store interface; use a fake store for unit tests and the real Postgres store in an integration test of the same behaviors.

## 6. Phase 3 — Key Management (EC + ML-KEM)

This is where the hybrid post-quantum design lands in the schema.

- **Test:** `PUT /v1/keys` persists the identity key, EC signed prekey, PQ (ML-KEM) signed prekey, and batches of one-time prekeys of both types. Assert each lands in its table.
- **Test:** uploading without the `pqSignedPrekey` is rejected (the PQ key is mandatory — the design requires hybrid).
- **Test:** `GET /v1/keys/{userId}` returns a bundle containing identity key, EC signed prekey, **one** EC one-time prekey, and **one** ML-KEM prekey.
- **Test:** fetching a bundle marks exactly one EC and one PQ one-time prekey `consumed`; a second fetch returns the next unused pair.
- **Test:** when one-time prekeys are exhausted, the bundle still returns identity + signed prekeys (graceful fallback), and `GET /v1/keys/count` reflects zero.
- **Test:** `GET /v1/keys/count` returns accurate EC and PQ remaining counts.
- **Test (concurrency):** two simultaneous bundle fetches never hand out the same one-time prekey (use a transaction with `FOR UPDATE SKIP LOCKED`; assert distinct key IDs).

Implement the keys service and store to pass these. The concurrency test is the one that justifies the locking strategy — write it before the implementation.

## 7. Phase 4 — Messaging & Store-and-Forward

- **Test:** `POST /v1/messages/{recipientId}` stores the envelope as opaque bytes and returns a message ID. Assert the stored `envelope` equals the input bytes (the server neither inspects nor transforms it).
- **Test:** posting to a nonexistent recipient returns 404.
- **Test:** `GET /v1/messages` returns queued envelopes for the authenticated user, oldest first, respecting `limit`.
- **Test:** delivered messages are removed/marked so a second pull doesn't return them.
- **Test:** `POST /v1/receipts` queues an encrypted receipt envelope for the recipient.
- **Test (sealed sender):** an envelope with no `senderId` is stored and delivered without error.

## 8. Phase 5 — Real-Time Delivery (WebSocket)

- **Test:** a client authenticates over `WS /v1/ws`; an unauthenticated upgrade is rejected.
- **Test:** when recipient is connected, a `POST /v1/messages` is pushed over the socket within a timeout (use a test client reading from the hub).
- **Test:** when recipient is offline, the message is queued (Phase 4 path) and a contentless push trigger fires (mocked push sender — assert payload carries **no** ciphertext).
- **Test:** presence — connect/disconnect updates Redis presence; a stale connection is reaped.
- **Test (fan-out):** a user with two connected sessions receives the message on both.

## 9. Phase 6 — Zero-Knowledge Invariant Suite

A dedicated suite that encodes the core security promise and runs in CI on every change.

- **Test:** scan the database schema/migrations and assert no table column is named or typed to hold plaintext message bodies, and no private-key column exists.
- **Test:** end-to-end — register two clients, run a real (test-harness) PQXDH handshake, send a message; assert the server-side stored bytes are indistinguishable from random (no plaintext substring, fails a plaintext-detection heuristic) and that no server-held key can decrypt the envelope.
- **Test:** log scrubbing — drive a full message flow with logging at debug level and assert captured logs contain no ciphertext payloads and no key material.
- **Test:** fuzz the envelope parser/route with malformed and oversized payloads; assert no panic, correct 4xx, and bounded memory.

This suite failing should block merge. It is the executable version of the product's central claim.

## 10. Phase 7 — Cross-Cutting Hardening

- **Test:** rate limiters on register/verify/message endpoints return 429 past threshold and recover after the window.
- **Test:** prekey replenishment reminder logic flags accounts below a low-water mark.
- **Test:** request validation rejects payloads exceeding size caps (envelopes, prekey batches).
- **Test:** signed prekey rotation — replacing a signed prekey invalidates the old one for new bundles but doesn't break queued messages.
- **Test:** graceful shutdown drains in-flight requests and closes WS connections cleanly.

## 11. CI Pipeline

1. `go vet` + `golangci-lint`.
2. Unit tests (fast, no containers).
3. Integration + invariant suites (Postgres/Redis via testcontainers).
4. Coverage gate on `keys`, `messages`, `accounts`, `store`.
5. OpenAPI drift check: regenerate from `openapi.yaml` and fail if generated code differs from committed.

## 12. Definition of Done (per feature)

- Failing test written first and reviewed as part of the change.
- Implementation passes unit + integration tests.
- Zero-knowledge invariant suite still green.
- No new lint findings; coverage gate met.
- OpenAPI spec updated if the contract changed, and drift check passes.

## 13. Recommended Build Order

Phase 0 → 1 → 2 → 3 → 4 → 5, with Phase 6 (invariant suite) started as soon as Phase 4 exists and kept green thereafter. Phase 7 runs continuously. The keys phase (§6) and the invariant suite (§9) carry the most security weight — give them the most review.
