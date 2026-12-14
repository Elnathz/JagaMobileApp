CREATE TABLE road_report_corroborations (
    report_id UUID NOT NULL REFERENCES road_reports(id) ON DELETE RESTRICT,
    account_id UUID NOT NULL REFERENCES accounts(id) ON DELETE RESTRICT,
    created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
    PRIMARY KEY (report_id, account_id)
);

ALTER TABLE road_reports
    ADD COLUMN photo_jpeg BYTEA CHECK (octet_length(photo_jpeg) <= 153600);
