use sqlx::{PgConnection, PgExecutor};
use uuid::Uuid;

use crate::{error::AppError, middleware::auth::ActiveMember};

#[derive(Debug, Clone, Copy, Default)]
pub struct ScopedSiteMetrics {
    pub verified_occupancy: i64,
    pub disputed_occupancy: i64,
    pub active_total_stays: i64,
    pub historical_arrivals_count: i64,
    pub unlisted_visitors_count: i64,
}

/// Centralized server-side authorization policy for reading a site (`sites` row).
pub async fn can_read_site<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
    site_id: Uuid,
    require_private_authority: bool,
) -> Result<bool, AppError>
where
    E: PgExecutor<'e>,
{
    can_read_site_in_op(
        executor,
        member,
        mode,
        site_id,
        None,
        require_private_authority,
    )
    .await
}

/// Centralized server-side authorization policy for reading a site within an optional operation context.
///
/// Rules:
/// - Desa coordinator (`is_desa_coordinator()`): all sites in `member.community_id` (if `op_context`
///   is provided, that operation must exist in `(community_id, mode)`).
/// - Resident: never authorized for private site endpoints (`false`).
/// - Public sites (`public_visible = TRUE`): visible to staff metadata queries only when
///   `require_private_authority == false`; occupancy/aggregate metrics require `require_private_authority == true`.
/// - RT coordinator (`is_rt_coordinator()`, requires non-null `area_id`, fail-closed if `None`):
///   authorized if the site has a proven active RT-area target relation in `mode` (and `op_context` when specified)
///   OR an active scoped `staff_grants` where ALL non-null dimensions (`site_id`, `operation_id`, `area_id`) match.
/// - Volunteer:
///   - `staff_grants`: ALL non-null dimensions (`site_id`, `operation_id`, `area_id`, `mode`) are combined with AND.
///     A grant with every scope dimension NULL is invalid and never matches.
///   - `tasks`: an active assigned task whose subject is staying at `site_id` grants site metadata visibility
///     ONLY when `require_private_authority == false` (never site-wide aggregate/occupancy authority).
pub async fn can_read_site_in_op<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
    site_id: Uuid,
    op_context: Option<Uuid>,
    require_private_authority: bool,
) -> Result<bool, AppError>
where
    E: PgExecutor<'e>,
{
    if member.role == "resident" {
        return Ok(false);
    }
    if member.is_desa_coordinator() {
        if let Some(op_id) = op_context {
            let valid: bool = sqlx::query_scalar(
                r#"
                SELECT EXISTS (
                    SELECT 1 FROM sites s
                    JOIN operations op ON op.community_id = s.community_id
                    WHERE s.community_id = $1
                      AND s.id = $2
                      AND op.id = $3
                      AND op.mode = $4
                )
                "#,
            )
            .bind(member.community_id)
            .bind(site_id)
            .bind(op_id)
            .bind(mode)
            .fetch_one(executor)
            .await?;
            return Ok(valid);
        }
        return Ok(true);
    }

    let is_rt_coord = member.is_rt_coordinator();
    let rt_area_id = if is_rt_coord {
        match member.area_id {
            Some(a) => Some(a),
            None => return Ok(false),
        }
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";
    if !is_rt_coord && !is_volunteer {
        return Ok(false);
    }

    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1
            FROM sites s
            WHERE s.community_id = $1
              AND s.id = $2
              AND (
                  $8::UUID IS NULL
                  OR EXISTS (
                      SELECT 1 FROM operations op_chk
                      WHERE op_chk.community_id = s.community_id
                        AND op_chk.id = $8
                        AND op_chk.mode = $5
                  )
              )
              AND (
                  (NOT $3::BOOL AND s.public_visible = TRUE)
                  OR (
                      $4::UUID IS NOT NULL
                      AND (
                          EXISTS (
                              SELECT 1 FROM shelter_stays ss
                              JOIN operations op
                                ON op.community_id = ss.community_id AND op.id = ss.operation_id
                              JOIN operation_targets ot
                                ON ot.community_id = ss.community_id
                               AND ot.operation_id = ss.operation_id
                               AND ot.resident_id = ss.resident_id
                              WHERE ss.community_id = s.community_id
                                AND ss.site_id = s.id
                                AND op.mode = $5
                                AND ($8::UUID IS NULL OR op.id = $8)
                                AND ot.area_id_snapshot = $4
                                AND ot.excluded_at IS NULL
                          )
                          OR EXISTS (
                              SELECT 1 FROM operation_sites os
                              JOIN operations op
                                ON op.community_id = s.community_id AND op.id = os.operation_id
                              WHERE os.site_id = s.id
                                AND op.mode = $5
                                AND ($8::UUID IS NULL OR op.id = $8)
                                AND EXISTS (
                                    SELECT 1 FROM operation_targets ot
                                    WHERE ot.community_id = op.community_id
                                      AND ot.operation_id = op.id
                                      AND ot.area_id_snapshot = $4
                                      AND ot.excluded_at IS NULL
                                )
                                AND NOT EXISTS (
                                    SELECT 1 FROM operation_targets ot2
                                    WHERE ot2.community_id = op.community_id
                                      AND ot2.operation_id = op.id
                                      AND ot2.area_id_snapshot <> $4
                                      AND ot2.excluded_at IS NULL
                                )
                          )
                      )
                  )
                  OR (
                      ($4::UUID IS NOT NULL OR $6::BOOL)
                      AND (
                          EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = s.community_id
                                AND g.membership_id = $7
                                AND g.mode = $5
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND g.capability IN ('manage_sites', 'verify_whereabouts', 'manage_operation', 'contingency_record')
                                -- Requested operation context (when provided) must be permitted by grant
                                AND ($8::UUID IS NULL OR g.operation_id IS NULL OR g.operation_id = $8)
                                -- Site dimension (AND)
                                AND (
                                    g.site_id = s.id
                                    OR (
                                        g.site_id IS NULL
                                        AND (
                                            (
                                                COALESCE($8::UUID, g.operation_id) IS NOT NULL
                                                AND (
                                                    EXISTS (
                                                        SELECT 1 FROM operation_sites os
                                                        JOIN operations op
                                                          ON op.community_id = s.community_id AND op.id = os.operation_id
                                                        WHERE os.operation_id = COALESCE($8::UUID, g.operation_id)
                                                          AND os.site_id = s.id
                                                          AND op.mode = $5
                                                    )
                                                    OR EXISTS (
                                                        SELECT 1 FROM shelter_stays ss
                                                        JOIN operations op
                                                          ON op.community_id = ss.community_id AND op.id = ss.operation_id
                                                        WHERE ss.community_id = s.community_id
                                                          AND ss.operation_id = COALESCE($8::UUID, g.operation_id)
                                                          AND ss.site_id = s.id
                                                          AND op.mode = $5
                                                    )
                                                )
                                            )
                                            OR (
                                                g.operation_id IS NULL
                                                AND g.area_id IS NOT NULL
                                                AND (
                                                    EXISTS (
                                                        SELECT 1 FROM shelter_stays ss
                                                        JOIN operations op
                                                          ON op.community_id = ss.community_id AND op.id = ss.operation_id
                                                        JOIN operation_targets ot
                                                          ON ot.community_id = ss.community_id
                                                         AND ot.operation_id = ss.operation_id
                                                         AND ot.resident_id = ss.resident_id
                                                        WHERE ss.community_id = s.community_id
                                                          AND ss.site_id = s.id
                                                          AND op.mode = $5
                                                          AND ($8::UUID IS NULL OR op.id = $8)
                                                          AND ot.area_id_snapshot = g.area_id
                                                          AND ot.excluded_at IS NULL
                                                    )
                                                    OR EXISTS (
                                                        SELECT 1 FROM operation_sites os
                                                        JOIN operations op
                                                          ON op.community_id = s.community_id AND op.id = os.operation_id
                                                        WHERE os.site_id = s.id
                                                          AND op.mode = $5
                                                          AND ($8::UUID IS NULL OR op.id = $8)
                                                          AND EXISTS (
                                                              SELECT 1 FROM operation_targets ot
                                                              WHERE ot.community_id = op.community_id
                                                                AND ot.operation_id = op.id
                                                                AND ot.area_id_snapshot = g.area_id
                                                                AND ot.excluded_at IS NULL
                                                          )
                                                          AND NOT EXISTS (
                                                              SELECT 1 FROM operation_targets ot2
                                                              WHERE ot2.community_id = op.community_id
                                                                AND ot2.operation_id = op.id
                                                                AND ot2.area_id_snapshot <> g.area_id
                                                                AND ot2.excluded_at IS NULL
                                                          )
                                                    )
                                                )
                                            )
                                        )
                                    )
                                )
                                -- Operation dimension (AND): non-null g.operation_id must exist in mode and relate to site s.id
                                AND (
                                    g.operation_id IS NULL
                                    OR EXISTS (
                                        SELECT 1 FROM operations op
                                        WHERE op.community_id = s.community_id
                                          AND op.id = g.operation_id
                                          AND op.mode = $5
                                          AND (
                                              EXISTS (
                                                  SELECT 1 FROM operation_sites os
                                                  WHERE os.community_id = s.community_id
                                                    AND os.operation_id = op.id
                                                    AND os.site_id = s.id
                                              )
                                              OR EXISTS (
                                                  SELECT 1 FROM shelter_stays ss
                                                  WHERE ss.community_id = s.community_id
                                                    AND ss.operation_id = op.id
                                                    AND ss.site_id = s.id
                                              )
                                          )
                                    )
                                )
                                -- Area dimension (AND): non-null g.area_id must relate via active target to site s.id in mode
                                AND (
                                    g.area_id IS NULL
                                    OR EXISTS (
                                        SELECT 1 FROM shelter_stays ss
                                        JOIN operations op
                                          ON op.community_id = ss.community_id AND op.id = ss.operation_id
                                        JOIN operation_targets ot
                                          ON ot.community_id = ss.community_id
                                         AND ot.operation_id = ss.operation_id
                                         AND ot.resident_id = ss.resident_id
                                        WHERE ss.community_id = s.community_id
                                          AND ss.site_id = s.id
                                          AND op.mode = $5
                                          AND (COALESCE($8::UUID, g.operation_id) IS NULL OR op.id = COALESCE($8::UUID, g.operation_id))
                                          AND ot.area_id_snapshot = g.area_id
                                          AND ot.excluded_at IS NULL
                                    )
                                    OR EXISTS (
                                        SELECT 1 FROM operation_sites os
                                        JOIN operations op
                                          ON op.community_id = s.community_id AND op.id = os.operation_id
                                        WHERE os.site_id = s.id
                                          AND op.mode = $5
                                          AND (COALESCE($8::UUID, g.operation_id) IS NULL OR op.id = COALESCE($8::UUID, g.operation_id))
                                          AND EXISTS (
                                              SELECT 1 FROM operation_targets ot
                                              WHERE ot.community_id = op.community_id
                                                AND ot.operation_id = op.id
                                                AND ot.area_id_snapshot = g.area_id
                                                AND ot.excluded_at IS NULL
                                          )
                                          AND NOT EXISTS (
                                              SELECT 1 FROM operation_targets ot2
                                              WHERE ot2.community_id = op.community_id
                                                AND ot2.operation_id = op.id
                                                AND ot2.area_id_snapshot <> g.area_id
                                                AND ot2.excluded_at IS NULL
                                          )
                                    )
                                )
                          )
                          OR (
                              NOT $3::BOOL
                              AND $6::BOOL
                              AND EXISTS (
                                  SELECT 1 FROM tasks t
                                  JOIN shelter_stays ss
                                    ON ss.community_id = t.community_id
                                   AND ss.operation_id = t.operation_id
                                   AND ss.site_id = s.id
                                  JOIN operations op_t
                                    ON op_t.community_id = ss.community_id
                                   AND op_t.id = ss.operation_id
                                  WHERE t.community_id = s.community_id
                                    AND t.mode = $5
                                    AND op_t.mode = $5
                                    AND t.assignee_membership_id = $7
                                    AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                                    AND ($8::UUID IS NULL OR t.operation_id = $8)
                                    AND (
                                        t.resident_id = ss.resident_id
                                        OR EXISTS (
                                            SELECT 1 FROM residents r
                                            WHERE r.community_id = t.community_id
                                              AND r.id = ss.resident_id
                                              AND r.household_id = t.household_id
                                        )
                                    )
                              )
                          )
                      )
                  )
              )
        )
        "#,
    )
    .bind(member.community_id)
    .bind(site_id)
    .bind(require_private_authority)
    .bind(rt_area_id)
    .bind(mode)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(op_context)
    .fetch_one(executor)
    .await?;

    Ok(allowed)
}

/// Computes strictly scoped occupancy and visitor counts directly in PostgreSQL (zero N+1)
/// for a site within `mode` and optional `requested_op_id`.
///
/// - Never leaks counts from operations or areas outside the caller's grants/area scope.
/// - Task-only volunteers without a site/operation grant receive zero aggregate counts.
pub async fn compute_scoped_site_occupancy(
    conn: &mut PgConnection,
    member: &ActiveMember,
    mode: &str,
    site_id: Uuid,
    requested_op_id: Option<Uuid>,
) -> Result<ScopedSiteMetrics, AppError> {
    if !can_read_site_in_op(&mut *conn, member, mode, site_id, requested_op_id, true).await? {
        return Ok(ScopedSiteMetrics::default());
    }

    let is_desa_coord = member.is_desa_coordinator();
    let rt_area_id = if member.is_rt_coordinator() {
        member.area_id
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";

    let (verified_occupancy, disputed_occupancy, active_total_stays, historical_arrivals_count): (
        i64,
        i64,
        i64,
        i64,
    ) = sqlx::query_as(
        r#"
        SELECT
            COUNT(*) FILTER (WHERE ss.checked_out_at IS NULL AND COALESCE(pos.conflict, FALSE) = FALSE)::BIGINT,
            COUNT(*) FILTER (WHERE ss.checked_out_at IS NULL AND COALESCE(pos.conflict, FALSE) = TRUE)::BIGINT,
            COUNT(*) FILTER (WHERE ss.checked_out_at IS NULL)::BIGINT,
            COUNT(*)::BIGINT
        FROM shelter_stays ss
        JOIN operations op
          ON op.community_id = ss.community_id AND op.id = ss.operation_id
        LEFT JOIN operation_targets ot
          ON ot.community_id = ss.community_id
         AND ot.operation_id = ss.operation_id
         AND ot.resident_id = ss.resident_id
        LEFT JOIN residents r
          ON r.community_id = ss.community_id AND r.id = ss.resident_id
        LEFT JOIN households h
          ON h.community_id = r.community_id AND h.id = r.household_id
        LEFT JOIN person_operation_state pos
          ON pos.operation_id = ss.operation_id AND pos.resident_id = ss.resident_id
        WHERE ss.community_id = $1
          AND ss.site_id = $2
          AND op.mode = $3
          AND (ot.resident_id IS NULL OR ot.excluded_at IS NULL)
          AND (
              ($4::UUID IS NOT NULL AND ss.operation_id = $4)
              OR ($4::UUID IS NULL)
          )
          AND (
              $5::BOOL
              OR (
                  $6::UUID IS NOT NULL
                  AND COALESCE(ot.area_id_snapshot, h.area_id) = $6
              )
              OR EXISTS (
                  SELECT 1 FROM staff_grants g
                  WHERE g.community_id = ss.community_id
                    AND g.membership_id = $7
                    AND g.mode = op.mode
                    AND g.revoked_at IS NULL
                    AND (g.expires_at IS NULL OR g.expires_at > NOW())
                    AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                    AND g.capability IN ('manage_sites', 'verify_whereabouts', 'manage_operation', 'contingency_record')
                    AND (g.site_id IS NULL OR g.site_id = ss.site_id)
                    AND (g.operation_id IS NULL OR g.operation_id = ss.operation_id)
                    AND (g.area_id IS NULL OR g.area_id = COALESCE(ot.area_id_snapshot, h.area_id))
              )
          )
        "#,
    )
    .bind(member.community_id)
    .bind(site_id)
    .bind(mode)
    .bind(requested_op_id)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(member.membership_id)
    .fetch_one(&mut *conn)
    .await?;

    let unlisted_visitors_count: i64 = sqlx::query_scalar(
        r#"
        SELECT COUNT(*)::BIGINT
        FROM visitors v
        LEFT JOIN operations op
          ON op.community_id = v.community_id AND op.id = v.operation_id
        LEFT JOIN contingency_journals cj
          ON cj.community_id = v.community_id AND cj.id = v.journal_id
        WHERE v.community_id = $1
          AND v.site_id = $2
          AND v.status = 'UNMATCHED'
          AND COALESCE(op.mode, cj.mode) = $3
          AND (
              ($4::UUID IS NOT NULL AND v.operation_id = $4)
              OR ($4::UUID IS NULL)
          )
          AND (
              $5::BOOL
              OR v.observer_id = $9
              OR (
                  $6::UUID IS NOT NULL
                  AND (
                      EXISTS (
                          SELECT 1 FROM shelter_stays ss
                          JOIN operations ss_op
                            ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                          JOIN operation_targets ot
                            ON ot.community_id = ss.community_id
                           AND ot.operation_id = ss.operation_id
                           AND ot.resident_id = ss.resident_id
                          WHERE ss.community_id = v.community_id
                            AND ss.site_id = v.site_id
                            AND ss_op.mode = $3
                            AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                            AND ot.area_id_snapshot = $6
                            AND ot.excluded_at IS NULL
                      )
                      OR (
                          v.operation_id IS NOT NULL
                          AND EXISTS (
                              SELECT 1 FROM operation_targets ot
                              WHERE ot.community_id = v.community_id
                                AND ot.operation_id = v.operation_id
                                AND ot.area_id_snapshot = $6
                                AND ot.excluded_at IS NULL
                          )
                          AND NOT EXISTS (
                              SELECT 1 FROM operation_targets ot2
                              WHERE ot2.community_id = v.community_id
                                AND ot2.operation_id = v.operation_id
                                AND ot2.area_id_snapshot <> $6
                                AND ot2.excluded_at IS NULL
                          )
                      )
                  )
              )
              OR (
                  ($6::UUID IS NOT NULL OR $7::BOOL)
                  AND EXISTS (
                      SELECT 1 FROM staff_grants g
                      WHERE g.community_id = v.community_id
                        AND g.membership_id = $8
                        AND g.mode = $3
                        AND g.revoked_at IS NULL
                        AND (g.expires_at IS NULL OR g.expires_at > NOW())
                        AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                        AND g.capability IN (
                            'verify_whereabouts',
                            'contingency_record',
                            'manage_operation',
                            'review_conflict',
                            'manage_sites'
                        )
                        AND (g.operation_id IS NULL OR g.operation_id = v.operation_id)
                        AND (g.site_id IS NULL OR g.site_id = v.site_id)
                        AND (
                            g.area_id IS NULL
                            OR EXISTS (
                                SELECT 1 FROM shelter_stays ss
                                JOIN operations ss_op
                                  ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                                JOIN operation_targets ot
                                  ON ot.community_id = ss.community_id
                                 AND ot.operation_id = ss.operation_id
                                 AND ot.resident_id = ss.resident_id
                                WHERE ss.community_id = v.community_id
                                  AND ss.site_id = v.site_id
                                  AND ss_op.mode = $3
                                  AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                                  AND ot.area_id_snapshot = g.area_id
                                  AND ot.excluded_at IS NULL
                            )
                            OR (
                                v.operation_id IS NOT NULL
                                AND EXISTS (
                                    SELECT 1 FROM operation_targets ot
                                    WHERE ot.community_id = v.community_id
                                      AND ot.operation_id = v.operation_id
                                      AND ot.area_id_snapshot = g.area_id
                                      AND ot.excluded_at IS NULL
                                )
                                AND NOT EXISTS (
                                    SELECT 1 FROM operation_targets ot2
                                    WHERE ot2.community_id = v.community_id
                                      AND ot2.operation_id = v.operation_id
                                      AND ot2.area_id_snapshot <> g.area_id
                                      AND ot2.excluded_at IS NULL
                                )
                            )
                        )
                  )
              )
          )
        "#,
    )
    .bind(member.community_id)
    .bind(site_id)
    .bind(mode)
    .bind(requested_op_id)
    .bind(is_desa_coord)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(member.account_id)
    .fetch_one(&mut *conn)
    .await?;

    Ok(ScopedSiteMetrics {
        verified_occupancy,
        disputed_occupancy,
        active_total_stays,
        historical_arrivals_count,
        unlisted_visitors_count,
    })
}

/// Centralized server-side authorization policy for reading an operation (`operations` row).
pub async fn can_read_operation<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
    op_id: Uuid,
) -> Result<bool, AppError>
where
    E: PgExecutor<'e>,
{
    if member.role == "resident" {
        return Ok(false);
    }
    if member.is_desa_coordinator() {
        return Ok(true);
    }

    let is_rt_coord = member.is_rt_coordinator();
    let rt_area_id = if is_rt_coord {
        match member.area_id {
            Some(a) => Some(a),
            None => return Ok(false),
        }
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";
    if !is_rt_coord && !is_volunteer {
        return Ok(false);
    }

    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1
            FROM operations o
            WHERE o.community_id = $1
              AND o.id = $2
              AND o.mode = $3
              AND (
                  (
                      $4::UUID IS NOT NULL
                      AND EXISTS (
                          SELECT 1 FROM operation_targets ot
                          WHERE ot.community_id = o.community_id
                            AND ot.operation_id = o.id
                            AND ot.area_id_snapshot = $4
                            AND ot.excluded_at IS NULL
                      )
                  )
                  OR (
                      ($4::UUID IS NOT NULL OR $5::BOOL)
                      AND (
                          EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = o.community_id
                                AND g.membership_id = $6
                                AND g.mode = o.mode
                                AND g.revoked_at IS NULL
                                AND (g.expires_at IS NULL OR g.expires_at > NOW())
                                AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                                AND g.capability IN (
                                    'manage_operation',
                                    'verify_whereabouts',
                                    'manage_sites',
                                    'manage_recovery',
                                    'review_conflict'
                                )
                                AND (g.operation_id IS NULL OR g.operation_id = o.id)
                                AND (
                                    g.site_id IS NULL
                                    OR EXISTS (
                                        SELECT 1 FROM operation_sites os
                                        WHERE os.operation_id = o.id
                                          AND os.site_id = g.site_id
                                    )
                                    OR EXISTS (
                                        SELECT 1 FROM shelter_stays ss
                                        WHERE ss.community_id = o.community_id
                                          AND ss.operation_id = o.id
                                          AND ss.site_id = g.site_id
                                    )
                                )
                                AND (
                                    g.area_id IS NULL
                                    OR EXISTS (
                                        SELECT 1 FROM operation_targets ot
                                        WHERE ot.community_id = o.community_id
                                          AND ot.operation_id = o.id
                                          AND ot.area_id_snapshot = g.area_id
                                          AND ot.excluded_at IS NULL
                                    )
                                )
                          )
                          OR (
                              $5::BOOL
                              AND EXISTS (
                                  SELECT 1 FROM tasks t
                                  WHERE t.community_id = o.community_id
                                    AND t.mode = o.mode
                                    AND t.operation_id = o.id
                                    AND t.assignee_membership_id = $6
                                    AND t.status NOT IN ('CANCELLED', 'REVIEWED')
                              )
                          )
                      )
                  )
              )
        )
        "#,
    )
    .bind(member.community_id)
    .bind(op_id)
    .bind(mode)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .fetch_one(executor)
    .await?;

    Ok(allowed)
}

/// Centralized server-side authorization policy for reading a visitor (`visitors` row).
///
/// Mode resolution is fail-closed: `COALESCE(op.mode, cj.mode) = mode` (never defaults an
/// unlinked/null-operation visitor to `'operational'`), and all shelter-stay area checks verify
/// both active target (`ot.excluded_at IS NULL`) and matching operation mode (`ss_op.mode = mode`).
pub async fn can_read_visitor<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
    visitor_id: Uuid,
) -> Result<bool, AppError>
where
    E: PgExecutor<'e>,
{
    if member.role == "resident" {
        return Ok(false);
    }
    if member.is_desa_coordinator() {
        return Ok(true);
    }

    let is_rt_coord = member.is_rt_coordinator();
    let rt_area_id = if is_rt_coord {
        match member.area_id {
            Some(a) => Some(a),
            None => return Ok(false),
        }
    } else {
        None
    };
    let is_volunteer = member.role == "volunteer";
    if !is_rt_coord && !is_volunteer {
        return Ok(false);
    }

    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1
            FROM visitors v
            LEFT JOIN operations op
              ON op.community_id = v.community_id AND op.id = v.operation_id
            LEFT JOIN contingency_journals cj
              ON cj.community_id = v.community_id AND cj.id = v.journal_id
            WHERE v.community_id = $1
              AND v.id = $2
              AND COALESCE(op.mode, cj.mode) = $3
              AND (
                  v.observer_id = $7
                  OR (
                      $4::UUID IS NOT NULL
                      AND (
                          EXISTS (
                              SELECT 1 FROM shelter_stays ss
                              JOIN operations ss_op
                                ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                              JOIN operation_targets ot
                                ON ot.community_id = ss.community_id
                               AND ot.operation_id = ss.operation_id
                               AND ot.resident_id = ss.resident_id
                              WHERE ss.community_id = v.community_id
                                AND ss.site_id = v.site_id
                                AND ss_op.mode = $3
                                AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                                AND ot.area_id_snapshot = $4
                                AND ot.excluded_at IS NULL
                          )
                          OR (
                              v.operation_id IS NOT NULL
                              AND EXISTS (
                                  SELECT 1 FROM operation_targets ot
                                  WHERE ot.community_id = v.community_id
                                    AND ot.operation_id = v.operation_id
                                    AND ot.area_id_snapshot = $4
                                    AND ot.excluded_at IS NULL
                              )
                              AND NOT EXISTS (
                                  SELECT 1 FROM operation_targets ot2
                                  WHERE ot2.community_id = v.community_id
                                    AND ot2.operation_id = v.operation_id
                                    AND ot2.area_id_snapshot <> $4
                                    AND ot2.excluded_at IS NULL
                              )
                          )
                      )
                  )
                  OR (
                      ($4::UUID IS NOT NULL OR $5::BOOL)
                      AND EXISTS (
                          SELECT 1 FROM staff_grants g
                          WHERE g.community_id = v.community_id
                            AND g.membership_id = $6
                            AND g.mode = $3
                            AND g.revoked_at IS NULL
                            AND (g.expires_at IS NULL OR g.expires_at > NOW())
                            AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                            AND g.capability IN (
                                'verify_whereabouts',
                                'contingency_record',
                                'manage_operation',
                                'review_conflict',
                                'manage_sites'
                            )
                            AND (g.operation_id IS NULL OR g.operation_id = v.operation_id)
                            AND (g.site_id IS NULL OR g.site_id = v.site_id)
                            AND (
                                g.area_id IS NULL
                                OR EXISTS (
                                    SELECT 1 FROM shelter_stays ss
                                    JOIN operations ss_op
                                      ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                                    JOIN operation_targets ot
                                      ON ot.community_id = ss.community_id
                                     AND ot.operation_id = ss.operation_id
                                     AND ot.resident_id = ss.resident_id
                                    WHERE ss.community_id = v.community_id
                                      AND ss.site_id = v.site_id
                                      AND ss_op.mode = $3
                                      AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                                      AND ot.area_id_snapshot = g.area_id
                                      AND ot.excluded_at IS NULL
                                )
                                OR (
                                    v.operation_id IS NOT NULL
                                    AND EXISTS (
                                        SELECT 1 FROM operation_targets ot
                                        WHERE ot.community_id = v.community_id
                                          AND ot.operation_id = v.operation_id
                                          AND ot.area_id_snapshot = g.area_id
                                          AND ot.excluded_at IS NULL
                                    )
                                    AND NOT EXISTS (
                                        SELECT 1 FROM operation_targets ot2
                                        WHERE ot2.community_id = v.community_id
                                          AND ot2.operation_id = v.operation_id
                                          AND ot2.area_id_snapshot <> g.area_id
                                          AND ot2.excluded_at IS NULL
                                    )
                                )
                            )
                      )
                  )
              )
        )
        "#,
    )
    .bind(member.community_id)
    .bind(visitor_id)
    .bind(mode)
    .bind(rt_area_id)
    .bind(is_volunteer)
    .bind(member.membership_id)
    .bind(member.account_id)
    .fetch_one(executor)
    .await?;

    Ok(allowed)
}

/// Checks whether a volunteer has any active grant or observed visitor allowing access to visitor list endpoint.
pub async fn has_any_visitor_endpoint_scope<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
) -> Result<bool, AppError>
where
    E: PgExecutor<'e>,
{
    if member.is_desa_coordinator() {
        return Ok(true);
    }
    if member.is_rt_coordinator() {
        return Ok(member.area_id.is_some());
    }
    if member.role != "volunteer" {
        return Ok(false);
    }
    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1 FROM staff_grants g
            WHERE g.community_id = $1
              AND g.membership_id = $2
              AND g.mode = $3
              AND g.revoked_at IS NULL
              AND (g.expires_at IS NULL OR g.expires_at > NOW())
              AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
              AND g.capability IN (
                  'verify_whereabouts',
                  'contingency_record',
                  'manage_operation',
                  'review_conflict',
                  'manage_sites'
              )
        )
        OR EXISTS (
            SELECT 1 FROM visitors v
            LEFT JOIN operations op
              ON op.community_id = v.community_id AND op.id = v.operation_id
            LEFT JOIN contingency_journals cj
              ON cj.community_id = v.community_id AND cj.id = v.journal_id
            WHERE v.community_id = $1
              AND v.observer_id = $4
              AND COALESCE(op.mode, cj.mode) = $3
        )
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(mode)
    .bind(member.account_id)
    .fetch_one(executor)
    .await?;
    Ok(allowed)
}

/// Checks whether a caller has authorized scope to access `/api/v1/map/operational` without
/// treating `NULL` operation parameters as an unscoped wildcard.
pub async fn has_operational_map_authority<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
    op_id: Option<Uuid>,
) -> Result<bool, AppError>
where
    E: PgExecutor<'e>,
{
    if member.is_desa_coordinator() {
        return Ok(true);
    }
    if member.is_rt_coordinator() {
        if member.area_id.is_none() {
            return Ok(false);
        }
        return match op_id {
            Some(oid) => can_read_operation(executor, member, mode, oid).await,
            None => Ok(true),
        };
    }
    if member.role != "volunteer" {
        return Ok(false);
    }

    if let Some(oid) = op_id {
        return can_read_operation(executor, member, mode, oid).await;
    }

    // No explicit operation_id requested: require an active operational grant in `mode`
    // (whose non-null operation/site/area dimensions exist in `mode`) OR an active operation-bound task in `mode`.
    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1 FROM staff_grants g
            WHERE g.community_id = $1
              AND g.membership_id = $2
              AND g.mode = $3
              AND g.revoked_at IS NULL
              AND (g.expires_at IS NULL OR g.expires_at > NOW())
              AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
              AND g.capability IN (
                  'manage_operation',
                  'verify_whereabouts',
                  'manage_sites',
                  'contingency_record',
                  'review_priority',
                  'manage_recovery'
              )
              AND (
                  g.operation_id IS NULL
                  OR EXISTS (
                      SELECT 1 FROM operations op
                      WHERE op.community_id = g.community_id
                        AND op.id = g.operation_id
                        AND op.mode = g.mode
                  )
              )
              AND (
                  g.site_id IS NULL
                  OR EXISTS (
                      SELECT 1 FROM sites s
                      WHERE s.community_id = g.community_id
                        AND s.id = g.site_id
                  )
              )
              AND (
                  g.area_id IS NULL
                  OR EXISTS (
                      SELECT 1 FROM areas a
                      WHERE a.community_id = g.community_id
                        AND a.id = g.area_id
                        AND a.active = TRUE
                  )
              )
        )
        OR EXISTS (
            SELECT 1 FROM tasks t
            JOIN operations op
              ON op.community_id = t.community_id AND op.id = t.operation_id
            WHERE t.community_id = $1
              AND t.mode = $3
              AND op.mode = $3
              AND t.operation_id IS NOT NULL
              AND t.assignee_membership_id = $2
              AND t.status NOT IN ('CANCELLED', 'REVIEWED')
        )
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(mode)
    .fetch_one(executor)
    .await?;
    Ok(allowed)
}

/// Checks whether `member` holds active mutation authority (`review_conflict` or
/// `manage_operation`) over the specific `visitor_id` resource in `mode`.
///
/// Every non-null dimension on `staff_grants` (`operation_id`, `site_id`, `area_id`) must
/// intersect the visitor's actual proven site/operation/area scope, and RT coordinators remain
/// bounded to their own `area_id`. A selected resident must also be covered by that grant.
/// When adding a new target, a manage_operation grant may cover an eligible resident in
/// an area already represented by the operation, subject to the amendment checks.
pub async fn can_review_visitor<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
    visitor_id: Uuid,
    resident_id: Option<Uuid>,
    amend: bool,
) -> Result<bool, AppError>
where
    E: PgExecutor<'e>,
{
    if member.is_desa_coordinator() {
        return Ok(true);
    }
    if member.role == "resident" {
        return Ok(false);
    }
    let rt_area_id = if member.is_rt_coordinator() {
        let Some(area_id) = member.area_id else {
            return Ok(false);
        };
        Some(area_id)
    } else if member.role == "volunteer" {
        None
    } else {
        return Ok(false);
    };

    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1
            FROM visitors v
            LEFT JOIN residents r
              ON r.community_id = v.community_id AND r.id = $6
            LEFT JOIN households h
              ON h.community_id = r.community_id AND h.id = r.household_id
            LEFT JOIN operations op
              ON op.community_id = v.community_id AND op.id = v.operation_id
            LEFT JOIN contingency_journals cj
              ON cj.community_id = v.community_id AND cj.id = v.journal_id
            WHERE v.community_id = $1
              AND v.id = $2
              AND COALESCE(op.mode, cj.mode) = $3
              AND (op.mode IS NULL OR cj.mode IS NULL OR op.mode = cj.mode)
              AND (
                  $4::UUID IS NULL
                  OR EXISTS (
                      SELECT 1 FROM shelter_stays ss
                      JOIN operations ss_op
                        ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                      JOIN operation_targets ot
                        ON ot.community_id = ss.community_id
                       AND ot.operation_id = ss.operation_id
                       AND ot.resident_id = ss.resident_id
                      WHERE ss.community_id = v.community_id
                        AND ss.site_id = v.site_id
                        AND ss_op.mode = $3
                        AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                        AND ot.area_id_snapshot = $4
                        AND ot.excluded_at IS NULL
                  )
                  OR (
                      v.operation_id IS NOT NULL
                      AND EXISTS (
                          SELECT 1 FROM operation_targets ot
                          WHERE ot.community_id = v.community_id
                            AND ot.operation_id = v.operation_id
                            AND ot.area_id_snapshot = $4
                            AND ot.excluded_at IS NULL
                      )
                      AND NOT EXISTS (
                          SELECT 1 FROM operation_targets ot2
                          WHERE ot2.community_id = v.community_id
                            AND ot2.operation_id = v.operation_id
                            AND ot2.area_id_snapshot <> $4
                            AND ot2.excluded_at IS NULL
                      )
                  )
              )
              AND EXISTS (
                  SELECT 1 FROM staff_grants g
                  WHERE g.community_id = v.community_id
                    AND g.membership_id = $5
                    AND g.mode = $3
                    AND g.revoked_at IS NULL
                    AND (g.expires_at IS NULL OR g.expires_at > NOW())
                    AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
                    AND g.capability IN ('review_conflict', 'manage_operation')
                    AND (g.operation_id IS NULL OR g.operation_id = v.operation_id)
                    AND (g.site_id IS NULL OR g.site_id = v.site_id)
                    AND ($4::UUID IS NULL OR g.area_id IS NULL OR g.area_id = $4)
                    AND ($6::UUID IS NULL OR (
                        h.id IS NOT NULL
                        AND ($4::UUID IS NULL OR h.area_id = $4)
                        AND (g.area_id IS NULL OR g.area_id = h.area_id)
                        AND (
                            (g.operation_id IS NULL AND g.site_id IS NULL)
                            OR (g.operation_id IS NOT NULL AND EXISTS (
                                SELECT 1 FROM operation_targets t
                                WHERE t.community_id = v.community_id
                                  AND t.operation_id = v.operation_id AND t.excluded_at IS NULL
                                  AND (t.resident_id = r.id OR (
                                      $7 AND g.capability = 'manage_operation'
                                      AND t.area_id_snapshot = h.area_id
                                  ))
                            ) AND (
                                g.site_id IS NULL OR EXISTS (
                                    SELECT 1 FROM shelter_stays s
                                    WHERE s.community_id = v.community_id
                                      AND s.operation_id = v.operation_id AND s.resident_id = r.id
                                      AND s.site_id = v.site_id AND s.checked_out_at IS NULL
                                ) OR ($7 AND g.capability = 'manage_operation' AND NOT EXISTS (
                                    SELECT 1 FROM shelter_stays s
                                    WHERE s.community_id = v.community_id
                                      AND s.operation_id = v.operation_id AND s.resident_id = r.id
                                      AND s.site_id <> v.site_id AND s.checked_out_at IS NULL
                                ))
                            ))
                            OR (g.operation_id IS NULL AND g.site_id IS NOT NULL AND EXISTS (
                                SELECT 1 FROM shelter_stays s
                                JOIN operations so ON so.community_id = s.community_id AND so.id = s.operation_id
                                WHERE s.community_id = v.community_id AND so.mode = $3
                                  AND (v.operation_id IS NULL OR s.operation_id = v.operation_id)
                                  AND s.site_id = v.site_id AND s.resident_id = r.id
                                  AND s.checked_out_at IS NULL
                            ))
                        )
                    ))
                    AND (
                        g.area_id IS NULL
                        OR EXISTS (
                            SELECT 1 FROM shelter_stays ss
                            JOIN operations ss_op
                              ON ss_op.community_id = ss.community_id AND ss_op.id = ss.operation_id
                            JOIN operation_targets ot
                              ON ot.community_id = ss.community_id
                             AND ot.operation_id = ss.operation_id
                             AND ot.resident_id = ss.resident_id
                            WHERE ss.community_id = v.community_id
                              AND ss.site_id = v.site_id
                              AND ss_op.mode = $3
                              AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                              AND ot.area_id_snapshot = g.area_id
                              AND ot.excluded_at IS NULL
                        )
                        OR (
                            v.operation_id IS NOT NULL
                            AND EXISTS (
                                SELECT 1 FROM operation_targets ot
                                WHERE ot.community_id = v.community_id
                                  AND ot.operation_id = v.operation_id
                                  AND ot.area_id_snapshot = g.area_id
                                  AND ot.excluded_at IS NULL
                            )
                            AND NOT EXISTS (
                                SELECT 1 FROM operation_targets ot2
                                WHERE ot2.community_id = v.community_id
                                  AND ot2.operation_id = v.operation_id
                                  AND ot2.area_id_snapshot <> g.area_id
                                  AND ot2.excluded_at IS NULL
                            )
                        )
                    )
              )
        )
        "#,
    )
    .bind(member.community_id)
    .bind(visitor_id)
    .bind(mode)
    .bind(rt_area_id)
    .bind(member.membership_id)
    .bind(resident_id)
    .bind(amend)
    .fetch_one(executor)
    .await?;

    Ok(allowed)
}

/// Checks whether `member` holds `manage_operation` authority to add/exclude a resident in
/// `target_area_id` on `op_id` (`mode`). `review_conflict` never satisfies this check.
pub async fn can_manage_operation_target<'e, E>(
    executor: E,
    member: &ActiveMember,
    mode: &str,
    op_id: Uuid,
    target_area_id: Uuid,
    context_site_id: Option<Uuid>,
) -> Result<bool, AppError>
where
    E: PgExecutor<'e>,
{
    if member.is_desa_coordinator() {
        return Ok(true);
    }
    if member.role == "resident" {
        return Ok(false);
    }
    if member.is_rt_coordinator() && member.area_id != Some(target_area_id) {
        return Ok(false);
    }
    if !member.is_rt_coordinator() && member.role != "volunteer" {
        return Ok(false);
    }

    let allowed: bool = sqlx::query_scalar(
        r#"
        SELECT EXISTS (
            SELECT 1 FROM staff_grants g
            WHERE g.community_id = $1
              AND g.membership_id = $2
              AND g.mode = $3
              AND g.revoked_at IS NULL
              AND (g.expires_at IS NULL OR g.expires_at > NOW())
              AND (g.area_id IS NOT NULL OR g.site_id IS NOT NULL OR g.operation_id IS NOT NULL)
              AND g.capability = 'manage_operation'
              AND (g.operation_id IS NULL OR g.operation_id = $4)
              AND (g.area_id IS NULL OR g.area_id = $5)
              AND (
                  g.site_id IS NULL
                  OR (
                      $6::UUID IS NOT NULL
                      AND g.site_id = $6
                      AND (
                          EXISTS (
                              SELECT 1 FROM operation_sites os
                              WHERE os.community_id = g.community_id
                                AND os.operation_id = $4
                                AND os.site_id = g.site_id
                          )
                          OR EXISTS (
                              SELECT 1 FROM shelter_stays ss
                              WHERE ss.community_id = g.community_id
                                AND ss.operation_id = $4
                                AND ss.site_id = g.site_id
                          )
                      )
                  )
              )
        )
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(mode)
    .bind(op_id)
    .bind(target_area_id)
    .bind(context_site_id)
    .fetch_one(executor)
    .await?;

    Ok(allowed)
}
