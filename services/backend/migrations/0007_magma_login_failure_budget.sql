-- MAGMA login rate-limit contract (`docs/MAGMA_MAPPING.md`):
--   max 1 successful login/hour and 10 failed attempts/hour per app_id.
--
-- `last_login_attempt_at` alone cannot express both limits: it is written before
-- the upstream request and therefore conflates a successful login with a
-- transient failure, locking retries for a full hour after a single timeout.
--
-- These columns separate the successful-login cooldown from the failed-attempt
-- budget so a transient 5xx/timeout can be retried within the 10/hour allowance.
ALTER TABLE upstream_token_state
    ADD COLUMN last_successful_login_at TIMESTAMPTZ NULL,
    ADD COLUMN failed_login_window_start TIMESTAMPTZ NULL,
    ADD COLUMN failed_login_count BIGINT NOT NULL DEFAULT 0
        CHECK (failed_login_count >= 0),
    ADD COLUMN next_login_attempt_at TIMESTAMPTZ NULL;

COMMENT ON COLUMN upstream_token_state.last_successful_login_at IS
    'Timestamp of the last successful upstream login; enforces max 1 successful login/hour.';
COMMENT ON COLUMN upstream_token_state.failed_login_window_start IS
    'Start of the current fixed 1-hour failed-attempt window.';
COMMENT ON COLUMN upstream_token_state.failed_login_count IS
    'Failed login attempts inside the current window; capped at 10/hour.';
COMMENT ON COLUMN upstream_token_state.next_login_attempt_at IS
    'Short backoff gate for the next login attempt after a failure.';
