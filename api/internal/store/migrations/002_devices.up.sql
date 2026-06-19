CREATE TABLE devices (
    id           serial      PRIMARY KEY,
    account_id   uuid        NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    name         text        NOT NULL,
    identity_key bytea       NOT NULL,
    created_at   timestamptz NOT NULL DEFAULT NOW(),
    last_seen    timestamptz
);

CREATE INDEX devices_account ON devices (account_id);
