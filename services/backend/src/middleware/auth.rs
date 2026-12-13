use axum::{
    extract::FromRequestParts,
    http::{header, request::Parts},
};
use sqlx::{PgExecutor, PgPool};
use time::OffsetDateTime;
use uuid::Uuid;

use crate::{app_state::AppState, auth::tokens::hash_opaque_token, error::AppError};

type SessionAuthRow = (
    Uuid,
    Uuid,
    Uuid,
    Option<Uuid>,
    Option<Uuid>,
    bool,
    OffsetDateTime,
);
type MembershipRow = (Uuid, Uuid, String, Option<Uuid>, Option<Uuid>, i64);

#[derive(Debug, Clone)]
pub struct AuthenticatedAccount {
    pub session_id: Uuid,
    pub family_id: Uuid,
    pub account_id: Uuid,
    pub membership_id: Option<Uuid>,
    pub device_id: Option<Uuid>,
    pub must_change_password: bool,
    pub refresh_expires_at: OffsetDateTime,
}

#[derive(Debug, Clone)]
pub struct ActiveMember {
    pub session_id: Uuid,
    pub family_id: Uuid,
    pub account_id: Uuid,
    pub device_id: Option<Uuid>,
    pub refresh_expires_at: OffsetDateTime,
    pub membership_id: Uuid,
    pub community_id: Uuid,
    pub role: String,
    pub area_id: Option<Uuid>,
    pub household_id: Option<Uuid>,
    pub scope_epoch: i64,
}

impl ActiveMember {
    pub fn is_desa_coordinator(&self) -> bool {
        self.role == "coordinator" && self.area_id.is_none()
    }

    pub fn is_rt_coordinator(&self) -> bool {
        self.role == "coordinator" && self.area_id.is_some()
    }

    pub fn require_coordinator(&self) -> Result<(), AppError> {
        if self.role == "coordinator" {
            Ok(())
        } else {
            Err(AppError::Forbidden(
                "FORBIDDEN",
                "Akses khusus koordinator.".to_string(),
            ))
        }
    }

    pub fn can_manage_area(&self, target_area_id: Option<Uuid>) -> bool {
        if self.is_desa_coordinator() {
            true
        } else if self.is_rt_coordinator() {
            self.area_id.is_some() && self.area_id == target_area_id
        } else {
            false
        }
    }

    pub async fn has_capability(&self, pool: &PgPool, capability: &str) -> Result<bool, AppError> {
        self.has_scoped_capability(pool, capability, Some("operational"), None, None, None)
            .await
    }

    pub async fn has_scoped_capability(
        &self,
        pool: &PgPool,
        capability: &str,
        mode: Option<&str>,
        area_id: Option<Uuid>,
        site_id: Option<Uuid>,
        operation_id: Option<Uuid>,
    ) -> Result<bool, AppError> {
        self.has_scoped_capability_exec(pool, capability, mode, area_id, site_id, operation_id)
            .await
    }

    /// Bounded-scope authority check. A grant whose `area_id`, `site_id`, and
    /// `operation_id` are all NULL is treated as invalid (never as a community-wide
    /// wildcard), so a legacy unscoped grant cannot authorize new work.
    pub async fn has_scoped_capability_exec<'e, E>(
        &self,
        executor: E,
        capability: &str,
        mode: Option<&str>,
        area_id: Option<Uuid>,
        site_id: Option<Uuid>,
        operation_id: Option<Uuid>,
    ) -> Result<bool, AppError>
    where
        E: PgExecutor<'e>,
    {
        if self.is_desa_coordinator() {
            return Ok(true);
        }
        let expiries = self
            .matching_grant_expiries_exec(
                executor,
                capability,
                mode,
                area_id,
                site_id,
                operation_id,
            )
            .await?;
        Ok(!expiries.is_empty())
    }

    /// Community-wide authority for capabilities whose contract is explicitly unscoped
    /// (`verify_road_report`). Do not use this for any other capability: every other
    /// capability must be bounded by area/site/operation.
    pub async fn has_community_wide_capability_exec<'e, E>(
        &self,
        executor: E,
        capability: &str,
        mode: Option<&str>,
    ) -> Result<bool, AppError>
    where
        E: PgExecutor<'e>,
    {
        if self.is_desa_coordinator() {
            return Ok(true);
        }
        let expiries = self
            .grant_expiries_exec(executor, capability, mode, &GrantScope::unscoped(), true)
            .await?;
        Ok(!expiries.is_empty())
    }

    /// Returns active matching grant expiries using fail-closed scope containment:
    /// a narrow grant (e.g. `site_id = S1`) never satisfies a wider/unscoped (`None`) request,
    /// and a grant without any scope dimension is never accepted.
    pub async fn matching_grant_expiries_exec<'e, E>(
        &self,
        executor: E,
        capability: &str,
        mode: Option<&str>,
        area_id: Option<Uuid>,
        site_id: Option<Uuid>,
        operation_id: Option<Uuid>,
    ) -> Result<Vec<Option<OffsetDateTime>>, AppError>
    where
        E: PgExecutor<'e>,
    {
        let scope = GrantScope {
            area_id,
            site_id,
            operation_id,
        };
        self.grant_expiries_exec(executor, capability, mode, &scope, false)
            .await
    }

    async fn grant_expiries_exec<'e, E>(
        &self,
        executor: E,
        capability: &str,
        mode: Option<&str>,
        scope: &GrantScope,
        allow_unscoped: bool,
    ) -> Result<Vec<Option<OffsetDateTime>>, AppError>
    where
        E: PgExecutor<'e>,
    {
        let rows: Vec<Option<OffsetDateTime>> = sqlx::query_scalar(
            r#"
            SELECT expires_at
            FROM staff_grants
            WHERE community_id = $1
              AND membership_id = $2
              AND capability = $3
              AND revoked_at IS NULL
              AND (expires_at IS NULL OR expires_at > NOW())
              AND ($4::TEXT IS NOT NULL AND mode = $4)
              AND (area_id IS NULL OR area_id = $5)
              AND (site_id IS NULL OR site_id = $6)
              AND (operation_id IS NULL OR operation_id = $7)
              AND (
                  $8::BOOL
                  OR area_id IS NOT NULL
                  OR site_id IS NOT NULL
                  OR operation_id IS NOT NULL
              )
            "#,
        )
        .bind(self.community_id)
        .bind(self.membership_id)
        .bind(capability)
        .bind(mode)
        .bind(scope.area_id)
        .bind(scope.site_id)
        .bind(scope.operation_id)
        .bind(allow_unscoped)
        .fetch_all(executor)
        .await?;
        Ok(rows)
    }
}

/// Requested grant scope for a capability check. `None` means "not constrained on this
/// dimension"; it never matches a grant that leaves every dimension NULL unless the caller
/// explicitly allows unscoped grants (only `verify_road_report` today).
struct GrantScope {
    area_id: Option<Uuid>,
    site_id: Option<Uuid>,
    operation_id: Option<Uuid>,
}

impl GrantScope {
    fn unscoped() -> Self {
        Self {
            area_id: None,
            site_id: None,
            operation_id: None,
        }
    }
}

fn extract_bearer_token(parts: &Parts) -> Result<&str, AppError> {
    let raw = parts
        .headers
        .get(header::AUTHORIZATION)
        .ok_or_else(|| {
            AppError::Unauthorized("SESSION_EXPIRED", "Token autentikasi wajib.".to_string())
        })?
        .to_str()
        .map_err(|_| {
            AppError::Unauthorized(
                "SESSION_EXPIRED",
                "Header otorisasi tidak valid.".to_string(),
            )
        })?;
    let token = raw.strip_prefix("Bearer ").ok_or_else(|| {
        AppError::Unauthorized("SESSION_EXPIRED", "Format Bearer tidak valid.".to_string())
    })?;
    let trimmed = token.trim();
    if trimmed.is_empty() {
        return Err(AppError::Unauthorized(
            "SESSION_EXPIRED",
            "Token kosong.".to_string(),
        ));
    }
    Ok(trimmed)
}

impl FromRequestParts<AppState> for AuthenticatedAccount {
    type Rejection = AppError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        let raw_token = extract_bearer_token(parts)?;
        let token_hash = hash_opaque_token(raw_token);

        let row: Option<SessionAuthRow> = sqlx::query_as(
            r#"
            SELECT s.id, s.family_id, s.account_id, s.membership_id, s.device_id,
                   a.must_change_password, s.refresh_expires_at
            FROM sessions s
            JOIN accounts a ON a.id = s.account_id
            JOIN refresh_families rf ON rf.id = s.family_id
            LEFT JOIN devices d ON d.id = s.device_id
            WHERE s.access_token_hash = $1
              AND s.revoked_at IS NULL
              AND s.rotated_at IS NULL
              AND s.access_expires_at > NOW()
              AND rf.revoked_at IS NULL
              AND rf.absolute_expires_at > NOW()
              AND a.disabled = FALSE
              AND (s.device_id IS NULL OR d.status = 'active')
            LIMIT 1
            "#,
        )
        .bind(token_hash.as_slice())
        .fetch_optional(&state.db)
        .await?;

        let (
            session_id,
            family_id,
            account_id,
            membership_id,
            device_id,
            must_change_password,
            refresh_expires_at,
        ) = row.ok_or_else(|| {
            AppError::Unauthorized(
                "SESSION_EXPIRED",
                "Sesi tidak valid atau telah berakhir.".to_string(),
            )
        })?;

        Ok(Self {
            session_id,
            family_id,
            account_id,
            membership_id,
            device_id,
            must_change_password,
            refresh_expires_at,
        })
    }
}

impl FromRequestParts<AppState> for ActiveMember {
    type Rejection = AppError;

    async fn from_request_parts(
        parts: &mut Parts,
        state: &AppState,
    ) -> Result<Self, Self::Rejection> {
        let auth = AuthenticatedAccount::from_request_parts(parts, state).await?;
        if auth.must_change_password {
            return Err(AppError::PasswordChangeRequired);
        }

        let row: Option<MembershipRow> = if let Some(mem_id) = auth.membership_id {
            sqlx::query_as(
                r#"
                    SELECT id, community_id, role, area_id, household_id, scope_epoch
                    FROM memberships
                    WHERE id = $1 AND account_id = $2 AND active = TRUE
                    LIMIT 1
                    "#,
            )
            .bind(mem_id)
            .bind(auth.account_id)
            .fetch_optional(&state.db)
            .await?
        } else {
            sqlx::query_as(
                r#"
                    SELECT id, community_id, role, area_id, household_id, scope_epoch
                    FROM memberships
                    WHERE account_id = $1 AND active = TRUE
                    ORDER BY created_at ASC
                    LIMIT 1
                    "#,
            )
            .bind(auth.account_id)
            .fetch_optional(&state.db)
            .await?
        };

        let (membership_id, community_id, role, area_id, household_id, scope_epoch) = row
            .ok_or_else(|| {
                AppError::Forbidden("SCOPE_REVOKED", "Keanggotaan tidak aktif.".to_string())
            })?;

        Ok(Self {
            session_id: auth.session_id,
            family_id: auth.family_id,
            account_id: auth.account_id,
            device_id: auth.device_id,
            refresh_expires_at: auth.refresh_expires_at,
            membership_id,
            community_id,
            role,
            area_id,
            household_id,
            scope_epoch,
        })
    }
}
