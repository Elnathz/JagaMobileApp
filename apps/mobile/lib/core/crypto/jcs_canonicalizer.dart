import 'dart:convert';

import '../errors/app_failure.dart';

/// Deterministic RFC 8785 (JCS) canonical JSON serializer and strict validator
/// for JAGA2 signed event envelopes.
class JcsCanonicalizer {
  const JcsCanonicalizer._();

  /// Encodes a JSON-compatible value into compact UTF-8 canonical JSON bytes
  /// with lexicographically sorted object keys.
  static List<int> canonicalizeToBytes(Object? value) {
    final buffer = StringBuffer();
    _writeValue(value, buffer);
    return utf8.encode(buffer.toString());
  }

  static String canonicalizeToString(Object? value) {
    final buffer = StringBuffer();
    _writeValue(value, buffer);
    return buffer.toString();
  }

  /// Validates that [rawJsonBytes] is valid UTF-8, has NO duplicate object keys,
  /// parses to a JSON object, and is already in exact canonical JCS byte form.
  static Map<String, dynamic> decodeStrictCanonicalObject(
    List<int> rawJsonBytes,
  ) {
    late final String text;
    try {
      text = utf8.decode(rawJsonBytes, allowMalformed: false);
    } on FormatException {
      throw AppFailure.malformedPayload();
    }

    if (_hasDuplicateObjectKeys(text)) {
      throw AppFailure.validation(
        code: 'DUPLICATE_JSON_KEY',
        userMessage: 'Payload event memiliki kunci JSON duplikat.',
      );
    }

    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw AppFailure.malformedPayload();
    }

    if (decoded is! Map<String, dynamic>) {
      throw AppFailure.malformedPayload();
    }

    final reCanonical = canonicalizeToBytes(decoded);
    if (reCanonical.length != rawJsonBytes.length) {
      throw AppFailure.validation(
        code: 'NON_CANONICAL_JSON',
        userMessage: 'Payload event tidak dalam format canonical JCS.',
      );
    }
    for (var i = 0; i < reCanonical.length; i++) {
      if (reCanonical[i] != rawJsonBytes[i]) {
        throw AppFailure.validation(
          code: 'NON_CANONICAL_JSON',
          userMessage: 'Payload event tidak dalam format canonical JCS.',
        );
      }
    }
    return decoded;
  }

  static void _writeValue(Object? value, StringBuffer out) {
    if (value == null || value is bool) {
      out.write(jsonEncode(value));
      return;
    }
    if (value is int) {
      out.write(value.toString());
      return;
    }
    if (value is double) {
      if (!value.isFinite) {
        throw AppFailure.validation(
          code: 'NON_FINITE_NUMBER',
          userMessage: 'Nilai angka tidak valid untuk canonical JSON.',
        );
      }
      if (value == 0) {
        out.write('0');
        return;
      }
      if (value == value.truncateToDouble() && value.abs() < 1e21) {
        out.write(value.toStringAsFixed(0));
        return;
      }
      out.write(value.toString());
      return;
    }
    if (value is String) {
      out.write(jsonEncode(value));
      return;
    }
    if (value is List) {
      out.write('[');
      for (var i = 0; i < value.length; i++) {
        if (i > 0) out.write(',');
        _writeValue(value[i], out);
      }
      out.write(']');
      return;
    }
    if (value is Map) {
      final keys = value.keys.map((k) {
        if (k is! String) {
          throw AppFailure.malformedPayload();
        }
        return k;
      }).toList()..sort();

      out.write('{');
      for (var i = 0; i < keys.length; i++) {
        if (i > 0) out.write(',');
        final k = keys[i];
        out.write(jsonEncode(k));
        out.write(':');
        _writeValue(value[k], out);
      }
      out.write('}');
      return;
    }
    throw AppFailure.malformedPayload();
  }

  /// Lightweight recursive-descent scanner that detects duplicate keys in any
  /// JSON object before Dart's `jsonDecode` silently overwrites them.
  static bool _hasDuplicateObjectKeys(String input) {
    final scanner = _JsonDuplicateKeyScanner(input);
    return scanner.hasDuplicates();
  }
}

class _JsonDuplicateKeyScanner {
  _JsonDuplicateKeyScanner(this.source);

  final String source;
  int _pos = 0;

  bool hasDuplicates() {
    _skipWs();
    if (_pos >= source.length) return false;
    return _scanValue();
  }

  void _skipWs() {
    while (_pos < source.length) {
      final c = source.codeUnitAt(_pos);
      if (c == 0x20 || c == 0x09 || c == 0x0A || c == 0x0D) {
        _pos++;
      } else {
        break;
      }
    }
  }

  bool _scanValue() {
    _skipWs();
    if (_pos >= source.length) return false;
    final ch = source[_pos];
    if (ch == '{') return _scanObject();
    if (ch == '[') return _scanArray();
    if (ch == '"') {
      _readString();
      return false;
    }
    while (_pos < source.length) {
      final c = source[_pos];
      if (c == ',' || c == '}' || c == ']' || c.trim().isEmpty) break;
      _pos++;
    }
    return false;
  }

  bool _scanObject() {
    _pos++; // '{'
    final seenKeys = <String>{};
    _skipWs();
    if (_pos < source.length && source[_pos] == '}') {
      _pos++;
      return false;
    }
    while (_pos < source.length) {
      _skipWs();
      if (_pos >= source.length || source[_pos] != '"') break;
      final key = _readString();
      if (!seenKeys.add(key)) return true;
      _skipWs();
      if (_pos < source.length && source[_pos] == ':') _pos++;
      if (_scanValue()) return true;
      _skipWs();
      if (_pos < source.length && source[_pos] == ',') {
        _pos++;
        continue;
      }
      if (_pos < source.length && source[_pos] == '}') {
        _pos++;
        break;
      }
      break;
    }
    return false;
  }

  bool _scanArray() {
    _pos++; // '['
    _skipWs();
    if (_pos < source.length && source[_pos] == ']') {
      _pos++;
      return false;
    }
    while (_pos < source.length) {
      if (_scanValue()) return true;
      _skipWs();
      if (_pos < source.length && source[_pos] == ',') {
        _pos++;
        continue;
      }
      if (_pos < source.length && source[_pos] == ']') {
        _pos++;
        break;
      }
      break;
    }
    return false;
  }

  String _readString() {
    final start = _pos;
    _pos++; // opening '"'
    while (_pos < source.length) {
      final ch = source[_pos];
      if (ch == '\\') {
        _pos += 2;
        continue;
      }
      if (ch == '"') {
        _pos++;
        final literal = source.substring(start, _pos);
        final decoded = jsonDecode(literal);
        return decoded is String ? decoded : literal;
      }
      _pos++;
    }
    return source.substring(start);
  }
}
