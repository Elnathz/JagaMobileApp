CREATE TABLE family_roster_requests (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id),
    household_id UUID NOT NULL REFERENCES households(id),
    resident_id UUID REFERENCES residents(id),
    resident_version BIGINT CHECK (resident_version > 0),
    submitted_by UUID NOT NULL REFERENCES accounts(id),
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    proposed_name TEXT NOT NULL CHECK (char_length(proposed_name) BETWEEN 2 AND 120),
    age_band TEXT CHECK (age_band IN ('INFANT', 'CHILD', 'ADULT', 'ELDERLY')),
    reason TEXT CHECK (char_length(reason) <= 240),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    status TEXT NOT NULL DEFAULT 'PENDING' CHECK (status IN ('PENDING', 'ACCEPTED', 'REJECTED')),
    reviewed_by UUID REFERENCES accounts(id),
    reviewed_at TIMESTAMPTZ
);
CREATE INDEX idx_family_roster_requests_scope ON family_roster_requests (community_id, household_id, mode, created_at DESC);
