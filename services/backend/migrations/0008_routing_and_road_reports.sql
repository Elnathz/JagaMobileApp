-- 0008_routing_and_road_reports.sql (WBS 2.19 & 2.20 — JAGA v0.6)
-- Published corridor graphs (operational/drill isolated), nodes, segments,
-- authenticated road reports (PENDING -> VERIFIED | REJECTED), and authoritative
-- road restrictions with routing_revision invalidation.

CREATE TABLE routing_graphs (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    community_slug TEXT NOT NULL,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    graph_version BIGINT NOT NULL DEFAULT 1 CHECK (graph_version >= 1),
    routing_revision BIGINT NOT NULL DEFAULT 1 CHECK (routing_revision >= 1),
    source_ref TEXT NOT NULL,
    published BOOLEAN NOT NULL DEFAULT TRUE,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (community_id, mode),
    UNIQUE (community_slug, mode)
);

CREATE TABLE road_nodes (
    id UUID PRIMARY KEY,
    graph_id UUID NOT NULL REFERENCES routing_graphs(id) ON DELETE RESTRICT,
    label TEXT NOT NULL,
    kind TEXT NOT NULL,
    lat DOUBLE PRECISION NOT NULL CHECK (lat BETWEEN -90 AND 90),
    lon DOUBLE PRECISION NOT NULL CHECK (lon BETWEEN -180 AND 180),
    site_id UUID NULL REFERENCES sites(id) ON DELETE RESTRICT,
    manual_start_allowed BOOLEAN NOT NULL DEFAULT TRUE
);
CREATE INDEX idx_road_nodes_graph ON road_nodes(graph_id);

CREATE TABLE road_segments (
    id UUID PRIMARY KEY,
    graph_id UUID NOT NULL REFERENCES routing_graphs(id) ON DELETE RESTRICT,
    from_node_id UUID NOT NULL REFERENCES road_nodes(id) ON DELETE RESTRICT,
    to_node_id UUID NOT NULL REFERENCES road_nodes(id) ON DELETE RESTRICT,
    geometry JSONB NOT NULL,
    length_m BIGINT NOT NULL CHECK (length_m >= 1),
    direction TEXT NOT NULL CHECK (direction IN ('ONE_WAY', 'TWO_WAY')),
    travel_profiles TEXT[] NOT NULL,
    source_ref TEXT NOT NULL,
    CONSTRAINT ck_road_segment_endpoints CHECK (from_node_id <> to_node_id)
);
CREATE INDEX idx_road_segments_graph ON road_segments(graph_id);

CREATE TABLE road_reports (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    graph_id UUID NOT NULL REFERENCES routing_graphs(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    graph_version BIGINT NOT NULL CHECK (graph_version >= 1),
    segment_id UUID NOT NULL REFERENCES road_segments(id) ON DELETE RESTRICT,
    reporter_account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    reporter_membership_id UUID NOT NULL REFERENCES memberships(id) ON DELETE RESTRICT,
    idempotency_key UUID NOT NULL,
    request_hash BYTEA NOT NULL CHECK (octet_length(request_hash) = 32),
    category TEXT NOT NULL CHECK (category IN ('CLOSED', 'PARTIAL', 'HAZARD', 'OTHER')),
    direction TEXT NULL CHECK (direction IS NULL OR direction IN ('ONE_WAY', 'TWO_WAY')),
    profile TEXT NULL CHECK (profile IS NULL OR profile IN ('WALK', 'WHEELCHAIR', 'MOTORCYCLE', 'CAR', 'EVAC_VEHICLE')),
    observed_at TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    state TEXT NOT NULL DEFAULT 'PENDING' CHECK (state IN ('PENDING', 'VERIFIED', 'REJECTED')),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    note TEXT NULL CHECK (note IS NULL OR char_length(note) <= 240),
    verified_by UUID NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    verified_at TIMESTAMPTZ NULL,
    verify_reason TEXT NULL CHECK (verify_reason IS NULL OR char_length(verify_reason) <= 240),
    verify_idempotency_key UUID NULL,
    verify_request_hash BYTEA NULL CHECK (verify_request_hash IS NULL OR octet_length(verify_request_hash) = 32),
    verify_response_snapshot JSONB NULL,
    UNIQUE (community_id, reporter_account_id, idempotency_key)
);
CREATE INDEX idx_road_reports_queue ON road_reports(community_id, mode, state, received_at DESC);

CREATE TABLE road_restrictions (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    graph_id UUID NOT NULL REFERENCES routing_graphs(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    segment_id UUID NOT NULL REFERENCES road_segments(id) ON DELETE RESTRICT,
    source_report_id UUID NULL REFERENCES road_reports(id) ON DELETE RESTRICT,
    direction TEXT NULL CHECK (direction IS NULL OR direction IN ('ONE_WAY', 'TWO_WAY')),
    profile TEXT NULL CHECK (profile IS NULL OR profile IN ('WALK', 'WHEELCHAIR', 'MOTORCYCLE', 'CAR', 'EVAC_VEHICLE')),
    state TEXT NOT NULL CHECK (state IN ('CLOSED', 'LIMITED', 'UNKNOWN', 'OPEN_REVIEWED')),
    effective_from TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    review_due TIMESTAMPTZ NULL,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    reason TEXT NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 240),
    source_ref TEXT NULL CHECK (source_ref IS NULL OR char_length(source_ref) <= 120),
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_road_restrictions_active ON road_restrictions(graph_id, segment_id) WHERE active = TRUE;

-- Allow durable inbox items for verified road restriction / route invalidation notices.
ALTER TABLE inbox_items DROP CONSTRAINT IF EXISTS inbox_items_kind_check;
ALTER TABLE inbox_items
    ADD CONSTRAINT inbox_items_kind_check
    CHECK (kind IN ('report_version', 'cycle_change', 'operation_change', 'assignment', 'review', 'road_restriction'));

-- Allow explicit delegated capability for road report verification.
ALTER TABLE staff_grants DROP CONSTRAINT IF EXISTS staff_grants_capability_check;
ALTER TABLE staff_grants
    ADD CONSTRAINT staff_grants_capability_check
    CHECK (capability IN (
        'verify_whereabouts', 'review_conflict', 'manage_sites', 'manage_operation',
        'manage_roster', 'issue_grants', 'transcribe_paper', 'contingency_record',
        'review_priority', 'verify_road_report'
    ));
