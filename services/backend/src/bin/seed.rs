use std::time::Duration;

use jaga_backend::config::Config;
use sqlx::postgres::PgPoolOptions;
use uuid::Uuid;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let _ = dotenvy::dotenv();
    let cfg = Config::from_env()?;

    let db = PgPoolOptions::new()
        .max_connections(2)
        .acquire_timeout(Duration::from_secs(3))
        .connect(&cfg.database_url)
        .await?;

    sqlx::migrate!("./migrations").run(&db).await?;

    let community_id = Uuid::parse_str("10000000-0000-4000-8000-000000000001")?;
    let rt01_id = Uuid::parse_str("10000000-0000-4000-8000-000000000011")?;
    let rt03_id = Uuid::parse_str("10000000-0000-4000-8000-000000000013")?;

    let mut tx = db.begin().await?;

    sqlx::query(
        r#"
        INSERT INTO communities (id, label, active)
        VALUES ($1, $2, TRUE)
        ON CONFLICT (id) DO NOTHING
        "#,
    )
    .bind(community_id)
    .bind("Komunitas Contoh")
    .execute(&mut *tx)
    .await?;

    for (area_id, label) in [(rt01_id, "RT 01"), (rt03_id, "RT 03")] {
        sqlx::query(
            r#"
            INSERT INTO areas (id, community_id, kind, label, active)
            VALUES ($1, $2, 'RT', $3, TRUE)
            ON CONFLICT (id) DO NOTHING
            "#,
        )
        .bind(area_id)
        .bind(community_id)
        .bind(label)
        .execute(&mut *tx)
        .await?;
    }

    for i in 1..=6u8 {
        let hh01_id = Uuid::parse_str(&format!("10000000-0000-4000-8000-00000000010{i}"))?;
        let hh03_id = Uuid::parse_str(&format!("10000000-0000-4000-8000-00000000030{i}"))?;

        for (hh_id, area_id, code) in [
            (hh01_id, rt01_id, format!("RT01-00{i}")),
            (hh03_id, rt03_id, format!("RT03-00{i}")),
        ] {
            sqlx::query(
                r#"
                INSERT INTO households (id, community_id, area_id, local_code, active, roster_source)
                VALUES ($1, $2, $3, $4, TRUE, 'synthetic_fixture')
                ON CONFLICT (id) DO NOTHING
                "#,
            )
            .bind(hh_id)
            .bind(community_id)
            .bind(area_id)
            .bind(code)
            .execute(&mut *tx)
            .await?;
        }
    }

    tx.commit().await?;
    println!("Seeded synthetic fixture: Komunitas Contoh (RT 01 & RT 03, 12 households)");
    Ok(())
}
