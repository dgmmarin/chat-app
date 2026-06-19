# Frontend Implementation Plan (TDD) — Flutter UI

A test-driven build plan for the Flutter client. The client is where all cryptography actually happens — keys are generated, stored, and used to encrypt/decrypt entirely on-device. So the testing strategy puts the heaviest rigor on the crypto and key-storage layers, then builds UI on top with widget and integration tests. Every layer follows **Red → Green → Refactor**.

## 1. Testing Philosophy & Tooling

- **Frameworks:**
  - `flutter_test` for unit and widget tests.
  - `mocktail` for mocking dependencies (no codegen).
  - `bloc_test` (if using BLoC/Cubit) for state-management tests.
  - `integration_test` for full on-device flows.
  - `patrol` (optional) for native interactions like secure storage and permissions.
- **Architecture for testability:** layered — `presentation` (widgets + state) → `domain` (use cases, entities) → `data` (repositories) → `services` (crypto, storage, network, websocket). Every service sits behind an interface so widgets never touch crypto or sockets directly and can be tested against fakes.
- **The crypto core (`libsignal` via FFI) is wrapped** in a `CryptoService` interface. Tests target the interface; a real implementation is exercised only in integration tests on a device/emulator where FFI is available.
- **Golden tests** for key visual surfaces (chat bubbles, safety-number screen) to catch regressions.
- **Coverage gate** on `domain`, `data`, and the crypto/storage wrappers.

## 2. Project Layout

```
/lib
  /presentation   screens, widgets, state (BLoC/Cubit)
  /domain         entities, use cases, repository interfaces
  /data           repository implementations, DTOs, mappers
  /services
    crypto        CryptoService interface + libsignal FFI impl
    storage       SecureKeyStore, EncryptedMessageDb (SQLCipher)
    network       ApiClient (typed against the OpenAPI contract)
    realtime      WebSocketService
  /core           result types, errors, clock, di
/test             unit + widget tests mirroring lib/
/integration_test end-to-end flows
```

## 3. Phase 0 — Harness & Contracts

1. **Test:** dependency-injection container resolves every service to a registered fake in test mode.
2. Define service **interfaces** (`CryptoService`, `SecureKeyStore`, `MessageDb`, `ApiClient`, `WebSocketService`) and fakes. Write a trivial test per fake to lock its contract.
3. **Test:** a `Result`/`Either` error type maps transport, crypto, and storage failures to typed domain errors. *Red* until the mapping exists.

Exit criteria: app boots in test mode against fakes; `flutter test` runs clean.

## 4. Phase 1 — Secure Key Storage

The most security-critical client layer. Private keys must persist only in platform-backed secure storage and never leak to logs or ordinary storage.

- **Test:** `SecureKeyStore.saveIdentityKey` writes via `flutter_secure_storage` (mocked) with the correct key namespace; reading returns the same bytes.
- **Test:** keys survive a simulated app restart (re-instantiate the store, read back).
- **Test:** deleting the account wipes all key entries (assert store empty afterward).
- **Test:** the store never returns private key bytes through any logging path (inject a spy logger; assert no key material captured).
- **Test (integration, on-device):** real Keychain/Keystore round-trips a key and it is unreadable after an uninstall/reinstall simulation.

## 5. Phase 2 — Crypto Service (PQXDH + Ratchet) Wrapper

Wrap `libsignal` so the rest of the app uses a clean interface. Correctness tests run against the real implementation in integration; unit tests verify the wrapper's orchestration with a fake.

- **Test:** `generateIdentity()` produces an identity keypair plus EC and ML-KEM prekey batches, and hands public material to the uploader while private material goes only to `SecureKeyStore`.
- **Test:** `establishSession(bundle)` consumes a prekey bundle (EC + ML-KEM) and produces a session — assert it uses **both** the Curve25519 and ML-KEM components of the bundle (hybrid PQXDH).
- **Test:** `encrypt(plaintext, session)` returns an opaque envelope; the plaintext never appears in the output bytes.
- **Test:** `decrypt(envelope, session)` of a freshly encrypted message yields the original plaintext (round-trip, integration with real libsignal).
- **Test:** ratchet advances — encrypting N messages yields N distinct message keys; capturing one key cannot decrypt a later message (forward secrecy).
- **Test:** out-of-order delivery — message 3 arriving before message 2 still decrypts both (skipped-key cache).
- **Test:** SPQR ongoing PQ ratchet — over a long session, post-compromise of one state does not expose future messages (integration).
- **Test:** ratchet/session state serializes to and restores from `SecureKeyStore` without breaking decryption of in-flight messages.

## 6. Phase 3 — Encrypted Local Message Store

- **Test:** `MessageDb` persists messages encrypted at rest (SQLCipher key from secure storage); opening without the key fails.
- **Test:** inserting and querying a conversation returns messages in order.
- **Test:** disappearing messages — a message past its TTL is purged by the cleanup routine.
- **Test:** account wipe clears the message DB and its key.

## 7. Phase 4 — API Client & Repositories

Typed against the OpenAPI contract; all bodies the client sends are already-encrypted blobs.

- **Test:** `ApiClient.register` / `verify` map responses to a token pair and store tokens securely.
- **Test:** the client attaches the bearer token and transparently refreshes on a 401, retrying once.
- **Test:** `uploadKeys` serializes EC + ML-KEM public material to the contract's `KeyUpload` shape.
- **Test:** `fetchBundle(userId)` parses a `PrekeyBundle` including the ML-KEM prekey.
- **Test:** `sendMessage` transmits only the ciphertext envelope (assert request body contains no plaintext).
- **Test:** repository layer surfaces typed errors (network, auth, not-found) rather than raw exceptions.
- **Test:** low one-time-prekey count from `keys/count` triggers a replenish use case.

## 8. Phase 5 — Real-Time & Sync

- **Test:** `WebSocketService` authenticates on connect and emits a typed stream of incoming envelopes.
- **Test:** on disconnect it retries with backoff; on reconnect it pulls missed messages via `GET /v1/messages`.
- **Test:** an incoming envelope is decrypted and persisted, and the conversation stream emits the new message exactly once (no duplicates across socket + catch-up pull).
- **Test:** delivery/read receipts are encrypted and sent when a message is received/opened.

## 9. Phase 6 — State Management (use cases → UI state)

Test each use case and the state emitted, with fakes underneath.

- **Test:** `SendMessageCubit` goes `sending → sent` on success and `sending → failed` on transport error, persisting optimistically.
- **Test:** `ConversationCubit` loads history from `MessageDb`, then merges live socket messages in order.
- **Test:** `RegistrationCubit` walks identifier → code → verified, surfacing field errors.
- **Test:** `SafetyNumberCubit` computes the fingerprint from both parties' identity keys and emits a changed state when the peer's key rotates.

## 10. Phase 7 — Widgets & Golden Tests

- **Test (widget):** chat screen renders a list of bubbles from a fake conversation state; sending appends an optimistic bubble.
- **Test (widget):** message input disables send while empty and shows a sending indicator.
- **Test (widget):** registration screens validate input and advance on success state.
- **Test (golden):** chat bubble (sent/received/failed), safety-number screen, and empty-conversation state match goldens across a couple of device sizes.
- **Test (widget):** a key-change warning banner appears when `SafetyNumberCubit` reports a changed fingerprint.

## 11. Phase 8 — End-to-End Integration

Full flows on a real emulator/device with the real crypto core and a test backend.

- **Test:** register → generate keys → upload → appear ready.
- **Test:** two test users establish a session and exchange a message that decrypts correctly on the receiver.
- **Test:** kill and relaunch the app mid-conversation; history loads from the encrypted DB and new messages still decrypt (ratchet state survived).
- **Test:** offline send queues locally and flushes on reconnect.
- **Test:** account deletion wipes keys, message DB, and tokens; relaunch shows the onboarding flow.

## 12. Cross-Cutting Security Tests

- **Test:** no plaintext or key material is ever written to application logs (spy logger across flows).
- **Test:** plaintext is never persisted to ordinary (non-encrypted) storage — only the SQLCipher DB and secure key store hold sensitive data.
- **Test:** screenshots/background snapshots are suppressed on the chat screen (where platform supports it).

## 13. CI Pipeline

1. `flutter analyze` + format check.
2. Unit + widget tests with coverage gate on `domain`, `data`, `services`.
3. Golden tests (fail on diff).
4. Integration tests on an emulator matrix (Android API levels + an iOS simulator).
5. Build artifacts for both platforms.

## 14. Definition of Done (per feature)

- Failing test written first.
- Unit/widget tests pass; integration test added for any flow touching crypto, storage, or the socket.
- Security cross-cutting tests still green (no plaintext/key leakage).
- Goldens updated intentionally, never blindly.
- Coverage gate met; analyzer clean.

## 15. Recommended Build Order

Phase 0 → 1 → 2 are the foundation and the highest-risk work — secure storage and the libsignal wrapper must be proven before any UI is built on them. Then 3 → 4 → 5 for data and transport, 6 → 7 for state and screens, and 8 for end-to-end. The crypto wrapper (§5) and the cross-cutting security tests (§12) deserve the deepest review, since they are where the product's privacy promise is kept or broken on the client.
