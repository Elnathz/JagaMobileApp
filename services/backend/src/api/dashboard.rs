use axum::{
    extract::{Query, State},
    http::StatusCode,
    Json,
};
use serde::{Deserialize, Serialize};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{
    api::{
        cycles::{format_utc, parse_cycle_mode},
        envelope::{wrap_response, ApiEnvelope},
        scope::can_read_operation,
    },
    app_state::AppState,
    error::AppError,
    middleware::auth::ActiveMember,
};

#[derive(Debug, Deserialize, Default)]
pub struct DashboardQuery {
    pub mode: Option<String>,
    pub cycle_id: Option<Uuid>,
    pub operation_id: Option<Uuid>,
    pub area_id: Option<Uuid>,
}

#[derive(Debug, sqlx::FromRow)]
struct LatestReportSummaryRow {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub version_seq: i64,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub received_at: OffsetDateTime,
}

#[derive(Debug, Serialize)]
pub struct LatestReportSummary {
    pub id: Uuid,
    pub volcano_id: Uuid,
    pub version_seq: i64,
    pub title: Option<String>,
    pub level_raw: Option<String>,
    pub received_at: String,
}

#[derive(Debug, sqlx::FromRow)]
struct CycleMetaRow {
    pub id: Uuid,
    pub status: String,
    pub version: i64,
    pub report_version_id: Uuid,
    pub local_note: Option<String>,
    pub opened_at: OffsetDateTime,
    pub closed_at: Option<OffsetDateTime>,
    pub superseded_by: Option<Uuid>,
}

#[derive(Debug, sqlx::FromRow)]
struct CycleCoverageRow {
    pub total_households: i64,
    pub confirmed_households: i64,
    pub self_confirmed: i64,
    pub assisted_confirmed: i64,
}

#[derive(Debug, Serialize)]
pub struct CycleDashboardSection {
    pub id: Uuid,
    pub status: String,
    pub version: i64,
    pub report_version_id: Uuid,
    pub needs_version_review: bool,
    pub local_note: Option<String>,
    pub opened_at: String,
    pub closed_at: Option<String>,
    pub superseded_by: Option<Uuid>,
    pub total_households: i64,
    pub confirmed_households: i64,
    pub unconfirmed_households: i64,
    pub self_confirmed: i64,
    pub assisted_confirmed: i64,
    pub coverage_ratio: Option<f64>,
}

#[derive(Debug, sqlx::FromRow)]
struct HelpRequestCountsRow {
    pub open_requests: i64,
    pub resolved_requests: i64,
    pub cancelled_requests: i64,
}

#[derive(Debug, sqlx::FromRow)]
struct TaskCountsRow {
    pub active_tasks: i64,
    pub pending_review_tasks: i64,
    pub reviewed_tasks: i64,
}

#[derive(Debug, Serialize)]
pub struct AssistanceDashboardSection {
    pub open_requests: i64,
    pub resolved_requests: i64,
    pub cancelled_requests: i64,
    pub active_tasks: i64,
    pub pending_review_tasks: i64,
    pub reviewed_tasks: i64,
}

#[derive(Debug, sqlx::FromRow)]
struct OperationMetaRow {
    pub id: Uuid,
    pub status: String,
    pub version: i64,
    pub authority_ref: String,
    pub opened_at: Option<OffsetDateTime>,
}

#[derive(Debug, sqlx::FromRow)]
struct OperationTargetCountsRow {
    pub total_targets: i64,
    pub verified_shelter: i64,
    pub verified_assembly: i64,
    pub verified_other: i64,
    pub reported_unverified: i64,
    pub unknown: i64,
    pub conflicts: i64,
}

#[derive(Debug, Serialize)]
pub struct OperationDashboardSection {
    pub id: Uuid,
    pub status: String,
    pub version: i64,
    pub authority_ref: String,
    pub opened_at: Option<String>,
    pub total_targets: i64,
    pub verified_shelter: i64,
    pub verified_assembly: i64,
    pub verified_other: i64,
    pub reported_unverified: i64,
    pub unknown: i64,
    pub conflicts: i64,
    pub unlisted_visitors: i64,
}

#[derive(Debug, Serialize)]
pub struct DashboardData {
    pub community_id: Uuid,
    pub mode: String,
    pub area_id: Option<Uuid>,
    pub latest_report_version: Option<LatestReportSummary>,
    pub needs_version_review: bool,
    pub cycle: Option<CycleDashboardSection>,
    pub assistance: AssistanceDashboardSection,
    pub operation: Option<OperationDashboardSection>,
}

pub async fn get_dashboard(
    State(state): State<AppState>,
    member: ActiveMember,
    Query(query): Query<DashboardQuery>,
) -> Result<(StatusCode, Json<ApiEnvelope<DashboardData>>), AppError> {
    member.require_coordinator()?;
    let mode = parse_cycle_mode(query.mode.as_deref())?;

    let effective_area_id = match member.area_id {
        Some(member_area) => {
            if let Some(requested_area) = query.area_id {
                if requested_area != member_area {
                    return Err(AppError::Forbidden(
                        "FORBIDDEN",
                        "Koordinator RT hanya dapat melihat dashboard wilayahnya sendiri."
                            .to_string(),
                    ));
                }
            }
            Some(member_area)
        }
        None => {
            if let Some(requested_area) = query.area_id {
                let exists: bool = sqlx::query_scalar(
                    "SELECT EXISTS(SELECT 1 FROM areas WHERE id = $1 AND community_id = $2)",
                )
                .bind(requested_area)
                .bind(member.community_id)
                .fetch_one(&state.db)
                .await?;
                if !exists {
                    return Err(AppError::NotFound);
                }
            }
            query.area_id
        }
    };

    let latest_report_row = sqlx::query_as::<_, LatestReportSummaryRow>(
        r#"
        SELECT id, volcano_id, version_seq, title, level_raw, received_at
        FROM report_versions
        WHERE mode = $1
        ORDER BY received_at DESC, version_seq DESC
        LIMIT 1
        "#,
    )
    .bind(state.magma_mode.as_str())
    .fetch_optional(&state.db)
    .await?;

    let latest_report_version = latest_report_row.map(|r| LatestReportSummary {
        id: r.id,
        volcano_id: r.volcano_id,
        version_seq: r.version_seq,
        title: r.title,
        level_raw: r.level_raw,
        received_at: format_utc(r.received_at),
    });

    let cycle_row = if let Some(cycle_id) = query.cycle_id {
        let found = sqlx::query_as::<_, CycleMetaRow>(
            r#"
            SELECT id, status, version, report_version_id, local_note, opened_at, closed_at, superseded_by
            FROM info_cycles
            WHERE id = $1 AND community_id = $2 AND mode = $3
            "#,
        )
        .bind(cycle_id)
        .bind(member.community_id)
        .bind(mode)
        .fetch_optional(&state.db)
        .await?;
        Some(found.ok_or(AppError::NotFound)?)
    } else {
        sqlx::query_as::<_, CycleMetaRow>(
            r#"
            SELECT id, status, version, report_version_id, local_note, opened_at, closed_at, superseded_by
            FROM info_cycles
            WHERE community_id = $1 AND mode = $2 AND status = 'OPEN'
            LIMIT 1
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .fetch_optional(&state.db)
        .await?
    };

    let cycle = match cycle_row {
        Some(c) => {
            let latest_for_volcano: Option<Uuid> = sqlx::query_scalar(
                r#"
                SELECT id
                FROM report_versions
                WHERE volcano_id = (SELECT volcano_id FROM report_versions WHERE id = $1)
                  AND mode = $2
                ORDER BY version_seq DESC
                LIMIT 1
                "#,
            )
            .bind(c.report_version_id)
            .bind(state.magma_mode.as_str())
            .fetch_optional(&state.db)
            .await?;

            let needs_review = latest_for_volcano
                .map(|latest_id| latest_id != c.report_version_id)
                .unwrap_or(false);

            let coverage = sqlx::query_as::<_, CycleCoverageRow>(
                r#"
                SELECT
                    COUNT(*)::BIGINT AS total_households,
                    COUNT(a.id)::BIGINT AS confirmed_households,
                    COUNT(a.id) FILTER (WHERE a.confirmation_method = 'self')::BIGINT AS self_confirmed,
                    COUNT(a.id) FILTER (WHERE a.confirmation_method = 'assisted')::BIGINT AS assisted_confirmed
                FROM cycle_households ch
                LEFT JOIN acknowledgements a
                    ON a.cycle_id = ch.cycle_id
                   AND a.household_id = ch.household_id
                   AND a.community_id = ch.community_id
                   AND a.report_version_id = $3
                WHERE ch.community_id = $1
                  AND ch.cycle_id = $2
                  AND ($4::UUID IS NULL OR ch.area_id_snapshot = $4)
                "#,
            )
            .bind(member.community_id)
            .bind(c.id)
            .bind(c.report_version_id)
            .bind(effective_area_id)
            .fetch_one(&state.db)
            .await?;

            let unconfirmed_households = coverage
                .total_households
                .saturating_sub(coverage.confirmed_households);
            let coverage_ratio = if coverage.total_households == 0 {
                None
            } else {
                Some(coverage.confirmed_households as f64 / coverage.total_households as f64)
            };

            Some(CycleDashboardSection {
                id: c.id,
                status: c.status,
                version: c.version,
                report_version_id: c.report_version_id,
                needs_version_review: needs_review,
                local_note: c.local_note,
                opened_at: format_utc(c.opened_at),
                closed_at: c.closed_at.map(format_utc),
                superseded_by: c.superseded_by,
                total_households: coverage.total_households,
                confirmed_households: coverage.confirmed_households,
                unconfirmed_households,
                self_confirmed: coverage.self_confirmed,
                assisted_confirmed: coverage.assisted_confirmed,
                coverage_ratio,
            })
        }
        None => None,
    };

    let help_counts = sqlx::query_as::<_, HelpRequestCountsRow>(
        r#"
        SELECT
            COUNT(*) FILTER (WHERE hr.status IN ('OPEN', 'ASSIGNED', 'IN_PROGRESS'))::BIGINT AS open_requests,
            COUNT(*) FILTER (WHERE hr.status = 'RESOLVED')::BIGINT AS resolved_requests,
            COUNT(*) FILTER (WHERE hr.status = 'CANCELLED')::BIGINT AS cancelled_requests
        FROM help_requests hr
        LEFT JOIN households h ON h.community_id = hr.community_id AND h.id = hr.household_id
        LEFT JOIN residents r ON r.community_id = hr.community_id AND r.id = hr.resident_id
        LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
        WHERE hr.community_id = $1
          AND hr.mode = $2
          AND ($3::UUID IS NULL OR COALESCE(h.area_id, h_res.area_id) = $3)
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(effective_area_id)
    .fetch_one(&state.db)
    .await?;

    let task_counts = sqlx::query_as::<_, TaskCountsRow>(
        r#"
        SELECT
            COUNT(*) FILTER (WHERE t.status IN ('ASSIGNED', 'IN_PROGRESS'))::BIGINT AS active_tasks,
            COUNT(*) FILTER (WHERE t.status = 'OUTCOME_RECORDED')::BIGINT AS pending_review_tasks,
            COUNT(*) FILTER (WHERE t.status = 'REVIEWED')::BIGINT AS reviewed_tasks
        FROM tasks t
        LEFT JOIN households h ON h.community_id = t.community_id AND h.id = t.household_id
        LEFT JOIN residents r ON r.community_id = t.community_id AND r.id = t.resident_id
        LEFT JOIN households h_res ON h_res.community_id = r.community_id AND h_res.id = r.household_id
        WHERE t.community_id = $1
          AND t.mode = $2
          AND ($3::UUID IS NULL OR COALESCE(h.area_id, h_res.area_id) = $3)
        "#,
    )
    .bind(member.community_id)
    .bind(mode)
    .bind(effective_area_id)
    .fetch_one(&state.db)
    .await?;

    let op_row = if let Some(operation_id) = query.operation_id {
        let found = sqlx::query_as::<_, OperationMetaRow>(
            r#"
            SELECT id, status, version, authority_ref, opened_at
            FROM operations
            WHERE id = $1 AND community_id = $2 AND mode = $3
            "#,
        )
        .bind(operation_id)
        .bind(member.community_id)
        .bind(mode)
        .fetch_optional(&state.db)
        .await?
        .ok_or(AppError::NotFound)?;
        if !can_read_operation(&state.db, &member, mode, found.id).await? {
            return Err(AppError::Forbidden(
                "FORBIDDEN",
                "Tidak berwenang melihat dashboard operasi ini.".to_string(),
            ));
        }
        Some(found)
    } else {
        let candidates = sqlx::query_as::<_, OperationMetaRow>(
            r#"
            SELECT id, status, version, authority_ref, opened_at
            FROM operations
            WHERE community_id = $1 AND mode = $2 AND status = 'OPEN'
            ORDER BY opened_at DESC NULLS LAST, created_at DESC, id ASC
            "#,
        )
        .bind(member.community_id)
        .bind(mode)
        .fetch_all(&state.db)
        .await?;
        let mut matched = None;
        for cand in candidates {
            if can_read_operation(&state.db, &member, mode, cand.id).await? {
                matched = Some(cand);
                break;
            }
        }
        matched
    };

    let operation = match op_row {
        Some(op) => {
            let counts = sqlx::query_as::<_, OperationTargetCountsRow>(
                r#"
                SELECT
                    COUNT(*)::BIGINT AS total_targets,
                    COUNT(*) FILTER (WHERE COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_SHELTER')::BIGINT AS verified_shelter,
                    COUNT(*) FILTER (WHERE COALESCE(pos.conflict, FALSE) = FALSE AND pos.status = 'VERIFIED_ASSEMBLY')::BIGINT AS verified_assembly,
                    COUNT(*) FILTER (WHERE COALESCE(pos.conflict, FALSE) = FALSE AND pos.status IN ('VERIFIED_DEPARTED', 'VERIFIED_ELSEWHERE', 'VERIFIED_CHECKED_OUT', 'VERIFIED_RETURNED'))::BIGINT AS verified_other,
                    COUNT(*) FILTER (WHERE COALESCE(pos.conflict, FALSE) = FALSE AND pos.status IN ('REPORTED_HOME', 'REPORTED_ELSEWHERE', 'REPORTED_IN_TRANSIT'))::BIGINT AS reported_unverified,
                    COUNT(*) FILTER (WHERE COALESCE(pos.conflict, FALSE) = FALSE AND COALESCE(pos.status, 'UNKNOWN') = 'UNKNOWN')::BIGINT AS unknown,
                    COUNT(*) FILTER (WHERE COALESCE(pos.conflict, FALSE) = TRUE)::BIGINT AS conflicts
                FROM operation_targets ot
                LEFT JOIN person_operation_state pos
                    ON pos.community_id = ot.community_id
                   AND pos.operation_id = ot.operation_id
                   AND pos.resident_id = ot.resident_id
                WHERE ot.community_id = $1
                  AND ot.operation_id = $2
                  AND ot.excluded_at IS NULL
                  AND ($3::UUID IS NULL OR ot.area_id_snapshot = $3)
                "#,
            )
            .bind(member.community_id)
            .bind(op.id)
            .bind(effective_area_id)
            .fetch_one(&state.db)
            .await?;

            let unlisted_visitors: i64 = if member.is_desa_coordinator()
                && effective_area_id.is_none()
            {
                sqlx::query_scalar(
                    r#"
                    SELECT COUNT(*)::BIGINT
                    FROM visitors
                    WHERE community_id = $1
                      AND operation_id = $2
                      AND status = 'UNMATCHED'
                    "#,
                )
                .bind(member.community_id)
                .bind(op.id)
                .fetch_one(&state.db)
                .await?
            } else if member.is_desa_coordinator() {
                sqlx::query_scalar(
                    r#"
                    SELECT COUNT(*)::BIGINT
                    FROM visitors v
                    WHERE v.community_id = $1
                      AND v.operation_id = $2
                      AND v.status = 'UNMATCHED'
                      AND (
                          EXISTS (
                              SELECT 1 FROM shelter_stays ss
                              JOIN operation_targets ot
                                ON ot.community_id = ss.community_id
                               AND ot.operation_id = ss.operation_id
                               AND ot.resident_id = ss.resident_id
                              WHERE ss.community_id = v.community_id
                                AND ss.operation_id = v.operation_id
                                AND ss.site_id = v.site_id
                                AND ot.area_id_snapshot = $3
                          )
                          OR (
                              EXISTS (
                                  SELECT 1 FROM operation_targets ot
                                  WHERE ot.community_id = v.community_id
                                    AND ot.operation_id = v.operation_id
                                    AND ot.area_id_snapshot = $3
                                    AND ot.excluded_at IS NULL
                              )
                              AND NOT EXISTS (
                                  SELECT 1 FROM operation_targets ot2
                                  WHERE ot2.community_id = v.community_id
                                    AND ot2.operation_id = v.operation_id
                                    AND ot2.area_id_snapshot <> $3
                                    AND ot2.excluded_at IS NULL
                              )
                          )
                      )
                    "#,
                )
                .bind(member.community_id)
                .bind(op.id)
                .bind(effective_area_id)
                .fetch_one(&state.db)
                .await?
            } else {
                sqlx::query_scalar(
                    r#"
                    SELECT COUNT(*)::BIGINT
                    FROM visitors v
                    JOIN operations op ON op.community_id = v.community_id AND op.id = v.operation_id
                    WHERE v.community_id = $1
                      AND v.operation_id = $2
                      AND op.mode = $3
                      AND v.status = 'UNMATCHED'
                      AND (
                          v.observer_id = $6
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
                                        AND ss.operation_id = v.operation_id
                                        AND ss.site_id = v.site_id
                                        AND ot.area_id_snapshot = $4
                                        AND ot.excluded_at IS NULL
                                  )
                                  OR (
                                      EXISTS (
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
                          OR EXISTS (
                              SELECT 1 FROM staff_grants g
                              WHERE g.community_id = v.community_id
                                AND g.membership_id = $5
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
                                        JOIN operation_targets ot
                                          ON ot.community_id = ss.community_id
                                         AND ot.operation_id = ss.operation_id
                                         AND ot.resident_id = ss.resident_id
                                        WHERE ss.community_id = v.community_id
                                          AND ss.operation_id = v.operation_id
                                          AND ss.site_id = v.site_id
                                          AND ot.area_id_snapshot = g.area_id
                                          AND ot.excluded_at IS NULL
                                    )
                                    OR (
                                        EXISTS (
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
                .bind(op.id)
                .bind(mode)
                .bind(effective_area_id)
                .bind(member.membership_id)
                .bind(member.account_id)
                .fetch_one(&state.db)
                .await?
            };

            Some(OperationDashboardSection {
                id: op.id,
                status: op.status,
                version: op.version,
                authority_ref: op.authority_ref,
                opened_at: op.opened_at.map(format_utc),
                total_targets: counts.total_targets,
                verified_shelter: counts.verified_shelter,
                verified_assembly: counts.verified_assembly,
                verified_other: counts.verified_other,
                reported_unverified: counts.reported_unverified,
                unknown: counts.unknown,
                conflicts: counts.conflicts,
                unlisted_visitors,
            })
        }
        None => None,
    };

    let needs_version_review = cycle
        .as_ref()
        .map(|c| c.needs_version_review)
        .unwrap_or(false);

    Ok((
        StatusCode::OK,
        Json(wrap_response(
            DashboardData {
                community_id: member.community_id,
                mode: mode.to_string(),
                area_id: effective_area_id,
                latest_report_version,
                needs_version_review,
                cycle,
                assistance: AssistanceDashboardSection {
                    open_requests: help_counts.open_requests,
                    resolved_requests: help_counts.resolved_requests,
                    cancelled_requests: help_counts.cancelled_requests,
                    active_tasks: task_counts.active_tasks,
                    pending_review_tasks: task_counts.pending_review_tasks,
                    reviewed_tasks: task_counts.reviewed_tasks,
                },
                operation,
            },
            state.magma_mode,
            Some(member.scope_epoch),
        )),
    ))
}
