-- 0005_sites_operations_whereabouts.sql (WBS 1.11)
-- Sites, evacuation operations with person targets, whereabouts evidence, stays, visitors.

CREATE TABLE sites (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    kind TEXT NOT NULL CHECK (kind IN ('SHELTER', 'ASSEMBLY', 'HEALTH', 'COORDINATION')),
    label TEXT NOT NULL,
    latitude DOUBLE PRECISION NULL CHECK (latitude IS NULL OR latitude BETWEEN -90 AND 90),
    longitude DOUBLE PRECISION NULL CHECK (longitude IS NULL OR longitude BETWEEN -180 AND 180),
    coords_verified BOOLEAN NOT NULL DEFAULT FALSE,
    state TEXT NOT NULL DEFAULT 'unknown' CHECK (state IN ('unknown', 'open', 'limited', 'closed')),
    capacity INTEGER NULL CHECK (capacity IS NULL OR capacity >= 0),
    public_visible BOOLEAN NOT NULL DEFAULT FALSE,
    source TEXT NOT NULL,
    reviewed_at TIMESTAMPTZ NULL,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (community_id, id),
    UNIQUE (community_id, label),
    CONSTRAINT ck_site_coords_pair CHECK ((latitude IS NULL) = (longitude IS NULL))
);

-- Tri-state facilities: NULL = unknown.
CREATE TABLE site_facilities (
    site_id UUID PRIMARY KEY REFERENCES sites(id) ON DELETE RESTRICT,
    accessible BOOLEAN NULL,
    water BOOLEAN NULL,
    toilet BOOLEAN NULL,
    health_post BOOLEAN NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE site_status_history (
    id UUID PRIMARY KEY,
    site_id UUID NOT NULL REFERENCES sites(id) ON DELETE RESTRICT,
    state TEXT NOT NULL CHECK (state IN ('unknown', 'open', 'limited', 'closed')),
    capacity INTEGER NULL CHECK (capacity IS NULL OR capacity >= 0),
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    source TEXT NOT NULL,
    recorded_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE operations (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    volcano_id UUID NOT NULL REFERENCES public_volcanoes(id) ON DELETE RESTRICT,
    authority_ref TEXT NOT NULL CHECK (char_length(authority_ref) BETWEEN 1 AND 128),
    authority_source TEXT NOT NULL,
    authority_issued_at TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'DRAFT' CHECK (status IN ('DRAFT', 'OPEN', 'CLOSED')),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    opened_at TIMESTAMPTZ NULL,
    closed_at TIMESTAMPTZ NULL,
    close_reason TEXT NULL,
    UNIQUE (community_id, id),
    UNIQUE (community_id, mode, id)
);
CREATE UNIQUE INDEX one_open_operation ON operations(community_id, mode) WHERE status = 'OPEN';

ALTER TABLE staff_grants
    ADD CONSTRAINT fk_staff_grant_site FOREIGN KEY (community_id, site_id)
        REFERENCES sites(community_id, id) ON DELETE RESTRICT,
    ADD CONSTRAINT fk_staff_grant_operation FOREIGN KEY (community_id, operation_id)
        REFERENCES operations(community_id, id) ON DELETE RESTRICT;

CREATE TABLE operation_sites (
    community_id UUID NOT NULL,
    operation_id UUID NOT NULL,
    site_id UUID NOT NULL,
    PRIMARY KEY (operation_id, site_id),
    CONSTRAINT fk_op_site_op FOREIGN KEY (community_id, operation_id)
        REFERENCES operations(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_op_site_site FOREIGN KEY (community_id, site_id)
        REFERENCES sites(community_id, id) ON DELETE RESTRICT
);

CREATE TABLE operation_targets (
    community_id UUID NOT NULL,
    operation_id UUID NOT NULL,
    resident_id UUID NOT NULL,
    household_id_snapshot UUID NOT NULL,
    area_id_snapshot UUID NOT NULL,
    in_initial_snapshot BOOLEAN NOT NULL DEFAULT TRUE,
    excluded_at TIMESTAMPTZ NULL,
    PRIMARY KEY (operation_id, resident_id),
    CONSTRAINT fk_target_op FOREIGN KEY (community_id, operation_id)
        REFERENCES operations(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_target_resident FOREIGN KEY (community_id, resident_id)
        REFERENCES residents(community_id, id) ON DELETE RESTRICT
);

CREATE TABLE target_amendments (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    operation_id UUID NOT NULL,
    resident_id UUID NOT NULL,
    action TEXT NOT NULL CHECK (action IN ('ADD', 'EXCLUDE')),
    reason TEXT NOT NULL,
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_target_amend_op FOREIGN KEY (community_id, operation_id)
        REFERENCES operations(community_id, id) ON DELETE RESTRICT
);

CREATE TABLE whereabouts_observations (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    operation_id UUID NOT NULL,
    resident_id UUID NOT NULL,
    kind TEXT NOT NULL CHECK (kind IN (
        'REPORTED_HOME', 'REPORTED_ELSEWHERE', 'REPORTED_IN_TRANSIT',
        'VERIFIED_DEPARTED', 'VERIFIED_ASSEMBLY', 'VERIFIED_SHELTER', 'VERIFIED_ELSEWHERE',
        'VERIFIED_CHECKED_OUT', 'VERIFIED_RETURNED'
    )),
    site_id UUID NULL,
    area_id UUID NULL,
    method TEXT NOT NULL CHECK (method IN ('self_report', 'family_report', 'officer_physical', 'trusted_counterpart', 'paper_transcribed')),
    observer_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    event_id UUID NULL UNIQUE,
    evidence_ref TEXT NULL,
    observed_at TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_wb_target FOREIGN KEY (operation_id, resident_id)
        REFERENCES operation_targets(operation_id, resident_id) ON DELETE RESTRICT,
    CONSTRAINT fk_wb_op FOREIGN KEY (community_id, operation_id)
        REFERENCES operations(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_wb_site FOREIGN KEY (community_id, site_id)
        REFERENCES sites(community_id, id) ON DELETE RESTRICT
);
CREATE INDEX idx_wb_person ON whereabouts_observations(operation_id, resident_id, observed_at);

CREATE TABLE person_operation_state (
    community_id UUID NOT NULL,
    operation_id UUID NOT NULL,
    resident_id UUID NOT NULL,
    status TEXT NOT NULL DEFAULT 'UNKNOWN' CHECK (status IN (
        'UNKNOWN', 'REPORTED_HOME', 'REPORTED_ELSEWHERE', 'REPORTED_IN_TRANSIT',
        'VERIFIED_DEPARTED', 'VERIFIED_ASSEMBLY', 'VERIFIED_SHELTER', 'VERIFIED_ELSEWHERE',
        'VERIFIED_CHECKED_OUT', 'VERIFIED_RETURNED'
    )),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    last_verified_observation_id UUID NULL REFERENCES whereabouts_observations(id) ON DELETE RESTRICT,
    latest_report_observation_id UUID NULL REFERENCES whereabouts_observations(id) ON DELETE RESTRICT,
    conflict BOOLEAN NOT NULL DEFAULT FALSE,
    as_of TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (operation_id, resident_id),
    CONSTRAINT fk_pos_target FOREIGN KEY (operation_id, resident_id)
        REFERENCES operation_targets(operation_id, resident_id) ON DELETE RESTRICT
);

CREATE TABLE shelter_stays (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    operation_id UUID NOT NULL,
    resident_id UUID NOT NULL,
    site_id UUID NOT NULL,
    arrival_observation_id UUID NOT NULL REFERENCES whereabouts_observations(id) ON DELETE RESTRICT,
    checkout_observation_id UUID NULL REFERENCES whereabouts_observations(id) ON DELETE RESTRICT,
    opened_at TIMESTAMPTZ NOT NULL,
    checked_out_at TIMESTAMPTZ NULL,
    CONSTRAINT fk_stay_target FOREIGN KEY (operation_id, resident_id)
        REFERENCES operation_targets(operation_id, resident_id) ON DELETE RESTRICT,
    CONSTRAINT fk_stay_site FOREIGN KEY (community_id, site_id)
        REFERENCES sites(community_id, id) ON DELETE RESTRICT
);
CREATE UNIQUE INDEX one_active_stay ON shelter_stays(operation_id, resident_id) WHERE checked_out_at IS NULL;

CREATE TABLE visitors (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    operation_id UUID NULL,
    journal_id UUID NULL,
    site_id UUID NOT NULL,
    minimal_label TEXT NOT NULL CHECK (char_length(minimal_label) BETWEEN 1 AND 64),
    observation_code TEXT NOT NULL,
    observer_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    event_id UUID NULL UNIQUE,
    observed_at TIMESTAMPTZ NOT NULL,
    status TEXT NOT NULL DEFAULT 'UNMATCHED' CHECK (status IN ('UNMATCHED', 'MATCHED', 'NO_MATCH')),
    CONSTRAINT ck_visitor_context CHECK (operation_id IS NOT NULL OR journal_id IS NOT NULL),
    CONSTRAINT fk_visitor_site FOREIGN KEY (community_id, site_id)
        REFERENCES sites(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_visitor_op FOREIGN KEY (community_id, operation_id)
        REFERENCES operations(community_id, id) ON DELETE RESTRICT
);

CREATE TABLE visitor_matches (
    id UUID PRIMARY KEY,
    visitor_id UUID NOT NULL REFERENCES visitors(id) ON DELETE RESTRICT,
    resident_id UUID NULL REFERENCES residents(id) ON DELETE RESTRICT,
    decision TEXT NOT NULL CHECK (decision IN ('MATCH', 'NO_MATCH')),
    reason TEXT NOT NULL,
    reviewer_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    target_amendment_id UUID NULL REFERENCES target_amendments(id) ON DELETE RESTRICT,
    decided_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT ck_match_requires_resident CHECK (decision <> 'MATCH' OR resident_id IS NOT NULL)
);
