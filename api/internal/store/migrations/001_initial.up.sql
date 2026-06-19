CREATE EXTENSION IF NOT EXISTS "uuid-ossp";

CREATE TABLE accounts (
    id              uuid        PRIMARY KEY DEFAULT uuid_generate_v4(),
    identifier_hash text        NOT NULL UNIQUE,
    registration_id integer     NOT NULL,
    created_at      timestamptz NOT NULL DEFAULT NOW(),
    last_seen       timestamptz
);

CREATE TABLE identity_keys (
    account_id uuid  NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    public_key bytea NOT NULL,
    PRIMARY KEY (account_id)
);

CREATE TABLE signed_prekeys (
    account_id    uuid        NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    key_id        integer     NOT NULL,
    ec_public_key bytea       NOT NULL,
    ec_signature  bytea       NOT NULL,
    created_at    timestamptz NOT NULL DEFAULT NOW(),
    PRIMARY KEY (account_id, key_id)
);

CREATE TABLE pq_signed_prekeys (
    account_id     uuid        NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    key_id         integer     NOT NULL,
    kem_public_key bytea       NOT NULL,
    signature      bytea       NOT NULL,
    created_at     timestamptz NOT NULL DEFAULT NOW(),
    PRIMARY KEY (account_id, key_id)
);

CREATE TABLE one_time_prekeys (
    id            bigserial   PRIMARY KEY,
    account_id    uuid        NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    key_id        integer     NOT NULL,
    ec_public_key bytea       NOT NULL,
    consumed      boolean     NOT NULL DEFAULT FALSE,
    created_at    timestamptz NOT NULL DEFAULT NOW(),
    UNIQUE (account_id, key_id)
);

CREATE TABLE pq_one_time_prekeys (
    id             bigserial   PRIMARY KEY,
    account_id     uuid        NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    key_id         integer     NOT NULL,
    kem_public_key bytea       NOT NULL,
    consumed       boolean     NOT NULL DEFAULT FALSE,
    created_at     timestamptz NOT NULL DEFAULT NOW(),
    UNIQUE (account_id, key_id)
);

CREATE TABLE messages (
    id           uuid        PRIMARY KEY DEFAULT uuid_generate_v4(),
    recipient_id uuid        NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    sender_id    uuid,
    envelope     bytea       NOT NULL,
    msg_type     integer     NOT NULL DEFAULT 0,
    delivered    boolean     NOT NULL DEFAULT FALSE,
    created_at   timestamptz NOT NULL DEFAULT NOW()
);

CREATE INDEX messages_recipient_pending ON messages (recipient_id, created_at)
    WHERE NOT delivered;

CREATE TABLE pending_verifications (
    identifier_hash text        PRIMARY KEY,
    code            text        NOT NULL,
    transport       text        NOT NULL,
    expires_at      timestamptz NOT NULL,
    created_at      timestamptz NOT NULL DEFAULT NOW()
);

CREATE TABLE refresh_tokens (
    token_hash  text        PRIMARY KEY,
    account_id  uuid        NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    expires_at  timestamptz NOT NULL,
    created_at  timestamptz NOT NULL DEFAULT NOW()
);
