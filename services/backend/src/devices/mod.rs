use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::{Signature, Signer, SigningKey, Verifier, VerifyingKey};
use time::{format_description::well_known::Rfc3339, OffsetDateTime};
use uuid::Uuid;

use crate::{error::AppError, sync::canonical_hash_sha256};

pub const JAGA_LEASE_DOMAIN_PREFIX: &[u8] = b"JAGA-LEASE-V2\0";
pub const MAX_LEASE_DURATION_SECS: i64 = 72 * 3600;

#[derive(Debug, Clone)]
pub struct SignedLease {
    pub lease_id: Uuid,
    pub claims_b64: String,
    pub signature_b64: String,
    pub claims_hash: [u8; 32],
    pub issued_at_iso: String,
    pub expires_at_iso: String,
}

#[allow(clippy::too_many_arguments)]
pub fn sign_lease_claims(
    signing_key: &SigningKey,
    server_key_id: Uuid,
    lease_id: Uuid,
    community_id: Uuid,
    membership_id: Uuid,
    actor_id: Uuid,
    device_id: Uuid,
    device_key_id: Uuid,
    scope_epoch: i64,
    roster_version: i64,
    issued_at: OffsetDateTime,
    expires_at: OffsetDateTime,
) -> Result<SignedLease, AppError> {
    let issued_iso = issued_at
        .replace_nanosecond(0)
        .unwrap_or(issued_at)
        .format(&Rfc3339)
        .map_err(|e| AppError::InternalMsg(format!("format issued_at failed: {e}")))?;
    let expires_iso = expires_at
        .replace_nanosecond(0)
        .unwrap_or(expires_at)
        .format(&Rfc3339)
        .map_err(|e| AppError::InternalMsg(format!("format expires_at failed: {e}")))?;

    // serde_json::Map uses BTreeMap by default (lexicographical key order -> RFC8785 JCS compatible)
    let claims_json = serde_json::json!({
        "actor_id": actor_id,
        "community_id": community_id,
        "device_id": device_id,
        "expires_at": expires_iso,
        "issued_at": issued_iso,
        "key_id": device_key_id,
        "lease_id": lease_id,
        "membership_id": membership_id,
        "roster_version": roster_version,
        "scope_epoch": scope_epoch,
        "server_key_id": server_key_id,
        "v": 2,
    });
    let claims_bytes = serde_json::to_vec(&claims_json)
        .map_err(|e| AppError::InternalMsg(format!("serialize lease claims failed: {e}")))?;
    let claims_hash = canonical_hash_sha256(&claims_bytes);

    let mut msg = Vec::with_capacity(JAGA_LEASE_DOMAIN_PREFIX.len() + claims_bytes.len());
    msg.extend_from_slice(JAGA_LEASE_DOMAIN_PREFIX);
    msg.extend_from_slice(&claims_bytes);

    let sig = signing_key.sign(&msg);
    Ok(SignedLease {
        lease_id,
        claims_b64: URL_SAFE_NO_PAD.encode(&claims_bytes),
        signature_b64: URL_SAFE_NO_PAD.encode(sig.to_bytes()),
        claims_hash,
        issued_at_iso: issued_iso,
        expires_at_iso: expires_iso,
    })
}

pub fn verify_lease_signature(
    server_public_key_bytes: &[u8; 32],
    claims_b64: &str,
    signature_b64: &str,
) -> Result<Vec<u8>, AppError> {
    let claims_bytes = URL_SAFE_NO_PAD
        .decode(claims_b64)
        .map_err(|_| AppError::InvalidInput("claims_b64 tidak valid.".to_string()))?;
    let sig_vec = URL_SAFE_NO_PAD
        .decode(signature_b64)
        .map_err(|_| AppError::InvalidInput("signature_b64 tidak valid.".to_string()))?;
    let sig_arr: [u8; 64] = sig_vec
        .try_into()
        .map_err(|_| AppError::InvalidInput("panjang signature harus 64 byte.".to_string()))?;

    let vk = VerifyingKey::from_bytes(server_public_key_bytes)
        .map_err(|_| AppError::InvalidInput("server public key tidak valid.".to_string()))?;
    let sig = Signature::from_bytes(&sig_arr);

    let mut msg = Vec::with_capacity(JAGA_LEASE_DOMAIN_PREFIX.len() + claims_bytes.len());
    msg.extend_from_slice(JAGA_LEASE_DOMAIN_PREFIX);
    msg.extend_from_slice(&claims_bytes);

    vk.verify(&msg, &sig).map_err(|_| {
        AppError::Unauthorized("LEASE_INVALID", "Signature lease tidak valid.".to_string())
    })?;
    Ok(claims_bytes)
}
