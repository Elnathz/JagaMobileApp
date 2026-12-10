-- 0003_volcanoes_reports_cycles.sql (WBS 1.11)
-- Public volcano catalogue, immutable report versions, upstream cache/quota,
-- household information cycles and acknowledgements.

CREATE TABLE public_volcanoes (
    id UUID PRIMARY KEY,
    source_key TEXT NOT NULL,
    mode TEXT NOT NULL CHECK (mode IN ('live', 'fixture')),
    name TEXT NOT NULL,
    latitude DOUBLE PRECISION NULL CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
    longitude DOUBLE PRECISION NULL CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180),
    coords_verified BOOLEAN NOT NULL DEFAULT FALSE,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (source_key, mode),
    CONSTRAINT ck_volcano_coords_pair CHECK ((latitude IS NULL) = (longitude IS NULL))
);

CREATE TABLE community_volcanoes (
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    volcano_id UUID NOT NULL REFERENCES public_volcanoes(id) ON DELETE RESTRICT,
    source TEXT NOT NULL,
    linked_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    linked_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (community_id, volcano_id)
);

CREATE TABLE report_versions (
    id UUID PRIMARY KEY,
    volcano_id UUID NOT NULL REFERENCES public_volcanoes(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('live', 'fixture')),
    version_seq BIGINT NOT NULL CHECK (version_seq >= 1),
    source_report_id TEXT NULL,
    source_revision_key TEXT NULL,
    content_hash BYTEA NOT NULL CHECK (octet_length(content_hash) = 32),
    title TEXT NULL,
    level_raw TEXT NULL,
    recommendation_raw TEXT NULL,
    issued_at TIMESTAMPTZ NULL,
    updated_at TIMESTAMPTZ NULL,
    source_url TEXT NULL,
    quality_flags TEXT[] NOT NULL DEFAULT '{}',
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (volcano_id, mode, version_seq)
);
CREATE UNIQUE INDEX uq_report_revision_key ON report_versions(volcano_id, mode, source_revision_key)
    WHERE source_revision_key IS NOT NULL;

CREATE TABLE upstream_cache (
    cache_key TEXT PRIMARY KEY,
    classification TEXT NOT NULL CHECK (classification IN ('live', 'partial', 'stale', 'unavailable', 'invalid')),
    payload_ref JSONB NULL,
    fetched_at TIMESTAMPTZ NULL,
    last_success_at TIMESTAMPTZ NULL,
    expires_at TIMESTAMPTZ NULL,
    last_attempt_at TIMESTAMPTZ NULL,
    error_code TEXT NULL,
    etag TEXT NULL
);

CREATE TABLE upstream_quota (
    credential_fingerprint TEXT NOT NULL,
    bucket TEXT NOT NULL,
    window_kind TEXT NOT NULL CHECK (window_kind IN ('minute', 'day')),
    window_start TIMESTAMPTZ NOT NULL,
    used BIGINT NOT NULL DEFAULT 0 CHECK (used >= 0),
    limit_value BIGINT NOT NULL CHECK (limit_value >= 0),
    next_allowed_at TIMESTAMPTZ NULL,
    PRIMARY KEY (credential_fingerprint, bucket, window_kind, window_start)
);

-- Token itself is never stored in plaintext; only an encrypted reference.
CREATE TABLE upstream_token_state (
    credential_fingerprint TEXT PRIMARY KEY,
    encrypted_token_ref TEXT NULL,
    token_obtained_at TIMESTAMPTZ NULL,
    last_login_attempt_at TIMESTAMPTZ NULL,
    last_login_result TEXT NULL,
    disabled BOOLEAN NOT NULL DEFAULT FALSE
);

CREATE TABLE info_cycles (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    report_version_id UUID NOT NULL REFERENCES report_versions(id) ON DELETE RESTRICT,
    status TEXT NOT NULL CHECK (status IN ('OPEN', 'CLOSED')),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    local_note TEXT NULL CHECK (local_note IS NULL OR char_length(local_note) <= 240),
    opened_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    opened_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    closed_at TIMESTAMPTZ NULL,
    close_reason TEXT NULL,
    superseded_by UUID NULL REFERENCES info_cycles(id) ON DELETE RESTRICT,
    UNIQUE (community_id, id)
);
CREATE UNIQUE INDEX one_open_cycle ON info_cycles(community_id, mode) WHERE status = 'OPEN';

CREATE TABLE cycle_households (
    community_id UUID NOT NULL,
    cycle_id UUID NOT NULL,
    household_id UUID NOT NULL,
    area_id_snapshot UUID NOT NULL,
    area_label_snapshot TEXT NOT NULL,
    household_code_snapshot TEXT NOT NULL,
    PRIMARY KEY (cycle_id, household_id),
    CONSTRAINT fk_cycle_household_cycle FOREIGN KEY (community_id, cycle_id)
        REFERENCES info_cycles(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_cycle_household_household FOREIGN KEY (community_id, household_id)
        REFERENCES households(community_id, id) ON DELETE RESTRICT
);
CREATE INDEX idx_cycle_households_area ON cycle_households(cycle_id, area_id_snapshot);

CREATE TABLE cycle_amendments (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    cycle_id UUID NOT NULL,
    household_id UUID NOT NULL,
    action TEXT NOT NULL CHECK (action IN ('ADD', 'EXCLUDE')),
    reason TEXT NOT NULL,
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_cycle_amendment_cycle FOREIGN KEY (community_id, cycle_id)
        REFERENCES info_cycles(community_id, id) ON DELETE RESTRICT
);

CREATE TABLE acknowledgements (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    cycle_id UUID NOT NULL,
    household_id UUID NOT NULL,
    report_version_id UUID NOT NULL REFERENCES report_versions(id) ON DELETE RESTRICT,
    event_id UUID NOT NULL UNIQUE,
    channel TEXT NOT NULL CHECK (channel IN ('app', 'wa_reply', 'phone', 'radio_reply', 'visit')),
    confirmation_method TEXT NOT NULL CHECK (confirmation_method IN ('self', 'assisted')),
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    task_id UUID NULL,
    client_at TIMESTAMPTZ NULL,
    server_received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_ack_snapshot FOREIGN KEY (cycle_id, household_id)
        REFERENCES cycle_households(cycle_id, household_id) ON DELETE RESTRICT,
    CONSTRAINT fk_ack_cycle FOREIGN KEY (community_id, cycle_id)
        REFERENCES info_cycles(community_id, id) ON DELETE RESTRICT
);
CREATE UNIQUE INDEX one_effective_ack ON acknowledgements(cycle_id, household_id);

CREATE TABLE distribution_logs (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    cycle_id UUID NOT NULL,
    channel TEXT NOT NULL CHECK (channel IN ('app', 'wa_broadcast', 'phone', 'radio', 'visit', 'poster', 'other')),
    distribution_ref TEXT NULL,
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    event_id UUID NULL UNIQUE,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_distribution_cycle FOREIGN KEY (community_id, cycle_id)
        REFERENCES info_cycles(community_id, id) ON DELETE RESTRICT
);
