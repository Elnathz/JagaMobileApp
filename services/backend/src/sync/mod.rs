use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::{Signature, Verifier, VerifyingKey};
use sha2::{Digest, Sha256};

pub const JAGA2_DOMAIN_PREFIX: &[u8] = b"JAGA-EVENT-V2\0";
pub const JAGA2_QR_PREFIX: &str = "JAGA2:";
pub const MAX_CANONICAL_BODY_BYTES: usize = 1024;
pub const MAX_QR_CHARS: usize = 1600;

#[derive(Debug, thiserror::Error)]
pub enum EnvelopeError {
    #[error("QR string exceeds max length of {MAX_QR_CHARS} ASCII chars")]
    QrTooLong,
    #[error("QR string must start with '{JAGA2_QR_PREFIX}'")]
    InvalidPrefix,
    #[error("QR envelope must contain exactly one '.' separator")]
    InvalidSeparator,
    #[error("invalid base64url encoding: {0}")]
    InvalidBase64(#[from] base64::DecodeError),
    #[error("canonical body must not be empty")]
    EmptyBody,
    #[error("canonical body exceeds {MAX_CANONICAL_BODY_BYTES} bytes")]
    BodyTooLarge,
    #[error("signature must be exactly 64 bytes")]
    InvalidSignatureLength,
    #[error("invalid Ed25519 public key")]
    InvalidPublicKey,
    #[error("Ed25519 signature verification failed")]
    SignatureMismatch,
}

pub fn canonical_hash_sha256(body_bytes: &[u8]) -> [u8; 32] {
    let mut hasher = Sha256::new();
    hasher.update(body_bytes);
    hasher.finalize().into()
}

pub fn verify_jaga2_signature(
    public_key_bytes: &[u8; 32],
    body_bytes: &[u8],
    signature_bytes: &[u8],
) -> Result<(), EnvelopeError> {
    if body_bytes.len() > MAX_CANONICAL_BODY_BYTES {
        return Err(EnvelopeError::BodyTooLarge);
    }
    let sig_array: [u8; 64] = signature_bytes
        .try_into()
        .map_err(|_| EnvelopeError::InvalidSignatureLength)?;

    let verifying_key =
        VerifyingKey::from_bytes(public_key_bytes).map_err(|_| EnvelopeError::InvalidPublicKey)?;
    let signature = Signature::from_bytes(&sig_array);

    let mut message = Vec::with_capacity(JAGA2_DOMAIN_PREFIX.len() + body_bytes.len());
    message.extend_from_slice(JAGA2_DOMAIN_PREFIX);
    message.extend_from_slice(body_bytes);

    verifying_key
        .verify(&message, &signature)
        .map_err(|_| EnvelopeError::SignatureMismatch)
}

pub fn decode_jaga2_qr(qr: &str) -> Result<(Vec<u8>, Vec<u8>), EnvelopeError> {
    if qr.len() > MAX_QR_CHARS || !qr.is_ascii() {
        return Err(EnvelopeError::QrTooLong);
    }
    let rest = qr
        .strip_prefix(JAGA2_QR_PREFIX)
        .ok_or(EnvelopeError::InvalidPrefix)?;
    let (body_b64, sig_b64) = rest
        .split_once('.')
        .ok_or(EnvelopeError::InvalidSeparator)?;
    if sig_b64.contains('.') {
        return Err(EnvelopeError::InvalidSeparator);
    }

    let body_bytes = URL_SAFE_NO_PAD.decode(body_b64)?;
    if body_bytes.is_empty() {
        return Err(EnvelopeError::EmptyBody);
    }
    if body_bytes.len() > MAX_CANONICAL_BODY_BYTES {
        return Err(EnvelopeError::BodyTooLarge);
    }
    let sig_bytes = URL_SAFE_NO_PAD.decode(sig_b64)?;
    if sig_bytes.len() != 64 {
        return Err(EnvelopeError::InvalidSignatureLength);
    }

    Ok((body_bytes, sig_bytes))
}
