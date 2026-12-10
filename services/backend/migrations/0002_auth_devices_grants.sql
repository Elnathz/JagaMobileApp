-- 0002_auth_devices_grants.sql (WBS 1.11)
-- Account-to-subject grants, staff capabilities, devices, sessions, leases.

CREATE TABLE account_subjects (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    membership_id UUID NOT NULL,
    household_id UUID NULL,
    resident_id UUID NULL,
    granted_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    revoked_at TIMESTAMPTZ NULL,
    CONSTRAINT ck_account_subject_target CHECK (household_id IS NOT NULL OR resident_id IS NOT NULL),
    CONSTRAINT fk_account_subject_membership FOREIGN KEY (community_id, membership_id)
        REFERENCES memberships(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_account_subject_household FOREIGN KEY (community_id, household_id)
        REFERENCES households(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_account_subject_resident FOREIGN KEY (community_id, resident_id)
        REFERENCES residents(community_id, id) ON DELETE RESTRICT
);
CREATE INDEX idx_account_subjects_membership ON account_subjects(community_id, membership_id) WHERE revoked_at IS NULL;

-- Capability grants scoped to area / site / operation. Sites and operations are
-- created in 0005; FKs for those columns are added there.
CREATE TABLE staff_grants (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    membership_id UUID NOT NULL,
    capability TEXT NOT NULL CHECK (capability IN (
        'verify_whereabouts', 'review_conflict', 'manage_sites', 'manage_operation',
        'manage_roster', 'issue_grants', 'transcribe_paper', 'contingency_record', 'review_priority'
    )),
    area_id UUID NULL,
    site_id UUID NULL,
    operation_id UUID NULL,
    mode TEXT NOT NULL DEFAULT 'operational' CHECK (mode IN ('operational', 'drill')),
    granted_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    granted_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    expires_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL,
    CONSTRAINT fk_staff_grant_membership FOREIGN KEY (community_id, membership_id)
        REFERENCES memberships(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_staff_grant_area FOREIGN KEY (community_id, area_id)
        REFERENCES areas(community_id, id) ON DELETE RESTRICT
);
CREATE INDEX idx_staff_grants_active ON staff_grants(community_id, membership_id, capability) WHERE revoked_at IS NULL;

CREATE TABLE devices (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    membership_id UUID NOT NULL,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    key_id UUID NOT NULL UNIQUE,
    public_key BYTEA NOT NULL UNIQUE CHECK (octet_length(public_key) = 32),
    label TEXT NULL CHECK (label IS NULL OR char_length(label) <= 64),
    status TEXT NOT NULL DEFAULT 'active' CHECK (status IN ('active', 'revoked')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    last_seen_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL,
    UNIQUE (community_id, id),
    CONSTRAINT fk_device_membership FOREIGN KEY (community_id, membership_id)
        REFERENCES memberships(community_id, id) ON DELETE RESTRICT
);

CREATE TABLE refresh_families (
    id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    absolute_expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ NULL,
    revoke_reason TEXT NULL
);

CREATE TABLE sessions (
    id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    membership_id UUID NULL REFERENCES memberships(id) ON DELETE RESTRICT,
    device_id UUID NULL REFERENCES devices(id) ON DELETE RESTRICT,
    family_id UUID NOT NULL REFERENCES refresh_families(id) ON DELETE RESTRICT,
    access_token_hash BYTEA NOT NULL UNIQUE CHECK (octet_length(access_token_hash) = 32),
    access_expires_at TIMESTAMPTZ NOT NULL,
    refresh_token_hash BYTEA NOT NULL UNIQUE CHECK (octet_length(refresh_token_hash) = 32),
    refresh_expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    rotated_at TIMESTAMPTZ NULL,
    revoked_at TIMESTAMPTZ NULL
);
CREATE INDEX idx_sessions_family ON sessions(family_id);

CREATE TABLE leases (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    device_id UUID NOT NULL,
    membership_id UUID NOT NULL,
    scope_epoch BIGINT NOT NULL CHECK (scope_epoch >= 1),
    roster_version BIGINT NOT NULL DEFAULT 1,
    issued_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    signed_claims_hash BYTEA NOT NULL CHECK (octet_length(signed_claims_hash) = 32),
    revoked_at TIMESTAMPTZ NULL,
    CONSTRAINT ck_lease_max_72h CHECK (expires_at > issued_at AND expires_at <= issued_at + INTERVAL '72 hours'),
    CONSTRAINT fk_lease_device FOREIGN KEY (community_id, device_id)
        REFERENCES devices(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_lease_membership FOREIGN KEY (community_id, membership_id)
        REFERENCES memberships(community_id, id) ON DELETE RESTRICT
);
CREATE INDEX idx_leases_device_active ON leases(device_id) WHERE revoked_at IS NULL;

-- Server signing key registry (private key material is NEVER stored in DB).
CREATE TABLE trust_keys (
    key_id UUID PRIMARY KEY,
    purpose TEXT NOT NULL CHECK (purpose IN ('lease_signing')),
    public_key BYTEA NOT NULL CHECK (octet_length(public_key) = 32),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    retired_at TIMESTAMPTZ NULL
);
