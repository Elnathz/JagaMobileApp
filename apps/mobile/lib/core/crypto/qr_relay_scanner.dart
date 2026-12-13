import '../crypto/jaga2_codec.dart';
import '../crypto/jcs_canonicalizer.dart';
import '../errors/app_failure.dart';
import '../models/models.dart';
import '../repository/http_outbox.dart';

enum QrRelayBatchItemStatus { imported, duplicate, rejected }

class QrRelayBatchItem {
  const QrRelayBatchItem({
    required this.index,
    required this.status,
    this.eventId,
    this.reasonCode,
  });

  final int index;
  final QrRelayBatchItemStatus status;
  final String? eventId;
  final String? reasonCode;
}

class QrRelayBatchReport {
  const QrRelayBatchReport({
    required this.items,
    required this.importedCount,
    required this.duplicateCount,
    required this.rejectedCount,
  });

  final List<QrRelayBatchItem> items;
  final int importedCount;
  final int duplicateCount;
  final int rejectedCount;
}

/// Validates and deduplicates rapid camera scans or batched single-event
/// `JAGA2:` QR strings while strictly keeping `contracts/qr.schema.json`
/// single-event compatibility (`maxLength: 1600`, no PII keys, Ed25519
/// signature verification before Drift relay persistence) (WBS 3.05 / 4.07).
class QrRelayBatchScanner {
  QrRelayBatchScanner._();

  /// `contracts/qr.schema.json` pattern.
  static final RegExp contractQrPattern = RegExp(
    r'^JAGA2:[A-Za-z0-9_-]{1,1366}\.[A-Za-z0-9_-]{86}$',
  );

  static const Set<String> _forbiddenPiiKeys = <String>{
    'display_name',
    'full_name',
    'name',
    'phone',
    'phone_number',
    'nik',
    'address',
    'email',
    'password',
  };

  /// Verifies strict contract compliance and absence of forbidden PII keys
  /// inside the signed JAGA2 payload without mutating storage.
  static void validateContractAndNoPii(String rawEnvelope) {
    if (rawEnvelope.length > Jaga2Codec.maxQrChars ||
        !contractQrPattern.hasMatch(rawEnvelope)) {
      throw AppFailure.validation(
        code: 'QR_CONTRACT_INVALID',
        userMessage: 'Format QR tidak sesuai kontrak JAGA2.',
      );
    }
    final decoded = Jaga2Codec.decodeQr(rawEnvelope);
    final body = JcsCanonicalizer.decodeStrictCanonicalObject(
      decoded.canonicalBodyBytes,
    );
    if (_containsForbiddenPiiKey(body)) {
      throw AppFailure.validation(
        code: 'QR_CONTAINS_FORBIDDEN_PII',
        userMessage: 'Payload QR mengandung data pribadi terlarang.',
      );
    }
  }

  static bool _containsForbiddenPiiKey(Object? node) {
    if (node is Map) {
      for (final entry in node.entries) {
        final key = entry.key.toString().toLowerCase();
        if (_forbiddenPiiKeys.contains(key)) return true;
        if (_containsForbiddenPiiKey(entry.value)) return true;
      }
    } else if (node is List) {
      for (final item in node) {
        if (_containsForbiddenPiiKey(item)) return true;
      }
    }
    return false;
  }

  /// Processes a rapid sequence of `JAGA2:` envelopes sequentially,
  /// deduplicating repeated frames in-memory and persisting each valid,
  /// trusted event atomically into [HttpOutbox]. Invalid/tampered items are
  /// isolated as `rejected` without aborting neighboring valid scans.
  static Future<QrRelayBatchReport> processSequence({
    required HttpOutbox outbox,
    required SessionState session,
    required List<String> rawEnvelopes,
    required void Function() assertCurrent,
  }) async {
    final seenEventIds = <String>{};
    final items = <QrRelayBatchItem>[];
    var imported = 0;
    var duplicate = 0;
    var rejected = 0;

    for (var i = 0; i < rawEnvelopes.length; i++) {
      final raw = rawEnvelopes[i].trim();
      try {
        validateContractAndNoPii(raw);
        final preview = await outbox.inspectQr(session, raw);
        if (!preview.signatureVerifiedLocally) {
          rejected++;
          items.add(
            QrRelayBatchItem(
              index: i,
              status: QrRelayBatchItemStatus.rejected,
              eventId: preview.eventId,
              reasonCode: 'QR_UNTRUSTED_OR_INVALID',
            ),
          );
          continue;
        }
        if (preview.isDuplicateLocally || !seenEventIds.add(preview.eventId)) {
          duplicate++;
          items.add(
            QrRelayBatchItem(
              index: i,
              status: QrRelayBatchItemStatus.duplicate,
              eventId: preview.eventId,
            ),
          );
          continue;
        }
        final receipt = await outbox.importQr(
          session,
          preview,
          assertCurrent: assertCurrent,
        );
        if (receipt.wasDuplicate) {
          duplicate++;
          items.add(
            QrRelayBatchItem(
              index: i,
              status: QrRelayBatchItemStatus.duplicate,
              eventId: receipt.eventId,
            ),
          );
        } else {
          imported++;
          items.add(
            QrRelayBatchItem(
              index: i,
              status: QrRelayBatchItemStatus.imported,
              eventId: receipt.eventId,
            ),
          );
        }
      } on AppFailure catch (failure) {
        rejected++;
        items.add(
          QrRelayBatchItem(
            index: i,
            status: QrRelayBatchItemStatus.rejected,
            reasonCode: failure.code,
          ),
        );
      }
    }

    return QrRelayBatchReport(
      items: List<QrRelayBatchItem>.unmodifiable(items),
      importedCount: imported,
      duplicateCount: duplicate,
      rejectedCount: rejected,
    );
  }
}
