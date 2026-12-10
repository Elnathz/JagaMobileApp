use std::sync::Arc;

use argon2::{
    password_hash::{PasswordHash, PasswordHasher, PasswordVerifier, SaltString},
    Algorithm, Argon2, Params, Version,
};
use rand::RngCore;
use tokio::sync::Semaphore;

use crate::error::AppError;

pub const ARGON2_M_COST_KIB: u32 = 19_456;
pub const ARGON2_T_COST: u32 = 2;
pub const ARGON2_P_COST: u32 = 1;

pub fn normalize_username(raw: &str) -> Result<String, AppError> {
    let norm = raw.trim().to_ascii_lowercase();
    if !(3..=64).contains(&norm.len()) {
        return Err(AppError::InvalidInput(
            "Username harus 3 sampai 64 karakter.".to_string(),
        ));
    }
    if !norm
        .bytes()
        .all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || matches!(b, b'_' | b'.' | b'-'))
    {
        return Err(AppError::InvalidInput(
            "Username hanya boleh huruf kecil, angka, titik, garis bawah, atau strip.".to_string(),
        ));
    }
    Ok(norm)
}

pub fn validate_password_policy(raw: &str) -> Result<(), AppError> {
    let char_len = raw.chars().count();
    if !(12..=128).contains(&char_len) {
        return Err(AppError::InvalidInput(
            "Kata sandi minimal 12 dan maksimal 128 karakter.".to_string(),
        ));
    }
    if raw.trim().is_empty() {
        return Err(AppError::InvalidInput(
            "Kata sandi tidak boleh hanya berisi spasi.".to_string(),
        ));
    }
    Ok(())
}

pub fn hash_password_sync(plain: &str) -> Result<String, AppError> {
    let mut salt_bytes = [0u8; 16];
    rand::thread_rng().fill_bytes(&mut salt_bytes);
    let salt = SaltString::encode_b64(&salt_bytes)
        .map_err(|e| AppError::InternalMsg(format!("salt encode failed: {e}")))?;
    let params = Params::new(ARGON2_M_COST_KIB, ARGON2_T_COST, ARGON2_P_COST, None)
        .map_err(|e| AppError::InternalMsg(format!("argon2 params failed: {e}")))?;
    let argon = Argon2::new(Algorithm::Argon2id, Version::V0x13, params);
    argon
        .hash_password(plain.as_bytes(), &salt)
        .map(|h| h.to_string())
        .map_err(|e| AppError::InternalMsg(format!("argon2 hash failed: {e}")))
}

pub async fn hash_password(semaphore: &Arc<Semaphore>, plain: &str) -> Result<String, AppError> {
    let _permit = semaphore
        .clone()
        .acquire_owned()
        .await
        .map_err(|_| AppError::InternalMsg("hash semaphore closed".to_string()))?;
    let owned = plain.to_string();
    tokio::task::spawn_blocking(move || hash_password_sync(&owned))
        .await
        .map_err(|e| AppError::InternalMsg(format!("hash worker join failed: {e}")))?
}

pub async fn verify_password(
    semaphore: &Arc<Semaphore>,
    plain: &str,
    phc_hash: &str,
) -> Result<bool, AppError> {
    let _permit = semaphore
        .clone()
        .acquire_owned()
        .await
        .map_err(|_| AppError::InternalMsg("hash semaphore closed".to_string()))?;
    let owned_plain = plain.to_string();
    let owned_hash = phc_hash.to_string();
    tokio::task::spawn_blocking(move || {
        let Ok(parsed) = PasswordHash::new(&owned_hash) else {
            return false;
        };
        Argon2::default()
            .verify_password(owned_plain.as_bytes(), &parsed)
            .is_ok()
    })
    .await
    .map_err(|e| AppError::InternalMsg(format!("verify worker join failed: {e}")))
}
