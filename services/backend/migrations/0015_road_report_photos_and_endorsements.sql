-- Road report photo attachment (compressed data URL) and collective citizen/volunteer endorsements (>= 2).

ALTER TABLE road_reports
    ADD COLUMN IF NOT EXISTS photo_data_url TEXT;

CREATE TABLE IF NOT EXISTS road_report_endorsements (
    id UUID PRIMARY KEY,
    community_id UUID NOT NULL,
    report_id UUID NOT NULL REFERENCES road_reports(id) ON DELETE CASCADE,
    account_id UUID NOT NULL REFERENCES accounts(id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    UNIQUE (report_id, account_id)
);

CREATE INDEX IF NOT EXISTS idx_road_report_endorsements_report
    ON road_report_endorsements(report_id);
