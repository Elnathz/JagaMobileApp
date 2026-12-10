use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::{Signer, SigningKey};
use jaga_backend::sync::{
    canonical_hash_sha256, decode_jaga2_qr, verify_jaga2_signature, EnvelopeError,
    JAGA2_DOMAIN_PREFIX,
};

const TEST_ONLY_SEED: [u8; 32] = [0x11; 32];

// Canonical RFC8785 JCS (keys sorted lexicographically, compact UTF-8, no whitespace)
const GOLDEN_CANONICAL_BODY: &str = r#"{"actor_id":"10000000-0000-4000-8000-000000000011","community_id":"10000000-0000-4000-8000-000000000001","cycle_id":"10000000-0000-4000-8000-000000000041","device_id":"10000000-0000-4000-8000-000000000061","event_id":"10000000-0000-4000-8000-000000000101","expected_version":null,"journal_id":null,"key_id":"10000000-0000-4000-8000-000000000071","lease_id":"10000000-0000-4000-8000-000000000081","mode":"operational","occurred_at":"2026-12-11T03:10:00Z","operation_id":null,"payload":{"channel":"visit","confirmation_method":"assisted","task_id":"10000000-0000-4000-8000-000000000091"},"report_version_id":"10000000-0000-4000-8000-000000000031","schema_version":2,"subject_id":"10000000-0000-4000-8000-000000000051","subject_kind":"household","type":"ACK_RECEIVED"}"#;

#[test]
fn jaga2_golden_vector_roundtrip_and_tamper_checks() {
    let signing_key = SigningKey::from_bytes(&TEST_ONLY_SEED);
    let verifying_key = signing_key.verifying_key();
    let pub_bytes = verifying_key.to_bytes();

    let body_bytes = GOLDEN_CANONICAL_BODY.as_bytes();
    assert!(body_bytes.len() <= 1024);

    let mut message = Vec::with_capacity(JAGA2_DOMAIN_PREFIX.len() + body_bytes.len());
    message.extend_from_slice(JAGA2_DOMAIN_PREFIX);
    message.extend_from_slice(body_bytes);

    let signature = signing_key.sign(&message);
    let sig_bytes = signature.to_bytes();

    let body_b64 = URL_SAFE_NO_PAD.encode(body_bytes);
    let sig_b64 = URL_SAFE_NO_PAD.encode(sig_bytes);
    let qr = format!("JAGA2:{body_b64}.{sig_b64}");

    let (decoded_body, decoded_sig) = decode_jaga2_qr(&qr).expect("valid QR");
    assert_eq!(decoded_body, body_bytes);
    assert_eq!(decoded_sig, sig_bytes);

    verify_jaga2_signature(&pub_bytes, &decoded_body, &decoded_sig).expect("valid signature");

    // 1-byte mutation must fail
    let mut tampered = decoded_body.clone();
    tampered[0] ^= 0x01;
    assert!(matches!(
        verify_jaga2_signature(&pub_bytes, &tampered, &decoded_sig),
        Err(EnvelopeError::SignatureMismatch)
    ));

    // Old JAGA1 prefix must be rejected
    let legacy_qr = qr.replacen("JAGA2:", "JAGA1:", 1);
    assert!(matches!(
        decode_jaga2_qr(&legacy_qr),
        Err(EnvelopeError::InvalidPrefix)
    ));

    // Print deterministic values for contracts/examples/jaga2-golden.json verification
    let hash_hex: String = canonical_hash_sha256(body_bytes)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    println!("pub_b64={}", URL_SAFE_NO_PAD.encode(pub_bytes));
    println!("body_b64={body_b64}");
    println!("sig_b64={sig_b64}");
    println!("sha256={hash_hex}");
}
