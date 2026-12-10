-- 0001_init_core.sql
-- Initial foundational tables for JAGA v0.5 (WBS 1.02)

CREATE TABLE IF NOT EXISTS communities (
    id UUID PRIMARY KEY,
    label TEXT NOT NULL UNIQUE,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    next_change_seq BIGINT NOT NULL DEFAULT 0 CHECK (next_change_seq >= 0),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS areas (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    parent_id UUID NULL,
    kind TEXT NOT NULL CHECK (kind IN ('DESA', 'DUSUN', 'RW', 'RT')),
    label TEXT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (community_id, id),
    UNIQUE (community_id, label)
);

ALTER TABLE areas
    ADD CONSTRAINT fk_areas_parent_scope
    FOREIGN KEY (community_id, parent_id)
    REFERENCES areas(community_id, id)
    ON DELETE RESTRICT;

CREATE TABLE IF NOT EXISTS households (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    area_id UUID NOT NULL,
    local_code TEXT NOT NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    roster_verified_at TIMESTAMPTZ NULL,
    roster_source TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (community_id, id),
    UNIQUE (community_id, area_id, local_code),
    CONSTRAINT fk_households_area_scope
        FOREIGN KEY (community_id, area_id)
        REFERENCES areas(community_id, id)
        ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS residents (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    household_id UUID NOT NULL,
    display_name TEXT NOT NULL,
    age_band TEXT NULL CHECK (age_band IN ('INFANT', 'CHILD', 'ADULT', 'ELDERLY')),
    active BOOLEAN NOT NULL DEFAULT TRUE,
    assessed_at TIMESTAMPTZ NULL,
    assessed_source TEXT NULL,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (community_id, id),
    CONSTRAINT fk_residents_household_scope
        FOREIGN KEY (community_id, household_id)
        REFERENCES households(community_id, id)
        ON DELETE RESTRICT
);

CREATE TABLE IF NOT EXISTS accounts (
    id UUID PRIMARY KEY,
    username_norm TEXT NOT NULL UNIQUE,
    password_hash TEXT NOT NULL,
    must_change_password BOOLEAN NOT NULL DEFAULT TRUE,
    disabled BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE IF NOT EXISTS memberships (
    id UUID PRIMARY KEY,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    role TEXT NOT NULL CHECK (role IN ('resident', 'volunteer', 'coordinator')),
    area_id UUID NULL,
    household_id UUID NULL,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    scope_epoch BIGINT NOT NULL DEFAULT 1 CHECK (scope_epoch >= 1),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (account_id, community_id),
    UNIQUE (community_id, id),
    CONSTRAINT fk_memberships_area_scope
        FOREIGN KEY (community_id, area_id)
        REFERENCES areas(community_id, id)
        ON DELETE RESTRICT,
    CONSTRAINT fk_memberships_household_scope
        FOREIGN KEY (community_id, household_id)
        REFERENCES households(community_id, id)
        ON DELETE RESTRICT
);
