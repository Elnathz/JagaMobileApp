-- Immutable provenance store for transcribed paper records (WBS 3.11.2).
CREATE TABLE paper_transcriptions (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL REFERENCES communities(id) ON DELETE RESTRICT,
    mode TEXT NOT NULL CHECK (mode IN ('operational', 'drill')),
    subject_kind TEXT NOT NULL CHECK (subject_kind IN ('resident', 'household')),
    subject_id UUID NOT NULL,
    operation_id UUID NULL REFERENCES operations(id) ON DELETE RESTRICT,
    area_id UUID NOT NULL REFERENCES areas(id) ON DELETE RESTRICT,
    need_code TEXT NULL,
    observed_state TEXT NOT NULL CHECK (observed_state IN ('reported', 'unknown')),
    source_method TEXT NOT NULL DEFAULT 'paper_transcribed' CHECK (source_method = 'paper_transcribed'),
    original_observer_label TEXT NULL,
    observed_at TIMESTAMPTZ NOT NULL,
    transcribed_by UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    transcribed_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    evidence_ref TEXT NULL,
    source_event_id UUID NULL,
    review_case_id UUID NULL REFERENCES review_cases(id) ON DELETE RESTRICT,
    UNIQUE (community_id, source_event_id)
);

CREATE INDEX idx_paper_transcriptions_subject
    ON paper_transcriptions (community_id, mode, subject_kind, subject_id, observed_at DESC);
