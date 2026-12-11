import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:quick_ledger/application/app_store.dart';
import 'package:quick_ledger/data/download_service_stub.dart';
import 'package:quick_ledger/data/repositories.dart';
import 'package:quick_ledger/domain/financial_reports.dart';
import 'package:quick_ledger/domain/models.dart';

/// 淨資產 must be the same number on 總覽、資產 and 財務報表, and must equal
/// 存款 + 投資現值 + 代訂應收款 − 信用卡待繳 − 電信待繳 worked out by hand.
void main() {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);

  Account account(String id, String name, int opening) => Account(
    id: id,
    userId: 'user',
    name: name,
    institution: '',
    type: '銀行帳戶',
    currency: 'TWD',
    openingBalanceMinor: opening,
    isActive: true,
    note: '',
    createdAt: DateTime(2026, 1, 1),
    updatedAt: DateTime(2026, 1, 1),
  );

  OrderParticipant participant(String id, {required bool self, int? amount}) =>
      OrderParticipant(
        id: id,
        name: id,
        isSelf: self,
        itemName: id,
        itemAmountMinor: amount ?? 20000,
        sharedFeeMinor: 0,
        discountMinor: 0,
        status: self ? CollectionStatus.paid : CollectionStatus.unpaid,
        collectionMethod: self ? '' : 'LINE Pay',
        collectionAccountId: self ? null : 'bank',
        token: id,
        note: '',
      );

  AppData seed() => AppData(
    accounts: [account('bank', '銀行', 1000000), account('cash', '現金', 5000)],
    cards: const [
      CreditCard(
        id: 'card',
        userId: 'user',
        name: '玫瑰卡',
        bank: '台新',
        lastFour: '1234',
        closingDay: 15,
        dueDay: 28,
        autoDebitDay: 28,
        debitAccountId: 'bank',
        isActive: true,
        note: '',
      ),
    ],
    expenses: [
      // A billed card charge (with an annual fee added to the bill below)…
      Expense(
        id: 'billed',
        userId: 'user',
        date: today.subtract(const Duration(days: 40)),
        amountMinor: 30000,
        paymentMethod: PaymentMethod.creditCard,
        item: '家電',
        category: '購物',
        cardId: 'card',
        merchant: '',
        note: '',
        isNecessary: true,
      ),
      // …an unbilled one…
      Expense(
        id: 'unbilled',
        userId: 'user',
        date: today,
        amountMinor: 12000,
        paymentMethod: PaymentMethod.creditCard,
        item: '晚餐',
        category: '餐飲',
        cardId: 'card',
        merchant: '',
        note: '',
        isNecessary: true,
      ),
      // …an unpaid telecom charge, and a cash expense.
      Expense(
        id: 'telecom',
        userId: 'user',
        date: today,
        amountMinor: 59900,
        paymentMethod: PaymentMethod.telecomBill,
        item: '手機月租',
        category: '訂閱',
        merchant: '',
        note: '',
        isNecessary: true,
      ),
      Expense(
        id: 'lunch',
        userId: 'user',
        date: today,
        amountMinor: 1500,
        paymentMethod: PaymentMethod.cash,
        item: '午餐',
        category: '餐飲',
        accountId: 'cash',
        merchant: '',
        note: '',
        isNecessary: true,
      ),
    ],
    bills: [
      CardBill(
        id: 'bill',
        userId: 'user',
        cardId: 'card',
        month: '${today.year}-${today.month.toString().padLeft(2, '0')}',
        chargeIds: const ['expense:billed'],
        manualAdjustmentMinor: 150000,
        paidMinor: 10000,
        dueDate: today.add(const Duration(days: 10)),
        autoDebitDate: today.add(const Duration(days: 10)),
        note: '',
      ),
    ],
    // 代墊：friend still owes 20000.
    orders: [
      GroupOrder(
        id: 'order',
        userId: 'user',
        name: '午餐團',
        date: today,
        platform: '店家',
        cardId: 'card',
        totalMinor: 40000,
        deliveryFeeMinor: 0,
        serviceFeeMinor: 0,
        discountMinor: 0,
        splitMethod: SplitMethod.equal,
        note: '',
        participants: [
          participant('self', self: true),
          participant('friend', self: false),
        ],
      ),
    ],
    products: [
      InvestmentProduct(
        id: '0050',
        userId: 'user',
        symbol: '0050',
        name: '元大台灣50',
        type: 'ETF',
        currency: 'TWD',
        currentPriceMinor: 20000,
        priceUpdatedAt: today,
        note: '',
      ),
    ],
    investmentAdjustments: [
      InvestmentAdjustment(
        id: 'snapshot',
        userId: 'user',
        productId: '0050',
        date: DateTime(2026, 1, 2),
        quantityMicros: 100 * 1000000,
        averageCostMinor: 15000,
        reason: '建立既有持倉',
      ),
    ],
    // A stale history point the report used to value holdings with, while
    // 總覽 used the current price.
    investmentPriceHistory: [
      InvestmentPricePoint(
        productId: '0050',
        priceMinor: 18000,
        date: DateTime(2026, 1, 2),
      ),
    ],
  );

  test('總覽、資產、報表 net worth agree and add up by hand', () async {
    final store = await _store(seed());
    final breakdown = store.netWorthBreakdown;

    final handSum =
        store.depositTotalMinor +
        store.investmentValueMinor +
        store.receivablesDefaultMinor -
        store.pendingCardDefaultMinor -
        store.pendingTelecomDefaultMinor;
    expect(store.netWorthMinor, handSum);
    expect(breakdown.netWorthMinor, handSum);
    // The parts include the receivable, the bill's manual adjustment and the
    // telecom charge — the items that used to be counted differently.
    expect(store.receivablesDefaultMinor, 20000);
    expect(store.pendingTelecomDefaultMinor, 59900);
    expect(store.investmentValueMinor, 100 * 20000);

    final report = FinancialReportService(
      store.data,
      liveNetWorth: breakdown,
    ).build(ReportPeriod(start: DateTime(now.year, now.month, 1), end: now));
    expect(report.netWorth, store.netWorthMinor);
    expect(report.totalAssets, breakdown.totalAssetsMinor);
    expect(report.totalLiabilities, breakdown.totalLiabilitiesMinor);

    final trend = FinancialReportService(
      store.data,
      liveNetWorth: breakdown,
    ).netWorthTrend(now);
    expect(trend.last.amountMinor, store.netWorthMinor);
  });

  test('past periods keep their own month-end balance sheet', () async {
    final store = await _store(seed());
    final lastMonthEnd = DateTime(now.year, now.month, 0);
    final withLive = FinancialReportService(
      store.data,
      liveNetWorth: store.netWorthBreakdown,
    ).build(ReportPeriod(start: DateTime(2026, 1, 1), end: lastMonthEnd));
    final historical = FinancialReportService(
      store.data,
    ).build(ReportPeriod(start: DateTime(2026, 1, 1), end: lastMonthEnd));
    expect(withLive.netWorth, historical.netWorth);
  });

  test('an overdrawn account lowers net worth on every page', () async {
    final data = seed();
    final store = await _store(
      data.copyWith(
        accounts: [...data.accounts, account('overdrawn', '透支帳戶', -3000)],
      ),
    );
    final report = FinancialReportService(
      store.data,
      liveNetWorth: store.netWorthBreakdown,
    ).build(ReportPeriod(start: DateTime(now.year, now.month, 1), end: now));
    expect(report.netWorth, store.netWorthMinor);
    expect(
      report.liabilities
          .where((line) => line.label == '帳戶透支')
          .single
          .amountMinor,
      3000,
    );
  });
}

Future<AppStore> _store(AppData seed) async {
  final store = AppStore(
    authRepository: _FakeAuth(),
    financeRepository: _MemoryFinance(seed),
    csvExportService: _FakeCsv(),
  );
  await store.initialize();
  return store;
}

class _FakeAuth implements AuthRepository {
  final controller = StreamController<bool>.broadcast();

  @override
  Stream<bool> get authStateChanges => controller.stream;
  @override
  String? get currentUserId => 'user';
  @override
  String? get currentUserDisplayName => '測試使用者';
  @override
  bool get isSignedIn => true;
  @override
  Future<void> signInWithLine({String? returnPath}) async {}
  @override
  Future<void> signOut() async {}
}

class _MemoryFinance implements FinanceRepository {
  _MemoryFinance(this.value);
  AppData value;
  int revision = 0;

  @override
  Future<SaveResult> clear() async {
    value = const AppData();
    return SaveResult(revision: ++revision, updatedAt: DateTime.now());
  }

  @override
  Future<FinanceSnapshot> load() async =>
      FinanceSnapshot(data: value, revision: revision, cloudExists: true);
  @override
  Future<SaveResult> save(AppData data) async {
    value = data;
    return SaveResult(revision: ++revision, updatedAt: DateTime.now());
  }

  @override
  Future<FinanceSnapshot> resolveInitialMigration(
    InitialMigrationAction action,
  ) => load();
}

class _FakeCsv implements CsvExportService {
  @override
  Future<void> export(String fileName, List<List<Object?>> rows) async {}
}
