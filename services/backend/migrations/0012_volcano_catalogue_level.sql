ALTER TABLE public_volcanoes
    ADD COLUMN activity_level SMALLINT CHECK (activity_level BETWEEN 1 AND 4),
    ADD COLUMN activity_since DATE;

ALTER TABLE report_versions
    ADD COLUMN visual_observation TEXT,
    ADD COLUMN seismic_observations TEXT[];
