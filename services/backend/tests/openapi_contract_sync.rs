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

fn parse_schema_required_and_props(block: &str) -> (Vec<String>, BTreeMap<String, Vec<String>>) {
    let mut required = Vec::new();
    let mut props: BTreeMap<String, Vec<String>> = BTreeMap::new();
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
                props.entry(name.clone()).or_default();
                current_prop = Some(name);
            } else if line.starts_with("          ") {
                if let Some(prop) = &current_prop {
                    props
                        .entry(prop.clone())
                        .or_default()
                        .push(trimmed.to_string());
                }
            }
        }
    }
    (required, props)
}

#[test]
fn openapi_bootstrap_snapshot_schemas_are_typed_and_consistent() {
    let yaml = load_openapi();

    // 1. BootstrapData requires snapshot and references BootstrapSnapshotDto
    let boot_block = extract_schema_block(&yaml, "BootstrapData");
    let (boot_req, boot_props) = parse_schema_required_and_props(boot_block);
    for field in [
        "mode",
        "data_mode",
        "epoch",
        "last_seq",
        "cursor",
        "server_time_utc",
        "session",
        "counts",
        "snapshot",
    ] {
        assert!(
            boot_req.iter().any(|r| r == field),
            "BootstrapData missing required field {field}"
        );
        assert!(
            boot_props.contains_key(field),
            "BootstrapData missing property {field}"
        );
    }
    assert!(
        boot_props["snapshot"]
            .iter()
            .any(|l| l.contains("#/components/schemas/BootstrapSnapshotDto")),
        "BootstrapData.snapshot must $ref BootstrapSnapshotDto"
    );

    // 2. BootstrapSnapshotDto must reference typed item schemas (no free-form additionalProperties)
    let snap_block = extract_schema_block(&yaml, "BootstrapSnapshotDto");
    assert!(
        !snap_block.contains("additionalProperties: true"),
        "BootstrapSnapshotDto must not use untyped additionalProperties: true"
    );
    let (snap_req, snap_props) = parse_schema_required_and_props(snap_block);
    let expected_collections = [
        (
            "areas",
            "BootstrapAreaItemDto",
            &[
                "id",
                "community_id",
                "parent_id",
                "kind",
                "label",
                "active",
                "version",
                "updated_at",
            ][..],
        ),
        (
            "households",
            "BootstrapHouseholdItemDto",
            &[
                "id",
                "community_id",
                "area_id",
                "local_code",
                "active",
                "version",
                "roster_source",
                "updated_at",
            ][..],
        ),
        (
            "cycles",
            "BootstrapCycleItemDto",
            &[
                "id",
                "community_id",
                "mode",
                "report_version_id",
                "status",
                "version",
                "local_note",
                "opened_at",
                "closed_at",
                "superseded_by",
            ][..],
        ),
        (
            "acknowledgements",
            "BootstrapAcknowledgementItemDto",
            &[
                "id",
                "community_id",
                "cycle_id",
                "household_id",
                "report_version_id",
                "channel",
                "confirmation_method",
                "actor_id",
                "task_id",
                "client_at",
                "server_received_at",
            ][..],
        ),
        (
            "operations",
            "BootstrapOperationItemDto",
            &[
                "id",
                "community_id",
                "mode",
                "volcano_id",
                "authority_ref",
                "status",
                "version",
                "opened_at",
                "closed_at",
            ][..],
        ),
        (
            "sites",
            "BootstrapSiteItemDto",
            &[
                "id",
                "community_id",
                "kind",
                "label",
                "state",
                "capacity",
                "public_visible",
                "version",
                "reviewed_at",
            ][..],
        ),
        (
            "residents",
            "BootstrapResidentItemDto",
            &[
                "id",
                "community_id",
                "household_id",
                "area_id",
                "display_name",
                "age_band",
                "active",
                "assessed_at",
                "version",
                "priority_band",
                "updated_at",
            ][..],
        ),
        (
            "person_operation_state",
            "BootstrapPersonOperationStateItemDto",
            &[
                "operation_id",
                "resident_id",
                "status",
                "version",
                "conflict",
                "last_verified_observation_id",
                "latest_report_observation_id",
                "as_of",
            ][..],
        ),
        (
            "visitors",
            "BootstrapVisitorItemDto",
            &[
                "id",
                "operation_id",
                "site_id",
                "minimal_label",
                "observation_code",
                "status",
                "observed_at",
            ][..],
        ),
        (
            "help_requests",
            "BootstrapHelpRequestItemDto",
            &[
                "id",
                "community_id",
                "mode",
                "subject_kind",
                "household_id",
                "resident_id",
                "cycle_id",
                "operation_id",
                "category",
                "status",
                "version",
                "close_reason",
                "updated_at",
            ][..],
        ),
        (
            "tasks",
            "BootstrapTaskItemDto",
            &[
                "id",
                "community_id",
                "mode",
                "kind",
                "request_id",
                "subject_kind",
                "household_id",
                "resident_id",
                "cycle_id",
                "operation_id",
                "assignee_membership_id",
                "status",
                "outcome",
                "version",
                "updated_at",
            ][..],
        ),
        (
            "stays",
            "BootstrapStayItemDto",
            &[
                "id",
                "operation_id",
                "resident_id",
                "site_id",
                "arrival_observation_id",
                "checkout_observation_id",
                "opened_at",
                "checked_out_at",
                "conflict",
            ][..],
        ),
        (
            "recovery_cases",
            "BootstrapRecoveryCaseItemDto",
            &[
                "case_id",
                "mode",
                "source_operation_id",
                "original_help_id",
                "subject_kind",
                "subject_ref",
                "category",
                "status",
                "assignee_ref",
                "next_review_at",
                "version",
                "created_at",
                "updated_at",
            ][..],
        ),
        (
            "contingency_journals",
            "BootstrapContingencyJournalItemDto",
            &[
                "id",
                "community_id",
                "mode",
                "authority_ref",
                "authority_source",
                "authority_observed_at",
                "actor_id",
                "status",
                "created_at",
            ][..],
        ),
        (
            "review_cases",
            "BootstrapReviewCaseItemDto",
            &[
                "id",
                "community_id",
                "mode",
                "kind",
                "subject_kind",
                "subject_id",
                "status",
                "disposition",
                "disposition_reason",
                "version",
                "resolved_at",
            ][..],
        ),
        (
            "inbox_items",
            "BootstrapInboxItemDto",
            &[
                "id",
                "mode",
                "kind",
                "audience_role",
                "audience_area_id",
                "ref_entity_kind",
                "ref_entity_id",
                "change_seq",
                "created_at",
                "read_at",
            ][..],
        ),
    ];

    for (col, item_schema, expected_fields) in expected_collections {
        assert!(
            snap_req.iter().any(|r| r == col),
            "BootstrapSnapshotDto missing required collection {col}"
        );
        assert!(
            snap_props
                .get(col)
                .map(|lines| lines
                    .iter()
                    .any(|l| l.contains(&format!("#/components/schemas/{item_schema}"))))
                .unwrap_or(false),
            "BootstrapSnapshotDto.{col} must $ref {item_schema}"
        );

        let item_block = extract_schema_block(&yaml, item_schema);
        let (item_req, item_props) = parse_schema_required_and_props(item_block);
        let req_set: BTreeSet<&str> = item_req.iter().map(String::as_str).collect();
        let prop_set: BTreeSet<&str> = item_props.keys().map(String::as_str).collect();
        let expected_set: BTreeSet<&str> = expected_fields.iter().copied().collect();
        assert_eq!(req_set, expected_set, "{item_schema} required mismatch");
        assert_eq!(prop_set, expected_set, "{item_schema} properties mismatch");
        for (prop_name, prop_lines) in &item_props {
            assert!(
                prop_lines.iter().any(|l| l.starts_with("type:")),
                "{item_schema}.{prop_name} must declare explicit type"
            );
        }
    }

    // Spot-check nullability & enum declarations against PR #28 SQL jsonb_build_object output
    let (_, ack_props) = parse_schema_required_and_props(extract_schema_block(
        &yaml,
        "BootstrapAcknowledgementItemDto",
    ));
    assert!(ack_props["task_id"]
        .iter()
        .any(|l| l.contains(r#"[string, "null"]"#)));
    assert!(ack_props["client_at"]
        .iter()
        .any(|l| l.contains(r#"[string, "null"]"#)));
    let (_, site_props) =
        parse_schema_required_and_props(extract_schema_block(&yaml, "BootstrapSiteItemDto"));
    assert!(site_props["capacity"]
        .iter()
        .any(|l| l.contains(r#"[integer, "null"]"#)));
    assert!(site_props["public_visible"]
        .iter()
        .any(|l| l == "type: boolean"));
    let (_, cyc_props) =
        parse_schema_required_and_props(extract_schema_block(&yaml, "BootstrapCycleItemDto"));
    assert!(cyc_props["mode"]
        .iter()
        .any(|l| l == "enum: [operational, drill]"));

    // 3. SyncPullData & SyncPullItemDto stay aligned with Rust serialization DTOs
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
            created_at: "2026-12-12T00:00:00Z".to_string(),
            entity: None,
        }],
    };
    let pull_json = serde_json::to_value(&pull_data).unwrap();
    let pull_keys: BTreeSet<&str> = pull_json
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    let (_, pull_props) =
        parse_schema_required_and_props(extract_schema_block(&yaml, "SyncPullData"));
    let pull_schema_keys: BTreeSet<&str> = pull_props.keys().map(String::as_str).collect();
    assert_eq!(
        pull_keys, pull_schema_keys,
        "SyncPullData mismatch with openapi.yaml"
    );

    let item_keys: BTreeSet<&str> = pull_json["items"][0]
        .as_object()
        .unwrap()
        .keys()
        .map(String::as_str)
        .collect();
    let (_, item_props) =
        parse_schema_required_and_props(extract_schema_block(&yaml, "SyncPullItemDto"));
    let item_schema_keys: BTreeSet<&str> = item_props.keys().map(String::as_str).collect();
    assert_eq!(
        item_keys, item_schema_keys,
        "SyncPullItemDto mismatch with openapi.yaml"
    );
}
