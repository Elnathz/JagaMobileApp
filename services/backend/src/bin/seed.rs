use std::time::Duration;

use jaga_backend::{
    app_state::AppState,
    auth::password::hash_password_sync,
    config::{validate_fixture_seed_target, Config, MagmaMode},
    sync::canonical_hash_sha256,
};
use sqlx::postgres::PgPoolOptions;
use uuid::Uuid;

fn fixture_uuid(prefix: &str, idx: usize) -> Result<Uuid, uuid::Error> {
    Uuid::parse_str(&format!("10000000-0000-4000-8000-{prefix}{idx:08}"))
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let _ = dotenvy::dotenv();
    let cfg = Config::from_env()?;
    let expected_db = validate_fixture_seed_target(cfg.magma_mode, &cfg.database_url)?;

    let demo_password = match std::env::var("DEMO_SEED_PASSWORD") {
        Ok(val) if !val.trim().is_empty() => val,
        _ if cfg.magma_mode == MagmaMode::Fixture => "JagaDemo2026!Simulasi".to_string(),
        _ => return Err("DEMO_SEED_PASSWORD must be set when MAGMA_MODE=live".into()),
    };
    let demo_hash = hash_password_sync(&demo_password)?;

    let db = PgPoolOptions::new()
        .max_connections(2)
        .acquire_timeout(Duration::from_secs(3))
        .connect(&cfg.database_url)
        .await?;

    let current_db: String = sqlx::query_scalar("SELECT current_database()::text")
        .fetch_one(&db)
        .await?;
    if current_db != expected_db {
        return Err(format!(
            "unsafe seed target mismatch: expected '{expected_db}', connected to '{current_db}'"
        )
        .into());
    }

    sqlx::migrate!("./migrations").run(&db).await?;
    AppState::from_config(db.clone(), &cfg)
        .ensure_server_trust_key()
        .await?;

    let community_id = Uuid::parse_str("10000000-0000-4000-8000-000000000001")?;
    let rt01_id = Uuid::parse_str("10000000-0000-4000-8000-000000000011")?;
    let rt03_id = Uuid::parse_str("10000000-0000-4000-8000-000000000013")?;
    let volcano_id = Uuid::parse_str("10000000-0000-4000-8000-000000000021")?;
    let report_v1_id = Uuid::parse_str("10000000-0000-4000-8000-000000000031")?;
    let cycle_id = Uuid::parse_str("10000000-0000-4000-8000-000000000041")?;
    let drill_cycle_id = Uuid::parse_str("10000000-0000-4000-8000-000000000042")?;
    let op_id = Uuid::parse_str("10000000-0000-4000-8000-000000000051")?;
    let site_a_id = Uuid::parse_str("10000000-0000-4000-8000-000000000061")?;
    let site_b_id = Uuid::parse_str("10000000-0000-4000-8000-000000000062")?;

    let coord_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000071")?;
    let vol_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000072")?;
    let res_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000073")?;
    let first_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000074")?;
    let posko_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000075")?;
    let coord_clean_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000076")?;
    let vol_clean_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000077")?;
    let res_clean_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000078")?;
    let rt01_clean_acc = Uuid::parse_str("10000000-0000-4000-8000-000000000079")?;

    let coord_mem = Uuid::parse_str("10000000-0000-4000-8000-000000000081")?;
    let vol_mem = Uuid::parse_str("10000000-0000-4000-8000-000000000082")?;
    let res_mem = Uuid::parse_str("10000000-0000-4000-8000-000000000083")?;
    let first_mem = Uuid::parse_str("10000000-0000-4000-8000-000000000084")?;
    let posko_mem = Uuid::parse_str("10000000-0000-4000-8000-000000000085")?;
    let coord_clean_mem = Uuid::parse_str("10000000-0000-4000-8000-000000000086")?;
    let vol_clean_mem = Uuid::parse_str("10000000-0000-4000-8000-000000000087")?;
    let res_clean_mem = Uuid::parse_str("10000000-0000-4000-8000-000000000088")?;
    let rt01_clean_mem = Uuid::parse_str("10000000-0000-4000-8000-00000000008a")?;

    let mut tx = db.begin().await?;

    // 1. Community & areas
    sqlx::query("INSERT INTO communities (id, label, active) VALUES ($1, $2, TRUE) ON CONFLICT (id) DO NOTHING")
        .bind(community_id)
        .bind("Komunitas Contoh")
        .execute(&mut *tx)
        .await?;

    for (area_id, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query("INSERT INTO areas (id, community_id, kind, label, active) VALUES ($1, $2, 'RT', $3, TRUE) ON CONFLICT (id) DO NOTHING")
            .bind(area_id)
            .bind(community_id)
            .bind(label)
            .execute(&mut *tx)
            .await?;
    }

    // 2. Accounts & memberships (Argon2id hashed; clean aliases + test-compat usernames)
    for (acc_id, uname, mem_id, role, area_id, must_change) in [
        (
            coord_acc,
            "koordinator_demo",
            coord_mem,
            "coordinator",
            None,
            false,
        ),
        (
            vol_acc,
            "relawan_demo",
            vol_mem,
            "volunteer",
            Some(rt01_id),
            false,
        ),
        (
            res_acc,
            "warga_demo",
            res_mem,
            "resident",
            Some(rt01_id),
            false,
        ),
        (
            first_acc,
            "rt01_first_login_demo",
            first_mem,
            "coordinator",
            Some(rt01_id),
            true,
        ),
        (posko_acc, "posko", posko_mem, "volunteer", None, false),
        (
            coord_clean_acc,
            "koordinator",
            coord_clean_mem,
            "coordinator",
            None,
            false,
        ),
        (
            vol_clean_acc,
            "relawan",
            vol_clean_mem,
            "volunteer",
            Some(rt01_id),
            false,
        ),
        (
            res_clean_acc,
            "warga",
            res_clean_mem,
            "resident",
            Some(rt01_id),
            false,
        ),
        (
            rt01_clean_acc,
            "koor_rt01",
            rt01_clean_mem,
            "coordinator",
            Some(rt01_id),
            false,
        ),
    ] {
        sqlx::query(
            r#"
            INSERT INTO accounts (id, username_norm, password_hash, must_change_password)
            VALUES ($1, $2, $3, $4)
            ON CONFLICT (id) DO UPDATE
            SET password_hash = EXCLUDED.password_hash
            WHERE accounts.password_hash = 'FIXTURE_PENDING_ARGON2'
            "#,
        )
        .bind(acc_id)
        .bind(uname)
        .bind(&demo_hash)
        .bind(must_change)
        .execute(&mut *tx)
        .await?;

        sqlx::query(
            "INSERT INTO memberships (id, account_id, community_id, role, area_id, active) VALUES ($1, $2, $3, $4, $5, TRUE) ON CONFLICT (id) DO NOTHING",
        )
        .bind(mem_id)
        .bind(acc_id)
        .bind(community_id)
        .bind(role)
        .bind(area_id)
        .execute(&mut *tx)
        .await?;
    }

    // 3. 12 households + 24 residents (2 per household) with realistic Indonesian names
    let mut hh_ids = Vec::with_capacity(12);
    let mut res_ids = Vec::with_capacity(24);
    for i in 1..=12usize {
        let (area_id, code) = if i <= 6 {
            (rt01_id, format!("RT01-{i:03}"))
        } else {
            (rt03_id, format!("RT03-{:03}", i - 6))
        };
        let hh_id = fixture_uuid("0100", i)?;
        let hh_id: Uuid = sqlx::query_scalar(
            r#"
            WITH ins AS (
                INSERT INTO households (id, community_id, area_id, local_code, active, roster_source)
                VALUES ($1, $2, $3, $4, TRUE, 'synthetic_fixture')
                ON CONFLICT (community_id, area_id, local_code) DO NOTHING
                RETURNING id
            )
            SELECT id FROM ins
            UNION ALL
            SELECT id FROM households WHERE community_id = $2 AND area_id = $3 AND local_code = $4
            LIMIT 1
            "#,
        )
        .bind(hh_id)
        .bind(community_id)
        .bind(area_id)
        .bind(&code)
        .fetch_one(&mut *tx)
        .await?;
        hh_ids.push((hh_id, area_id, code.clone()));

        const SEED_RESIDENT_NAMES: [&str; 24] = [
            "Bayu Pratama",
            "Siti Aminah",
            "Budi Santoso",
            "Dewi Lestari",
            "Agus Salim",
            "Rina Wijaya",
            "Dimas Saputra",
            "Nisa Rahmawati",
            "Fajar Nugroho",
            "Wulan Sari",
            "Hadi Wijaya",
            "Ratna Kusuma",
            "Teguh Santoso",
            "Fitri Handayani",
            "Rizki Ramadhan",
            "Intan Permata",
            "Yoga Pratama",
            "Nanda Putri",
            "Bima Putra",
            "Ayu Lestari",
            "Ari Wibowo",
            "Maya Puspita",
            "Raka Mahendra",
            "Lina Marlina",
        ];

        const SEED_AGE_BANDS: [&str; 24] = [
            "ADULT",   // 1  Bayu Pratama
            "ADULT",   // 2  Siti Aminah
            "ELDERLY", // 3  Budi Santoso
            "ELDERLY", // 4  Dewi Lestari
            "ADULT",   // 5  Agus Salim
            "CHILD",   // 6  Rina Wijaya
            "ADULT",   // 7  Dimas Saputra
            "INFANT",  // 8  Nisa Rahmawati
            "ADULT",   // 9  Fajar Nugroho
            "ADULT",   // 10 Wulan Sari
            "ELDERLY", // 11 Hadi Wijaya
            "ADULT",   // 12 Ratna Kusuma (UNASSESSED)
            "ELDERLY", // 13 Teguh Santoso
            "ADULT",   // 14 Fitri Handayani
            "CHILD",   // 15 Rizki Ramadhan
            "ADULT",   // 16 Intan Permata
            "ADULT",   // 17 Yoga Pratama
            "INFANT",  // 18 Nanda Putri
            "ADULT",   // 19 Bima Putra
            "ELDERLY", // 20 Ayu Lestari
            "ADULT",   // 21 Ari Wibowo
            "CHILD",   // 22 Maya Puspita
            "ADULT",   // 23 Raka Mahendra
            "ADULT",   // 24 Lina Marlina (UNASSESSED)
        ];

        for j in 1..=2usize {
            let r_idx = (i - 1) * 2 + j;
            let r_id = fixture_uuid("0200", r_idx)?;
            res_ids.push((r_id, hh_id, area_id));
            let age_band = SEED_AGE_BANDS[r_idx - 1];
            let resident_name = SEED_RESIDENT_NAMES[r_idx - 1];
            let is_assessed = r_idx != 12 && r_idx != 24;
            sqlx::query(
                r#"
                INSERT INTO residents (
                    id, community_id, household_id, display_name, age_band, active,
                    assessed_at, assessed_source
                )
                VALUES ($1, $2, $3, $4, $5, TRUE, CASE WHEN $6 THEN NOW() ELSE NULL END, 'synthetic_fixture')
                ON CONFLICT (id) DO NOTHING
                "#,
            )
            .bind(r_id)
            .bind(community_id)
            .bind(hh_id)
            .bind(resident_name)
            .bind(age_band)
            .bind(is_assessed)
            .execute(&mut *tx)
            .await?;
        }
    }

    // 4. Synthetic volcano & immutable report version
    sqlx::query(
        "INSERT INTO public_volcanoes (id, source_key, mode, name) VALUES ($1, 'sim-volcano-01', 'fixture', 'Gunung Contoh (SIMULASI)') ON CONFLICT (id) DO NOTHING",
    )
    .bind(volcano_id)
    .execute(&mut *tx)
    .await?;

    let hash = canonical_hash_sha256(b"simulasi-report-v1");
    sqlx::query(
        "INSERT INTO report_versions (id, volcano_id, mode, version_seq, content_hash, title, level_raw, recommendation_raw) VALUES ($1, $2, 'fixture', 1, $3, 'Laporan Simulasi v1', NULL, NULL) ON CONFLICT (id) DO NOTHING",
    )
    .bind(report_v1_id)
    .bind(volcano_id)
    .bind(hash.as_slice())
    .execute(&mut *tx)
    .await?;

    // 5. Open operational info_cycle + 12 snapshot + 7 acks + 1 isolated drill cycle
    sqlx::query(
        "INSERT INTO info_cycles (id, community_id, mode, report_version_id, status, local_note, opened_by) VALUES ($1, $2, 'operational', $3, 'OPEN', 'Siklus simulasi aktif', $4) ON CONFLICT (id) DO NOTHING",
    )
    .bind(cycle_id)
    .bind(community_id)
    .bind(report_v1_id)
    .bind(coord_acc)
    .execute(&mut *tx)
    .await?;

    sqlx::query(
        "INSERT INTO info_cycles (id, community_id, mode, report_version_id, status, local_note, opened_by) VALUES ($1, $2, 'drill', $3, 'OPEN', 'SIMULASI LATIHAN', $4) ON CONFLICT (id) DO NOTHING",
    )
    .bind(drill_cycle_id)
    .bind(community_id)
    .bind(report_v1_id)
    .bind(coord_acc)
    .execute(&mut *tx)
    .await?;

    for (idx, (hh_id, area_id, code)) in hh_ids.iter().enumerate() {
        let area_label = if *area_id == rt01_id {
            "RT 01"
        } else {
            "RT 03"
        };
        sqlx::query(
            "INSERT INTO cycle_households (community_id, cycle_id, household_id, area_id_snapshot, area_label_snapshot, household_code_snapshot) VALUES ($1, $2, $3, $4, $5, $6) ON CONFLICT (cycle_id, household_id) DO NOTHING",
        )
        .bind(community_id)
        .bind(cycle_id)
        .bind(hh_id)
        .bind(area_id)
        .bind(area_label)
        .bind(code)
        .execute(&mut *tx)
        .await?;

        if idx < 7 {
            let ack_id = fixture_uuid("0300", idx + 1)?;
            let ev_id = fixture_uuid("0400", idx + 1)?;
            let method = if idx < 4 { "self" } else { "assisted" };
            let channel = if idx < 4 { "app" } else { "visit" };
            sqlx::query(
                "INSERT INTO acknowledgements (id, community_id, cycle_id, household_id, report_version_id, event_id, channel, confirmation_method, actor_id) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9) ON CONFLICT (cycle_id, household_id) DO NOTHING",
            )
            .bind(ack_id)
            .bind(community_id)
            .bind(cycle_id)
            .bind(hh_id)
            .bind(report_v1_id)
            .bind(ev_id)
            .bind(channel)
            .bind(method)
            .bind(if idx < 4 { res_acc } else { vol_acc })
            .execute(&mut *tx)
            .await?;
        }
    }

    // 6. Sites Posko A & Posko B
    for (s_id, kind, label, cap) in [
        (site_a_id, "SHELTER", "Posko Balai Desa Tanjungreka", 50i32),
        (site_b_id, "ASSEMBLY", "Titik Kumpul RT 01", 40i32),
    ] {
        let (lat, lon) = if kind == "SHELTER" {
            (-7.616_f64, 110.421_f64)
        } else {
            (-7.610_f64, 110.420_f64)
        };
        sqlx::query(
            "INSERT INTO sites (id, community_id, kind, label, state, capacity, public_visible, source, latitude, longitude, coords_verified) VALUES ($1, $2, $3, $4, 'open', $5, TRUE, 'Pemetaan Desa Tanjungreka', $6, $7, TRUE) ON CONFLICT (id) DO NOTHING",
        )
        .bind(s_id)
        .bind(community_id)
        .bind(kind)
        .bind(label)
        .bind(cap)
        .bind(lat)
        .bind(lon)
        .execute(&mut *tx)
        .await?;
    }

    // 7. Open operation with 16 targets (10 shelter, 2 assembly, 1 departed, 1 transit, 2 unknown) + 1 unlisted visitor
    sqlx::query(
        "INSERT INTO operations (id, community_id, mode, volcano_id, authority_ref, authority_source, authority_issued_at, status, created_by, opened_at) VALUES ($1, $2, 'operational', $3, 'SIMULASI-OP-01', 'fixture', NOW(), 'OPEN', $4, NOW()) ON CONFLICT (id) DO NOTHING",
    )
    .bind(op_id)
    .bind(community_id)
    .bind(volcano_id)
    .bind(coord_acc)
    .execute(&mut *tx)
    .await?;

    for (idx, (r_id, hh_id, area_id)) in res_ids.iter().take(16).enumerate() {
        sqlx::query(
            "INSERT INTO operation_targets (community_id, operation_id, resident_id, household_id_snapshot, area_id_snapshot, in_initial_snapshot) VALUES ($1, $2, $3, $4, $5, TRUE) ON CONFLICT (operation_id, resident_id) DO NOTHING",
        )
        .bind(community_id)
        .bind(op_id)
        .bind(r_id)
        .bind(hh_id)
        .bind(area_id)
        .execute(&mut *tx)
        .await?;

        let (status, site_opt) = match idx {
            0..=9 => ("VERIFIED_SHELTER", Some(site_a_id)),
            10..=11 => ("VERIFIED_ASSEMBLY", Some(site_b_id)),
            12 => ("VERIFIED_DEPARTED", None),
            13 => ("REPORTED_IN_TRANSIT", None),
            _ => ("UNKNOWN", None),
        };
        let obs_opt = if status == "UNKNOWN" {
            None
        } else {
            let obs_id = fixture_uuid("0500", idx + 1)?;
            let method = if status == "REPORTED_IN_TRANSIT" {
                "self_report"
            } else {
                "officer_physical"
            };
            sqlx::query(
                "INSERT INTO whereabouts_observations (id, community_id, operation_id, resident_id, kind, site_id, method, observer_id, observed_at) VALUES ($1, $2, $3, $4, $5, $6, $7, $8, NOW()) ON CONFLICT (id) DO NOTHING",
            )
            .bind(obs_id)
            .bind(community_id)
            .bind(op_id)
            .bind(r_id)
            .bind(status)
            .bind(site_opt)
            .bind(method)
            .bind(vol_acc)
            .execute(&mut *tx)
            .await?;
            Some(obs_id)
        };

        sqlx::query(
            "INSERT INTO person_operation_state (community_id, operation_id, resident_id, status, last_verified_observation_id) VALUES ($1, $2, $3, $4, $5) ON CONFLICT (operation_id, resident_id) DO NOTHING",
        )
        .bind(community_id)
        .bind(op_id)
        .bind(r_id)
        .bind(status)
        .bind(if status == "REPORTED_IN_TRANSIT" { None } else { obs_opt })
        .execute(&mut *tx)
        .await?;

        if status == "VERIFIED_SHELTER" {
            if let Some(obs_id) = obs_opt {
                let stay_id = fixture_uuid("0600", idx + 1)?;
                sqlx::query(
                    "INSERT INTO shelter_stays (id, community_id, operation_id, resident_id, site_id, arrival_observation_id, opened_at) VALUES ($1, $2, $3, $4, $5, $6, NOW()) ON CONFLICT (id) DO NOTHING",
                )
                .bind(stay_id)
                .bind(community_id)
                .bind(op_id)
                .bind(r_id)
                .bind(site_a_id)
                .bind(obs_id)
                .execute(&mut *tx)
                .await?;
            }
        }
    }

    // 1 unlisted visitor separate from denominator
    sqlx::query(
        "INSERT INTO visitors (id, community_id, operation_id, site_id, minimal_label, observation_code, observer_id, observed_at) VALUES ($1, $2, $3, $4, 'Tamu Belum Tercatat 01', 'WALK_IN', $5, NOW()) ON CONFLICT (id) DO NOTHING",
    )
    .bind(fixture_uuid("0700", 1)?)
    .bind(community_id)
    .bind(op_id)
    .bind(site_a_id)
    .bind(vol_acc)
    .execute(&mut *tx)
    .await?;

    // 8. Priority rule set, functional needs, and full priority assessment coverage
    // across all 5 states (URGENT_REVIEW, ASSISTANCE_PRIORITY, FOLLOW_UP, ROUTINE, UNASSESSED)
    let rule_set_id: Uuid = sqlx::query_scalar(
        r#"
        WITH ins AS (
            INSERT INTO priority_rule_sets (
                id, community_id, rule_version, status, effective_at, approved_by, rules
            )
            VALUES (
                $1, $2, 'jaga-synthetic-v1', 'synthetic_demo', NOW(), 'synthetic_fixture', $3
            )
            ON CONFLICT (rule_version) DO NOTHING
            RETURNING id
        )
        SELECT id FROM ins
        UNION ALL
        SELECT id FROM priority_rule_sets WHERE rule_version = 'jaga-synthetic-v1'
        LIMIT 1
        "#,
    )
    .bind(fixture_uuid("0850", 1)?)
    .bind(community_id)
    .bind(serde_json::json!({
        "kind": "deterministic_functional_needs",
        "urgent_review_codes": ["unaccompanied_child", "health_worker_support", "medication_continuity"],
        "assistance_priority_codes": ["mobility_support", "assistive_device", "escort", "transport", "pregnancy_support", "communication_access"],
        "unknown_profile_band": "UNASSESSED"
    }))
    .fetch_one(&mut *tx)
    .await?;

    // (resident_index_1based, need_code, state)
    let seeded_needs: &[(usize, &str, &str)] = &[
        (1, "mobility_support", "verified"),
        (2, "pregnancy_support", "verified"),
        (3, "health_worker_support", "verified"),
        (3, "transport", "verified"),
        (4, "medication_continuity", "verified"),
        (6, "other_functional", "reported"),
        (8, "escort", "verified"),
        (9, "mobility_support", "unknown"),
        (11, "assistive_device", "verified"),
        (13, "medication_continuity", "verified"),
        (15, "unaccompanied_child", "verified"),
        (16, "communication_access", "verified"),
        (17, "transport", "unknown"),
        (18, "other_functional", "reported"),
        (20, "transport", "verified"),
        (22, "escort", "unknown"),
    ];

    for (idx, (r_idx, need_code, state)) in seeded_needs.iter().enumerate() {
        sqlx::query(
            r#"
            INSERT INTO resident_needs (
                id, community_id, resident_id, need_code, source_method, state, observed_at
            )
            VALUES ($1, $2, $3, $4, 'staff_observed', $5, NOW())
            ON CONFLICT (id) DO NOTHING
            "#,
        )
        .bind(fixture_uuid("0800", idx + 1)?)
        .bind(community_id)
        .bind(res_ids[*r_idx - 1].0)
        .bind(*need_code)
        .bind(*state)
        .execute(&mut *tx)
        .await?;
    }

    for (idx, (r_id, _, _)) in res_ids.iter().enumerate() {
        let r_idx = idx + 1;
        let is_assessed = r_idx != 12 && r_idx != 24;
        let active_needs: Vec<(String, String)> = seeded_needs
            .iter()
            .filter(|(n_idx, _, _)| *n_idx == r_idx)
            .map(|(_, code, state)| ((*code).to_string(), (*state).to_string()))
            .collect();
        let (band, reasons) =
            jaga_backend::api::roster::compute_deterministic_priority(is_assessed, &active_needs);
        sqlx::query(
            r#"
            INSERT INTO priority_assessments (
                id, community_id, resident_id, rule_set_id, band, reason_codes,
                computed_band, is_override, assessor_id, source, assessed_at
            )
            VALUES ($1, $2, $3, $4, $5, $6, $5, FALSE, $7, 'synthetic_fixture', NOW())
            ON CONFLICT (id) DO NOTHING
            "#,
        )
        .bind(fixture_uuid("0860", r_idx)?)
        .bind(community_id)
        .bind(r_id)
        .bind(rule_set_id)
        .bind(band)
        .bind(&reasons)
        .bind(coord_acc)
        .execute(&mut *tx)
        .await?;
    }

    for idx in 1..=3usize {
        let hh_id = hh_ids[idx + 7].0; // gap households RT03
        sqlx::query(
            "INSERT INTO tasks (id, community_id, mode, kind, subject_kind, household_id, cycle_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'OUTREACH', 'household', $3, $4, $5, 'ASSIGNED', $6) ON CONFLICT DO NOTHING",
        )
        .bind(fixture_uuid("0900", idx)?)
        .bind(community_id)
        .bind(hh_id)
        .bind(cycle_id)
        .bind(vol_mem)
        .bind(coord_acc)
        .execute(&mut *tx)
        .await?;

        let clean_hh_id = hh_ids[idx + 3].0;
        sqlx::query(
            "INSERT INTO tasks (id, community_id, mode, kind, subject_kind, household_id, cycle_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'OUTREACH', 'household', $3, $4, $5, 'ASSIGNED', $6) ON CONFLICT DO NOTHING",
        )
        .bind(fixture_uuid("0910", idx)?)
        .bind(community_id)
        .bind(clean_hh_id)
        .bind(cycle_id)
        .bind(vol_clean_mem)
        .bind(coord_acc)
        .execute(&mut *tx)
        .await?;
    }

    // Extra volunteer EVAC_SUPPORT outreach/escort task in RT01
    sqlx::query(
        "INSERT INTO tasks (id, community_id, mode, kind, subject_kind, resident_id, operation_id, assignee_membership_id, status, created_by) VALUES ($1, $2, 'operational', 'EVAC_SUPPORT', 'resident', $3, $4, $5, 'ASSIGNED', $6) ON CONFLICT (id) DO NOTHING",
    )
    .bind(fixture_uuid("0900", 10)?)
    .bind(community_id)
    .bind(res_ids[1].0)
    .bind(op_id)
    .bind(vol_clean_mem)
    .bind(coord_acc)
    .execute(&mut *tx)
    .await?;

    // Grants for posko & relawan (including contingency_record so offline field alerts work cleanly)
    for (gid, mem_id, cap, area_opt, site_opt, op_opt) in [
        (
            fixture_uuid("0b00", 1)?,
            posko_mem,
            "verify_whereabouts",
            None,
            Some(site_a_id),
            Some(op_id),
        ),
        (
            fixture_uuid("0b00", 2)?,
            posko_mem,
            "contingency_record",
            None,
            Some(site_a_id),
            Some(op_id),
        ),
        (
            fixture_uuid("0b00", 3)?,
            posko_mem,
            "review_conflict",
            None,
            Some(site_a_id),
            Some(op_id),
        ),
        (
            fixture_uuid("0b00", 4)?,
            vol_mem,
            "contingency_record",
            Some(rt01_id),
            None,
            Some(op_id),
        ),
        (
            fixture_uuid("0b00", 5)?,
            vol_clean_mem,
            "contingency_record",
            Some(rt01_id),
            None,
            Some(op_id),
        ),
    ] {
        sqlx::query(
            r#"
            INSERT INTO staff_grants (id, community_id, membership_id, capability, area_id, site_id, operation_id, mode, granted_by)
            VALUES ($1, $2, $3, $4, $5, $6, $7, 'operational', $8)
            ON CONFLICT (id) DO NOTHING
            "#,
        )
        .bind(gid)
        .bind(community_id)
        .bind(mem_id)
        .bind(cap)
        .bind(area_opt)
        .bind(site_opt)
        .bind(op_opt)
        .bind(coord_acc)
        .execute(&mut *tx)
        .await?;
    }

    // Initialize community_seq for operational & drill
    for mode in ["operational", "drill"] {
        sqlx::query("INSERT INTO community_seq (community_id, mode) VALUES ($1, $2) ON CONFLICT (community_id, mode) DO NOTHING")
            .bind(community_id)
            .bind(mode)
            .execute(&mut *tx)
            .await?;
    }

    // Link resident demo + clean alias to RT01-001 household and subject grant
    let demo_hh_id = hh_ids[0].0;
    for (mem_id, subj_id) in [
        (res_mem, "10000000-0000-4000-8000-000000000089"),
        (res_clean_mem, "10000000-0000-4000-8000-00000000008b"),
    ] {
        sqlx::query(
            "UPDATE memberships SET household_id = $2 WHERE id = $1 AND household_id IS NULL",
        )
        .bind(mem_id)
        .bind(demo_hh_id)
        .execute(&mut *tx)
        .await?;
        sqlx::query(
            r#"
            INSERT INTO account_subjects (id, community_id, membership_id, household_id, granted_by)
            VALUES ($1, $2, $3, $4, $5)
            ON CONFLICT (id) DO NOTHING
            "#,
        )
        .bind(Uuid::parse_str(subj_id)?)
        .bind(community_id)
        .bind(mem_id)
        .bind(demo_hh_id)
        .bind(coord_acc)
        .execute(&mut *tx)
        .await?;
    }

    // 9. Synthetic corridor routing graph (SIMULASI) — operational & drill isolated
    // Topology: A -> B (250m) -> D (250m) [500m primary] and A -> C (400m) -> D (400m) [800m alternate]
    for (mode_idx, mode) in ["operational", "drill"].iter().enumerate() {
        let base_idx = mode_idx * 10;
        let graph_id = fixture_uuid("0a00", base_idx + 1)?;
        let node_a = fixture_uuid("0a00", base_idx + 2)?;
        let node_b = fixture_uuid("0a00", base_idx + 3)?;
        let node_c = fixture_uuid("0a00", base_idx + 4)?;
        let node_d = fixture_uuid("0a00", base_idx + 5)?;
        let seg_ab = fixture_uuid("0a00", base_idx + 6)?;
        let seg_bd = fixture_uuid("0a00", base_idx + 7)?;
        let seg_ac = fixture_uuid("0a00", base_idx + 8)?;
        let seg_cd = fixture_uuid("0a00", base_idx + 9)?;
        let source_ref = "SIMULASI - Koridor Evakuasi Sintetis v0.6";

        sqlx::query(
            r#"
            INSERT INTO routing_graphs (id, community_id, community_slug, mode, graph_version, routing_revision, source_ref, published)
            VALUES ($1, $2, 'komunitas-contoh', $3, 1, 1, $4, TRUE)
            ON CONFLICT (community_id, mode) DO NOTHING
            "#,
        )
        .bind(graph_id)
        .bind(community_id)
        .bind(*mode)
        .bind(source_ref)
        .execute(&mut *tx)
        .await?;

        for (nid, label, kind, lat, lon, site_opt, manual_ok) in [
            (
                node_a,
                "Titik Kumpul Simulasi RT 01",
                "ASSEMBLY",
                -7.6100_f64,
                110.4200_f64,
                None,
                true,
            ),
            (
                node_b,
                "Simpang Utara Simulasi",
                "JUNCTION",
                -7.6120_f64,
                110.4220_f64,
                None,
                true,
            ),
            (
                node_c,
                "Simpang Selatan Simulasi",
                "JUNCTION",
                -7.6140_f64,
                110.4180_f64,
                None,
                true,
            ),
            (
                node_d,
                "Posko Simulasi A",
                "SHELTER",
                -7.6160_f64,
                110.4210_f64,
                Some(site_a_id),
                false,
            ),
        ] {
            sqlx::query(
                r#"
                INSERT INTO road_nodes (id, graph_id, label, kind, lat, lon, site_id, manual_start_allowed)
                VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
                ON CONFLICT (id) DO NOTHING
                "#,
            )
            .bind(nid)
            .bind(graph_id)
            .bind(label)
            .bind(kind)
            .bind(lat)
            .bind(lon)
            .bind(site_opt)
            .bind(manual_ok)
            .execute(&mut *tx)
            .await?;
        }

        let profiles = vec!["WALK", "WHEELCHAIR", "MOTORCYCLE", "CAR", "EVAC_VEHICLE"];
        for (sid, from_n, to_n, len_m, geom) in [
            (
                seg_ab,
                node_a,
                node_b,
                250_i64,
                serde_json::json!([
                    { "lat": -7.6100, "lon": 110.4200 },
                    { "lat": -7.6120, "lon": 110.4220 }
                ]),
            ),
            (
                seg_bd,
                node_b,
                node_d,
                250_i64,
                serde_json::json!([
                    { "lat": -7.6120, "lon": 110.4220 },
                    { "lat": -7.6160, "lon": 110.4210 }
                ]),
            ),
            (
                seg_ac,
                node_a,
                node_c,
                400_i64,
                serde_json::json!([
                    { "lat": -7.6100, "lon": 110.4200 },
                    { "lat": -7.6140, "lon": 110.4180 }
                ]),
            ),
            (
                seg_cd,
                node_c,
                node_d,
                400_i64,
                serde_json::json!([
                    { "lat": -7.6140, "lon": 110.4180 },
                    { "lat": -7.6160, "lon": 110.4210 }
                ]),
            ),
        ] {
            sqlx::query(
                r#"
                INSERT INTO road_segments (id, graph_id, from_node_id, to_node_id, geometry, length_m, direction, travel_profiles, source_ref)
                VALUES ($1, $2, $3, $4, $5, $6, 'TWO_WAY', $7, $8)
                ON CONFLICT (id) DO NOTHING
                "#,
            )
            .bind(sid)
            .bind(graph_id)
            .bind(from_n)
            .bind(to_n)
            .bind(geom)
            .bind(len_m)
            .bind(&profiles)
            .bind(source_ref)
            .execute(&mut *tx)
            .await?;
        }
    }

    tx.commit().await?;
    println!("Seeded v0.6 synthetic fixture: 12 households, 24 residents, 16 op targets, 7 acks, 1 unlisted visitor, 2 needs, 3 tasks, corridor graph A-B-D/A-C-D, drill isolated");
    Ok(())
}
