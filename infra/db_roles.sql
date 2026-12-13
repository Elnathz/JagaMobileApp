-- Executed as JAGA's bootstrap role, from scripts/provision_db_roles.sh.
-- psql receives generated, hex-only role passwords via stdin. Suppress SELECT
-- results, including the return value from set_config.
\o /dev/null
SELECT set_config('jaga.migrator_pw', :'migrator_pw', false);
SELECT set_config('jaga.runtime_pw', :'runtime_pw', false);
\o

BEGIN;
DO $$
DECLARE
    m_pw text := current_setting('jaga.migrator_pw');
    r_pw text := current_setting('jaga.runtime_pw');
BEGIN
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'jaga_migrator') THEN
        EXECUTE format('CREATE ROLE jaga_migrator LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT', m_pw);
    END IF;
    IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'jaga_runtime') THEN
        EXECUTE format('CREATE ROLE jaga_runtime LOGIN PASSWORD %L NOSUPERUSER NOCREATEDB NOCREATEROLE NOINHERIT', r_pw);
    END IF;
    EXECUTE format('REVOKE ALL ON DATABASE %I FROM PUBLIC', current_database());
    EXECUTE format('GRANT CONNECT ON DATABASE %I TO jaga_migrator, jaga_runtime', current_database());
END
$$;

REVOKE CREATE ON SCHEMA public FROM PUBLIC, jaga_runtime;
GRANT USAGE, CREATE ON SCHEMA public TO jaga_migrator;
GRANT USAGE ON SCHEMA public TO jaga_runtime;
ALTER DEFAULT PRIVILEGES FOR ROLE jaga_migrator IN SCHEMA public
    GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO jaga_runtime;
ALTER DEFAULT PRIVILEGES FOR ROLE jaga_migrator IN SCHEMA public
    GRANT USAGE, SELECT ON SEQUENCES TO jaga_runtime;

-- Existing installations retain their data. SQLx migration records only need read access.
DO $$
DECLARE
    rel record;
BEGIN
    FOR rel IN SELECT tablename FROM pg_tables
        WHERE schemaname = 'public' AND tablename <> '_sqlx_migrations'
    LOOP
        EXECUTE format('GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.%I TO jaga_runtime', rel.tablename);
    END LOOP;
    IF to_regclass('public._sqlx_migrations') IS NOT NULL THEN
        REVOKE INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER ON public._sqlx_migrations FROM jaga_runtime;
        GRANT SELECT ON public._sqlx_migrations TO jaga_runtime;
    END IF;
END
$$;

GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO jaga_runtime;
COMMIT;
