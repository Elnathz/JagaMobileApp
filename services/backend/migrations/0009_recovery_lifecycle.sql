-- 0008_recovery_lifecycle.sql (WBS 2.22 — JAGA v0.6)
-- Disaster lifecycle phases (Preparedness / Response / Recovery), carry-over recovery cases
-- with immutable history, and versioned post-operation evaluations.
-- Note: migration 0007 is owned by PR #21 (routing & road reports).

CREATE TABLE community_phases (
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    phase TEXT NOT NULL CHECK (phase IN ('PREPAREDNESS', 'RESPONSE', 'RECOVERY')),
    authority_ref TEXT NOT NULL CHECK (char_length(authority_ref) BETWEEN 1 AND 128),
    authority_source TEXT NOT NULL CHECK (char_length(authority_source) BETWEEN 1 AND 120),
    authority_issued_at TIMESTAMPTZ NOT NULL,
    operation_id UUID NULL REFERENCES operations(id) ON DELETE RESTRICT,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    updated_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (community_id, mode)
);

CREATE TABLE recovery_cases (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    source_operation_id UUID NOT NULL REFERENCES operations(id) ON DELETE RESTRICT,
    original_help_id UUID NULL REFERENCES help_requests(id) ON DELETE RESTRICT,
    subject_kind TEXT NOT NULL CHECK (subject_kind IN ('household', 'resident')),
    subject_id UUID NOT NULL,
    area_id UUID NULL REFERENCES areas(id) ON DELETE RESTRICT,
    subject_ref TEXT NOT NULL CHECK (char_length(subject_ref) BETWEEN 1 AND 80),
    category TEXT NOT NULL CHECK (char_length(category) BETWEEN 1 AND 64),
    status TEXT NOT NULL DEFAULT 'OPEN' CHECK (status IN ('OPEN', 'IN_PROGRESS', 'WAITING_VERIFICATION', 'RESOLVED', 'CLOSED')),
    assignee_membership_id UUID NULL,
    assignee_ref TEXT NULL CHECK (assignee_ref IS NULL OR char_length(assignee_ref) <= 80),
    authority_ref TEXT NULL CHECK (authority_ref IS NULL OR char_length(authority_ref) <= 128),
    evidence_ref TEXT NULL CHECK (evidence_ref IS NULL OR char_length(evidence_ref) <= 128),
    next_review_at TIMESTAMPTZ NULL,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_recovery_assignee FOREIGN KEY (community_id, assignee_membership_id)
        REFERENCES memberships(community_id, id) ON DELETE RESTRICT
);
CREATE UNIQUE INDEX uq_recovery_carryover_help
    ON recovery_cases(community_id, mode, original_help_id)
    WHERE original_help_id IS NOT NULL;
CREATE INDEX idx_recovery_cases_scope
    ON recovery_cases(community_id, mode, status, updated_at DESC);

CREATE TABLE recovery_case_history (
    id UUID PRIMARY KEY,
    case_id UUID NOT NULL REFERENCES recovery_cases(id) ON DELETE RESTRICT,
    action TEXT NOT NULL CHECK (action IN ('CREATED', 'CARRY_OVER', 'ASSIGN', 'PROGRESS', 'SUBMIT_VERIFICATION', 'RESOLVE', 'CLOSE', 'REOPEN')),
    old_status TEXT NULL,
    new_status TEXT NOT NULL,
    old_version BIGINT NULL,
    new_version BIGINT NOT NULL,
    reason TEXT NOT NULL CHECK (char_length(reason) BETWEEN 1 AND 240),
    evidence_ref TEXT NULL CHECK (evidence_ref IS NULL OR char_length(evidence_ref) <= 128),
    actor_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);
CREATE INDEX idx_recovery_history_case ON recovery_case_history(case_id, created_at ASC);

CREATE TABLE operation_evaluations (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    operation_id UUID NOT NULL REFERENCES operations(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    snapshot_version BIGINT NOT NULL CHECK (snapshot_version >= 1),
    as_of TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    aggregate_metrics JSONB NOT NULL,
    small_cell_suppressed BOOLEAN NOT NULL DEFAULT FALSE,
    notes TEXT NULL CHECK (notes IS NULL OR char_length(notes) <= 500),
    reviewer_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (operation_id, snapshot_version)
);

-- Allow durable inbox items & grants for recovery lifecycle without clobbering 0007's additions.
ALTER TABLE inbox_items DROP CONSTRAINT IF EXISTS inbox_items_kind_check;
ALTER TABLE inbox_items
    ADD CONSTRAINT inbox_items_kind_check
    CHECK (kind IN (
        'report_version', 'cycle_change', 'operation_change', 'assignment',
        'review', 'road_restriction', 'recovery_case', 'phase_change'
    ));

ALTER TABLE staff_grants DROP CONSTRAINT IF EXISTS staff_grants_capability_check;
ALTER TABLE staff_grants
    ADD CONSTRAINT staff_grants_capability_check
    CHECK (capability IN (
        'verify_whereabouts', 'review_conflict', 'manage_sites', 'manage_operation',
        'manage_roster', 'issue_grants', 'transcribe_paper', 'contingency_record',
        'review_priority', 'verify_road_report', 'manage_recovery'
    ));
