use std::path::PathBuf;

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::{Signer, SigningKey};
use jaga_backend::sync::{
    canonical_hash_sha256, decode_jaga2_qr, verify_jaga2_signature, EnvelopeError,
    JAGA2_DOMAIN_PREFIX,
};
use serde_json::Value;

const TEST_ONLY_SEED: [u8; 32] = [0x11; 32];

fn golden_file_path() -> PathBuf {
    PathBuf::from(env!("CARGO_MANIFEST_DIR")).join("../../contracts/examples/jaga2-golden.json")
}

#[test]
fn jaga2_golden_file_matches_exact_canonical_bytes_and_tamper_checks() {
    let raw = std::fs::read_to_string(golden_file_path())
        .expect("read contracts/examples/jaga2-golden.json");
    let doc: Value = serde_json::from_str(&raw).expect("valid golden json");

    let canonical_body = &doc["canonical_body"];
    assert!(canonical_body.is_object());

    // serde_json default Map is BTreeMap (sorted keys), compact UTF-8 -> RFC8785 JCS for string/int/null/object
    let expected_body_bytes = serde_json::to_vec(canonical_body).expect("serialize canonical_body");
    assert!(expected_body_bytes.len() <= 1024);

    let signing_key = SigningKey::from_bytes(&TEST_ONLY_SEED);
    let pub_bytes = signing_key.verifying_key().to_bytes();

    let mut message = Vec::with_capacity(JAGA2_DOMAIN_PREFIX.len() + expected_body_bytes.len());
    message.extend_from_slice(JAGA2_DOMAIN_PREFIX);
    message.extend_from_slice(&expected_body_bytes);
    let expected_sig_bytes = signing_key.sign(&message).to_bytes();

    let expected_pub_b64 = URL_SAFE_NO_PAD.encode(pub_bytes);
    let expected_body_b64 = URL_SAFE_NO_PAD.encode(&expected_body_bytes);
    let expected_sig_b64 = URL_SAFE_NO_PAD.encode(expected_sig_bytes);
    let expected_sha256: String = canonical_hash_sha256(&expected_body_bytes)
        .iter()
        .map(|b| format!("{b:02x}"))
        .collect();
    let expected_qr = format!("JAGA2:{expected_body_b64}.{expected_sig_b64}");

    assert_eq!(doc["protocol"].as_str(), Some("JAGA2"));
    assert_eq!(
        doc["public_key_b64"].as_str(),
        Some(expected_pub_b64.as_str())
    );
    assert_eq!(doc["body_b64"].as_str(), Some(expected_body_b64.as_str()));
    assert_eq!(
        doc["signature_b64"].as_str(),
        Some(expected_sig_b64.as_str())
    );
    assert_eq!(
        doc["body_sha256_hex"].as_str(),
        Some(expected_sha256.as_str())
    );
    assert_eq!(doc["qr_string"].as_str(), Some(expected_qr.as_str()));

    // Decode & verify the exact QR string from the golden file
    let qr = doc["qr_string"].as_str().unwrap();
    let (decoded_body, decoded_sig) = decode_jaga2_qr(qr).expect("valid QR");
    assert_eq!(decoded_body, expected_body_bytes);
    assert_eq!(decoded_sig, expected_sig_bytes);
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

    // Empty body must be rejected (matches qr.schema.json {1,1366})
    let empty_body_qr = format!("JAGA2:.{expected_sig_b64}");
    assert!(matches!(
        decode_jaga2_qr(&empty_body_qr),
        Err(EnvelopeError::EmptyBody)
    ));
}
