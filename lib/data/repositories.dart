import 'dart:async';
import 'dart:typed_data';

import '../domain/models.dart';
import 'ocr_models.dart';

abstract interface class AuthRepository {
  String? get currentUserId;
  String? get currentUserDisplayName;
  bool get isSignedIn;
  Stream<bool> get authStateChanges;
  Future<void> signInWithLine({String? returnPath});
  Future<void> signOut();
}

abstract interface class FinanceRepository {
  Future<FinanceSnapshot> load();
  Future<SaveResult> save(AppData data);
  Future<SaveResult> clear();
  Future<FinanceSnapshot> resolveInitialMigration(
    InitialMigrationAction action,
  );
}

class MarketInstrument {
  const MarketInstrument({
    required this.market,
    required this.symbol,
    required this.name,
    required this.type,
    required this.currency,
    required this.closePriceMinor,
    required this.quoteDate,
  });

  final String market;
  final String symbol;
  final String name;
  final String type;
  final CurrencyCode currency;
  final int closePriceMinor;
  final DateTime? quoteDate;

  factory MarketInstrument.fromJson(Json json) => MarketInstrument(
    market: json['market'] as String? ?? 'TWSE',
    symbol: json['symbol'] as String,
    name: json['name'] as String,
    type: json['type'] as String,
    currency: json['currency'] as String? ?? 'TWD',
    closePriceMinor: (json['closePriceMinor'] as num?)?.toInt() ?? 0,
    quoteDate: json['quoteDate'] == null
        ? null
        : DateTime.parse(json['quoteDate'] as String),
  );

  Json toJson() => {
    'market': market,
    'symbol': symbol,
    'name': name,
    'type': type,
    'currency': currency,
    'closePriceMinor': closePriceMinor,
    'quoteDate': quoteDate?.toIso8601String(),
  };
}

abstract interface class MarketDataRepository {
  Future<List<MarketInstrument>> loadCatalog({bool forceRefresh = false});
  Future<List<MarketInstrument>> search(String query);
  Future<List<MarketInstrument>> quotes(Iterable<String> symbols);
}

class PublicCollectionDetails {
  const PublicCollectionDetails({
    required this.orderName,
    required this.orderDate,
    required this.orderNote,
    required this.participantName,
    required this.itemName,
    required this.itemAmountMinor,
    required this.sharedFeeMinor,
    required this.discountMinor,
    required this.dueMinor,
    required this.status,
    required this.collectionMethod,
    required this.bankQrData,
    required this.bankAccountInfo,
  });

  final String orderName;
  final DateTime orderDate;
  final String orderNote;
  final String participantName;
  final String itemName;
  final int itemAmountMinor;
  final int sharedFeeMinor;
  final int discountMinor;
  final int dueMinor;
  final CollectionStatus status;
  final String collectionMethod;
  final String bankQrData;
  final String bankAccountInfo;

  factory PublicCollectionDetails.fromJson(Json json) =>
      PublicCollectionDetails(
        orderName: json['orderName'] as String,
        orderDate: DateTime.parse(json['orderDate'] as String),
        orderNote: json['orderNote'] as String? ?? '',
        participantName: json['participantName'] as String,
        itemName: json['itemName'] as String,
        itemAmountMinor: (json['itemAmountMinor'] as num).toInt(),
        sharedFeeMinor: (json['sharedFeeMinor'] as num).toInt(),
        discountMinor: (json['discountMinor'] as num).toInt(),
        dueMinor: (json['dueMinor'] as num).toInt(),
        status: CollectionStatus.values.byName(
          json['collectionStatus'] as String,
        ),
        collectionMethod: json['collectionMethod'] as String,
        bankQrData: json['bankQrData'] as String? ?? '',
        bankAccountInfo: json['bankAccountInfo'] as String? ?? '',
      );
}

abstract interface class PublicCollectionRepository {
  Future<PublicCollectionDetails?> load(String token);
  Future<void> markPending(String token);
}

class CaptureSetupStatus {
  const CaptureSetupStatus({
    required this.hasToken,
    required this.lineLinked,
    required this.pendingCount,
    this.tokenCreatedAt,
    this.tokenLastUsedAt,
    this.lastCapturedAt,
  });

  final bool hasToken;
  final bool lineLinked;
  final int pendingCount;
  final DateTime? tokenCreatedAt;
  final DateTime? tokenLastUsedAt;
  final DateTime? lastCapturedAt;

  factory CaptureSetupStatus.fromJson(Json json) => CaptureSetupStatus(
    hasToken: json['hasToken'] == true,
    lineLinked: json['lineLinked'] == true,
    pendingCount: (json['pendingCount'] as num? ?? 0).toInt(),
    tokenCreatedAt: _optionalDate(json['tokenCreatedAt']),
    tokenLastUsedAt: _optionalDate(json['tokenLastUsedAt']),
    lastCapturedAt: _optionalDate(json['lastCapturedAt']),
  );

  static DateTime? _optionalDate(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;
}

/// Endpoints the 自動記帳 shortcuts and Apps Script post to. All of them
/// share the one capture token.
class CaptureEndpoints {
  const CaptureEndpoints(this.functionsBaseUrl);

  final String functionsBaseUrl;

  String get applePay => '$functionsBaseUrl/apple-pay-ingest';
  String get screenshot => '$functionsBaseUrl/line-pay-screenshot-ingest';
  String get cardEmail => '$functionsBaseUrl/card-email-ingest';
}

abstract interface class CaptureSetupRepository {
  CaptureEndpoints get endpoints;
  Future<CaptureSetupStatus> loadStatus();

  /// Issues a new token (the old one stops working) and returns it. The
  /// server keeps only its hash, so this is the only time it is readable.
  Future<String> issueToken();
}

enum InitialMigrationAction { uploadLocal, merge, useCloud, replaceCloud }

class FinanceSnapshot {
  const FinanceSnapshot({
    required this.data,
    this.revision = 0,
    this.updatedAt,
    this.cloudExists = false,
    this.isOffline = false,
    this.localCandidate,
  });

  final AppData data;
  final int revision;
  final DateTime? updatedAt;
  final bool cloudExists;
  final bool isOffline;
  final AppData? localCandidate;

  bool get needsInitialMigration => localCandidate != null && !isOffline;
}

class SaveResult {
  const SaveResult({required this.revision, required this.updatedAt});

  final int revision;
  final DateTime updatedAt;
}

class FinanceConflictException implements Exception {
  const FinanceConflictException(this.serverRevision);
  final int serverRevision;

  @override
  String toString() => '雲端資料已在其他裝置更新，請重新載入';
}

class FinanceConnectionException implements Exception {
  const FinanceConnectionException([this.cause]);
  final Object? cause;

  @override
  String toString() => '目前無法連線到雲端，請稍後再試';
}

abstract interface class LocalPersistence {
  Future<String?> read();
  Future<void> write(String value);
  Future<void> clear();
}

abstract interface class CsvExportService {
  Future<void> export(String fileName, List<List<Object?>> rows);
}

class ImportImage {
  const ImportImage({
    required this.name,
    required this.mimeType,
    required this.bytes,
  });

  final String name;
  final String mimeType;
  final Uint8List bytes;
}

class ImportedParticipant {
  const ImportedParticipant({
    required this.name,
    required this.isSelf,
    required this.itemName,
    required this.itemAmountMinor,
    this.nameConfidence = 1,
    this.itemConfidence = 1,
    this.amountConfidence = 1,
  });

  final String name;
  final bool isSelf;
  final String itemName;
  final int itemAmountMinor;
  final double nameConfidence;
  final double itemConfidence;
  final double amountConfidence;

  factory ImportedParticipant.fromJson(Json json) => ImportedParticipant(
    name: json['name'] as String,
    isSelf: json['isSelf'] as bool,
    itemName: (json['items'] as List)
        .map((item) {
          final value = item as Json;
          final quantity = value['quantity'] as int? ?? 1;
          return quantity == 1
              ? value['name'] as String
              : '${value['name']} ×$quantity';
        })
        .join('、'),
    itemAmountMinor: json['itemAmountMinor'] as int,
    nameConfidence: (json['nameConfidence'] as num?)?.toDouble() ?? 1,
    itemConfidence: (json['itemConfidence'] as num?)?.toDouble() ?? 1,
    amountConfidence: (json['amountConfidence'] as num?)?.toDouble() ?? 1,
  );
}

class ImportedOrder {
  const ImportedOrder({
    required this.name,
    required this.platform,
    required this.date,
    required this.totalMinor,
    required this.deliveryFeeMinor,
    required this.serviceFeeMinor,
    required this.discountMinor,
    required this.paymentLastFour,
    required this.participants,
    required this.warnings,
    required this.reconciliationDifferenceMinor,
    this.fieldConfidence = const {},
  });

  final String name;
  final String platform;
  final DateTime date;
  final int totalMinor;
  final int deliveryFeeMinor;
  final int serviceFeeMinor;
  final int discountMinor;
  final String? paymentLastFour;
  final List<ImportedParticipant> participants;
  final List<String> warnings;
  final int reconciliationDifferenceMinor;
  final Map<String, double> fieldConfidence;

  bool isLowConfidence(String field) => (fieldConfidence[field] ?? 1) < 0.75;

  factory ImportedOrder.fromJson(Json json) => ImportedOrder(
    name: json['name'] as String,
    platform: json['platform'] as String,
    date: DateTime.parse(json['date'] as String),
    totalMinor: json['totalMinor'] as int,
    deliveryFeeMinor: json['deliveryFeeMinor'] as int,
    serviceFeeMinor: json['serviceFeeMinor'] as int,
    discountMinor: json['discountMinor'] as int,
    paymentLastFour: json['paymentLastFour'] as String?,
    participants: (json['participants'] as List)
        .map((item) => ImportedParticipant.fromJson(item as Json))
        .toList(),
    warnings: List<String>.from(json['warnings'] as List? ?? const []),
    reconciliationDifferenceMinor:
        json['reconciliationDifferenceMinor'] as int? ?? 0,
    fieldConfidence: {
      for (final entry in (json['fieldConfidence'] as Map? ?? const {}).entries)
        entry.key.toString(): (entry.value as num).toDouble(),
    },
  );
}

abstract interface class OrderImportRepository {
  Future<ImportedOrder> importUberEats(
    List<ImportImage> images, {
    OcrProgressCallback? onProgress,
  });
}

/// One row of a parsed credit-card e-statement: a statement line KGZ has no
/// matching charge for, or a KGZ charge the statement doesn't list.
class CardStatementLine {
  const CardStatementLine({
    required this.description,
    required this.amountMinor,
    required this.kind,
    this.date,
  });

  final DateTime? date;
  final String description;
  final int amountMinor;

  /// charge, refund, payment, fee or installment (KGZ charges: charge).
  final String kind;

  factory CardStatementLine.fromJson(Json json) => CardStatementLine(
    date: json['date'] is String ? DateTime.tryParse(json['date'] as String) : null,
    description:
        json['description'] as String? ?? json['label'] as String? ?? '',
    amountMinor: (json['amountMinor'] as num? ?? 0).toInt(),
    kind: json['kind'] as String? ?? 'charge',
  );
}

/// A credit-card e-statement the server read from Gmail
/// (card-statement-ingest), shown on the bill it belongs to.
class CardStatementImport {
  const CardStatementImport({
    required this.id,
    required this.status,
    required this.bank,
    required this.totalDueMinor,
    required this.newChargesMinor,
    required this.carryoverMinor,
    required this.balanced,
    required this.matchedCount,
    required this.missingInLedger,
    required this.missingOnStatement,
    this.lines = const [],
    this.cardId,
    this.billId,
    this.billMonth,
    this.cardLastFour,
    this.closingDate,
    this.dueDate,
    this.filledCount,
  });

  final String id;

  /// parsed (waiting), applied (reconciled) or dismissed.
  final String status;
  final String bank;
  final String? cardId;
  final String? billId;
  final String? billMonth;
  final String? cardLastFour;
  final DateTime? closingDate;
  final DateTime? dueDate;
  final int totalDueMinor;

  /// This cycle's new charges (total due minus an unpaid carry-over).
  final int newChargesMinor;
  final int carryoverMinor;

  /// Previous balance plus every statement line equals the total due.
  final bool balanced;
  final int matchedCount;
  final List<CardStatementLine> missingInLedger;
  final List<CardStatementLine> missingOnStatement;

  /// Every line on the statement (payments included).
  final List<CardStatementLine> lines;
  final int? filledCount;

  String get bankName => switch (bank) {
    'cathay' => '國泰世華',
    'taishin' => '台新',
    'tcb' => '合作金庫',
    _ => '銀行',
  };

  bool get isPending => status == 'parsed' && billId != null;

  /// Lines 補上漏記的 would book: positive missing lines, minus those a
  /// credit of the same amount cancels (same rule as planFill on the server).
  int get fillableCount {
    final positives = [
      for (final line in missingInLedger)
        if (line.kind != 'payment' && line.amountMinor > 0) line.amountMinor,
    ];
    for (final line in missingInLedger) {
      if (line.kind == 'payment' || line.amountMinor >= 0) continue;
      final index = positives.indexOf(-line.amountMinor);
      if (index >= 0) positives.removeAt(index);
    }
    return filledCount == null ? positives.length : 0;
  }

  factory CardStatementImport.fromJson(Json json) {
    List<CardStatementLine> lines(Object? value) => [
      if (value is List)
        for (final item in value)
          if (item is Map)
            CardStatementLine.fromJson(Map<String, dynamic>.from(item)),
    ];
    DateTime? date(Object? value) =>
        value is String ? DateTime.tryParse(value) : null;
    int minor(Object? value) => (value as num? ?? 0).toInt();
    return CardStatementImport(
      id: json['id'] as String,
      status: json['status'] as String? ?? 'parsed',
      bank: json['bank'] as String? ?? 'unknown',
      cardId: json['cardId'] as String?,
      billId: json['billId'] as String?,
      billMonth: json['billMonth'] as String?,
      cardLastFour: json['cardLastFour'] as String?,
      closingDate: date(json['closingDate']),
      dueDate: date(json['dueDate']),
      totalDueMinor: minor(json['totalDueMinor']),
      newChargesMinor: minor(json['newChargesMinor'] ?? json['totalDueMinor']),
      carryoverMinor: minor(json['carryoverMinor']),
      balanced: json['balanced'] == true,
      matchedCount: minor(json['matchedCount']),
      missingInLedger: lines(json['missingInLedger']),
      missingOnStatement: lines(json['missingOnStatement']),
      lines: lines(json['lines']),
      filledCount: (json['filledCount'] as num?)?.toInt(),
    );
  }
}

/// A charge on a KGZ bill, for ticking it off against the statement.
class StatementCharge {
  const StatementCharge({
    required this.id,
    required this.date,
    required this.amountMinor,
    required this.label,
  });

  /// 'expense:<id>' or 'order:<id>' (CardBill.chargeIds).
  final String id;
  final DateTime date;
  final int amountMinor;
  final String label;

  /// Booked from the bank's e-statement (補上漏記的), not typed in.
  bool get fromStatement => id.startsWith('expense:statement-');
}

class StatementReconciliation {
  const StatementReconciliation({
    required this.matched,
    required this.unmatchedLines,
  });

  /// Charge id → the statement line it was ticked off against.
  final Map<String, CardStatementLine> matched;

  /// Statement lines (payments excluded) no KGZ charge matched.
  final List<CardStatementLine> unmatchedLines;
}

/// Ticks KGZ charges off against statement lines: same amount, purchase
/// dates at most [maxDays] apart, closest date first, each used once; then a
/// refund line plus its purchase line against a charge of the difference.
/// Same rule as matchStatement in supabase/functions/_shared/card_statement.ts.
StatementReconciliation reconcileStatement(
  List<CardStatementLine> lines,
  List<StatementCharge> charges, {
  int maxDays = 4,
}) {
  int days(DateTime a, DateTime b) => DateTime(a.year, a.month, a.day)
      .difference(DateTime(b.year, b.month, b.day))
      .inDays
      .abs();
  final pool = [...charges];
  final matched = <String, CardStatementLine>{};
  final unmatched = <CardStatementLine>[];
  for (final line in lines) {
    if (line.kind == 'payment') continue;
    final date = line.date;
    StatementCharge? best;
    var bestDistance = maxDays + 1;
    if (date != null) {
      for (final charge in pool) {
        if (charge.amountMinor != line.amountMinor) continue;
        final distance = days(charge.date, date);
        if (distance <= maxDays && distance < bestDistance) {
          best = charge;
          bestDistance = distance;
        }
      }
    }
    if (best != null) {
      matched[best.id] = line;
      pool.remove(best);
    } else {
      unmatched.add(line);
    }
  }
  // A tax refund taken off its purchase in KGZ (刷卡明細截圖的退稅): the
  // statement lists the purchase and the refund apart, KGZ has one charge
  // of the difference. Pair them up, refund newest first, the closest
  // purchase dated up to 60 days before the refund. The charge is shown
  // against the purchase line.
  final refunds = unmatched
      .where((line) =>
          line.amountMinor < 0 && line.kind != 'payment' && line.date != null)
      .toList()
    ..sort((a, b) => b.date!.compareTo(a.date!));
  for (final refund in refunds) {
    CardStatementLine? purchase;
    StatementCharge? charge;
    var bestDistance = maxDays + 1;
    for (final candidate in unmatched) {
      final date = candidate.date;
      if (date == null || candidate.amountMinor <= -refund.amountMinor) continue;
      final gap = DateTime(refund.date!.year, refund.date!.month, refund.date!.day)
          .difference(DateTime(date.year, date.month, date.day))
          .inDays;
      if (gap < 0 || gap > 60) continue;
      for (final item in pool) {
        if (item.amountMinor != candidate.amountMinor + refund.amountMinor) continue;
        final distance = days(item.date, date);
        if (distance <= maxDays && distance < bestDistance) {
          purchase = candidate;
          charge = item;
          bestDistance = distance;
        }
      }
    }
    if (purchase == null || charge == null) continue;
    matched[charge.id] = purchase;
    pool.remove(charge);
    unmatched
      ..remove(purchase)
      ..remove(refund);
  }
  return StatementReconciliation(matched: matched, unmatchedLines: unmatched);
}

class CardStatementActionResult {
  const CardStatementActionResult({required this.ok, required this.message});

  final bool ok;
  final String message;
}

/// Parsed e-statements and their 補上漏記的／以帳單金額核對／先不要 actions.
abstract interface class CardStatementRepository {
  Future<List<CardStatementImport>> list();

  /// [action] is fill, apply or dismiss. The server writes to the ledger;
  /// reload the finance snapshot afterwards.
  Future<CardStatementActionResult> act(String importId, String action);
}
