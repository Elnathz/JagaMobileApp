use std::collections::HashSet;
use std::fmt;

use base64::{engine::general_purpose::URL_SAFE_NO_PAD, Engine as _};
use ed25519_dalek::{Signature, Verifier, VerifyingKey};
use serde::de::{self, Deserialize, Deserializer, MapAccess, SeqAccess, Visitor};
use serde_json::{Map, Number, Value};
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
    #[error("canonical body must be valid UTF-8 JSON object")]
    MalformedJson,
    #[error("canonical body contains duplicate JSON key")]
    DuplicateJsonKey,
    #[error("canonical body does not match RFC 8785 JCS bytes")]
    NonCanonicalJson,
}

struct StrictJsonValue(Value);

impl<'de> Deserialize<'de> for StrictJsonValue {
    fn deserialize<D>(deserializer: D) -> Result<Self, D::Error>
    where
        D: Deserializer<'de>,
    {
        struct StrictVisitor;

        impl<'de> Visitor<'de> for StrictVisitor {
            type Value = StrictJsonValue;

            fn expecting(&self, f: &mut fmt::Formatter<'_>) -> fmt::Result {
                f.write_str("a strict JSON value without duplicate object keys")
            }

            fn visit_bool<E>(self, v: bool) -> Result<Self::Value, E> {
                Ok(StrictJsonValue(Value::Bool(v)))
            }

            fn visit_i64<E>(self, v: i64) -> Result<Self::Value, E> {
                Ok(StrictJsonValue(Value::Number(v.into())))
            }

            fn visit_u64<E>(self, v: u64) -> Result<Self::Value, E> {
                Ok(StrictJsonValue(Value::Number(v.into())))
            }

            fn visit_f64<E: de::Error>(self, v: f64) -> Result<Self::Value, E> {
                if !v.is_finite() {
                    return Err(E::custom("non-finite float is not valid in canonical JSON"));
                }
                let num = Number::from_f64(v)
                    .ok_or_else(|| E::custom("non-finite float in canonical JSON"))?;
                Ok(StrictJsonValue(Value::Number(num)))
            }

            fn visit_str<E: de::Error>(self, v: &str) -> Result<Self::Value, E> {
                Ok(StrictJsonValue(Value::String(v.to_owned())))
            }

            fn visit_string<E>(self, v: String) -> Result<Self::Value, E> {
                Ok(StrictJsonValue(Value::String(v)))
            }

            fn visit_unit<E>(self) -> Result<Self::Value, E> {
                Ok(StrictJsonValue(Value::Null))
            }

            fn visit_none<E>(self) -> Result<Self::Value, E> {
                Ok(StrictJsonValue(Value::Null))
            }

            fn visit_seq<A: SeqAccess<'de>>(self, mut seq: A) -> Result<Self::Value, A::Error> {
                let mut vec = Vec::new();
                while let Some(elem) = seq.next_element::<StrictJsonValue>()? {
                    vec.push(elem.0);
                }
                Ok(StrictJsonValue(Value::Array(vec)))
            }

            fn visit_map<A: MapAccess<'de>>(self, mut map: A) -> Result<Self::Value, A::Error> {
                let mut seen = HashSet::new();
                let mut out = Map::new();
                while let Some(key) = map.next_key::<String>()? {
                    if !seen.insert(key.clone()) {
                        return Err(de::Error::custom(format!("DUPLICATE_JSON_KEY:{key}")));
                    }
                    let val = map.next_value::<StrictJsonValue>()?;
                    out.insert(key, val.0);
                }
                Ok(StrictJsonValue(Value::Object(out)))
            }
        }

        deserializer.deserialize_any(StrictVisitor)
    }
}

fn write_jcs_value(value: &Value, out: &mut String) -> Result<(), EnvelopeError> {
    match value {
        Value::Null => out.push_str("null"),
        Value::Bool(b) => out.push_str(if *b { "true" } else { "false" }),
        Value::Number(n) => {
            if let Some(i) = n.as_i64() {
                out.push_str(&i.to_string());
            } else if let Some(u) = n.as_u64() {
                out.push_str(&u.to_string());
            } else if let Some(f) = n.as_f64() {
                if !f.is_finite() {
                    return Err(EnvelopeError::NonCanonicalJson);
                }
                if f == 0.0 {
                    out.push('0');
                } else if f.fract() == 0.0 && f.abs() < 1e21 {
                    let s = format!("{f:.0}");
                    out.push_str(&s);
                } else {
                    let s =
                        serde_json::to_string(n).map_err(|_| EnvelopeError::NonCanonicalJson)?;
                    out.push_str(&s);
                }
            } else {
                return Err(EnvelopeError::NonCanonicalJson);
            }
        }
        Value::String(s) => {
            let enc = serde_json::to_string(s).map_err(|_| EnvelopeError::NonCanonicalJson)?;
            out.push_str(&enc);
        }
        Value::Array(items) => {
            out.push('[');
            for (idx, item) in items.iter().enumerate() {
                if idx > 0 {
                    out.push(',');
                }
                write_jcs_value(item, out)?;
            }
            out.push(']');
        }
        Value::Object(map) => {
            // serde_json::Map uses BTreeMap; sort explicitly by UTF-16 code units per RFC 8785.
            let mut keys: Vec<&String> = map.keys().collect();
            keys.sort_by(|a, b| a.encode_utf16().cmp(b.encode_utf16()));
            out.push('{');
            for (idx, key) in keys.iter().enumerate() {
                if idx > 0 {
                    out.push(',');
                }
                let enc_key =
                    serde_json::to_string(key).map_err(|_| EnvelopeError::NonCanonicalJson)?;
                out.push_str(&enc_key);
                out.push(':');
                write_jcs_value(&map[*key], out)?;
            }
            out.push('}');
        }
    }
    Ok(())
}

/// Validates that `raw_bytes` is UTF-8, parses as a JSON object without duplicate
/// keys at any nesting level, and matches RFC 8785 JCS canonical bytes byte-for-byte.
pub fn parse_strict_canonical_jcs_object(raw_bytes: &[u8]) -> Result<Value, EnvelopeError> {
    let text = std::str::from_utf8(raw_bytes).map_err(|_| EnvelopeError::MalformedJson)?;
    let mut de = serde_json::Deserializer::from_str(text);
    let strict = StrictJsonValue::deserialize(&mut de).map_err(|err| {
        if err.to_string().contains("DUPLICATE_JSON_KEY:") {
            EnvelopeError::DuplicateJsonKey
        } else {
            EnvelopeError::MalformedJson
        }
    })?;
    de.end().map_err(|_| EnvelopeError::MalformedJson)?;

    if !strict.0.is_object() {
        return Err(EnvelopeError::MalformedJson);
    }

    let mut canonical = String::with_capacity(raw_bytes.len());
    write_jcs_value(&strict.0, &mut canonical)?;
    if canonical.as_bytes() != raw_bytes {
        return Err(EnvelopeError::NonCanonicalJson);
    }

    Ok(strict.0)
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

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn strict_jcs_accepts_golden_and_rejects_duplicates_or_whitespace() {
        let canonical = br#"{"a":1,"nested":{"x":2,"y":null}}"#;
        assert!(parse_strict_canonical_jcs_object(canonical).is_ok());

        let with_ws = br#"{"a": 1, "nested": {"x": 2, "y": null}}"#;
        assert!(matches!(
            parse_strict_canonical_jcs_object(with_ws),
            Err(EnvelopeError::NonCanonicalJson)
        ));

        let unsorted = br#"{"nested":{"x":2,"y":null},"a":1}"#;
        assert!(matches!(
            parse_strict_canonical_jcs_object(unsorted),
            Err(EnvelopeError::NonCanonicalJson)
        ));

        let nested_dup = br#"{"a":1,"nested":{"x":2,"x":3}}"#;
        assert!(matches!(
            parse_strict_canonical_jcs_object(nested_dup),
            Err(EnvelopeError::DuplicateJsonKey)
        ));

        let escaped_dup = br#"{"a":1,"nested":{"x":2,"\u0078":3}}"#;
        assert!(matches!(
            parse_strict_canonical_jcs_object(escaped_dup),
            Err(EnvelopeError::DuplicateJsonKey)
        ));
    }
}
