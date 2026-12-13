-- Least-privilege PostgreSQL role provisioning for JAGA production (WBS 4.03 / 3.10).
-- Run as PostgreSQL bootstrap superuser once against the target database before first migration:
--   psql -U postgres -d jaga_prod -v migrator_pw='REPLACE_WITH_STRONG_PW' -v runtime_pw='REPLACE_WITH_STRONG_PW' -f infra/db_roles.sql
--
-- Separation:
--   - `jaga_migrator`: owns schema `public` & runs DDL migrations via `--migrate-only` (MIGRATION_DATABASE_URL).
--   - `jaga_runtime`: DML-only (`SELECT, INSERT, UPDATE, DELETE`, sequence `USAGE, SELECT`) used by `api` (DATABASE_URL).
--     Cannot ALTER/DROP tables or bypass DDL ownership.

SELECT set_config('jaga.migrator_pw', :'migrator_pw', false);
SELECT set_config('jaga.runtime_pw', :'runtime_pw', false);

DO $$
DECLARE
    m_pw TEXT := current_setting('jaga.migrator_pw');
    r_pw TEXT := current_setting('jaga.runtime_pw');
    db_name TEXT := current_database();
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'jaga_migrator') THEN
        EXECUTE format(
            'CREATE ROLE jaga_migrator LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT',
            m_pw
        );
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'jaga_runtime') THEN
        EXECUTE format(
            'CREATE ROLE jaga_runtime LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT',
            r_pw
        );
    END IF;

    EXECUTE format('GRANT CONNECT, TEMP ON DATABASE %I TO jaga_migrator', db_name);
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO jaga_runtime', db_name);
END
$$;

GRANT USAGE, CREATE ON SCHEMA public TO jaga_migrator;
GRANT USAGE ON SCHEMA public TO jaga_runtime;

GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO jaga_runtime;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO jaga_runtime;

ALTER DEFAULT PRIVILEGES FOR ROLE jaga_migrator IN SCHEMA public
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO jaga_runtime;
ALTER DEFAULT PRIVILEGES FOR ROLE jaga_migrator IN SCHEMA public
    GRANT USAGE, SELECT ON SEQUENCES TO jaga_runtime;
