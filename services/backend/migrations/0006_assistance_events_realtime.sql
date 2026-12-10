-- 0006_assistance_events_realtime.sql (WBS 1.11)
-- Help/tasks, follow-up cases, contingency journals, handovers, signed event
-- ledger + receipts, review cases, change feed, inbox and audit.

CREATE TABLE help_requests (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    subject_kind TEXT NOT NULL CHECK (subject_kind IN ('household', 'resident')),
    household_id UUID NULL,
    resident_id UUID NULL,
    cycle_id UUID NULL,
    operation_id UUID NULL,
    category TEXT NOT NULL CHECK (category IN ('mobility', 'information_access', 'transport', 'escort', 'other')),
    status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'ASSIGNED', 'IN_PROGRESS', 'RESOLVED', 'CANCELLED')),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_event_id UUID NOT NULL UNIQUE,
    close_reason TEXT NULL,
    resolved_by UUID NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (community_id, id),
    CONSTRAINT ck_help_subject CHECK (
        (subject_kind = 'household' AND household_id IS NOT NULL AND resident_id IS NULL)
        OR (subject_kind = 'resident' AND resident_id IS NOT NULL)
    ),
    CONSTRAINT ck_help_context CHECK (cycle_id IS NOT NULL OR operation_id IS NOT NULL),
    CONSTRAINT fk_help_household FOREIGN KEY (community_id, household_id)
        REFERENCES households(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_help_resident FOREIGN KEY (community_id, resident_id)
        REFERENCES residents(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_help_cycle FOREIGN KEY (community_id, cycle_id)
        REFERENCES info_cycles(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_help_op FOREIGN KEY (community_id, operation_id)
        REFERENCES operations(community_id, id) ON DELETE RESTRICT
);
CREATE INDEX idx_help_scope_status ON help_requests(community_id, mode, status);

CREATE TABLE tasks (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    kind TEXT NOT NULL CHECK (kind IN ('ASSISTANCE', 'OUTREACH', 'EVAC_SUPPORT')),
    request_id UUID NULL,
    subject_kind TEXT NOT NULL CHECK (subject_kind IN ('household', 'resident')),
    household_id UUID NULL,
    resident_id UUID NULL,
    cycle_id UUID NULL,
    operation_id UUID NULL,
    assignee_membership_id UUID NOT NULL,
    status TEXT NOT NULL DEFAULT 'ASSIGNED' CHECK (status IN ('ASSIGNED', 'IN_PROGRESS', 'OUTCOME_RECORDED', 'REVIEWED', 'CANCELLED')),
    outcome TEXT NULL CHECK (outcome IS NULL OR outcome IN ('DELIVERED', 'ASSISTED', 'UNREACHABLE', 'FOLLOW_UP_REQUIRED')),
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    replaces_task_id UUID NULL REFERENCES tasks(id) ON DELETE RESTRICT,
    cancel_reason TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (community_id, id),
    CONSTRAINT ck_task_kind_request CHECK (
        (kind = 'ASSISTANCE' AND request_id IS NOT NULL) OR (kind <> 'ASSISTANCE' AND request_id IS NULL)
    ),
    CONSTRAINT ck_task_subject CHECK (
        (subject_kind = 'household' AND household_id IS NOT NULL) OR (subject_kind = 'resident' AND resident_id IS NOT NULL)
    ),
    CONSTRAINT fk_task_request FOREIGN KEY (community_id, request_id)
        REFERENCES help_requests(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_task_assignee FOREIGN KEY (community_id, assignee_membership_id)
        REFERENCES memberships(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_task_cycle FOREIGN KEY (community_id, cycle_id)
        REFERENCES info_cycles(community_id, id) ON DELETE RESTRICT,
    CONSTRAINT fk_task_op FOREIGN KEY (community_id, operation_id)
        REFERENCES operations(community_id, id) ON DELETE RESTRICT
);
CREATE UNIQUE INDEX uq_active_assistance_task ON tasks(community_id, request_id)
    WHERE request_id IS NOT NULL AND status IN ('ASSIGNED', 'IN_PROGRESS');
CREATE UNIQUE INDEX uq_active_outreach_task ON tasks(community_id, cycle_id, household_id)
    WHERE kind = 'OUTREACH' AND status IN ('ASSIGNED', 'IN_PROGRESS');
CREATE INDEX idx_tasks_assignee ON tasks(community_id, assignee_membership_id, status);

ALTER TABLE acknowledgements
    ADD CONSTRAINT fk_ack_task FOREIGN KEY (task_id) REFERENCES tasks(id) ON DELETE RESTRICT;

CREATE TABLE followup_cases (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    context_id UUID NOT NULL,
    subject_kind TEXT NOT NULL CHECK (subject_kind IN ('household', 'resident', 'visitor')),
    subject_id UUID NOT NULL,
    reason_kind TEXT NOT NULL CHECK (reason_kind IN ('info_gap', 'unmet_need', 'conflict', 'stale_report', 'unlisted_visitor', 'unverified_target')),
    status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'ASSIGNED', 'IN_REVIEW', 'CLOSED')),
    pic_membership_id UUID NULL,
    due_at TIMESTAMPTZ NULL,
    task_id UUID NULL REFERENCES tasks(id) ON DELETE RESTRICT,
    close_reason TEXT NULL,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_followup_pic FOREIGN KEY (community_id, pic_membership_id)
        REFERENCES memberships(community_id, id) ON DELETE RESTRICT
);
CREATE UNIQUE INDEX one_active_case ON followup_cases(community_id, mode, context_id, subject_kind, subject_id, reason_kind)
    WHERE status <> 'CLOSED';

CREATE TABLE case_actions (
    id UUID PRIMARY KEY,
    case_id UUID NOT NULL REFERENCES followup_cases(id) ON DELETE RESTRICT,
    action TEXT NOT NULL,
    reason TEXT NULL,
    outcome TEXT NULL,
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE contingency_journals (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    authority_ref TEXT NOT NULL,
    authority_source TEXT NOT NULL,
    authority_observed_at TIMESTAMPTZ NOT NULL,
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    status TEXT NOT NULL DEFAULT 'PROVISIONAL' CHECK (status IN ('PROVISIONAL', 'MAPPED', 'REJECTED')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE journal_mappings (
    id UUID PRIMARY KEY,
    journal_id UUID NOT NULL REFERENCES contingency_journals(id) ON DELETE RESTRICT,
    operation_id UUID NOT NULL REFERENCES operations(id) ON DELETE RESTRICT,
    approved_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    reason TEXT NOT NULL,
    approved_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (journal_id)
);

ALTER TABLE visitors
    ADD CONSTRAINT fk_visitor_journal FOREIGN KEY (journal_id) REFERENCES contingency_journals(id) ON DELETE RESTRICT;

CREATE TABLE handovers (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    operation_id UUID NULL REFERENCES operations(id) ON DELETE RESTRICT,
    site_id UUID NULL REFERENCES sites(id) ON DELETE RESTRICT,
    outgoing_actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    incoming_actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    pending_manifest JSONB NOT NULL DEFAULT '[]',
    unresolved_case_ids UUID[] NOT NULL DEFAULT '{}',
    status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'ACKNOWLEDGED', 'REVIEW')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    acknowledged_at TIMESTAMPTZ NULL,
    CONSTRAINT ck_handover_actors CHECK (outgoing_actor_id <> incoming_actor_id)
);

-- Immutable signed event ledger (JAGA2). Original bytes never rewritten.
CREATE TABLE events (
    event_id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    type TEXT NOT NULL CHECK (type IN (
        'ACK_RECEIVED', 'HELP_REQUESTED', 'TASK_STARTED', 'TASK_OUTCOME', 'DISTRIBUTION_RECORDED',
        'WHEREABOUTS_REPORTED', 'WHEREABOUTS_VERIFIED', 'STAY_CHECKED_OUT', 'VISITOR_OBSERVED',
        'NEED_OBSERVED', 'CONTINGENCY_OBSERVED', 'HANDOVER_OBSERVED'
    )),
    schema_version SMALLINT NOT NULL CHECK (schema_version = 2),
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    relay_actor_id UUID NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    device_id UUID NOT NULL REFERENCES devices(id) ON DELETE RESTRICT,
    key_id UUID NOT NULL,
    lease_id UUID NOT NULL REFERENCES leases(id) ON DELETE RESTRICT,
    subject_kind TEXT NOT NULL,
    subject_id UUID NOT NULL,
    canonical_hash BYTEA NOT NULL CHECK (octet_length(canonical_hash) = 32),
    signed_body BYTEA NOT NULL CHECK (octet_length(signed_body) <= 1024),
    signature BYTEA NOT NULL CHECK (octet_length(signature) = 64),
    occurred_at TIMESTAMPTZ NOT NULL,
    received_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_events_actor ON events(community_id, actor_id, received_at);

CREATE TABLE receipts (
    event_id UUID PRIMARY KEY REFERENCES events(event_id) ON DELETE RESTRICT,
    canonical_hash BYTEA NOT NULL CHECK (octet_length(canonical_hash) = 32),
    result TEXT NOT NULL CHECK (result IN ('accepted', 'review_required', 'rejected')),
    applied BOOLEAN NOT NULL,
    code TEXT NOT NULL,
    change_seq BIGINT NULL,
    resource_version BIGINT NULL,
    server_received_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE TABLE review_cases (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    kind TEXT NOT NULL CHECK (kind IN ('whereabouts_conflict', 'expired_lease', 'contingency_mapping', 'paper_transcription', 'visitor_match', 'priority_rule_change')),
    subject_kind TEXT NOT NULL,
    subject_id UUID NOT NULL,
    expected_version BIGINT NULL,
    status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'ASSIGNED', 'RESOLVED')),
    assigned_reviewer_id UUID NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    disposition TEXT NULL,
    disposition_reason TEXT NULL,
    correction_event_id UUID NULL,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    resolved_at TIMESTAMPTZ NULL,
    CONSTRAINT ck_review_resolution CHECK (status <> 'RESOLVED' OR (disposition IS NOT NULL AND disposition_reason IS NOT NULL))
);

CREATE TABLE review_evidence (
    review_id UUID NOT NULL REFERENCES review_cases(id) ON DELETE RESTRICT,
    evidence_kind TEXT NOT NULL CHECK (evidence_kind IN ('event', 'observation', 'journal', 'transcription')),
    evidence_id UUID NOT NULL,
    selected BOOLEAN NOT NULL DEFAULT FALSE,
    PRIMARY KEY (review_id, evidence_kind, evidence_id)
);

-- Commit-ordered change feed per community+mode; row lock serialises writes.
CREATE TABLE community_seq (
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    epoch BIGINT NOT NULL DEFAULT 1 CHECK (epoch >= 1),
    next_seq BIGINT NOT NULL DEFAULT 1 CHECK (next_seq >= 1),
    PRIMARY KEY (community_id, mode)
);

CREATE TABLE changes (
    community_id UUID NOT NULL,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    seq BIGINT NOT NULL,
    entity_kind TEXT NOT NULL,
    entity_id UUID NOT NULL,
    op TEXT NOT NULL CHECK (op IN ('upsert', 'delete')),
    entity_version BIGINT NULL,
    scope_area_id UUID NULL,
    scope_operation_id UUID NULL,
    scope_site_id UUID NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (community_id, mode, seq),
    CONSTRAINT fk_changes_seq FOREIGN KEY (community_id, mode) REFERENCES community_seq(community_id, mode) ON DELETE RESTRICT
);

CREATE TABLE inbox_items (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    kind TEXT NOT NULL CHECK (kind IN ('report_version', 'cycle_change', 'operation_change', 'assignment', 'review')),
    audience_role TEXT NULL,
    audience_membership_id UUID NULL REFERENCES memberships(id) ON DELETE RESTRICT,
    audience_area_id UUID NULL REFERENCES areas(id) ON DELETE RESTRICT,
    ref_entity_kind TEXT NOT NULL,
    ref_entity_id UUID NOT NULL,
    change_seq BIGINT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (community_id, mode, kind, ref_entity_id, audience_membership_id)
);

-- Server-side read state is optional; local read state remains authoritative for UI.
CREATE TABLE read_state (
    inbox_item_id UUID NOT NULL REFERENCES inbox_items(id) ON DELETE RESTRICT,
    device_id UUID NOT NULL REFERENCES devices(id) ON DELETE RESTRICT,
    read_at TIMESTAMPTZ NOT NULL,
    PRIMARY KEY (inbox_item_id, device_id)
);

CREATE TABLE audit_records (
    id UUID PRIMARY KEY,
    community_id UUID NULL REFERENCES communities(id) ON DELETE RESTRICT,
    actor_id UUID NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    relay_actor_id UUID NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    action TEXT NOT NULL,
    entity_kind TEXT NOT NULL,
    entity_id UUID NULL,
    reason TEXT NULL,
    outcome TEXT NOT NULL,
    request_id TEXT NULL,
    server_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_audit_entity ON audit_records(entity_kind, entity_id);
