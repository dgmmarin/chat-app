# Project Brief: Post-Quantum End-to-End Encrypted Messaging App

## 1. Overview

A privacy-first messaging application where all messages and chats are encrypted on-device. The backend never has access to plaintext — it stores and routes only ciphertext. Modeled on Signal's security guarantees, hardened against future quantum adversaries through hybrid post-quantum cryptography.

## 2. Tech Stack

| Layer | Choice |
|-------|--------|
| Frontend | Flutter (iOS, Android, optional desktop) |
| Backend | Go (Golang) |
| Transport | HTTPS/TLS + WebSockets for real-time delivery |
| Datastore | PostgreSQL (encrypted blobs, metadata), Redis (presence, queues) |
| Crypto core | `libsignal` (Rust core, FFI bindings) |

## 3. Core Security Principle

The server is a **zero-knowledge relay**. It stores public keys, encrypted payloads, and minimal routing metadata. Private keys and message plaintext exist only on client devices. Compromise of the backend must not expose message content.

## 4. Cryptographic Design (Post-Quantum, Hybrid)

**Threat model addressed:** "Harvest now, decrypt later" — an adversary recording ciphertext today to decrypt once quantum computers mature.

The design uses **hybrid cryptography** throughout: every shared secret is derived from a classical elliptic-curve operation **and** a post-quantum KEM, combined through a KDF. An attacker must break *both* to win, so the system is never weaker than the classical-only version. Hybrid security is a conservative design — it benefits from widely deployed elliptic-curve cryptography as a fallback rather than relying solely on the newer post-quantum solution.

### Two layers of PQ protection

1. **Initial key agreement — PQXDH** (replaces X3DH). Combines elliptic-curve cryptography with a post-quantum key encapsulation mechanism (KEM) to derive the initial shared secret. The KEM is **ML-KEM** (NIST-standardized, derived from Kyber). At session setup, the sender performs both a Curve25519 handshake and an ML-KEM encapsulation against the recipient's PQ prekey, mixing both secrets into the initial root key.

2. **Ongoing ratchet — SPQR** (Sparse Post-Quantum Ratchet). PQXDH alone only protects the handshake; if a device's state later leaks, subsequent Double-Ratchet messages revert to ECC-only and become harvest-vulnerable again. SPQR runs a post-quantum KEM ratchet in parallel with the classic Double Ratchet, continuously mixing fresh PQ secrets into the encryption keys — restoring post-quantum forward secrecy and post-compromise security across the whole conversation.

### Primitives

- **Identity keys:** Long-term Curve25519 keypair per user, generated on-device.
- **Prekeys:** Signed prekeys + batch of one-time prekeys, in both EC and ML-KEM variants.
- **Message encryption:** Per-message keys via Double Ratchet + SPQR; AES-256-GCM or ChaCha20-Poly1305 for payload.
- **Symmetric layer is already quantum-safe:** 256-bit keys remain secure against Grover's algorithm (effective strength halved to ~128-bit). No change needed.
- **Group messaging:** Sender Keys model for scalable group encryption.

### Important caveats

- **Authentication remains classical.** PQXDH does not protect against *active* quantum attackers — one with a quantum computer able to compute discrete logs could impersonate a user by deriving the secret behind their elliptic-curve identity key. The PQ layers defend confidentiality against passive harvesting, not active impersonation by a future quantum adversary. A fully PQ identity/signature scheme is an open area; plan for it but don't expect it from libsignal today.
- **Bandwidth cost.** ML-KEM keys and ciphertexts are large (roughly a 1,184-byte public key + 1,088-byte ciphertext vs. a few dozen bytes for Diffie-Hellman). SPQR mitigates this by chunking PQ key material across message headers, but budget for heavier prekey bundles and larger envelopes.

## 5. Backend Responsibilities (Go)

- User registration and phone/email verification (no plaintext message access).
- Public key + prekey bundle storage and distribution (EC and ML-KEM).
- Encrypted message queueing and delivery (store-and-forward for offline users).
- WebSocket fan-out for online delivery and read receipts (encrypted).
- Push notification triggers (notify only — no content).
- Rate limiting, abuse prevention, account management.

## 6. Frontend Responsibilities (Flutter)

- On-device key generation and secure storage (Keychain / Keystore via `flutter_secure_storage`).
- All encryption/decryption locally before send / after receive.
- Session, ratchet, and SPQR state management per conversation.
- Safety-number / key-fingerprint verification UI.
- Local encrypted database (SQLCipher) for message history.

## 7. Key Data Flows

1. **Registration:** Client generates identity keys → uploads public keys + prekey bundle (EC + ML-KEM) → server stores them.
2. **Start conversation:** Sender fetches recipient's prekey bundle → runs PQXDH (Curve25519 handshake + ML-KEM encapsulation) → establishes session → encrypts message → server relays ciphertext.
3. **Messaging:** Each message advances the Double Ratchet and the SPQR ratchet; server only sees encrypted envelopes + routing metadata.
4. **Offline delivery:** Server queues ciphertext until recipient reconnects.

## 8. Privacy & Hardening

- Minimize stored metadata; consider sealed-sender to hide sender identity from the server.
- No plaintext logging anywhere in the backend pipeline.
- Optional disappearing messages (client-enforced TTL).
- Encrypted backups protected by a user passphrase.
- Reproducible builds and independent security audit before launch.

## 9. MVP Scope

1-to-1 encrypted text messaging, registration/key exchange (PQXDH), offline delivery, and safety-number verification.

**Out of scope (Phase 1):** group chats, attachments, voice/video calls, multi-device sync. Each adds significant cryptographic complexity and deserves a dedicated phase.

## 10. Suggested Build Sequence

1. Registration + key upload/fetch (Go backend, thin Flutter client).
2. PQXDH session setup via libsignal, validated with two test clients exchanging one message.
3. Store-and-forward queue + WebSocket live delivery.
4. SPQR ongoing ratchet, safety-number verification UI, prekey replenishment.
5. Later phases: media, groups, multi-device.
