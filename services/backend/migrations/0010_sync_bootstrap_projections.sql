ALTER TABLE changes ADD COLUMN scope_device_id UUID;

CREATE FUNCTION jaga_append_change(
    p_community_id UUID,
    p_mode TEXT,
    p_entity_kind TEXT,
    p_entity_id UUID,
    p_op TEXT,
    p_entity_version BIGINT,
    p_area_id UUID,
    p_operation_id UUID,
    p_site_id UUID,
    p_device_id UUID DEFAULT NULL
) RETURNS BIGINT LANGUAGE plpgsql AS $$
DECLARE
    change_seq BIGINT;
BEGIN
    INSERT INTO community_seq (community_id, mode, next_seq)
    VALUES (p_community_id, p_mode, 2)
    ON CONFLICT (community_id, mode) DO UPDATE
    SET next_seq = community_seq.next_seq + 1
    RETURNING next_seq - 1 INTO change_seq;

    INSERT INTO changes (
        community_id, mode, seq, entity_kind, entity_id, op, entity_version,
        scope_area_id, scope_operation_id, scope_site_id, scope_device_id
    ) VALUES (
        p_community_id, p_mode, change_seq, p_entity_kind, p_entity_id, p_op, p_entity_version,
        p_area_id, p_operation_id, p_site_id, p_device_id
    );

    RETURN change_seq;
END;
$$;

CREATE FUNCTION jaga_log_operation_target() RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    PERFORM jaga_append_change(
        NEW.community_id, o.mode, 'operation_target', NEW.resident_id,
        'upsert', NULL, NEW.area_id_snapshot, NEW.operation_id, NULL
    )
    FROM operations o
    WHERE o.community_id = NEW.community_id AND o.id = NEW.operation_id;
    RETURN NULL;
END;
$$;

CREATE FUNCTION jaga_log_shelter_stay() RETURNS TRIGGER LANGUAGE plpgsql AS $$
DECLARE
    operation_mode TEXT;
BEGIN
    SELECT o.mode INTO STRICT operation_mode
    FROM operations o
    WHERE o.community_id = NEW.community_id AND o.id = NEW.operation_id;

    PERFORM jaga_append_change(
        NEW.community_id, operation_mode, 'stay', NEW.id,
        'upsert', NULL, NULL, NEW.operation_id, NEW.site_id
    );

    -- A new stay grants site-scoped readers access to its operation target.
    IF TG_OP = 'INSERT' THEN
        PERFORM jaga_append_change(
            NEW.community_id, operation_mode, 'operation_target', ot.resident_id,
            'upsert', NULL, ot.area_id_snapshot, ot.operation_id, NULL
        )
        FROM operation_targets ot
        WHERE ot.community_id = NEW.community_id
          AND ot.operation_id = NEW.operation_id AND ot.resident_id = NEW.resident_id;
    END IF;
    RETURN NULL;
END;
$$;

CREATE FUNCTION jaga_log_stay_conflict_change() RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    -- Bootstrap reads this flag from person_operation_state for all stays of this subject.
    PERFORM jaga_append_change(
        ss.community_id, o.mode, 'stay', ss.id,
        'upsert', NULL, NULL, ss.operation_id, ss.site_id
    )
    FROM shelter_stays ss
    JOIN operations o ON o.community_id = ss.community_id AND o.id = ss.operation_id
    WHERE ss.community_id = NEW.community_id
      AND ss.operation_id = NEW.operation_id AND ss.resident_id = NEW.resident_id
    ORDER BY ss.id;
    RETURN NULL;
END;
$$;

CREATE FUNCTION jaga_log_inbox_item() RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    PERFORM jaga_append_change(
        NEW.community_id, NEW.mode, 'inbox_item', NEW.id,
        'upsert', NULL, NEW.audience_area_id, NULL, NULL
    );
    RETURN NULL;
END;
$$;

CREATE FUNCTION jaga_log_inbox_read() RETURNS TRIGGER LANGUAGE plpgsql AS $$
BEGIN
    PERFORM jaga_append_change(
        ii.community_id, ii.mode, 'inbox_item', ii.id,
        'upsert', NULL, ii.audience_area_id, NULL, NULL, NEW.device_id
    )
    FROM inbox_items ii WHERE ii.id = NEW.inbox_item_id;
    RETURN NULL;
END;
$$;

-- Allocate supplemental sequence numbers after domain writes acquire their row locks.
CREATE CONSTRAINT TRIGGER changes_operation_target
AFTER INSERT OR UPDATE ON operation_targets DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION jaga_log_operation_target();

CREATE CONSTRAINT TRIGGER changes_shelter_stay
AFTER INSERT OR UPDATE ON shelter_stays DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION jaga_log_shelter_stay();

CREATE CONSTRAINT TRIGGER changes_stay_conflict
AFTER UPDATE ON person_operation_state DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW WHEN (OLD.conflict IS DISTINCT FROM NEW.conflict)
EXECUTE FUNCTION jaga_log_stay_conflict_change();

CREATE CONSTRAINT TRIGGER changes_inbox_item
AFTER INSERT OR UPDATE ON inbox_items DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION jaga_log_inbox_item();

CREATE CONSTRAINT TRIGGER changes_inbox_read
AFTER INSERT OR UPDATE ON read_state DEFERRABLE INITIALLY DEFERRED
FOR EACH ROW EXECUTE FUNCTION jaga_log_inbox_read();

CREATE INDEX idx_changes_bootstrap_projection
    ON changes (community_id, mode, entity_kind, seq)
    WHERE entity_kind IN ('operation_target', 'stay', 'inbox_item');

-- Existing cursors may have skipped these projections before change capture was installed.
INSERT INTO community_seq (community_id, mode, epoch)
SELECT c.id, m.mode, 2
FROM communities c
CROSS JOIN (VALUES ('operational'), ('drill')) AS m(mode)
ON CONFLICT (community_id, mode) DO UPDATE SET epoch = community_seq.epoch + 1;
