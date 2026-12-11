import 'package:flutter_test/flutter_test.dart';
import 'package:quick_ledger/application/stores/ledger_queries.dart';
import 'package:quick_ledger/domain/models.dart';

/// 付款方式 and 付款帳戶 must stay in step: switching methods never leaves a
/// source that belongs to the previous method selected.
void main() {
  final now = DateTime(2026, 8, 1);
  Account account(String id, String name, String type) => Account(
    id: id,
    userId: 'user',
    name: name,
    institution: '',
    type: type,
    currency: 'TWD',
    openingBalanceMinor: 0,
    isActive: true,
    note: '',
    createdAt: now,
    updatedAt: now,
  );
  CreditCard card(String id, PaymentCardType type) => CreditCard(
    id: id,
    userId: 'user',
    name: id,
    bank: '',
    lastFour: '0000',
    closingDay: 15,
    dueDay: 28,
    autoDebitDay: 28,
    debitAccountId: 'bank',
    isActive: true,
    note: '',
    cardType: type,
  );
  final data = AppData(
    accounts: [
      account('bank', '薪轉帳戶', '銀行帳戶'),
      account(systemCashAccountId, '現金', '現金'),
      account('wallet', '街口', '電子支付'),
    ],
    cards: [
      card('credit', PaymentCardType.credit),
      card('debit', PaymentCardType.debit),
    ],
  );
  final ledger = LedgerQueries(() => data);

  test('信用卡 → 現金 picks the cash wallet, not the card', () {
    expect(
      ledger.defaultAccountFor(PaymentMethod.cash, current: 'bank'),
      systemCashAccountId,
    );
    expect(
      ledger.defaultCardFor(PaymentMethod.cash, current: 'credit'),
      isNull,
    );
  });

  test('現金 → 信用卡 picks a credit card and drops the account', () {
    expect(ledger.defaultCardFor(PaymentMethod.creditCard), 'credit');
    expect(
      ledger.defaultCardFor(PaymentMethod.creditCard, current: 'debit'),
      'credit',
    );
    expect(ledger.defaultAccountFor(PaymentMethod.creditCard), isNull);
  });

  test('信用卡 → 轉帳 picks a bank account, never the cash wallet', () {
    expect(
      ledger.defaultAccountFor(
        PaymentMethod.transfer,
        current: systemCashAccountId,
      ),
      'bank',
    );
    expect(
      ledger.defaultAccountFor(PaymentMethod.transfer, current: 'bank'),
      'bank',
    );
  });

  test('saving rejects a source that does not match the method', () {
    expect(
      ledger.paymentSourceError(PaymentMethod.cash, cardId: 'credit'),
      isNotNull,
    );
    expect(
      ledger.paymentSourceError(PaymentMethod.cash, accountId: 'credit'),
      isNotNull,
    );
    expect(
      ledger.paymentSourceError(PaymentMethod.creditCard, cardId: 'debit'),
      isNotNull,
    );
    expect(
      ledger.paymentSourceError(PaymentMethod.debitCard, cardId: 'credit'),
      isNotNull,
    );
    expect(
      ledger.paymentSourceError(
        PaymentMethod.cash,
        accountId: systemCashAccountId,
      ),
      isNull,
    );
    expect(
      ledger.paymentSourceError(PaymentMethod.creditCard, cardId: 'credit'),
      isNull,
    );
    expect(ledger.paymentSourceError(PaymentMethod.telecomBill), isNull);
  });
}
