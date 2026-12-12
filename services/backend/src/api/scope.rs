use sqlx::PgExecutor;
use uuid::Uuid;

use crate::{error::AppError, middleware::auth::ActiveMember};

/// Centralized server-side authorization policy for reading a site (`sites` row).
///
/// Rules:
/// - Desa coordinator (`is_desa_coordinator()`): all sites in `member.community_id`.
/// - Resident: never authorized for private site endpoints (`false`).
/// - Public sites (`public_visible = TRUE`): visible to staff when `require_private_authority == false`,
///   while detailed private metrics (`get_site_occupancy`) require `require_private_authority == true`.
/// - RT coordinator (`is_rt_coordinator()`, requires non-null `area_id`, fail-closed if `None`):
///   authorized if the site has a proven RT-area relation in `mode` (stay by an RT resident or an
///   operation exclusively targeting that RT) OR an active scoped `staff_grants` covering the site.
/// - Volunteer: authorized ONLY if an active `staff_grants` covers the site in `mode` OR an active
///   assigned task has its subject staying at that site in `mode`.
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
            FROM sites s
            WHERE s.community_id = $1
              AND s.id = $2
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
                                AND ot.area_id_snapshot = $4
                          )
                          OR EXISTS (
                              SELECT 1 FROM operation_sites os
                              JOIN operations op
                                ON op.community_id = s.community_id AND op.id = os.operation_id
                              WHERE os.site_id = s.id
                                AND op.mode = $5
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
                                AND g.capability IN ('manage_sites', 'verify_whereabouts', 'manage_operation', 'contingency_record')
                                AND (
                                    g.site_id = s.id
                                    OR (
                                        g.site_id IS NULL
                                        AND g.operation_id IS NOT NULL
                                        AND EXISTS (
                                            SELECT 1 FROM operation_sites os
                                            JOIN operations op
                                              ON op.community_id = s.community_id AND op.id = os.operation_id
                                            WHERE os.operation_id = g.operation_id
                                              AND os.site_id = s.id
                                              AND op.mode = $5
                                        )
                                        AND (
                                            g.area_id IS NULL
                                            OR EXISTS (
                                                SELECT 1 FROM shelter_stays ss
                                                JOIN operation_targets ot
                                                  ON ot.community_id = ss.community_id
                                                 AND ot.operation_id = ss.operation_id
                                                 AND ot.resident_id = ss.resident_id
                                                WHERE ss.community_id = s.community_id
                                                  AND ss.operation_id = g.operation_id
                                                  AND ss.site_id = s.id
                                                  AND ot.area_id_snapshot = g.area_id
                                            )
                                            OR (
                                                EXISTS (
                                                    SELECT 1 FROM operation_targets ot
                                                    WHERE ot.community_id = s.community_id
                                                      AND ot.operation_id = g.operation_id
                                                      AND ot.area_id_snapshot = g.area_id
                                                      AND ot.excluded_at IS NULL
                                                )
                                                AND NOT EXISTS (
                                                    SELECT 1 FROM operation_targets ot2
                                                    WHERE ot2.community_id = s.community_id
                                                      AND ot2.operation_id = g.operation_id
                                                      AND ot2.area_id_snapshot <> g.area_id
                                                      AND ot2.excluded_at IS NULL
                                                )
                                            )
                                        )
                                    )
                                    OR (
                                        g.site_id IS NULL
                                        AND g.operation_id IS NULL
                                        AND g.area_id IS NULL
                                        AND g.capability = 'manage_sites'
                                    )
                                )
                          )
                          OR (
                              $6::BOOL
                              AND EXISTS (
                                  SELECT 1 FROM tasks t
                                  JOIN shelter_stays ss
                                    ON ss.community_id = t.community_id
                                   AND ss.operation_id = t.operation_id
                                   AND ss.site_id = s.id
                                  WHERE t.community_id = s.community_id
                                    AND t.mode = $5
                                    AND t.assignee_membership_id = $7
                                    AND t.status NOT IN ('CANCELLED', 'REVIEWED')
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
    .fetch_one(executor)
    .await?;

    Ok(allowed)
}

/// Centralized server-side authorization policy for reading an operation (`operations` row).
///
/// Rules:
/// - Desa coordinator: all operations in `member.community_id`.
/// - RT coordinator (`area_id` required, fail-closed if `None`): operations that have at least one
///   active target in `member.area_id` OR match an active scoped `staff_grants`.
/// - Volunteer: operations matching an active scoped `staff_grants` (respecting `mode`, `operation_id`,
///   `site_id` via `operation_sites`, and `area_id` via `operation_targets`) OR an active assigned task.
/// - Resident: `false`.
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
            WHERE v.community_id = $1
              AND v.id = $2
              AND COALESCE(op.mode, 'operational') = $3
              AND (
                  v.observer_id = $7
                  OR (
                      $4::UUID IS NOT NULL
                      AND (
                          EXISTS (
                              SELECT 1 FROM shelter_stays ss
                              JOIN operation_targets ot
                                ON ot.community_id = ss.community_id
                               AND ot.operation_id = ss.operation_id
                               AND ot.resident_id = ss.resident_id
                              WHERE ss.community_id = v.community_id
                                AND ss.site_id = v.site_id
                                AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                                AND ot.area_id_snapshot = $4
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
                                    JOIN operation_targets ot
                                      ON ot.community_id = ss.community_id
                                     AND ot.operation_id = ss.operation_id
                                     AND ot.resident_id = ss.resident_id
                                    WHERE ss.community_id = v.community_id
                                      AND ss.site_id = v.site_id
                                      AND (v.operation_id IS NULL OR ss.operation_id = v.operation_id)
                                      AND ot.area_id_snapshot = g.area_id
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

/// Checks whether a volunteer has any active grant or task allowing access to visitor list endpoint.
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
            WHERE v.community_id = $1
              AND v.observer_id = $4
              AND COALESCE(op.mode, 'operational') = $3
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

/// Checks whether a caller has any authorized scope to access `/api/v1/map/operational`.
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
              AND g.capability IN (
                  'manage_operation',
                  'verify_whereabouts',
                  'manage_sites',
                  'contingency_record',
                  'review_priority',
                  'manage_recovery'
              )
              AND ($4::UUID IS NULL OR g.operation_id IS NULL OR g.operation_id = $4)
        )
        OR EXISTS (
            SELECT 1 FROM tasks t
            WHERE t.community_id = $1
              AND t.mode = $3
              AND t.assignee_membership_id = $2
              AND t.status NOT IN ('CANCELLED', 'REVIEWED')
              AND ($4::UUID IS NULL OR t.operation_id = $4)
        )
        "#,
    )
    .bind(member.community_id)
    .bind(member.membership_id)
    .bind(mode)
    .bind(op_id)
    .fetch_one(executor)
    .await?;
    Ok(allowed)
}
