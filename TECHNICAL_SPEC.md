# Technical Specification: API, Data Schema & Message Flow

Companion to the Project Brief. All endpoints carry ciphertext or public key material only. Authentication uses a short-lived JWT access token plus a refresh token issued after registration.

## 1. API Endpoint Specification

### Registration & Auth

| Method | Path | Purpose |
|--------|------|---------|
| `POST` | `/v1/accounts/register` | Request verification code for phone/email |
| `POST` | `/v1/accounts/verify` | Confirm code, returns auth tokens |
| `POST` | `/v1/auth/refresh` | Exchange refresh token |
| `DELETE` | `/v1/accounts` | Delete account and all server-side material |

### Key Management

| Method | Path | Purpose |
|--------|------|---------|
| `PUT` | `/v1/keys` | Upload identity key, signed prekeys, one-time prekeys (EC + ML-KEM) |
| `GET` | `/v1/keys/{userId}` | Fetch a recipient's prekey bundle (consumes one one-time prekey of each type) |
| `GET` | `/v1/keys/count` | Check remaining one-time prekeys; replenish when low |

### Messaging

| Method | Path | Purpose |
|--------|------|---------|
| `POST` | `/v1/messages/{recipientId}` | Submit encrypted envelope for delivery |
| `GET` | `/v1/messages` | Pull queued ciphertext (offline catch-up) |
| `WS` | `/v1/ws` | Real-time delivery, receipts, typing indicators (all encrypted) |
| `POST` | `/v1/receipts` | Delivery/read receipts (encrypted) |

### Devices (later multi-device phase)

| Method | Path | Purpose |
|--------|------|---------|
| `GET` | `/v1/devices` | List linked devices |
| `POST` | `/v1/devices` | Link a new device |
| `DELETE` | `/v1/devices/{id}` | Unlink a device |

## 2. Database Schema (PostgreSQL)

```sql
accounts
  id                 uuid PRIMARY KEY
  identifier_hash    text         -- hashed phone/email, never plaintext
  registration_id    integer
  created_at         timestamptz
  last_seen          timestamptz

identity_keys
  account_id         uuid REFERENCES accounts(id)
  public_key         bytea        -- Curve25519 public only

signed_prekeys
  account_id         uuid
  key_id             integer
  ec_public_key      bytea        -- Curve25519
  ec_signature       bytea

pq_signed_prekeys                 -- POST-QUANTUM
  account_id         uuid
  key_id             integer
  kem_public_key     bytea        -- ML-KEM (~1.2 KB), signed by identity key
  signature          bytea

one_time_prekeys
  account_id         uuid
  key_id             integer
  ec_public_key      bytea
  consumed           boolean

pq_one_time_prekeys               -- POST-QUANTUM
  account_id         uuid
  key_id             integer
  kem_public_key     bytea
  consumed           boolean

messages                          -- store-and-forward queue
  id                 uuid PRIMARY KEY
  recipient_id       uuid REFERENCES accounts(id)
  sender_id          uuid         -- nullable if sealed-sender
  envelope           bytea        -- ciphertext, server cannot read
  created_at         timestamptz
  delivered          boolean
```

What is deliberately absent: no message bodies, no plaintext group membership, no private key material. Everything in `envelope` is opaque to the server.

## 3. Detailed Message Send Flow

1. Client A wants to message B for the first time. Calls `GET /v1/keys/{B}`.
2. Server returns B's identity key, current EC signed prekey, one EC one-time prekey, **and** one ML-KEM prekey, marking the one-time keys consumed.
3. Client A runs **PQXDH**: a Curve25519 handshake combined with an ML-KEM encapsulation against B's PQ prekey, mixing both shared secrets into the initial root key and initializing the Double Ratchet + SPQR session.
4. Client A encrypts the message with the derived message key (AES-256-GCM), producing an envelope.
5. Client A `POST`s the envelope. Server queues it and, if B is online, pushes over WebSocket; otherwise sends a contentless push notification.
6. Client B derives the same secret on its side, decrypts, and advances both ratchets. Subsequent messages use ratcheting keys with no further server key lookups.

## 4. Engineering Considerations

- **Prekey exhaustion.** One-time prekeys (both EC and ML-KEM) are consumed per new session. The client must monitor `GET /v1/keys/count` and replenish proactively, or new conversations fall back to the signed prekey only (weaker initial secrecy).
- **Key rotation.** Signed prekeys rotate on a schedule (e.g. weekly). Identity-key changes must trigger a safety-number change warning in the peer's UI.
- **Ratchet state persistence.** Flutter must durably store per-conversation Double Ratchet *and* SPQR state in the encrypted local DB. Losing it breaks decryption of in-flight messages. Handle reinstalls and corruption gracefully.
- **Out-of-order / lost messages.** The Double Ratchet tolerates skipped messages by caching skipped message keys — bound that cache to prevent memory abuse.
- **Sealed sender.** To hide sender identity from the server, A encrypts its identity inside the envelope using B's profile key; the server routes by a delivery token. Adds complexity — reasonable to defer past MVP.
- **Don't hand-roll crypto.** Use `libsignal`, which already ships PQXDH and SPQR. Write end-to-end tests asserting the server never holds a key capable of decryption, and fuzz the envelope parser. The hybrid combination is exactly the layer that benefits most from audited, formally-verified code.
