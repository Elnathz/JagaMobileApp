use axum::body::Body;
use axum::http::{Method, Request, StatusCode};
use http_body_util::BodyExt;
use jaga_backend::{
    app_state::AppState, auth::password::hash_password_sync, build_router, config::MagmaMode,
};
use serde_json::{json, Value};
use sqlx::postgres::PgPoolOptions;
use sqlx::PgPool;
use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;
use std::time::Duration;
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use tower::ServiceExt;
use uuid::Uuid;

struct TempDb {
    admin_url: String,
    db_name: String,
    pool: PgPool,
}

impl TempDb {
    async fn create() -> Self {
        let _ = dotenvy::dotenv();
        let base_url = std::env::var("DATABASE_URL").unwrap_or_else(|_| {
            "postgres://jaga:jaga_dev_local_only@127.0.0.1:5432/jaga_fixture".to_string()
        });
        let (prefix, _) = base_url
            .rsplit_once('/')
            .expect("DATABASE_URL must contain '/'");
        let admin_url = format!("{prefix}/postgres");
        let db_name = format!("jaga_test_{}", Uuid::new_v4().simple());
        let test_url = format!("{prefix}/{db_name}");

        let admin_pool = PgPoolOptions::new()
            .max_connections(2)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&admin_url)
            .await
            .expect("connect to postgres admin db");

        sqlx::query(&format!(r#"CREATE DATABASE "{db_name}""#))
            .execute(&admin_pool)
            .await
            .expect("create temp test database");
        admin_pool.close().await;

        let pool = PgPoolOptions::new()
            .max_connections(5)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&test_url)
            .await
            .expect("connect to temp test database");

        sqlx::migrate!("./migrations")
            .run(&pool)
            .await
            .expect("run migrations on temp test database");

        Self {
            admin_url,
            db_name,
            pool,
        }
    }

    async fn cleanup(self) {
        self.pool.close().await;
        if let Ok(admin_pool) = PgPoolOptions::new()
            .max_connections(2)
            .acquire_timeout(Duration::from_secs(5))
            .connect(&self.admin_url)
            .await
        {
            let _ = sqlx::query(
                "SELECT pg_terminate_backend(pid) FROM pg_stat_activity WHERE datname = $1 AND pid <> pg_backend_pid()",
            )
            .bind(&self.db_name)
            .execute(&admin_pool)
            .await;
            let _ = sqlx::query(&format!(r#"DROP DATABASE IF EXISTS "{}""#, self.db_name))
                .execute(&admin_pool)
                .await;
            admin_pool.close().await;
        }
    }
}

async fn send_req(
    app: &axum::Router,
    method: Method,
    uri: &str,
    token: Option<&str>,
    body: Option<Value>,
) -> (StatusCode, Value) {
    let mut builder = Request::builder().method(method).uri(uri);
    if let Some(tok) = token {
        builder = builder.header("authorization", format!("Bearer {tok}"));
    }
    let req = if let Some(b) = body {
        builder = builder.header("content-type", "application/json");
        builder.body(Body::from(b.to_string())).unwrap()
    } else {
        builder.body(Body::empty()).unwrap()
    };
    let resp = app.clone().oneshot(req).await.unwrap();
    let status = resp.status();
    let bytes = resp.into_body().collect().await.unwrap().to_bytes();
    let val = serde_json::from_slice(&bytes).unwrap_or(Value::Null);
    (status, val)
}

fn load_openapi() -> String {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let openapi_path = manifest_dir
        .join("..")
        .join("..")
        .join("contracts")
        .join("openapi.yaml");
    std::fs::read_to_string(&openapi_path).expect("read contracts/openapi.yaml")
}

fn validate_sync_envelope(yaml: &str, data_schema: &str, response: &Value) -> Result<(), String> {
    let Some(envelope) = response.as_object() else {
        return Err("expected response envelope object".into());
    };
    if envelope.len() != 2 || !envelope.contains_key("meta") || !envelope.contains_key("data") {
        return Err("expected data and meta in response envelope".into());
    }
    let meta = &envelope["meta"];
    let data = &envelope["data"];
    validate_object_against_schema(yaml, "ResponseMeta", meta)?;
    validate_object_against_schema(yaml, data_schema, data)?;
    let expected_epoch = match data_schema {
        "BootstrapData" => &data["session"]["scope_epoch"],
        "SyncPullData" => &data["scope_epoch"],
        _ => return Err(format!("unsupported response schema: {data_schema}")),
    };
    if !expected_epoch.is_i64() || meta["scope_epoch"] != *expected_epoch {
        return Err("meta.scope_epoch must match the data scope epoch".into());
    }
    Ok(())
}

fn extract_schema_block<'a>(yaml: &'a str, schema_name: &str) -> &'a str {
    let needle = format!("    {schema_name}:");
    let start = yaml
        .find(&needle)
        .unwrap_or_else(|| panic!("missing schema {schema_name} in openapi.yaml"));
    let rest = &yaml[start + needle.len()..];
    let mut offset = 0usize;
    for (idx, line) in rest.split_inclusive('\n').enumerate() {
        let trimmed = line.trim();
        if idx > 0 && !trimmed.is_empty() && !line.starts_with("      ") && !line.starts_with("  #")
        {
            return &rest[..offset];
        }
        offset += line.len();
    }
    rest
}

fn parse_inline_list(raw: &str) -> Vec<String> {
    raw.trim()
        .trim_start_matches('[')
        .trim_end_matches(']')
        .split(',')
        .map(|s| s.trim().trim_matches('"').to_string())
        .filter(|s| !s.is_empty())
        .collect()
}

#[derive(Debug, Clone)]
struct PropertySpec {
    allowed_types: Vec<String>,
    format: Option<String>,
    enum_values: Option<Vec<String>>,
    ref_schema: Option<String>,
    items_ref: Option<String>,
    items_scalar_type: Option<String>,
}

fn parse_property_spec(lines: &[String]) -> PropertySpec {
    let mut allowed_types = Vec::new();
    let mut format = None;
    let mut enum_values = None;
    let mut ref_schema = None;
    let mut items_ref = None;
    let mut items_scalar_type = None;
    for (i, line) in lines.iter().enumerate() {
        if let Some(rest) = line.strip_prefix("type:") {
            if lines.get(i.saturating_sub(1)).map(String::as_str) == Some("items:") && i > 0 {
                items_scalar_type = Some(rest.trim().trim_matches('"').to_string());
            } else {
                let val = rest.trim();
                if val.starts_with('[') {
                    allowed_types = parse_inline_list(val);
                } else {
                    allowed_types = vec![val.trim_matches('"').to_string()];
                }
            }
        } else if let Some(rest) = line.strip_prefix("format:") {
            format = Some(rest.trim().trim_matches('"').to_string());
        } else if let Some(rest) = line.strip_prefix("enum:") {
            enum_values = Some(parse_inline_list(rest));
        } else if let Some(rest) = line.strip_prefix("$ref:") {
            if lines.get(i.saturating_sub(1)).map(String::as_str) != Some("items:") || i == 0 {
                let r = rest.trim().trim_matches('"');
                if let Some(name) = r.strip_prefix("#/components/schemas/") {
                    ref_schema = Some(name.to_string());
                }
            }
        } else if line == "items:" {
            if let Some(next) = lines.get(i + 1) {
                if let Some(rest) = next.strip_prefix("$ref:") {
                    let r = rest.trim().trim_matches('"');
                    if let Some(name) = r.strip_prefix("#/components/schemas/") {
                        items_ref = Some(name.to_string());
                    }
                }
            }
        }
    }
    PropertySpec {
        allowed_types,
        format,
        enum_values,
        ref_schema,
        items_ref,
        items_scalar_type,
    }
}

fn parse_schema_required_and_props(block: &str) -> (Vec<String>, BTreeMap<String, PropertySpec>) {
    let mut required = Vec::new();
    let mut raw_props: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut in_required = false;
    let mut in_props = false;
    let mut current_prop: Option<String> = None;

    for line in block.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        if line.starts_with("      required:") {
            in_required = true;
            in_props = false;
            current_prop = None;
            let inline = trimmed.trim_start_matches("required:").trim();
            if inline.starts_with('[') {
                required.extend(parse_inline_list(inline));
                in_required = false;
            }
            continue;
        }
        if line.starts_with("      properties:") {
            in_required = false;
            in_props = true;
            current_prop = None;
            continue;
        }
        if in_required {
            if trimmed.starts_with('[') {
                required.extend(parse_inline_list(trimmed));
                in_required = false;
            } else if trimmed.starts_with("- ") {
                required.push(trimmed.trim_start_matches("- ").trim().to_string());
            } else if line.starts_with("      ") && !line.starts_with("        ") {
                in_required = false;
            }
        }
        if in_props {
            if line.starts_with("        ")
                && !line.starts_with("          ")
                && trimmed.ends_with(':')
            {
                let name = trimmed.trim_end_matches(':').to_string();
                raw_props.entry(name.clone()).or_default();
                current_prop = Some(name);
            } else if line.starts_with("          ") {
                if let Some(prop) = &current_prop {
                    raw_props
                        .entry(prop.clone())
                        .or_default()
                        .push(trimmed.to_string());
                }
            }
        }
    }
    let props = raw_props
        .into_iter()
        .map(|(k, lines)| (k, parse_property_spec(&lines)))
        .collect();
    (required, props)
}

fn value_matches_json_type(val: &Value, expected: &str) -> bool {
    match expected {
        "string" => val.is_string(),
        "integer" => val.is_i64() || val.is_u64(),
        "number" => val.is_number(),
        "boolean" => val.is_boolean(),
        "array" => val.is_array(),
        "object" => val.is_object(),
        "null" => val.is_null(),
        _ => false,
    }
}

fn value_matches_format(value: &Value, format: &str) -> bool {
    if value.is_null() {
        // The type check decides whether null is permitted before this function runs.
        return true;
    }
    match format {
        "uuid" => value.as_str().is_some_and(|text| {
            Uuid::parse_str(text)
                .is_ok_and(|id| id.hyphenated().to_string().eq_ignore_ascii_case(text))
        }),
        "date-time" => value
            .as_str()
            .is_some_and(|text| OffsetDateTime::parse(text, &Rfc3339).is_ok()),
        "int32" => value.as_i64().is_some_and(|n| i32::try_from(n).is_ok()),
        "int64" => value.as_i64().is_some(),
        _ => false,
    }
}

// Test helper for the bootstrap and pull response schemas. It covers required fields,
// types, enums, array item shapes and the formats used by these DTOs. It is not a
// general OpenAPI or JSON Schema validator (for example, arbitrary bounds and compositions).
fn validate_object_against_schema(
    yaml: &str,
    schema_name: &str,
    value: &Value,
) -> Result<(), String> {
    let Some(obj) = value.as_object() else {
        return Err(format!("{schema_name}: expected JSON object"));
    };
    let (required, props) =
        parse_schema_required_and_props(extract_schema_block(yaml, schema_name));
    for req in &required {
        if !obj.contains_key(req) {
            return Err(format!("{schema_name}: missing required property '{req}'"));
        }
    }
    for (k, v) in obj {
        let Some(spec) = props.get(k) else {
            return Err(format!("{schema_name}: unexpected property '{k}'"));
        };
        if let Some(ref_name) = &spec.ref_schema {
            validate_object_against_schema(yaml, ref_name, v)?;
            continue;
        }
        if spec.allowed_types.is_empty() {
            return Err(format!("{schema_name}.{k}: missing explicit OpenAPI type"));
        }
        if !spec
            .allowed_types
            .iter()
            .any(|t| value_matches_json_type(v, t))
        {
            return Err(format!(
                "{schema_name}.{k}: value {v} does not match {:?}",
                spec.allowed_types
            ));
        }
        if let Some(format) = &spec.format {
            if !value_matches_format(v, format) {
                return Err(format!(
                    "{schema_name}.{k}: value does not match format {format}"
                ));
            }
        }
        if let (Some(enums), Some(s)) = (&spec.enum_values, v.as_str()) {
            if !enums.iter().any(|e| e == s) {
                return Err(format!(
                    "{schema_name}.{k}: enum value '{s}' not in {enums:?}"
                ));
            }
        }
        if let (Some(item_schema), Some(arr)) = (&spec.items_ref, v.as_array()) {
            for item in arr {
                validate_object_against_schema(yaml, item_schema, item)?;
            }
        } else if let (Some(scalar_ty), Some(arr)) = (&spec.items_scalar_type, v.as_array()) {
            for item in arr {
                if !value_matches_json_type(item, scalar_ty) {
                    return Err(format!(
                        "{schema_name}.{k}[]: value {item} does not match {scalar_ty}"
                    ));
                }
            }
        }
    }
    Ok(())
}

#[tokio::test]
async fn openapi_bootstrap_and_sync_pull_actual_responses_match_schema() {
    let yaml = load_openapi();

    // 1. Structural check: BootstrapSnapshotDto declares all 18 typed collections (no free-form objects)
    let snap_block = extract_schema_block(&yaml, "BootstrapSnapshotDto");
    assert!(!snap_block.contains("additionalProperties: true"));
    let (snap_req, snap_props) = parse_schema_required_and_props(snap_block);
    let expected_collections = [
        ("areas", "BootstrapAreaItemDto"),
        ("households", "BootstrapHouseholdItemDto"),
        ("cycles", "BootstrapCycleItemDto"),
        ("acknowledgements", "BootstrapAcknowledgementItemDto"),
        ("operations", "BootstrapOperationItemDto"),
        ("operation_targets", "BootstrapOperationTargetItemDto"),
        ("sites", "BootstrapSiteItemDto"),
        ("residents", "BootstrapResidentItemDto"),
        ("priority_assessments", "BootstrapPriorityAssessmentItemDto"),
        (
            "person_operation_state",
            "BootstrapPersonOperationStateItemDto",
        ),
        ("visitors", "BootstrapVisitorItemDto"),
        ("help_requests", "BootstrapHelpRequestItemDto"),
        ("tasks", "BootstrapTaskItemDto"),
        ("stays", "BootstrapStayItemDto"),
        ("recovery_cases", "BootstrapRecoveryCaseItemDto"),
        ("contingency_journals", "BootstrapContingencyJournalItemDto"),
        ("review_cases", "BootstrapReviewCaseItemDto"),
        ("inbox_items", "BootstrapInboxItemDto"),
    ];
    let expected_cols_set: BTreeSet<&str> = expected_collections.iter().map(|(c, _)| *c).collect();
    let snap_req_set: BTreeSet<&str> = snap_req.iter().map(String::as_str).collect();
    assert_eq!(snap_req_set, expected_cols_set);
    for (col, item_schema) in expected_collections {
        assert_eq!(
            snap_props[col].items_ref.as_deref(),
            Some(item_schema),
            "BootstrapSnapshotDto.{col} must $ref {item_schema}"
        );
    }

    // 2. Call the ACTUAL GET /api/v1/bootstrap and GET /api/v1/sync/pull handlers against TempDb
    let temp = TempDb::create().await;
    let state = AppState::new(temp.pool.clone(), MagmaMode::Fixture);
    let app = build_router(state);

    let community_id = Uuid::new_v4();
    let area_id = Uuid::new_v4();
    let hh_id = Uuid::new_v4();
    let res_id = Uuid::new_v4();
    let volcano_id = Uuid::new_v4();
    let rep_ver_id = Uuid::new_v4();
    let cycle_id = Uuid::new_v4();
    let op_id = Uuid::new_v4();
    let site_id = Uuid::new_v4();
    let coord_acc = Uuid::new_v4();
    let coord_mem = Uuid::new_v4();

    let pw = "JagaTest2026!Secure";
    let pw_hash = hash_password_sync(pw).unwrap();

    sqlx::query(
        "INSERT INTO communities (id, label, active) VALUES ($1, 'Komunitas Kontrak', TRUE)",
    )
    .bind(community_id)
    .execute(&temp.pool)
    .await
    .unwrap();
    sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', 'RT 01', TRUE)")
        .bind(area_id)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    for mode in ["operational", "drill"] {
        sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, $2)")
            .bind(community_id)
            .bind(mode)
            .execute(&temp.pool)
            .await
            .unwrap();
    }
    // Leave households.roster_source = NULL and residents.age_band = NULL to test nullable DB columns end-to-end
    sqlx::query("INSERT INTO households (id, community_id, area_id, local_code, roster_source, active) VALUES ($1, $2, $3, 'RT01-001', NULL, TRUE)")
        .bind(hh_id)
        .bind(community_id)
        .bind(area_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO residents (id, community_id, household_id, display_name, age_band, active) VALUES ($1, $2, $3, 'Warga Null Band', NULL, TRUE)")
        .bind(res_id)
        .bind(community_id)
        .bind(hh_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO accounts (id, username_norm, password_hash, must_change_password) VALUES ($1, 'coord_openapi', $2, FALSE)")
        .bind(coord_acc)
        .bind(&pw_hash)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO memberships (id, account_id, community_id, role, active) VALUES ($1, $2, $3, 'coordinator', TRUE)")
        .bind(coord_mem)
        .bind(coord_acc)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-oa-01', 'fixture', 'Gunung OpenAPI')")
        .bind(volcano_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO report_versions (id, volcano_id, mode, version_seq, content_hash, title, recommendation_raw, issued_at, source_url) VALUES ($1, $2, 'fixture', 1, decode(repeat('ab', 32), 'hex'), 'Laporan', 'Rekomendasi', NOW(), 'https://example.invalid')")
        .bind(rep_ver_id)
        .bind(volcano_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO info_cycles (id, community_id, mode, report_version_id, status, opened_by) VALUES ($1, $2, 'operational', $3, 'OPEN', $4)")
        .bind(cycle_id)
        .bind(community_id)
        .bind(rep_ver_id)
        .bind(coord_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO cycle_households (community_id, cycle_id, household_id, area_id_snapshot, area_label_snapshot, household_code_snapshot) VALUES ($1, $2, $3, $4, 'RT 01', 'RT01-001')")
        .bind(community_id)
        .bind(cycle_id)
        .bind(hh_id)
        .bind(area_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO acknowledgements (id, community_id, cycle_id, household_id, report_version_id, event_id, channel, confirmation_method, actor_id) VALUES ($1, $2, $3, $4, $5, $6, 'app', 'self', $7)")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(cycle_id)
        .bind(hh_id)
        .bind(rep_ver_id)
        .bind(Uuid::new_v4())
        .bind(coord_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO sites (id, community_id, kind, label, state, capacity, public_visible, source) VALUES ($1, $2, 'SHELTER', 'Posko OA', 'open', NULL, TRUE, 'test')")
        .bind(site_id)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by) VALUES ($1, $2, 'operational', $3, 'SK-OA-01', 'BPBD', NOW(), 'OPEN', $4)")
        .bind(op_id)
        .bind(community_id)
        .bind(volcano_id)
        .bind(coord_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot) VALUES ($1, $2, $3, $4, $5)")
        .bind(community_id)
        .bind(op_id)
        .bind(res_id)
        .bind(hh_id)
        .bind(area_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO person_operation_state (community_id, operation_id, resident_id, status) VALUES ($1, $2, $3, 'UNKNOWN')")
        .bind(community_id)
        .bind(op_id)
        .bind(res_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let rule_id = Uuid::new_v4();
    sqlx::query("INSERT INTO priority_rule_sets (id, community_id, rule_version, status, effective_at, rules) VALUES ($1, $2, 'v1', 'approved', NOW(), '{}'::jsonb)")
        .bind(rule_id)
        .bind(community_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO priority_assessments (id, community_id, resident_id, rule_set_id, band, computed_band, reason_codes, is_override, source) VALUES ($1, $2, $3, $4, 'ROUTINE', 'ROUTINE', ARRAY['baseline'], FALSE, 'staff_verified')")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(res_id)
        .bind(rule_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    let obs_id = Uuid::new_v4();
    sqlx::query("INSERT INTO whereabouts_observations (id, community_id, operation_id, resident_id, site_id, kind, method, observer_id, event_id, observed_at) VALUES ($1, $2, $3, $4, $5, 'VERIFIED_SHELTER', 'officer_physical', $6, $7, NOW())")
        .bind(obs_id)
        .bind(community_id)
        .bind(op_id)
        .bind(res_id)
        .bind(site_id)
        .bind(coord_acc)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO shelter_stays (id, community_id, operation_id, resident_id, site_id, arrival_observation_id, opened_at) VALUES ($1, $2, $3, $4, $5, $6, NOW())")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(op_id)
        .bind(res_id)
        .bind(site_id)
        .bind(obs_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at, status) VALUES ($1, $2, $3, $4, 'Tamu OA', 'vis-01', $5, NOW(), 'UNMATCHED')")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(op_id)
        .bind(site_id)
        .bind(coord_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    let hr_id = Uuid::new_v4();
    sqlx::query("INSERT INTO help_requests (id, community_id, mode, subject_kind, resident_id, operation_id, category, status, created_by, created_event_id) VALUES ($1, $2, 'operational', 'resident', $3, $4, 'mobility', 'OPEN', $5, $6)")
        .bind(hr_id)
        .bind(community_id)
        .bind(res_id)
        .bind(op_id)
        .bind(coord_acc)
        .bind(Uuid::new_v4())
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO tasks (id, community_id, mode, kind, request_id, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'ASSISTANCE', $3, 'resident', $4, $5, $6, 'ASSIGNED', $7)")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(hr_id)
        .bind(res_id)
        .bind(op_id)
        .bind(coord_mem)
        .bind(coord_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO recovery_cases (id, community_id, mode, source_operation_id, subject_kind, subject_id, area_id, subject_ref, category, status, created_by) VALUES ($1, $2, 'operational', $3, 'resident', $4, $5, 'res:oa', 'mobility', 'OPEN', $6)")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(op_id)
        .bind(res_id)
        .bind(area_id)
        .bind(coord_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO contingency_journals (id, community_id, mode, authority_ref, authority_source, authority_observed_at, actor_id, status) VALUES ($1, $2, 'operational', 'SK-OA-K', 'BPBD', NOW(), $3, 'PROVISIONAL')")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(coord_acc)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO review_cases (id, community_id, mode, kind, subject_kind, subject_id, status) VALUES ($1, $2, 'operational', 'whereabouts_conflict', 'resident', $3, 'OPEN')")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(res_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("INSERT INTO inbox_items (id, community_id, mode, kind, ref_entity_kind, ref_entity_id, change_seq) VALUES ($1, $2, 'operational', 'assignment', 'help_request', $3, NULL)")
        .bind(Uuid::new_v4())
        .bind(community_id)
        .bind(hr_id)
        .execute(&temp.pool)
        .await
        .unwrap();
    sqlx::query("SELECT jaga_append_change($1, 'operational', 'help_request', $2, 'upsert', 1, NULL, $3, NULL)")
        .bind(community_id)
        .bind(hr_id)
        .bind(op_id)
        .execute(&temp.pool)
        .await
        .unwrap();

    let (st, login) = send_req(
        &app,
        Method::POST,
        "/api/v1/auth/login",
        None,
        Some(json!({ "username": "coord_openapi", "password": pw })),
    )
    .await;
    assert_eq!(st, StatusCode::OK, "login: {login}");
    let tok = login["data"]["access_token"].as_str().unwrap();

    // Actual GET /api/v1/bootstrap response validated directly against OpenAPI
    let (st, boot_resp) = send_req(
        &app,
        Method::GET,
        "/api/v1/bootstrap?mode=operational",
        Some(tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "bootstrap: {boot_resp}");
    let actual_boot = &boot_resp["data"];
    for (col, _) in expected_collections {
        assert!(
            !actual_boot["snapshot"][col].as_array().unwrap().is_empty(),
            "expected non-empty snapshot.{col} in actual handler response"
        );
    }
    validate_sync_envelope(&yaml, "BootstrapData", &boot_resp).expect(
        "actual GET /api/v1/bootstrap handler response must satisfy OpenAPI BootstrapData schema",
    );

    // Actual GET /api/v1/sync/pull response validated directly against OpenAPI
    let (st, pull_resp) = send_req(
        &app,
        Method::GET,
        "/api/v1/sync/pull?mode=operational",
        Some(tok),
        None,
    )
    .await;
    assert_eq!(st, StatusCode::OK, "sync pull: {pull_resp}");
    assert!(!pull_resp["data"]["items"].as_array().unwrap().is_empty());
    validate_sync_envelope(&yaml, "SyncPullData", &pull_resp).expect(
        "actual GET /api/v1/sync/pull handler response must satisfy OpenAPI SyncPullData schema",
    );
    let items = pull_resp["data"]["items"].as_array().unwrap();
    for (kind, collection) in [
        ("operation_target", "operation_targets"),
        ("stay", "stays"),
        ("inbox_item", "inbox_items"),
    ] {
        let item = items
            .iter()
            .find(|item| item["entity_kind"] == kind)
            .unwrap();
        assert_eq!(item["entity"], actual_boot["snapshot"][collection][0]);
    }

    let cursor = actual_boot["cursor"].as_str().unwrap();
    let (status, resumed_pull) = send_req(
        &app,
        Method::GET,
        &format!("/api/v1/sync/pull?cursor={cursor}"),
        Some(tok),
        None,
    )
    .await;
    assert_eq!(status, StatusCode::OK, "{resumed_pull}");
    validate_sync_envelope(&yaml, "SyncPullData", &resumed_pull).unwrap();
    assert_eq!(resumed_pull["data"]["items"], json!([]));
    assert_eq!(resumed_pull["data"]["last_seq"], actual_boot["last_seq"]);

    let mut wrong_meta = pull_resp.clone();
    let meta = wrong_meta["meta"].as_object_mut().unwrap();
    let time = meta.remove("server_time").unwrap();
    meta.insert("server_time_utc".into(), time);
    assert!(validate_sync_envelope(&yaml, "SyncPullData", &wrong_meta).is_err());

    let mut invalid_op = pull_resp.clone();
    invalid_op["data"]["items"][0]["op"] = json!("merge");
    assert!(validate_sync_envelope(&yaml, "SyncPullData", &invalid_op).is_err());

    let mut missing_entity = pull_resp.clone();
    missing_entity["data"]["items"][0]
        .as_object_mut()
        .unwrap()
        .remove("entity");
    assert!(validate_sync_envelope(&yaml, "SyncPullData", &missing_entity).is_err());

    let mut invalid_uuid = actual_boot.clone();
    invalid_uuid["snapshot"]["residents"][0]["id"] = json!("not-a-uuid");
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &invalid_uuid).is_err());

    let mut invalid_time = pull_resp.clone();
    invalid_time["data"]["items"][0]["created_at"] = json!("13-12-2026");
    assert!(validate_sync_envelope(&yaml, "SyncPullData", &invalid_time).is_err());

    let mut oversized_capacity = actual_boot.clone();
    oversized_capacity["snapshot"]["sites"][0]["capacity"] = json!(i64::from(i32::MAX) + 1);
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &oversized_capacity).is_err());

    let mut oversized_seq = pull_resp.clone();
    oversized_seq["data"]["items"][0]["seq"] = json!(u64::MAX);
    assert!(validate_sync_envelope(&yaml, "SyncPullData", &oversized_seq).is_err());

    // 3. Negative schema validation cases (wrong type, non-nullable null, invalid enum, missing field)
    let mut bad_type = actual_boot.clone();
    bad_type["snapshot"]["residents"][0]["version"] = json!("wrong-string-type");
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &bad_type).is_err());

    let mut bad_null_cycle = actual_boot.clone();
    bad_null_cycle["snapshot"]["cycles"][0]["report_version_id"] = Value::Null;
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &bad_null_cycle).is_err());

    let mut bad_null_op = actual_boot.clone();
    bad_null_op["snapshot"]["operations"][0]["volcano_id"] = Value::Null;
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &bad_null_op).is_err());

    let mut bad_enum = actual_boot.clone();
    bad_enum["mode"] = json!("staging");
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &bad_enum).is_err());

    let mut missing_field = actual_boot.clone();
    missing_field["snapshot"]
        .as_object_mut()
        .unwrap()
        .remove("operation_targets");
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &missing_field).is_err());

    temp.cleanup().await;
}
