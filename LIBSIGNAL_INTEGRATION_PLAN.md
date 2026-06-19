# Real Post-Quantum Crypto Integration Plan (libsignal)

> Status: **NOT STARTED.** Production currently wires `FakeCryptoService` (an XOR
> stand-in) in `app/lib/core/di.dart`. This is the single remaining gap between
> the app and its privacy promise. Everything else — backend, transport,
> storage, UI, store-and-forward — is implemented and was exercised end-to-end
> on two emulators (see "What testing proved" below).

## Why this is needed (proven empirically)

A two-device live test (Alice on `emulator-5554`, Bob on `emulator-5556`, both
against the local backend) showed the **entire pipeline works**: register →
verify → generate + upload hybrid EC+ML-KEM keys → discovery search → establish
session → encrypt → zero-knowledge relay → store-and-forward → sync → render in
the conversation UI.

The **only** failure was message fidelity: Bob received Alice's message but it
decrypted to garbage (`Hello-Bo3*rf>*.ls)@5<ceq&8awQ&E2EE`). Root cause:
`FakeCryptoService.establishSession` mints a **random** XOR key and there is no
real key agreement, so Alice's key cannot be reconstructed by Bob. (The send
path keys the session by `session_$recipientId` and the receive path by
`session_$senderId`; with the fake these derive different keys. With a real
ratchet, the shared secret comes from the PQXDH handshake, not the session-id
string, so this is a fake-only artifact.) This is precisely what libsignal
fixes.

## The design target (from TECHNICAL_SPEC / TDD plans)

Hybrid post-quantum X3DH ("PQXDH"): classical Curve25519 X3DH **plus** an ML-KEM
(Kyber) encapsulation, then the Double Ratchet, plus Signal's SPQR ongoing PQ
ratchet. The server schema and key endpoints already carry both EC and ML-KEM
material (`identity_keys`, `signed_prekeys`, `pq_signed_prekeys`,
`one_time_prekeys`, `pq_one_time_prekeys`), and the bundle endpoint already
returns the PQ prekey. So the server side is ready; the work is entirely
client-side FFI.

## Options (recommended → least)

### Option A — FFI to Signal's Rust `libsignal` (recommended)
Signal's official `libsignal` (Rust) is the only mature implementation of PQXDH
+ Double Ratchet + SPQR. Bind to it from Dart via FFI.

- **Pros:** real, audited, exactly the spec'd protocol; same core Signal ships.
- **Cons:** heaviest build setup. Requires:
  - Rust toolchain + `cargo-ndk` for Android (`arm64-v8a`, `armeabi-v7a`,
    `x86_64`), and an `xcframework` for iOS (`aarch64-apple-ios` +
    simulator).
  - A thin C ABI shim over the parts we need (identity/prekey generation,
    session establishment from a bundle, encrypt/decrypt, ratchet
    serialize/restore), since `libsignal`'s FFI surface is bridge-specific.
  - `dart:ffi` bindings (consider `ffigen`) and per-platform bundling
    (`.so` via Gradle `jniLibs`, `.xcframework` via CocoaPods).
- **Effort:** ~1–2 weeks for a working round-trip on both platforms; more for
  packaging/CI hardening.

### Option B — Dart port (`libsignal_protocol_dart`)
A pure-Dart port of the classical Signal protocol exists.

- **Pros:** no native toolchain; fast to wire behind the existing
  `CryptoService` interface.
- **Cons:** **no post-quantum support** (no PQXDH / ML-KEM / SPQR). Using it
  would silently drop the product's core "post-quantum" claim. Acceptable only
  as a stepping stone to validate the wiring, never as the shipping crypto.

### Option C — Hand-rolled PQXDH (not recommended)
Implementing PQXDH + Double Ratchet + ML-KEM from primitives. Maximum control,
but security-critical crypto written from scratch is the highest-risk path and
should not ship without formal review. Listed for completeness only.

## Recommended sequence

1. **Spike (Option A, Android only):** stand up the Rust shim + one FFI call
   (`generateIdentity`) behind a build flag; prove `.so` loads in the emulator.
2. **Round-trip:** implement `establishSession`/`encrypt`/`decrypt` against the
   real bundle; replace the two-device test's garbled result with a clean
   decrypt. This is the go/no-go milestone.
3. **Ratchet + persistence:** wire session/ratchet state into
   `SecureKeyStore`; cover forward-secrecy and out-of-order delivery (the tests
   already specced in `FRONTEND_TDD_PLAN.md` §5).
4. **iOS:** add the `xcframework` and bundling.
5. **Swap DI:** change `app/lib/core/di.dart` production branch from
   `FakeCryptoService()` to `LibsignalCryptoService()` (the stub already
   implements the interface — `app/lib/services/crypto/libsignal_crypto_service.dart`).
6. **CI:** native build matrix; keep `FakeCryptoService` for unit/widget tests.

## Seam already in place (low integration risk)

- `CryptoService` interface (`app/lib/services/crypto/crypto_service.dart`) is
  the single boundary; nothing else in the app touches crypto.
- `LibsignalCryptoService` stub already conforms to it — only the method bodies
  need real implementations.
- DI swap is one line. Tests keep using the fake.

## Spike results (2026-06-19) — host FFI chain proven

A working spike now lives in `native/diverse_crypto/` (Rust cdylib) with a Dart
binding at `app/lib/services/crypto/native/diverse_crypto_ffi.dart`:

- **Real hybrid key agreement**: X25519 (`x25519-dalek`) + ML-KEM-768
  (`ml-kem`) combined via HKDF-SHA256, with ChaCha20-Poly1305 AEAD.
- **C ABI** (`dc_x25519_keypair`, `dc_mlkem_keypair`, `dc_initiator`,
  `dc_responder`, `dc_aead_encrypt`, `dc_aead_decrypt`) — buffer-oriented so the
  `dart:ffi` binding is trivial.
- **Proven on the Linux host** (`app/test/services/crypto/native_pqxdh_ffi_test.dart`,
  3 tests green): two independent parties derive the **same** key from each
  other's public material, and the exact message that decrypted to garbage under
  `FakeCryptoService` now round-trips correctly through Dart↔Rust FFI. A wrong
  key fails (AEAD integrity).

This de-risks the three hardest integration questions: the FFI marshalling, the
crates (`x25519-dalek` + `ml-kem`) build cleanly, and a real hybrid PQ shared
secret is reproducible across parties.

**Important caveat — this spike is NOT production crypto.** It is a *one-shot*
hybrid ECDH+KEM, not the full PQXDH/Double-Ratchet/SPQR protocol: no triple-DH
over identity+signed+one-time prekeys, no ratchet, no skipped-key handling, no
forward secrecy across messages, and it has not been audited. For shipping,
either (A) bind Signal's audited Rust `libsignal` (preferred — full protocol),
or (B) extend this crate into a complete, reviewed Double Ratchet. Do not ship
the spike as-is.

### Android + app integration — DONE (2026-06-19)

- **Cross-compiled to Android**: installed `rustup` + `x86_64/aarch64-linux-android`
  targets + `cargo-ndk`; built `libdiverse_crypto.so` into
  `app/android/app/src/main/jniLibs/{x86_64,arm64-v8a}/`.
- **Proven on-device** (`app/integration_test/native_crypto_android_test.dart`):
  the `.so` loads from the APK and runs the hybrid handshake on the emulator.
- **Wired into the real app**: `HybridFfiCryptoService`
  (`app/lib/services/crypto/hybrid_ffi_crypto_service.dart`) implements
  `CryptoService` — `generateIdentity` persists private prekeys to
  `SecureKeyStore`; `encrypt` lazily fetches the recipient's bundle, runs the
  initiator handshake, and prepends a handshake header
  (`[ver][ecKeyId][pqKeyId][ephemeral][kemCiphertext]`); `decrypt` loads the
  matching private keys and runs the responder. `di.dart` production branch now
  wires this instead of `FakeCryptoService`.
- **End-to-end on-device proof** (`app/integration_test/real_crypto_e2e_test.dart`):
  Alice and Bob (two real client stacks) onboard with real hybrid keys against
  the live backend; Alice's message relays through the zero-knowledge server and
  Bob decrypts `"Hello-Bob-this-is-Alice-via-PQ-E2EE"` correctly — the exact case
  that was garbage under `FakeCryptoService`.
- **Backend gap fixed**: `GetPrekeyBundle` now falls back to the PQ signed prekey
  when one-time PQ prekeys are exhausted (was returning no PQ component).

### Still required for production

1. **Real protocol, not the spike**: this is still a *one-shot* hybrid handshake
   — no Double Ratchet, no forward secrecy across messages, no skipped-key
   handling, unaudited. Replace with Signal's Rust `libsignal` (Option A) or a
   reviewed full ratchet before shipping. `HybridFfiCryptoService` re-runs the
   handshake per message and has no ratchet state.
2. **iOS**: add an `xcframework` build + bundling (only Android is wired).
3. **Key lifecycle**: prekey rotation, one-time-prekey exhaustion across many
   peers, and ratchet-state persistence/migration.
4. Replace the cosmetic prekey signatures with real signed-prekey signatures the
   recipient verifies.

## Minor dev findings from the E2E run (not blockers)

- **Contact search has no debounce / stale-response cancellation**
  (`app/lib/presentation/contacts/cubit/contacts_cubit.dart`): rapid typing can
  leave a stale "Not on Diverse Chat yet" for a user who *is* registered (the
  lookup itself is correct). Add request sequencing + a short debounce.
- **No message sync on resume:** `ConversationListCubit.load()` (hence
  `SyncMessagesUseCase`) runs on cubit creation, not on app foreground, so a
  message that arrives while the app is backgrounded only appears on next cold
  start. Trigger a sync on `AppLifecycleState.resumed` / WS reconnect.
- Two trivial UI TODOs remain (contact share, in-conversation search).
