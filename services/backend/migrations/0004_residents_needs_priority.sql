-- 0004_residents_needs_priority.sql (WBS 1.11)
-- Functional needs (no diagnosis) and deterministic priority assessments.

CREATE TABLE resident_needs (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    resident_id UUID NOT NULL,
    need_code TEXT NOT NULL CHECK (need_code IN (
        'mobility_support', 'assistive_device', 'escort', 'transport',
        'medication_continuity', 'health_worker_support', 'communication_access',
        'unaccompanied_child', 'pregnancy_support', 'other_functional'
    )),
    source_method TEXT NOT NULL CHECK (source_method IN ('self_report', 'family_report', 'staff_observed', 'staff_verified', 'paper_transcribed')),
    state TEXT NOT NULL CHECK (state IN ('reported', 'verified', 'resolved', 'unknown')),
    observed_at TIMESTAMPTZ NOT NULL,
    reviewed_by UUID NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    reviewed_at TIMESTAMPTZ NULL,
    version BIGINT NOT NULL DEFAULT 1 CHECK (version >= 1),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    CONSTRAINT fk_need_resident FOREIGN KEY (community_id, resident_id)
        REFERENCES residents(community_id, id) ON DELETE RESTRICT
);
CREATE UNIQUE INDEX one_active_need_per_code ON resident_needs(resident_id, need_code)
    WHERE state IN ('reported', 'verified', 'unknown');

CREATE TABLE priority_rule_sets (
    id UUID PRIMARY KEY,
    community_id UUID NULL REFERENCES communities(id) ON DELETE RESTRICT,
    rule_version TEXT NOT NULL,
    status TEXT NOT NULL CHECK (status IN ('synthetic_demo', 'approved', 'retired')),
    effective_at TIMESTAMPTZ NOT NULL,
    approved_by TEXT NULL,
    approval_ref TEXT NULL,
    rules JSONB NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (rule_version)
);

CREATE TABLE priority_assessments (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    resident_id UUID NOT NULL,
    rule_set_id UUID NOT NULL REFERENCES priority_rule_sets(id) ON DELETE RESTRICT,
    band TEXT NOT NULL CHECK (band IN ('URGENT_REVIEW', 'ASSISTANCE_PRIORITY', 'FOLLOW_UP', 'ROUTINE', 'UNASSESSED')),
    reason_codes TEXT[] NOT NULL DEFAULT '{}',
    computed_band TEXT NOT NULL CHECK (computed_band IN ('URGENT_REVIEW', 'ASSISTANCE_PRIORITY', 'FOLLOW_UP', 'ROUTINE', 'UNASSESSED')),
    is_override BOOLEAN NOT NULL DEFAULT FALSE,
    override_reason TEXT NULL,
    override_expires_at TIMESTAMPTZ NULL,
    assessor_id UUID NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    source TEXT NOT NULL,
    assessed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    superseded_at TIMESTAMPTZ NULL,
    CONSTRAINT ck_override_requires_reason CHECK (
        NOT is_override OR (override_reason IS NOT NULL AND override_expires_at IS NOT NULL AND assessor_id IS NOT NULL)
    ),
    CONSTRAINT fk_priority_resident FOREIGN KEY (community_id, resident_id)
        REFERENCES residents(community_id, id) ON DELETE RESTRICT
);
CREATE UNIQUE INDEX one_current_assessment ON priority_assessments(resident_id) WHERE superseded_at IS NULL;
