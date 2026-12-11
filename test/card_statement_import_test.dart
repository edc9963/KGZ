import 'package:flutter_test/flutter_test.dart';
import 'package:quick_ledger/data/repositories.dart';

void main() {
  test('parses a card_statement_web_list item', () {
    final statement = CardStatementImport.fromJson({
      'id': '00000000-0000-4000-8000-000000000001',
      'status': 'parsed',
      'bank': 'cathay',
      'cardId': 'cube',
      'billId': 'cube-oct',
      'billMonth': '2026-10',
      'closingDate': '2026-11-08',
      'dueDate': '2026-11-23',
      'totalDueMinor': 2330400,
      'newChargesMinor': 2330400,
      'carryoverMinor': 0,
      'balanced': true,
      'matchedCount': 3,
      'missingInLedger': [
        {'date': '2026-10-12', 'description': '國壽續期', 'amountMinor': 170800, 'kind': 'charge'},
        {'date': '2026-10-31', 'description': '年費', 'amountMinor': 180000, 'kind': 'fee'},
        {'date': '2026-10-31', 'description': '年費優惠', 'amountMinor': -180000, 'kind': 'refund'},
        {'date': '2026-10-07', 'description': '優食', 'amountMinor': -199000, 'kind': 'refund'},
      ],
      'missingOnStatement': [
        {'id': 'expense:n', 'date': '2026-10-20', 'amountMinor': 39000, 'label': 'Netflix'},
      ],
      'filledCount': null,
    });
    expect(statement.bankName, '國泰世華');
    expect(statement.isPending, isTrue);
    expect(statement.dueDate, DateTime(2026, 11, 23));
    expect(statement.missingOnStatement.single.description, 'Netflix');
    // 年費 and its waiver cancel; the unmatched refund is not filled.
    expect(statement.fillableCount, 1);
  });

  test('nothing to fill once filled, applied is not pending', () {
    final statement = CardStatementImport.fromJson({
      'id': 'x',
      'status': 'applied',
      'bank': 'tcb',
      'billId': 'b',
      'totalDueMinor': 0,
      'balanced': true,
      'missingInLedger': [
        {'amountMinor': 100, 'kind': 'charge', 'description': 'x'},
      ],
      'filledCount': 1,
    });
    expect(statement.isPending, isFalse);
    expect(statement.fillableCount, 0);
    expect(statement.bankName, '合作金庫');
  });

  test('ticks off charges against statement lines', () {
    CardStatementLine line(String date, int amount, String text, [String kind = 'charge']) =>
        CardStatementLine(date: DateTime.parse(date), description: text, amountMinor: amount, kind: kind);
    final lines = [
      line('2026-10-22', -676200, '自動扣繳', 'payment'),
      line('2026-10-06', 50000, '悠遊卡加值'),
      line('2026-10-09', 50000, '悠遊卡加值'),
      line('2026-10-10', 15500, '高鐵'),
    ];
    final result = reconcileStatement(lines, [
      StatementCharge(id: 'expense:a', date: DateTime(2026, 10, 5, 20), amountMinor: 50000, label: '捷運'),
      StatementCharge(id: 'expense:statement-x-0', date: DateTime(2026, 10, 9, 12), amountMinor: 50000, label: '補登'),
      StatementCharge(id: 'expense:n', date: DateTime(2026, 10, 20), amountMinor: 39000, label: 'Netflix'),
    ]);
    expect(result.matched.keys, ['expense:a', 'expense:statement-x-0']);
    expect(result.matched['expense:a']!.date, DateTime(2026, 10, 6));
    expect(result.unmatchedLines.map((l) => l.description), ['高鐵']);
    expect(
      StatementCharge(id: 'expense:statement-x-0', date: DateTime(2026), amountMinor: 1, label: '').fromStatement,
      isTrue,
    );
    expect(
      StatementCharge(id: 'expense:a', date: DateTime(2026), amountMinor: 1, label: '').fromStatement,
      isFalse,
    );
  });

  test('a refund taken off its purchase matches the reduced charge', () {
    CardStatementLine line(int day, int amount, String text) => CardStatementLine(
          date: DateTime(2026, 11, day),
          description: text,
          amountMinor: amount,
          kind: amount < 0 ? 'refund' : 'charge',
        );
    final result = reconcileStatement([
      line(13, 596500, 'ANIMATE LACHICFUKUOKATENJ'),
      line(14, 10500, '優步－古莫檸早午餐'),
      line(15, -31200, 'ANIMATE 退稅'),
      line(16, -2000, '其他退款'),
    ], [
      StatementCharge(id: 'expense:anim', date: DateTime(2026, 11, 13, 12), amountMinor: 565300, label: 'ANIMATE'),
      StatementCharge(id: 'expense:bf', date: DateTime(2026, 11, 14, 12), amountMinor: 10500, label: '早午餐'),
    ]);
    expect(result.matched['expense:anim']?.amountMinor, 596500);
    expect(result.matched['expense:bf']?.amountMinor, 10500);
    expect(result.unmatchedLines.map((l) => l.amountMinor), [-2000]);
  });
}
