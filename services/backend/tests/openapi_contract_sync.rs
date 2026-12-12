use serde_json::{json, Value};
use std::collections::{BTreeMap, BTreeSet};
use std::path::PathBuf;

fn load_openapi() -> String {
    let manifest_dir = PathBuf::from(env!("CARGO_MANIFEST_DIR"));
    let openapi_path = manifest_dir
        .join("..")
        .join("..")
        .join("contracts")
        .join("openapi.yaml");
    std::fs::read_to_string(&openapi_path).expect("read contracts/openapi.yaml")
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
    enum_values: Option<Vec<String>>,
    ref_schema: Option<String>,
    items_ref: Option<String>,
}

fn parse_property_spec(lines: &[String]) -> PropertySpec {
    let mut allowed_types = Vec::new();
    let mut enum_values = None;
    let mut ref_schema = None;
    let mut items_ref = None;
    for (i, line) in lines.iter().enumerate() {
        if let Some(rest) = line.strip_prefix("type:") {
            let val = rest.trim();
            if val.starts_with('[') {
                allowed_types = parse_inline_list(val);
            } else {
                allowed_types = vec![val.trim_matches('"').to_string()];
            }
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
        enum_values,
        ref_schema,
        items_ref,
    }
}

fn parse_schema_required_and_props(
    block: &str,
) -> (Vec<String>, BTreeMap<String, PropertySpec>, Vec<String>) {
    let mut required = Vec::new();
    let mut raw_props: BTreeMap<String, Vec<String>> = BTreeMap::new();
    let mut schema_meta = Vec::new();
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
        if !in_required && !in_props {
            schema_meta.push(trimmed.to_string());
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
    (required, props, schema_meta)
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

fn validate_object_against_schema(
    yaml: &str,
    schema_name: &str,
    value: &Value,
) -> Result<(), String> {
    let Some(obj) = value.as_object() else {
        return Err(format!("{schema_name}: expected JSON object"));
    };
    let (required, props, _) =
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
        }
    }
    Ok(())
}

#[test]
fn openapi_bootstrap_snapshot_schemas_match_db_nullability_and_payload_types() {
    let yaml = load_openapi();

    // 1. Structural & type checks across BootstrapData -> BootstrapSnapshotDto -> all 16 item schemas
    let snap_block = extract_schema_block(&yaml, "BootstrapSnapshotDto");
    assert!(
        !snap_block.contains("additionalProperties: true"),
        "BootstrapSnapshotDto must not use untyped additionalProperties: true"
    );
    let (snap_req, snap_props, _) = parse_schema_required_and_props(snap_block);
    let expected_collections = [
        ("areas", "BootstrapAreaItemDto"),
        ("households", "BootstrapHouseholdItemDto"),
        ("cycles", "BootstrapCycleItemDto"),
        ("acknowledgements", "BootstrapAcknowledgementItemDto"),
        ("operations", "BootstrapOperationItemDto"),
        ("sites", "BootstrapSiteItemDto"),
        ("residents", "BootstrapResidentItemDto"),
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

    // 2. Full fixture payload validation exercising nullable DB columns (`age_band: null`, `roster_source: null`, `change_seq: null`, etc.)
    //    and non-null DB columns (`cycles.report_version_id`, `operations.volcano_id`, `operations.authority_ref`).
    let uid = "00000000-0000-0000-0000-000000000001";
    let ts = "2026-12-12T10:00:00Z";
    let sample_bootstrap = json!({
        "mode": "operational",
        "data_mode": "fixture",
        "epoch": 1,
        "last_seq": 5,
        "cursor": "eyJtb2RlIjoib3BlcmF0aW9uYWwifQ",
        "server_time_utc": ts,
        "active_cycle_id": uid,
        "active_operation_id": null,
        "session": {
            "account_id": uid,
            "membership_id": uid,
            "community_id": uid,
            "role": "coordinator",
            "area_id": null,
            "household_id": null,
            "scope_epoch": 1
        },
        "counts": {
            "open_help_requests": 1,
            "unread_inbox_items": 1,
            "open_reviews": 1
        },
        "snapshot": {
            "areas": [{
                "id": uid, "community_id": uid, "parent_id": null, "kind": "RT",
                "label": "RT 01", "active": true, "version": 1, "updated_at": ts
            }],
            "households": [{
                "id": uid, "community_id": uid, "area_id": uid, "local_code": "RT01-001",
                "active": true, "version": 1, "roster_source": null, "updated_at": ts
            }],
            "cycles": [{
                "id": uid, "community_id": uid, "mode": "operational", "report_version_id": uid,
                "status": "OPEN", "version": 1, "local_note": null, "opened_at": ts,
                "closed_at": null, "superseded_by": null
            }],
            "acknowledgements": [{
                "id": uid, "community_id": uid, "cycle_id": uid, "household_id": uid,
                "report_version_id": uid, "channel": "app", "confirmation_method": "self",
                "actor_id": uid, "task_id": null, "client_at": null, "server_received_at": ts
            }],
            "operations": [{
                "id": uid, "community_id": uid, "mode": "operational", "volcano_id": uid,
                "authority_ref": "SK-01", "status": "OPEN", "version": 1,
                "opened_at": null, "closed_at": null
            }],
            "sites": [{
                "id": uid, "community_id": uid, "kind": "SHELTER", "label": "Posko A",
                "state": "open", "capacity": null, "public_visible": true,
                "version": 1, "reviewed_at": null
            }],
            "residents": [{
                "id": uid, "community_id": uid, "household_id": uid, "area_id": uid,
                "display_name": "Warga Contoh", "age_band": null, "active": true,
                "assessed_at": null, "version": 1, "priority_band": "UNASSESSED", "updated_at": ts
            }],
            "person_operation_state": [{
                "operation_id": uid, "resident_id": uid, "status": "UNKNOWN",
                "version": 1, "conflict": false,
                "last_verified_observation_id": null, "latest_report_observation_id": null,
                "as_of": ts
            }],
            "visitors": [{
                "id": uid, "operation_id": uid, "site_id": uid,
                "minimal_label": "Tamu", "observation_code": "V-01",
                "status": "RECORDED", "observed_at": ts
            }],
            "help_requests": [{
                "id": uid, "community_id": uid, "mode": "operational", "subject_kind": "resident",
                "household_id": null, "resident_id": uid, "cycle_id": null, "operation_id": uid,
                "category": "mobility", "status": "OPEN", "version": 1,
                "close_reason": null, "updated_at": ts
            }],
            "tasks": [{
                "id": uid, "community_id": uid, "mode": "operational", "kind": "ASSISTANCE",
                "request_id": uid, "subject_kind": "resident", "household_id": null,
                "resident_id": uid, "cycle_id": null, "operation_id": uid,
                "assignee_membership_id": uid, "status": "ASSIGNED",
                "outcome": null, "version": 1, "updated_at": ts
            }],
            "stays": [{
                "id": uid, "operation_id": uid, "resident_id": uid, "site_id": uid,
                "arrival_observation_id": uid, "checkout_observation_id": null,
                "opened_at": ts, "checked_out_at": null, "conflict": false
            }],
            "recovery_cases": [{
                "case_id": uid, "mode": "operational", "source_operation_id": uid,
                "original_help_id": null, "subject_kind": "resident", "subject_ref": "res:01",
                "category": "mobility", "status": "OPEN", "assignee_ref": null,
                "next_review_at": null, "version": 1, "created_at": ts, "updated_at": ts
            }],
            "contingency_journals": [{
                "id": uid, "community_id": uid, "mode": "operational",
                "authority_ref": "SK-KONT", "authority_source": "BPBD",
                "authority_observed_at": ts, "actor_id": uid,
                "status": "PROVISIONAL", "created_at": ts
            }],
            "review_cases": [{
                "id": uid, "community_id": uid, "mode": "operational",
                "kind": "whereabouts_conflict", "subject_kind": "resident", "subject_id": uid,
                "status": "OPEN", "disposition": null, "disposition_reason": null,
                "version": 1, "resolved_at": null
            }],
            "inbox_items": [{
                "id": uid, "mode": "operational", "kind": "assignment",
                "audience_role": null, "audience_area_id": null,
                "ref_entity_kind": "task", "ref_entity_id": uid,
                "change_seq": null, "created_at": ts, "read_at": null
            }]
        }
    });
    validate_object_against_schema(&yaml, "BootstrapData", &sample_bootstrap)
        .expect("sample BootstrapData payload with nullable fields must satisfy OpenAPI schema");

    // 3. Negative schema validation cases (wrong type, non-nullable null, invalid enum, missing field)
    let mut bad_type = sample_bootstrap.clone();
    bad_type["snapshot"]["residents"][0]["version"] = json!("wrong-string-type");
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &bad_type).is_err());

    let mut bad_null_cycle = sample_bootstrap.clone();
    bad_null_cycle["snapshot"]["cycles"][0]["report_version_id"] = Value::Null;
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &bad_null_cycle).is_err());

    let mut bad_null_op = sample_bootstrap.clone();
    bad_null_op["snapshot"]["operations"][0]["volcano_id"] = Value::Null;
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &bad_null_op).is_err());

    let mut bad_enum = sample_bootstrap.clone();
    bad_enum["mode"] = json!("staging");
    assert!(validate_object_against_schema(&yaml, "BootstrapData", &bad_enum).is_err());

    // 4. SyncPullData & SyncPullItemDto serialized from Rust DTOs must also pass OpenAPI schema validation
    let pull_data = jaga_backend::api::sync_pull::SyncPullData {
        mode: "operational".to_string(),
        epoch: 1,
        scope_epoch: 1,
        last_seq: 1,
        next_cursor: "c2".to_string(),
        has_more: false,
        items: vec![jaga_backend::api::sync_pull::SyncPullItemDto {
            seq: 1,
            entity_kind: "help_request".to_string(),
            entity_id: uuid::Uuid::nil(),
            op: "upsert".to_string(),
            entity_version: Some(1),
            scope_area_id: None,
            scope_operation_id: None,
            scope_site_id: None,
            created_at: ts.to_string(),
            entity: None,
        }],
    };
    let pull_json = serde_json::to_value(&pull_data).unwrap();
    validate_object_against_schema(&yaml, "SyncPullData", &pull_json)
        .expect("serialized SyncPullData must match OpenAPI SyncPullData schema");
}
