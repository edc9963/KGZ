import 'dart:async';
import 'dart:convert';

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:quick_ledger/application/app_store.dart';
import 'package:quick_ledger/application/providers.dart';
import 'package:quick_ledger/application/theme_mode_controller.dart';
import 'package:quick_ledger/data/ocr_models.dart';
import 'package:quick_ledger/data/repositories.dart';
import 'package:quick_ledger/domain/models.dart';
import 'package:quick_ledger/main.dart';
import 'package:quick_ledger/presentation/design_tokens.dart';
import 'package:quick_ledger/presentation/pages/dashboard_page.dart';
import 'package:quick_ledger/presentation/pages/accounts_page.dart';
import 'package:quick_ledger/presentation/pages/cards_page.dart';
import 'package:quick_ledger/presentation/pages/expenses_page.dart';
import 'package:quick_ledger/presentation/pages/login_page.dart';
import 'package:quick_ledger/presentation/pages/investments_page.dart';
import 'package:quick_ledger/presentation/pages/orders_page.dart';
import 'package:quick_ledger/presentation/import_image_picker_models.dart';
import 'package:quick_ledger/presentation/pages/reconciliation_page.dart';
import 'package:quick_ledger/presentation/pages/reports_page.dart';
import 'package:quick_ledger/presentation/theme.dart';
import 'package:quick_ledger/presentation/forui_theme.dart';
import 'package:quick_ledger/presentation/widgets/common.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Enters [value] into a `MoneyField` via its calculator popup instead of
/// `tester.enterText`, which is a silent no-op on `MoneyField`: it wraps a
/// `readOnly` text field, and Flutter never opens a text-input connection
/// for a readOnly field, so `enterText` leaves it unchanged with no error
/// or exception -- the value just silently never arrives.
///
/// Taps [fieldFinder] to open the calculator (a bottom sheet on narrow
/// layouts, a dialog otherwise -- see `showMoneyCalculator` in
/// widgets/common.dart), presses the on-screen buttons matching each
/// character of [value] (commas are stripped; the keypad has no
/// minus-digit key, so a leading '-' is applied by pressing '±' after all
/// digits), then taps "確定帶入金額" to write the result back through
/// `MoneyField.onChanged`.
Future<void> enterMoneyFieldValue(
  WidgetTester tester,
  Finder fieldFinder,
  String value,
) async {
  await tester.tap(fieldFinder);
  await tester.pumpAndSettle();

  // Scope every button lookup to the calculator's own subtree so a digit
  // that also happens to appear as plain text elsewhere on the underlying
  // page (behind the sheet/dialog) can't be mistaken for a keypad button.
  Finder calculatorRoot() => find
      .ancestor(of: find.text('小算盤'), matching: find.byType(SafeArea))
      .first;
  Future<void> pressButton(String label) async {
    await tester.tap(
      find.descendant(of: calculatorRoot(), matching: find.text(label)).first,
    );
    await tester.pump();
  }

  final negative = value.startsWith('-');
  final digits = value.replaceAll(',', '').replaceAll('-', '');
  for (final char in digits.split('')) {
    await pressButton(char);
  }
  if (negative) await pressButton('±');
  await pressButton('確定帶入金額');
  await tester.pumpAndSettle();
}

void main() {
  test(
    'order editor restores the saved collection fee instead of card cost',
    () {
      const participant = OrderParticipant(
        id: 'friend',
        name: '朋友',
        isSelf: false,
        itemName: '餐點',
        itemAmountMinor: 10000,
        sharedFeeMinor: 300,
        discountMinor: 0,
        suggestedDueMinor: 10400,
        status: CollectionStatus.unpaid,
        collectionMethod: collectionMethodCash,
        collectionAccountId: systemCashAccountId,
        token: 'token',
        note: '',
      );

      expect(collectionFeeMinorForEditing(participant), 400);
    },
  );

  test('order editor keeps the self participant first after cloud reload', () {
    OrderParticipant participant(String id, {bool isSelf = false}) =>
        OrderParticipant(
          id: id,
          name: id,
          isSelf: isSelf,
          itemName: '餐點',
          itemAmountMinor: 10000,
          sharedFeeMinor: 0,
          discountMinor: 0,
          status: isSelf ? CollectionStatus.paid : CollectionStatus.unpaid,
          collectionMethod: isSelf ? '' : collectionMethodCash,
          collectionAccountId: isSelf ? null : systemCashAccountId,
          token: '$id-token',
          note: '',
        );

    final sorted = participantsWithSelfFirst([
      participant('friend-a'),
      participant('self', isSelf: true),
      participant('friend-b'),
    ]);

    expect(sorted.map((item) => item.id), ['self', 'friend-a', 'friend-b']);
  });

  test('self fee does not increase the collection overage', () {
    expect(
      nonSelfFeeDifferenceMinor(
        isSelf: const [true, false, false],
        targetSharesMinor: const [100, 200, 200],
        assignedSharesMinor: const [100, 300, 300],
      ),
      -200,
    );
  });

  test('Uber Eats screenshot selection validates cancel, type, and limits', () {
    PickedImportImage image(String name, int size, {bool withData = true}) =>
        PickedImportImage(
          name: name,
          size: size,
          bytes: withData ? base64Decode('AA==') : null,
        );

    expect(validateUberEatsImportFiles(null), isNull);
    expect(validateUberEatsImportFiles([image('receipt.png', 1024)]), isNull);
    expect(
      validateUberEatsImportFiles([
        for (var index = 0; index < 7; index++) image('$index.png', 1),
      ]),
      contains('最多'),
    );
    expect(
      validateUberEatsImportFiles([image('large.jpg', 6 * 1024 * 1024 + 1)]),
      contains('6 MB'),
    );
    expect(
      validateUberEatsImportFiles([
        image('one.webp', 6 * 1024 * 1024),
        image('two.webp', 6 * 1024 * 1024),
        image('three.webp', 6 * 1024 * 1024),
        image('four.webp', 3 * 1024 * 1024),
      ]),
      contains('20 MB'),
    );
    expect(
      validateUberEatsImportFiles([image('receipt.heic', 1024)]),
      contains('PNG'),
    );
    expect(
      validateUberEatsImportFiles([
        image('receipt.png', 1024, withData: false),
      ]),
      contains('PNG'),
    );
  });

  testWidgets('screenshot import clearly explains when a card is required', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(auth: auth);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(18),
              child: OrdersPage(),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('從截圖匯入'));
    await tester.pumpAndSettle();
    expect(find.text('請先建立信用卡'), findsOneWidget);
    expect(find.text('前往信用卡'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'mobile create flow chooses a source and opens full-width editor',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _WidgetAuth()..signedIn = true;
      final store = await _makeStore(auth: auth, finance: _importFinance());
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStoreProvider.overrideWith((ref) => store)],
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            builder: kgzForuiBuilder,
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(18),
                child: OrdersPage(),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('新增代訂').first);
      await tester.pumpAndSettle();
      expect(find.text('手動輸入'), findsOneWidget);
      expect(find.text('截圖辨識'), findsOneWidget);
      await tester.tap(find.text('手動輸入'));
      await tester.pumpAndSettle();

      expect(find.text('訂單資訊'), findsOneWidget);
      expect(find.text('下一步'), findsOneWidget);
      expect(
        tester.getSize(find.byKey(const ValueKey('kgz-dialog-body'))).width,
        390,
      );
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [390.0, 430.0, 900.0]) {
    testWidgets('Uber Eats import is responsive at ${width.toInt()}px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final auth = _WidgetAuth()..signedIn = true;
      final store = await _makeStore(
        auth: auth,
        finance: _importFinance(),
        orderImport: const _WidgetOrderImport(),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStoreProvider.overrideWith((ref) => store)],
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            builder: kgzForuiBuilder,
            home: buildUberEatsImportDialogForTest(
              images: [
                _testImportImage('ue-1.png'),
                _testImportImage('ue-2.png'),
              ],
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.textContaining('不會上傳或保存'), findsOneWidget);
      expect(find.text('ue-1.png'), findsOneWidget);
      expect(find.text('ue-2.png'), findsOneWidget);
      expect(find.text('開始辨識'), findsOneWidget);
      expect(tester.takeException(), isNull);

      if (width < 600) {
        await tester.tap(find.bySemanticsLabel('往後移').first);
        await tester.pump();
        expect(
          tester.getTopLeft(find.text('ue-2.png')).dy,
          lessThan(tester.getTopLeft(find.text('ue-1.png')).dy),
        );
        await tester.tap(find.bySemanticsLabel('移除截圖').first);
        await tester.pump();
        expect(find.text('ue-2.png'), findsNothing);
        expect(tester.takeException(), isNull);
      }

      await tester.tap(find.text('開始辨識'));
      await tester.pumpAndSettle();
      expect(find.text('平台'), findsOneWidget);
      expect(find.text('付款信用卡'), findsOneWidget);
      expect(find.text('確認匯入'), findsOneWidget);
      expect(find.text('本人負擔費用'), findsOneWidget);
      expect(find.text('收款附加費'), findsOneWidget);
      expect(find.text('統一調整收款附加費'), findsOneWidget);
      expect(find.text('預計收款'), findsOneWidget);
      expect(find.text('總共收款'), findsOneWidget);
      expect(find.text('預計多收'), findsOneWidget);
      expect(find.text('分攤設定'), findsOneWidget);
      expect(find.text('本人分攤附加費'), findsOneWidget);
      expect(find.text('訂單折扣'), findsOneWidget);
      expect(find.text('手動固定'), findsOneWidget);
      expect(find.text('自動分配'), findsOneWidget);
      expect(find.text('已分配'), findsOneWidget);
      expect(find.text('重設費用分攤'), findsNothing);

      final deliverySwitch = find.byKey(
        const ValueKey('include-self-delivery'),
      );
      final serviceSwitch = find.byKey(const ValueKey('include-self-service'));
      final totalMetric = find.byKey(const ValueKey('discount-total'));
      final fixedMetric = find.byKey(const ValueKey('discount-fixed'));
      final automaticMetric = find.byKey(const ValueKey('discount-automatic'));
      final assignedMetric = find.byKey(const ValueKey('discount-assigned'));
      if (width < 600) {
        expect(
          tester.getTopLeft(serviceSwitch).dy,
          greaterThan(tester.getTopLeft(deliverySwitch).dy),
        );
        expect(
          tester.getTopLeft(fixedMetric).dy,
          tester.getTopLeft(totalMetric).dy,
        );
        expect(
          tester.getTopLeft(automaticMetric).dy,
          greaterThan(tester.getTopLeft(totalMetric).dy),
        );
      } else {
        expect(
          tester.getTopLeft(serviceSwitch).dy,
          tester.getTopLeft(deliverySwitch).dy,
        );
        expect({
          tester.getTopLeft(totalMetric).dy,
          tester.getTopLeft(fixedMetric).dy,
          tester.getTopLeft(automaticMetric).dy,
          tester.getTopLeft(assignedMetric).dy,
        }, hasLength(1));
      }
      expect(tester.takeException(), isNull);
      if (width == 430) {
        await tester.ensureVisible(deliverySwitch);
        await tester.pumpAndSettle();
        expect(tester.widget<FSwitch>(deliverySwitch).value, isFalse);
        await tester.tap(deliverySwitch);
        await tester.pump();
        expect(tester.widget<FSwitch>(deliverySwitch).value, isTrue);
        await tester.tap(deliverySwitch);
        await tester.pump();
      }
      if (width == 390) {
        await tester.ensureVisible(
          find.byKey(const ValueKey('fee-plus-收款附加費')),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('fee-plus-收款附加費')));
        await tester.pump();
        expect(find.bySemanticsLabel('已固定，點擊恢復自動'), findsOneWidget);
        expect(find.textContaining('目前多收'), findsOneWidget);
        await tester.tap(find.text('確認匯入'));
        await tester.pumpAndSettle();
        expect(store.data.orders, hasLength(1));
        expect(store.data.orders.single.name, '測試代訂');
        expect(store.data.orders.single.expectedCollectionResultMinor, 100);
      }
    });
  }

  testWidgets('mobile import highlights low-confidence OCR fields', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(430, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(
      auth: auth,
      finance: _importFinance(),
      orderImport: const _WidgetOrderImport(lowConfidence: true),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: buildUberEatsImportDialogForTest(
            images: [_testImportImage('ue.png')],
          ),
        ),
      ),
    );

    await tester.tap(find.text('開始辨識'));
    await tester.pumpAndSettle();
    expect(find.text('總額（元）・待確認'), findsOneWidget);
    expect(find.text('姓名（自己）・待確認'), findsOneWidget);
    expect(find.text('請確認：請確認本人・黃色欄位需核對'), findsOneWidget);
    expect(find.textContaining('使用瀏覽器本機 OCR'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile OCR shows progress and allows retry after failure', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final repository = _PendingWidgetOrderImport();
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(
      auth: auth,
      finance: _importFinance(),
      orderImport: repository,
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: buildUberEatsImportDialogForTest(
            images: [_testImportImage('ue.png')],
          ),
        ),
      ),
    );

    await tester.tap(find.text('開始辨識'));
    await tester.pump();
    expect(find.text('正在下載測試模型'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) => widget is FProgress || widget is FDeterminateProgress,
      ),
      findsOneWidget,
    );

    repository.completer.completeError(StateError('測試辨識失敗'));
    await tester.pumpAndSettle();
    expect(find.text('重新辨識'), findsOneWidget);
    expect(find.textContaining('測試辨識失敗'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('mobile OCR review returns to the top after recognition', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(
      auth: auth,
      finance: _importFinance(),
      orderImport: const _WidgetOrderImport(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: buildUberEatsImportDialogForTest(
            images: [
              for (var index = 0; index < 8; index++)
                _testImportImage('ue-$index.png'),
            ],
          ),
        ),
      ),
    );

    final importScroll = find.byKey(const ValueKey('uber-eats-import-scroll'));
    await tester.drag(importScroll, const Offset(0, -500));
    await tester.pumpAndSettle();
    final scrollable = find
        .descendant(of: importScroll, matching: find.byType(Scrollable))
        .first;
    expect(
      tester.state<ScrollableState>(scrollable).position.pixels,
      greaterThan(0),
    );

    await tester.tap(find.text('開始辨識'));
    await tester.pumpAndSettle();

    expect(tester.state<ScrollableState>(scrollable).position.pixels, 0);
    expect(find.text('查看原始截圖'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('login identifies the protected LINE flow', (tester) async {
    final auth = _WidgetAuth();
    final store = await _makeStore(auth: auth);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const LoginPage(),
        ),
      ),
    );
    expect(find.text('歡迎使用快記帳'), findsOneWidget);
    expect(find.text('使用 LINE 登入'), findsOneWidget);
    expect(find.textContaining('Supabase Custom OIDC'), findsNothing);
    expect(auth.signInCalls, 0);
  });

  testWidgets('LINE official account login starts automatically once', (
    tester,
  ) async {
    final auth = _WidgetAuth();
    final store = await _makeStore(auth: auth);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const LoginPage(autoSignIn: true, returnPath: '/dashboard'),
        ),
      ),
    );

    await tester.pump();
    await tester.pump();

    expect(auth.signInCalls, 1);
    expect(auth.lastReturnPath, '/dashboard');
    expect(find.textContaining('正在透過 LINE 登入'), findsOneWidget);
  });

  testWidgets('failed automatic LINE login waits for a manual retry', (
    tester,
  ) async {
    final auth = _WidgetAuth(signInError: StateError('cancelled'));
    final store = await _makeStore(auth: auth);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const LoginPage(autoSignIn: true),
        ),
      ),
    );

    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(auth.signInCalls, 1);
    expect(find.textContaining('LINE 登入失敗'), findsOneWidget);

    await tester.tap(find.text('使用 LINE 登入'));
    await tester.pump();
    expect(auth.signInCalls, 2);
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('LINE official account login skips an existing session', (
    tester,
  ) async {
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(auth: auth);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const LoginPage(autoSignIn: true),
        ),
      ),
    );

    await tester.pump();
    expect(auth.signInCalls, 0);
  });

  testWidgets('first cloud login shows local migration choices', (
    tester,
  ) async {
    final auth = _WidgetAuth()..signedIn = true;
    final now = DateTime.utc(2026, 7, 30);
    final finance = _WidgetFinance(
      cloudExists: false,
      localCandidate: AppData(
        accounts: [
          Account(
            id: 'local-account',
            userId: 'user',
            name: '本機帳戶',
            institution: '',
            type: '銀行帳戶',
            currency: 'TWD',
            openingBalanceMinor: 0,
            isActive: true,
            note: '',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      ),
    );
    final store = await _makeStore(auth: auth, finance: finance);

    final themeModeController = await _makeThemeModeController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStoreProvider.overrideWith((ref) => store),
          themeModeControllerProvider.overrideWith(
            (ref) => themeModeController,
          ),
        ],
        child: QuickLedgerApp(
          store: store,
          themeModeController: themeModeController,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('上傳本機資料'), findsOneWidget);
    expect(find.textContaining('1 筆既有資料'), findsOneWidget);
    expect(find.text('略過本機資料'), findsOneWidget);
  });

  for (final route in ['/cards', '/reports', '/settings']) {
    testWidgets('opening $route directly stays on $route after sign-in restore', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await _makeStore(
        auth: _WidgetAuth()..signedIn = true,
        finance: _WidgetFinance(),
      );
      final themeModeController = await _makeThemeModeController();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appStoreProvider.overrideWith((ref) => store),
            themeModeControllerProvider.overrideWith(
              (ref) => themeModeController,
            ),
          ],
          child: QuickLedgerApp(
            store: store,
            themeModeController: themeModeController,
            launchLocation: route,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final router = GoRouter.of(tester.element(find.byType(Navigator).first));
      expect(router.state.uri.path, route);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('cancelling ?create=expense returns the URL to /expenses', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(),
    );
    final themeModeController = await _makeThemeModeController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStoreProvider.overrideWith((ref) => store),
          themeModeControllerProvider.overrideWith(
            (ref) => themeModeController,
          ),
        ],
        child: QuickLedgerApp(
          store: store,
          themeModeController: themeModeController,
          launchLocation: '/expenses?create=expense',
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('新增消費'), findsWidgets);
    await tester.tap(find.widgetWithText(FButton, '取消'));
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.byType(Navigator).first));
    expect(router.state.uri.toString(), '/expenses');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a signed-out deep link goes to login and keeps the target', (
    tester,
  ) async {
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = false,
      finance: _WidgetFinance(),
    );
    final themeModeController = await _makeThemeModeController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStoreProvider.overrideWith((ref) => store),
          themeModeControllerProvider.overrideWith(
            (ref) => themeModeController,
          ),
        ],
        child: QuickLedgerApp(
          store: store,
          themeModeController: themeModeController,
          launchLocation: '/reports',
        ),
      ),
    );
    await tester.pumpAndSettle();
    final router = GoRouter.of(tester.element(find.byType(Navigator).first));
    expect(router.state.uri.path, '/login');
    expect(router.state.uri.queryParameters['next'], '/reports');
  });

  testWidgets('merge action immediately shows progress feedback', (
    tester,
  ) async {
    final auth = _WidgetAuth()..signedIn = true;
    final migrationCompleter = Completer<void>();
    final finance = _WidgetFinance(
      data: const AppData(settings: UserSettings(defaultCategory: '雲端')),
      localCandidate: const AppData(
        settings: UserSettings(defaultCategory: '本機'),
      ),
      migrationCompleter: migrationCompleter,
    );
    final store = await _makeStore(auth: auth, finance: finance);

    final themeModeController = await _makeThemeModeController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStoreProvider.overrideWith((ref) => store),
          themeModeControllerProvider.overrideWith(
            (ref) => themeModeController,
          ),
        ],
        child: QuickLedgerApp(
          store: store,
          themeModeController: themeModeController,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('安全合併'));
    await tester.pump();

    expect(find.text('正在處理資料，請稍候…'), findsOneWidget);
    expect(finance.lastMigrationAction, InitialMigrationAction.merge);

    migrationCompleter.complete();
    await tester.pumpAndSettle();
    expect(find.text('選擇資料合併方式'), findsNothing);
  });

  testWidgets('use-cloud failure is visible inside migration card', (
    tester,
  ) async {
    final auth = _WidgetAuth()..signedIn = true;
    final finance = _WidgetFinance(
      data: const AppData(settings: UserSettings(defaultCategory: '雲端')),
      localCandidate: const AppData(
        settings: UserSettings(defaultCategory: '本機'),
      ),
      migrationError: const FinanceConnectionException(),
    );
    final store = await _makeStore(auth: auth, finance: finance);

    final themeModeController = await _makeThemeModeController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStoreProvider.overrideWith((ref) => store),
          themeModeControllerProvider.overrideWith(
            (ref) => themeModeController,
          ),
        ],
        child: QuickLedgerApp(
          store: store,
          themeModeController: themeModeController,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('使用雲端'));
    await tester.pumpAndSettle();

    expect(finance.lastMigrationAction, InitialMigrationAction.useCloud);
    expect(find.text('資料處理失敗，請稍後再試'), findsWidgets);
  });

  testWidgets('offline cloud cache is visible but read only', (tester) async {
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(
      auth: auth,
      finance: _WidgetFinance(
        data: const AppData(settings: UserSettings(defaultCategory: '離線快取')),
        offline: true,
      ),
    );

    final themeModeController = await _makeThemeModeController();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appStoreProvider.overrideWith((ref) => store),
          themeModeControllerProvider.overrideWith(
            (ref) => themeModeController,
          ),
        ],
        child: QuickLedgerApp(
          store: store,
          themeModeController: themeModeController,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('目前離線，資料僅供查看'), findsOneWidget);
    expect(find.text('重新載入'), findsOneWidget);
    expect(store.canWrite, isFalse);
  });

  testWidgets('group-order self cost appears once in expense records', (
    tester,
  ) async {
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(
      auth: auth,
      finance: _WidgetFinance(
        data: AppData(
          orders: [
            GroupOrder(
              id: 'order-1',
              userId: 'user',
              name: 'Uber Eats 代訂',
              date: DateTime.now(),
              platform: 'Uber Eats',
              cardId: 'card-1',
              totalMinor: 68300,
              deliveryFeeMinor: 0,
              serviceFeeMinor: 3000,
              discountMinor: 700,
              splitMethod: SplitMethod.equal,
              note: '',
              participants: const [
                OrderParticipant(
                  id: 'self',
                  name: '均維',
                  isSelf: true,
                  itemName: '綠咖哩雞飯',
                  itemAmountMinor: 18000,
                  sharedFeeMinor: 800,
                  discountMinor: 700,
                  status: CollectionStatus.paid,
                  collectionMethod: '本人',
                  collectionAccountId: null,
                  token: 'self-token',
                  note: '',
                ),
              ],
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ExpensesPage()),
          ),
        ),
      ),
    );

    expect(find.text('綠咖哩雞飯（代訂本人）'), findsOneWidget);
    expect(find.text(r'NT$181'), findsOneWidget);
    expect(find.textContaining('代訂本人消費'), findsOneWidget);
    expect(find.text('沒有符合條件的消費'), findsNothing);
  });

  testWidgets('same-day records share one date header', (tester) async {
    final now = DateTime.now();
    Expense expense(String id, String item, int hour) => Expense(
      id: id,
      userId: 'user',
      date: DateTime(now.year, now.month, now.day, hour),
      amountMinor: 10000,
      paymentMethod: PaymentMethod.cash,
      item: item,
      category: '餐飲',
      accountId: 'account',
      merchant: '',
      note: '',
      isNecessary: true,
    );
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          expenses: [expense('lunch', '午餐', 0), expense('dinner', '晚餐', 0)],
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ExpensesPage()),
          ),
        ),
      ),
    );

    expect(find.text('午餐'), findsOneWidget);
    expect(find.text('晚餐'), findsOneWidget);
    expect(find.text('今天'), findsOneWidget);
  });

  testWidgets('import preview can remove self and last person then add again', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(
      auth: auth,
      finance: _WidgetFinance(
        data: AppData(
          cards: [
            CreditCard(
              id: 'card-1',
              userId: 'user',
              name: '測試卡',
              bank: '銀行',
              lastFour: '4936',
              closingDay: 1,
              dueDay: 15,
              autoDebitDay: 15,
              debitAccountId: 'account-1',
              isActive: true,
              note: '',
            ),
          ],
        ),
      ),
      orderImport: const _WidgetOrderImport(),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: Scaffold(body: buildUberEatsImportDialogForTest()),
        ),
      ),
    );
    await tester.tap(find.text('開始辨識'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('import-remove-person-0')),
      findsOneWidget,
    );
    expect(find.text('姓名（自己）'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('import-remove-person-0')));
    await tester.pump();
    expect(find.text('姓名（自己）'), findsNothing);
    expect(find.text('目前沒有本人參與者'), findsOneWidget);
    expect(
      tester
          .widget<FSwitch>(find.byKey(const ValueKey('include-self-delivery')))
          .onChange,
      isNull,
    );

    await tester.tap(find.byKey(const ValueKey('import-remove-person-0')));
    await tester.pump();
    expect(find.text('目前沒有人員，請新增至少一位才能匯入。'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('import-add-person')));
    await tester.pump();
    expect(
      find.byKey(const ValueKey('import-remove-person-0')),
      findsOneWidget,
    );
    expect(find.text('姓名'), findsOneWidget);
    expect(find.text('姓名（自己）'), findsNothing);
    // Let forui's 100 ms press animation finish before teardown.
    await tester.pump(const Duration(milliseconds: 200));
  });

  testWidgets('credit card with month-end dates can be edited', (tester) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.utc(2026, 8, 6);
    final account = Account(
      id: 'account-1',
      userId: 'user',
      name: '扣款帳戶',
      institution: '銀行',
      type: '銀行帳戶',
      currency: 'TWD',
      openingBalanceMinor: 0,
      isActive: true,
      note: '',
      createdAt: now,
      updatedAt: now,
    );
    final deletedAccount = Account(
      id: 'deleted-account',
      userId: 'user',
      name: '已刪除舊帳戶',
      institution: '舊銀行',
      type: '銀行帳戶',
      currency: 'TWD',
      openingBalanceMinor: 0,
      isActive: false,
      note: '',
      createdAt: now,
      updatedAt: now,
    );
    final auth = _WidgetAuth()..signedIn = true;
    final store = await _makeStore(
      auth: auth,
      finance: _WidgetFinance(
        data: AppData(
          accounts: [account, deletedAccount],
          cards: [
            CreditCard(
              id: 'card-1',
              userId: 'user',
              name: '月底結帳卡',
              bank: '銀行',
              lastFour: '1234',
              closingDay: 29,
              dueDay: 30,
              autoDebitDay: 31,
              debitAccountId: account.id,
              isActive: true,
              note: '',
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(body: CardsPage()),
        ),
      ),
    );

    await tester.tap(find.bySemanticsLabel('卡片操作'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('編輯'));
    await tester.pumpAndSettle();

    expect(find.text('編輯信用卡'), findsOneWidget);
    await tester.tap(find.byType(KgzSelect<String>).first);
    await tester.pumpAndSettle();
    expect(find.text('已刪除舊帳戶'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'credit card expands charges with bill status and unbilled total',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.utc(2026, 8, 11);
      const card = CreditCard(
        id: 'card',
        userId: 'user',
        name: '明細測試卡',
        bank: '銀行',
        lastFour: '5678',
        closingDay: 15,
        dueDay: 28,
        autoDebitDay: 28,
        debitAccountId: 'bank',
        isActive: true,
        note: '',
      );
      Expense expense(String id, String item, int amount) => Expense(
        id: id,
        userId: 'user',
        date: now,
        amountMinor: amount,
        paymentMethod: PaymentMethod.creditCard,
        item: item,
        category: '餐飲',
        cardId: card.id,
        merchant: '',
        note: '',
        isNecessary: true,
      );
      final store = await _makeStore(
        auth: _WidgetAuth()..signedIn = true,
        finance: _WidgetFinance(
          data: AppData(
            cards: const [card],
            expenses: [
              expense('billed', '已入帳午餐', 10000),
              expense('unbilled', '未入帳晚餐', 25000),
            ],
            bills: [
              CardBill(
                id: 'bill',
                userId: 'user',
                cardId: card.id,
                month: '2026-08',
                chargeIds: const ['expense:billed'],
                manualAdjustmentMinor: 0,
                paidMinor: 0,
                dueDate: now,
                autoDebitDate: now,
                note: '',
              ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStoreProvider.overrideWith((ref) => store)],
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            builder: kgzForuiBuilder,
            home: const Scaffold(body: CardsPage()),
          ),
        ),
      );

      expect(find.textContaining('未入帳 NT\$250'), findsOneWidget);
      await tester.tap(find.text('明細測試卡'));
      await tester.pumpAndSettle();
      expect(find.text('已入帳午餐'), findsOneWidget);
      expect(find.text('未入帳晚餐'), findsOneWidget);
      expect(find.textContaining('已列入 2026-08 帳單'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('statement reconciliation and payment history render at 390px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final account = Account(
      id: 'bill-bank',
      userId: 'user',
      name: '帳單扣款帳戶',
      institution: '銀行',
      type: '活存',
      currency: 'TWD',
      openingBalanceMinor: 100000,
      isActive: true,
      note: '',
      createdAt: now,
      updatedAt: now,
    );
    const card = CreditCard(
      id: 'bill-card',
      userId: 'user',
      name: '帳單核對卡',
      bank: '銀行',
      lastFour: '7788',
      closingDay: 15,
      dueDay: 28,
      autoDebitDay: 28,
      debitAccountId: 'bill-bank',
      isActive: true,
      note: '',
    );
    final expense = Expense(
      id: 'bill-charge',
      userId: 'user',
      date: now,
      amountMinor: 10000,
      paymentMethod: PaymentMethod.creditCard,
      item: '核對消費',
      category: '購物',
      cardId: card.id,
      merchant: '商店',
      note: '',
      isNecessary: false,
    );
    final bill = CardBill(
      id: 'bill-detail',
      userId: 'user',
      cardId: card.id,
      month: '${now.year}-${now.month.toString().padLeft(2, '0')}',
      chargeIds: const ['expense:bill-charge'],
      manualAdjustmentMinor: 0,
      paidMinor: 4000,
      dueDate: now.add(const Duration(days: 10)),
      autoDebitDate: now.add(const Duration(days: 8)),
      note: '',
      statementAmountMinor: 12000,
      reconciliationReason: CardBillReconciliationReason.feeOrInterest,
    );
    final payment = FinancialTransaction(
      id: 'card-payment:bill-detail:first',
      userId: 'user',
      date: now,
      type: FinancialTransactionType.cardPayment,
      label: '部分繳款',
      amountMinor: 4000,
      currency: 'TWD',
      relatedEntityType: 'cardBill',
      relatedEntityId: bill.id,
      impacts: const [
        AccountImpact(
          accountId: 'bill-bank',
          amountMinor: -4000,
          currency: 'TWD',
        ),
      ],
    );
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          accounts: [account],
          cards: const [card],
          expenses: [expense],
          bills: [bill],
          transactions: [payment],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(body: CardsPage()),
        ),
      ),
    );
    await tester.tap(find.text('信用卡帳單'));
    await tester.pumpAndSettle();
    expect(find.textContaining('部分繳款'), findsOneWidget);
    expect(find.text('所有狀態'), findsOneWidget);
    await tester.tap(find.textContaining('帳單核對卡').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('銀行實際總額'), findsOneWidget);
    expect(find.textContaining('核對差額'), findsOneWidget);
    expect(find.text('繳款紀錄'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('account ledger opens and reuses the expense editor', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final created = DateTime.utc(2026, 8, 1);
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          accounts: [
            Account(
              id: 'account',
              userId: 'user',
              name: '日常帳戶',
              institution: '測試銀行',
              type: '銀行帳戶',
              currency: 'TWD',
              openingBalanceMinor: 100000,
              isActive: true,
              note: '',
              createdAt: created,
              updatedAt: created,
            ),
          ],
          expenses: [
            Expense(
              id: 'lunch',
              userId: 'user',
              date: DateTime.utc(2026, 8, 2),
              amountMinor: 12000,
              paymentMethod: PaymentMethod.cash,
              item: '午餐',
              category: '餐飲',
              accountId: 'account',
              merchant: '',
              note: '',
              isNecessary: true,
            ),
          ],
        ),
      ),
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: AccountsPage()),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);

    await tester.ensureVisible(find.text('日常帳戶'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('日常帳戶'));
    await tester.pumpAndSettle();
    expect(find.text('日常帳戶 扣／入帳明細'), findsOneWidget);
    expect(find.text('午餐'), findsOneWidget);
    expect(find.text('期初餘額'), findsWidgets);
    await tester.tap(find.bySemanticsLabel('明細操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('編輯'));
    await tester.pumpAndSettle();
    expect(find.text('編輯消費'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('日常帳戶 扣／入帳明細'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.bySemanticsLabel('明細操作').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('刪除'));
    await tester.pumpAndSettle();
    expect(find.text('刪除消費？'), findsOneWidget);
    await tester.tap(find.widgetWithText(FButton, '刪除'));
    await tester.pumpAndSettle();
    expect(store.data.expenses, isEmpty);
    expect(store.accountBalance('account'), 100000);
    expect(find.text('午餐'), findsNothing);
    expect(find.text('日常帳戶 扣／入帳明細'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('balance adjustment can set a new total directly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.utc(2026, 8, 1);
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          accounts: [
            Account(
              id: 'bank',
              userId: 'user',
              name: '彰銀',
              institution: '彰化銀行',
              type: '銀行帳戶',
              currency: 'TWD',
              openingBalanceMinor: 800000,
              isActive: true,
              note: '',
              createdAt: now,
              updatedAt: now,
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: AccountsPage()),
          ),
        ),
      ),
    );

    final row = find.ancestor(
      of: find.text('彰銀'),
      matching: find.byType(FItem),
    );
    await tester.tap(
      find.descendant(of: row, matching: find.byType(KgzPopoverMenu<String>)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('餘額調整'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('直接改總額'));
    await tester.pumpAndSettle();
    await enterMoneyFieldValue(tester, find.byType(MoneyField).first, '10000');
    await tester.tap(find.text('套用調整'));
    await tester.pumpAndSettle();

    expect(store.accountBalance('bank'), 1000000);
    expect(store.data.balanceAdjustments.single.amountMinor, 200000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reconciliation page books a difference at 390px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.utc(2026, 1, 1);
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          accounts: [
            Account(
              id: 'bank',
              userId: 'user',
              name: '彰銀',
              institution: '彰化銀行',
              type: '銀行帳戶',
              currency: 'TWD',
              openingBalanceMinor: 800000,
              isActive: true,
              note: '',
              createdAt: now,
              updatedAt: now,
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ReconciliationPage()),
          ),
        ),
      ),
    );

    expect(find.textContaining('尚未對帳', findRichText: true), findsWidgets);
    final row = find.ancestor(
      of: find.text('彰銀'),
      matching: find.byType(FItem),
    );
    await tester.tap(
      find.descendant(of: row, matching: find.widgetWithText(FButton, '對帳')),
    );
    await tester.pumpAndSettle();
    await enterMoneyFieldValue(tester, find.byType(MoneyField).first, '7950');
    await tester.pumpAndSettle();
    expect(find.textContaining('差額 −NT\$50'), findsOneWidget);
    await tester.tap(find.text('確認並調整'));
    await tester.pumpAndSettle();

    expect(store.accountBalance('bank'), 795000);
    final record = store.data.reconciliations.single;
    expect(record.differenceMinor, -5000);
    expect(record.adjustmentId, store.data.balanceAdjustments.single.id);
    expect(find.text('還沒有對帳紀錄'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'rejected bill reconciliation stays in the dialog, not a banner',
    (tester) async {
      tester.view.physicalSize = const Size(390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      const card = CreditCard(
        id: 'rejected-card',
        userId: 'user',
        name: '退件卡',
        bank: '銀行',
        lastFour: '1122',
        closingDay: 15,
        dueDay: 28,
        autoDebitDay: 28,
        debitAccountId: '',
        isActive: true,
        note: '',
      );
      final bill = CardBill(
        id: 'rejected-bill',
        userId: 'user',
        cardId: card.id,
        month: '${now.year}-${now.month.toString().padLeft(2, '0')}',
        chargeIds: const [],
        manualAdjustmentMinor: 0,
        paidMinor: 4000,
        dueDate: now.add(const Duration(days: 10)),
        autoDebitDate: now.add(const Duration(days: 8)),
        note: '',
        statementAmountMinor: 4000,
        reconciliationReason: CardBillReconciliationReason.feeOrInterest,
      );
      final store = await _makeStore(
        auth: _WidgetAuth()..signedIn = true,
        finance: _WidgetFinance(
          data: AppData(cards: const [card], bills: [bill]),
        ),
      );
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStoreProvider.overrideWith((ref) => store)],
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            builder: kgzForuiBuilder,
            home: const Scaffold(
              body: SingleChildScrollView(child: ReconciliationPage()),
            ),
          ),
        ),
      );

      final reconcile = find.widgetWithText(FButton, '核對').first;
      await tester.ensureVisible(reconcile);
      await tester.pumpAndSettle();
      await tester.tap(reconcile);
      await tester.pumpAndSettle();
      // Matches the (empty) charge total, so the dialog's own checks pass and
      // the store is what rejects it: it's below what's already been paid.
      await enterMoneyFieldValue(tester, find.byType(MoneyField).first, '0');
      await tester.pumpAndSettle();
      await tester.tap(find.text('確認無差異'));
      await tester.pumpAndSettle();

      expect(find.text('實際帳單總額不得低於已繳金額'), findsOneWidget);
      expect(store.lastSyncError, isNull);
      expect(store.data.bills.single.statementAmountMinor, 4000);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('investment reconciliation books a snapshot at 390px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          products: [
            InvestmentProduct(
              id: 'etf',
              userId: 'user',
              symbol: '0050',
              name: '元大台灣50',
              type: 'ETF',
              currency: 'TWD',
              currentPriceMinor: 20000,
              priceUpdatedAt: DateTime(2026, 9, 1),
              note: '',
            ),
          ],
          investmentAdjustments: [
            InvestmentAdjustment(
              id: 'opening',
              userId: 'user',
              productId: 'etf',
              date: DateTime(2026, 1, 1),
              quantityMicros: 1000 * 1000000,
              averageCostMinor: 15000,
              reason: '期初持倉',
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ReconciliationPage()),
          ),
        ),
      ),
    );

    final row = find.ancestor(
      of: find.text('元大台灣50（0050）'),
      matching: find.byType(FItem),
    );
    await tester.ensureVisible(row);
    await tester.tap(
      find.descendant(of: row, matching: find.widgetWithText(FButton, '對帳')),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(FTextField, '實際持有數量'), '1100');
    await tester.pumpAndSettle();
    expect(find.textContaining('數量差 +100 單位'), findsOneWidget);
    await tester.tap(find.text('確認並調整'));
    await tester.pumpAndSettle();

    expect(store.holdings['etf']!.quantityMicros, 1100 * 1000000);
    expect(
      store.data.reconciliations.single.quantityDifferenceMicros,
      100 * 1000000,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('reconciliation page checks a telecom bill at 390px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.utc(2026, 1, 1);
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          accounts: [
            Account(
              id: 'bank',
              userId: 'user',
              name: '彰銀',
              institution: '彰化銀行',
              type: '銀行帳戶',
              currency: 'TWD',
              openingBalanceMinor: 800000,
              isActive: true,
              note: '',
              createdAt: now,
              updatedAt: now,
            ),
          ],
          telecomBillPayments: [
            TelecomBillPayment(
              id: 'telecom-payment',
              userId: 'user',
              recurringExpenseId: 'telecom',
              month: '2026-09',
              expenseIds: const [],
              amountMinor: 59900,
              paidAt: DateTime(2026, 9, 10),
              debitAccountId: 'bank',
              balanceInsufficient: false,
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ReconciliationPage()),
          ),
        ),
      ),
    );

    expect(find.text('電信帳單 2026-09'), findsOneWidget);
    final row = find.ancestor(
      of: find.text('電信帳單 2026-09'),
      matching: find.byType(FItem),
    );
    await tester.tap(
      find.descendant(of: row, matching: find.widgetWithText(FButton, '核對')),
    );
    await tester.pumpAndSettle();
    await enterMoneyFieldValue(tester, find.byType(MoneyField).first, '612');
    await tester.pumpAndSettle();
    expect(find.textContaining('差額 +NT\$13'), findsOneWidget);
    await tester.tap(find.text('確認並調整'));
    await tester.pumpAndSettle();

    final record = store.data.reconciliations.single;
    expect(record.targetType, ReconciliationTargetType.telecomBill);
    expect(record.differenceMinor, 1300);
    expect(store.data.balanceAdjustments.single.amountMinor, -1300);
    // Checked bills drop out of the default 待核對 filter…
    expect(find.text('電信帳單 2026-09'), findsOneWidget); // history row
    await tester.tap(find.text('全部'));
    await tester.pumpAndSettle();
    // …and come back under 全部.
    expect(find.text('電信帳單 2026-09'), findsNWidgets(2));
    expect(tester.takeException(), isNull);
  });

  test(
    'current month income and balance totals are exposed by the store',
    () async {
      final now = DateTime.now();
      final account = Account(
        id: 'bank',
        userId: 'user',
        name: '薪轉帳戶',
        institution: '',
        type: '銀行帳戶',
        currency: 'TWD',
        openingBalanceMinor: 0,
        isActive: true,
        note: '',
        createdAt: now,
        updatedAt: now,
      );
      final store = await _makeStore(
        auth: _WidgetAuth()..signedIn = true,
        finance: _WidgetFinance(
          data: AppData(
            accounts: [account],
            incomes: [
              IncomeEntry(
                id: 'income',
                userId: 'user',
                date: now,
                amountMinor: 5000000,
                item: '薪資',
                category: '薪資',
                accountId: account.id,
                note: '',
              ),
            ],
            expenses: [
              Expense(
                id: 'expense',
                userId: 'user',
                date: now,
                amountMinor: 1200000,
                paymentMethod: PaymentMethod.transfer,
                item: '房租',
                category: '房租',
                accountId: account.id,
                merchant: '',
                note: '',
                isNecessary: true,
              ),
            ],
          ),
        ),
      );

      expect(store.currentMonthIncomeDefaultMinor, 5000000);
      expect(store.currentMonthBalanceDefaultMinor, 3800000);
    },
  );

  for (final size in [
    const Size(390, 844),
    const Size(768, 1024),
    const Size(1440, 900),
  ]) {
    testWidgets('dashboard renders at ${size.width.toInt()}px', (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await _makeStore();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStoreProvider.overrideWith((ref) => store)],
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            builder: kgzForuiBuilder,
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: DashboardPage(),
              ),
            ),
          ),
        ),
      );
      expect(find.text('財務總覽'), findsOneWidget);
      expect(find.text('日均支出'), findsOneWidget);
      expect(find.text('月底預估支出'), findsOneWidget);
      expect(find.text('信用卡待繳'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('dashboard spending uses the groups and colors of the report', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await initializeDateFormatting('zh_TW');
    final auth = _WidgetAuth()..signedIn = true;
    final now = DateTime.now();
    Expense expense(String category, int amount) => Expense(
      id: category,
      userId: 'user',
      date: now,
      amountMinor: amount,
      paymentMethod: PaymentMethod.cash,
      item: category,
      category: category,
      accountId: 'bank',
      merchant: '',
      note: '',
      isNecessary: true,
    );
    final finance = _WidgetFinance(
      data: AppData(
        categories: defaultBookkeepingCategories('user'),
        expenses: [
          expense('投資', 3800),
          expense('餐飲', 2400),
          expense('娛樂', 1500),
          expense('購物', 1100),
          expense('其他', 500),
          expense('醫療', 400),
          expense('房租', 300),
          expense('交通', 200),
        ],
      ),
    );
    final store = await _makeStore(auth: auth, finance: finance);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: DashboardPage(),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    // Every group gets a bar in the color picked in 設定 → 分類, with the tail
    // (其他 500 + 交通 200) folded into a last 其他 bar so nothing goes missing,
    // and 投資 left out of spending altogether.
    // The first bar on the page is the 本月結餘 meter, not a spending bar.
    expect(store.currentMonthExpenseMinor, 6400);
    expect(
      tester
          .widgetList<KgzProgressBar>(find.byType(KgzProgressBar))
          .skip(1)
          .map((bar) => bar.color),
      [
        categoryColorOptions['coral'],
        categoryColorOptions['amber'],
        categoryColorOptions['purple'],
        categoryColorOptions['rose'],
        categoryColorOptions['green'],
        categoryColorOptions['slate'],
      ],
    );
    expect(find.text('11%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('dashboard summary cards navigate to their destination pages', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _makeStore();
    final routes = <String, String>{
      '淨資產': '/reports',
      '日均支出': '/expenses',
      '月底預估支出': '/reports',
      '信用卡待繳': '/cards',
      '存款合計': '/accounts',
      '投資現值': '/investments',
      '代墊應收款': '/orders',
      '本月代收收益': '/orders',
    };
    final router = GoRouter(
      initialLocation: '/dashboard',
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (context, state) => const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: DashboardPage(),
            ),
          ),
        ),
        for (final path in routes.values.toSet())
          GoRoute(
            path: path,
            builder: (context, state) => Scaffold(body: Text(path)),
          ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp.router(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          routerConfig: router,
        ),
      ),
    );

    for (final entry in routes.entries) {
      router.go('/dashboard');
      await tester.pumpAndSettle();
      if (find.text(entry.key).hitTestable().evaluate().isEmpty) {
        await tester.tap(find.text('其他財務摘要'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text(entry.key));
      await tester.pumpAndSettle();
      expect(router.routeInformationProvider.value.uri.path, entry.value);
    }
  });

  testWidgets('recurring expense tab shows telecom billing settings', (
    tester,
  ) async {
    final now = DateTime(2026, 8, 1);
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          accounts: [
            Account(
              id: 'bank',
              userId: 'user',
              name: '電信扣款帳戶',
              institution: '銀行',
              type: '銀行帳戶',
              currency: 'TWD',
              openingBalanceMinor: 100000,
              isActive: true,
              note: '',
              createdAt: now,
              updatedAt: now,
            ),
          ],
          recurringExpenses: const [
            RecurringExpense(
              id: 'phone',
              userId: 'user',
              item: '手機月租',
              category: '訂閱',
              amountMinor: 59900,
              paymentMethod: PaymentMethod.telecomBill,
              dayOfMonth: 31,
              startMonth: '2026-08',
              telecomDebitAccountId: 'bank',
              isActive: true,
              isNecessary: true,
              note: '',
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ExpensesPage()),
          ),
        ),
      ),
    );

    await tester.tap(find.text('固定支出'));
    await tester.pumpAndSettle();
    expect(find.text('手機月租'), findsOneWidget);
    expect(find.textContaining('每月 31 日・電信帳單繳費'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('telecom payment requires an active recurring bill', (
    tester,
  ) async {
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: const AppData(
          settings: UserSettings(
            defaultPaymentMethod: PaymentMethod.telecomBill,
          ),
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(
              child: ExpensesPage(createOnOpen: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('新增消費'), findsWidgets);
    expect(find.text('請先到固定支出設定電信月租與扣款帳號'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching 信用卡 → 現金 re-picks the payment account', (
    tester,
  ) async {
    final now = DateTime(2026, 8, 7);
    Account account(String id, String name, String type) => Account(
      id: id,
      userId: 'user',
      name: name,
      institution: '',
      type: type,
      currency: 'TWD',
      openingBalanceMinor: 100000,
      isActive: true,
      note: '',
      createdAt: now,
      updatedAt: now,
    );
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          settings: const UserSettings(
            defaultPaymentMethod: PaymentMethod.creditCard,
          ),
          accounts: [
            account('bank', '薪轉帳戶', '銀行帳戶'),
            account(systemCashAccountId, '現金', '現金'),
          ],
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
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ExpensesPage(createOnOpen: true)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('玫瑰卡 •1234'), findsOneWidget);
    // Nothing filled in yet: 儲存 is disabled rather than merely failing.
    expect(
      tester.widget<FButton>(find.widgetWithText(FButton, '儲存')).onPress,
      isNull,
    );

    await tester.tap(find.byType(KgzSelect<PaymentMethod>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('現金').last);
    await tester.pumpAndSettle();

    // The card is gone and the account field shows the cash wallet.
    expect(find.text('玫瑰卡 •1234'), findsNothing);
    expect(find.text('付款帳戶'), findsOneWidget);
    final accountSelect = tester.widget<KgzSelect<String>>(
      find.byType(KgzSelect<String>).last,
    );
    expect(accountSelect.value, systemCashAccountId);

    await tester.enterText(find.widgetWithText(FTextFormField, '消費項目'), '早餐');
    await enterMoneyFieldValue(
      tester,
      find.widgetWithText(FTextFormField, '金額'),
      '80',
    );
    await tester.tap(find.widgetWithText(FButton, '儲存'));
    await tester.pumpAndSettle();

    final saved = store.data.expenses.single;
    expect(saved.paymentMethod, PaymentMethod.cash);
    expect(saved.accountId, systemCashAccountId);
    expect(saved.cardId, isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('上月 filter moves the summary and chart with the list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1200, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.now();
    final lastMonth = DateTime(now.year, now.month - 1, 10);
    Expense expense(String id, String item, DateTime date, int amount) =>
        Expense(
          id: id,
          userId: 'user',
          date: date,
          amountMinor: amount,
          paymentMethod: PaymentMethod.cash,
          item: item,
          category: '餐飲',
          accountId: systemCashAccountId,
          merchant: '',
          note: '',
          isNecessary: true,
        );
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          accounts: [
            Account(
              id: systemCashAccountId,
              userId: 'user',
              name: '現金',
              institution: '',
              type: '現金',
              currency: 'TWD',
              openingBalanceMinor: 0,
              isActive: true,
              note: '',
              createdAt: DateTime(2026, 1, 1),
              updatedAt: DateTime(2026, 1, 1),
            ),
          ],
          expenses: [
            expense('this', '本月午餐', now, 12300),
            expense('last', '上月晚餐', lastMonth, 45600),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ExpensesPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('本月支出'), findsOneWidget);
    expect(find.text('本月午餐'), findsOneWidget);
    expect(find.text('上月晚餐'), findsNothing);

    await tester.tap(find.widgetWithText(FButton, '篩選'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('上月').last);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FButton, '完成'));
    await tester.pumpAndSettle();

    // List, summary cards and chart all describe last month now.
    expect(find.text('上月晚餐'), findsOneWidget);
    expect(find.text('本月午餐'), findsNothing);
    expect(find.text('上月支出'), findsOneWidget);
    expect(find.text('上月結餘'), findsOneWidget);
    expect(find.text('上月支出分類'), findsOneWidget);
    expect(find.text('本月支出'), findsNothing);
    expect(find.text(r'NT$456'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a search with no results says so and shows the keyword', (
    tester,
  ) async {
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          expenses: [
            Expense(
              id: 'lunch',
              userId: 'user',
              date: DateTime.now(),
              amountMinor: 12000,
              paymentMethod: PaymentMethod.cash,
              item: '午餐',
              category: '餐飲',
              merchant: '',
              note: '',
              isNecessary: true,
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: ExpensesPage()),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('午餐'), findsWidgets);
    await tester.enterText(find.byType(TextField).first, '不存在的關鍵字');
    await tester.pumpAndSettle();
    expect(find.text('找不到符合搜尋的交易'), findsOneWidget);
    expect(find.textContaining('「不存在的關鍵字」'), findsOneWidget);
    expect(find.text('沒有符合條件的收支'), findsNothing);

    await tester.ensureVisible(find.widgetWithText(FButton, '清除搜尋'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FButton, '清除搜尋'));
    await tester.pumpAndSettle();
    expect(find.text('午餐'), findsWidgets);
  });

  testWidgets('income editor saves into the selected account', (tester) async {
    final auth = _WidgetAuth()..signedIn = true;
    final now = DateTime(2026, 8, 7);
    final finance = _WidgetFinance(
      data: AppData(
        accounts: [
          Account(
            id: 'bank',
            userId: 'user',
            name: '薪轉帳戶',
            institution: '',
            type: '銀行帳戶',
            currency: 'TWD',
            openingBalanceMinor: 0,
            isActive: true,
            note: '',
            createdAt: now,
            updatedAt: now,
          ),
        ],
      ),
    );
    final store = await _makeStore(auth: auth, finance: finance);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(
              child: ExpensesPage(createIncomeOnOpen: true),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(FTextFormField, '收入項目'), '八月薪資');
    await enterMoneyFieldValue(
      tester,
      find.widgetWithText(FTextFormField, '金額'),
      '50000',
    );
    await tester.tap(find.widgetWithText(FButton, '儲存'));
    await tester.pumpAndSettle();

    expect(store.data.incomes.single.item, '八月薪資');
    expect(store.accountBalance('bank'), 5000000);
    expect(find.text('八月薪資'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('investment page creates an unpriced snapshot in one dialog', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final store = await _makeStore(auth: _WidgetAuth()..signedIn = true);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: InvestmentsPage(),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('create-holding')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('holding-product-symbol')),
      '0050',
    );
    await tester.enterText(
      find.byKey(const ValueKey('holding-product-name')),
      '元大台灣50',
    );
    await tester.enterText(
      find.byKey(const ValueKey('holding-quantity')),
      '10',
    );
    await enterMoneyFieldValue(
      tester,
      find.byKey(const ValueKey('holding-unit-cost')),
      '150',
    );
    await tester.pump();
    expect(
      tester
          .widget<FButton>(find.byKey(const ValueKey('save-holding')))
          .onPress,
      isNotNull,
    );
    await tester.ensureVisible(find.byKey(const ValueKey('save-holding')));
    await tester.tap(find.byKey(const ValueKey('save-holding')));
    await tester.pumpAndSettle();

    expect(store.data.products.single.name, '元大台灣50');
    expect(store.data.products.single.currentPriceMinor, 0);
    expect(store.data.investmentAdjustments, hasLength(1));
    expect(store.data.investmentTransactions, isEmpty);
    expect(store.holdings.values.single.quantity, 10);
    expect(find.text('尚未設定目前價格'), findsOneWidget);
    expect(find.text('尚未定價'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('investment-charts-empty')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  for (final width in [390.0, 1200.0]) {
    testWidgets('investment charts render priced holdings at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await _makeStore(auth: _WidgetAuth()..signedIn = true);
      final now = DateTime.now();
      for (final (id, price, cost) in [
        ('0050', 18000, 15000),
        ('2330', 90000, 100000),
      ]) {
        await store.createInvestmentHolding(
          product: InvestmentProduct(
            id: id,
            userId: 'user',
            symbol: id,
            name: '商品$id',
            type: 'ETF',
            currency: 'TWD',
            currentPriceMinor: price,
            priceUpdatedAt: now,
            note: '',
          ),
          adjustment: InvestmentAdjustment(
            id: 'snapshot-$id',
            userId: 'user',
            productId: id,
            date: now,
            quantityMicros: 10000000,
            averageCostMinor: cost,
            reason: '建立既有持倉',
          ),
        );
      }
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStoreProvider.overrideWith((ref) => store)],
          child: MaterialApp(
            theme: buildAppTheme(Brightness.light),
            builder: kgzForuiBuilder,
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(16),
                child: InvestmentsPage(),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      if (width < 600) {
        // Phones list holdings first and keep the charts collapsed.
        expect(find.byKey(const ValueKey('investment-charts')), findsNothing);
        final toggle = find.byKey(const ValueKey('investment-charts-toggle'));
        await tester.ensureVisible(toggle);
        await tester.tap(toggle);
        await tester.pumpAndSettle();
      }
      expect(find.byKey(const ValueKey('investment-charts')), findsOneWidget);
      expect(find.byType(PieChart), findsOneWidget);
      expect(find.byType(BarChart), findsOneWidget);
      expect(find.byType(LineChart), findsOneWidget);
      expect(store.investmentTrend().last.valueMinor, 1080000);
      expect(store.investmentTrend().last.costMinor, 1150000);

      final range = find.text('12 個月');
      await tester.ensureVisible(range);
      await tester.tap(range);
      await tester.pumpAndSettle();
      expect(store.investmentTrend(months: 12), hasLength(12));
      expect(find.byType(LineChart), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('investment purchase previews and debits the selected account', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.utc(2026, 8, 11);
    final account = Account(
      id: 'bank',
      userId: 'user',
      name: '證券交割戶',
      institution: '',
      type: '銀行帳戶',
      currency: 'TWD',
      openingBalanceMinor: 10000000,
      isActive: true,
      note: '',
      createdAt: now,
      updatedAt: now,
    );
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(data: AppData(accounts: [account])),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: InvestmentsPage()),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('create-holding')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('新買入'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('holding-product-name')),
      '測試 ETF',
    );
    await tester.enterText(find.byKey(const ValueKey('holding-quantity')), '2');
    await enterMoneyFieldValue(
      tester,
      find.byKey(const ValueKey('holding-unit-cost')),
      '1000',
    );
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('holding-debit-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('證券交割戶').last);
    await tester.pumpAndSettle();
    expect(find.text('預計扣款 NT\$2,000'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('save-holding')));
    await tester.tap(find.byKey(const ValueKey('save-holding')));
    await tester.pumpAndSettle();

    expect(store.data.investmentTransactions, hasLength(1));
    expect(store.data.investmentTransactions.single.debitAccountId, 'bank');
    expect(store.accountBalance('bank'), 9800000);
    expect(tester.takeException(), isNull);
  });

  testWidgets('existing investment snapshot is prefilled and updated', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final now = DateTime.utc(2026, 8, 11);
    final product = InvestmentProduct(
      id: 'fund',
      userId: 'user',
      symbol: 'FUND',
      name: '既有基金',
      type: '基金',
      currency: 'TWD',
      currentPriceMinor: 12000,
      priceUpdatedAt: now,
      note: '',
    );
    final store = await _makeStore(
      auth: _WidgetAuth()..signedIn = true,
      finance: _WidgetFinance(
        data: AppData(
          products: [product],
          investmentAdjustments: [
            InvestmentAdjustment(
              id: 'initial',
              userId: 'user',
              productId: product.id,
              date: now.subtract(const Duration(days: 1)),
              quantityMicros: 3000000,
              averageCostMinor: 10000,
              reason: '初始',
            ),
          ],
        ),
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(child: InvestmentsPage()),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('create-holding')));
    await tester.pumpAndSettle();
    expect(find.text('尚未設定目前價格'), findsNothing);
    expect(find.text('NT\$360'), findsWidgets);
    expect(find.text('更新庫存'), findsWidgets);
    expect(
      tester
          .widget<TextField>(
            find.descendant(
              of: find.byKey(const ValueKey('holding-quantity')),
              matching: find.byType(TextField),
            ),
          )
          .controller
          ?.text,
      '3.0',
    );
    expect(
      tester
          .widget<MoneyField>(find.byKey(const ValueKey('holding-unit-cost')))
          .controller
          .text,
      '100.0',
    );
    await tester.enterText(find.byKey(const ValueKey('holding-quantity')), '4');
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('save-holding')));
    await tester.pumpAndSettle();

    expect(store.data.investmentAdjustments, hasLength(2));
    expect(store.holdings['fund']?.quantity, 4);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reports render charts and statements responsively', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final auth = _WidgetAuth()..signedIn = true;
    final now = DateTime.now();
    final finance = _WidgetFinance(
      data: AppData(
        accounts: [
          Account(
            id: 'bank',
            userId: 'user',
            name: '銀行',
            institution: '',
            type: '銀行帳戶',
            currency: 'TWD',
            openingBalanceMinor: 100000,
            isActive: true,
            note: '',
            createdAt: DateTime(now.year, now.month, 1),
            updatedAt: now,
          ),
        ],
        expenses: [
          Expense(
            id: 'food',
            userId: 'user',
            date: now,
            amountMinor: 10000,
            paymentMethod: PaymentMethod.transfer,
            item: '餐飲',
            category: '餐飲',
            accountId: 'bank',
            merchant: '',
            note: '',
            isNecessary: true,
          ),
        ],
      ),
    );
    final store = await _makeStore(auth: auth, finance: finance);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [appStoreProvider.overrideWith((ref) => store)],
        child: MaterialApp(
          theme: buildAppTheme(Brightness.light),
          builder: kgzForuiBuilder,
          home: const Scaffold(
            body: SingleChildScrollView(
              padding: EdgeInsets.all(16),
              child: ReportsPage(),
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('財務報表'), findsOneWidget);
    expect(find.text('淨資產趨勢'), findsOneWidget);
    expect(find.text('近 6 個月收入／支出'), findsOneWidget);
    expect(find.text('現金流摘要'), findsOneWidget);
    final netWorthTop = tester.getTopLeft(find.text('淨資產'));
    final incomeTop = tester.getTopLeft(find.text('本期收入'));
    final expenseTop = tester.getTopLeft(find.text('本期支出'));
    // 淨資產 is the full-width hero card; the other figures share a row below it.
    expect(incomeTop.dy, greaterThan(netWorthTop.dy));
    expect(expenseTop.dy, incomeTop.dy);
    final reportTabs = find.ancestor(
      of: find.text('收支損益'),
      matching: find.byWidgetPredicate((widget) => widget is KgzTabBar),
    );
    expect(tester.getSize(reportTabs).width, lessThanOrEqualTo(358));
    final expenseGrouping = find.ancestor(
      of: find.text('支付方式'),
      matching: find.byWidgetPredicate((widget) => widget is KgzTabBar),
    );
    expect(tester.getSize(expenseGrouping).width, lessThanOrEqualTo(358));
    await tester.tap(find.text('支付方式'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(milliseconds: 200));
  });

  for (final (brightness, fill, label) in [
    (Brightness.light, const Color(0xFFC85F6B), Colors.white),
    (Brightness.dark, const Color(0xFFFF6685), const Color(0xFF0D0E15)),
  ]) {
    testWidgets('payment-method pie follows the ${brightness.name} theme', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 1600);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final auth = _WidgetAuth()..signedIn = true;
      final now = DateTime.now();
      final finance = _WidgetFinance(
        data: AppData(
          expenses: [
            Expense(
              id: 'food',
              userId: 'user',
              date: now,
              amountMinor: 10000,
              paymentMethod: PaymentMethod.cash,
              item: '午餐',
              category: '餐飲',
              merchant: '',
              note: '',
              isNecessary: true,
            ),
          ],
        ),
      );
      final store = await _makeStore(auth: auth, finance: finance);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [appStoreProvider.overrideWith((ref) => store)],
          child: MaterialApp(
            theme: buildAppTheme(brightness),
            builder: kgzForuiBuilder,
            home: const Scaffold(
              body: SingleChildScrollView(child: ReportsPage()),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(find.text('支付方式'));
      await tester.pump(const Duration(milliseconds: 500));

      final slice = tester
          .widgetList<PieChart>(find.byType(PieChart))
          .first
          .data
          .sections
          .single;
      expect(slice.color, fill);
      expect(slice.titleStyle?.color, label);
    });
  }
}

ImportImage _testImportImage(String name) => ImportImage(
  name: name,
  mimeType: 'image/png',
  bytes: base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
  ),
);

_WidgetFinance _importFinance() => _WidgetFinance(
  data: AppData(
    cards: [
      CreditCard(
        id: 'card-1',
        userId: 'user',
        name: '測試卡',
        bank: '銀行',
        lastFour: '4936',
        closingDay: 1,
        dueDay: 15,
        autoDebitDay: 15,
        debitAccountId: 'account-1',
        isActive: true,
        note: '',
      ),
    ],
  ),
);

Future<AppStore> _makeStore({
  _WidgetAuth? auth,
  _WidgetFinance? finance,
  OrderImportRepository? orderImport,
}) async {
  final store = AppStore(
    authRepository: auth ?? _WidgetAuth(),
    financeRepository: finance ?? _WidgetFinance(),
    csvExportService: _WidgetCsv(),
    orderImportRepository: orderImport,
  );
  await store.initialize();
  return store;
}

/// A [ThemeModeController] backed by an in-memory (mocked) SharedPreferences
/// instance, for widget tests that mount [QuickLedgerApp] directly.
Future<ThemeModeController> _makeThemeModeController() async {
  SharedPreferences.setMockInitialValues({});
  final preferences = await SharedPreferences.getInstance();
  return ThemeModeController(
    preferences,
    initialMode: ThemeModeController.readStored(preferences),
  );
}

class _WidgetOrderImport implements OrderImportRepository {
  const _WidgetOrderImport({this.lowConfidence = false});

  final bool lowConfidence;

  @override
  Future<ImportedOrder> importUberEats(
    List<ImportImage> images, {
    OcrProgressCallback? onProgress,
  }) async => ImportedOrder(
    name: '測試代訂',
    platform: 'Uber Eats',
    date: DateTime(2026, 8, 6),
    totalMinor: 30000,
    deliveryFeeMinor: 0,
    serviceFeeMinor: 0,
    discountMinor: 0,
    paymentLastFour: '4936',
    participants: [
      ImportedParticipant(
        name: '本人',
        isSelf: true,
        itemName: '餐點一',
        itemAmountMinor: 12000,
        nameConfidence: lowConfidence ? 0.5 : 1,
      ),
      const ImportedParticipant(
        name: '同事',
        isSelf: false,
        itemName: '餐點二',
        itemAmountMinor: 18000,
      ),
    ],
    warnings: lowConfidence
        ? const ['使用瀏覽器本機 OCR，請逐項確認辨識結果', '未辨識到「您」']
        : const [],
    reconciliationDifferenceMinor: 0,
    fieldConfidence: {if (lowConfidence) 'total': 0.5},
  );
}

class _PendingWidgetOrderImport implements OrderImportRepository {
  final completer = Completer<ImportedOrder>();

  @override
  Future<ImportedOrder> importUberEats(
    List<ImportImage> images, {
    OcrProgressCallback? onProgress,
  }) {
    onProgress?.call(
      const OcrProgress(
        stage: 'model',
        progress: 0.35,
        message: '正在下載測試模型',
        engine: 'PP-OCRv5',
      ),
    );
    return completer.future;
  }
}

class _WidgetAuth implements AuthRepository {
  _WidgetAuth({this.signInError});

  final controller = StreamController<bool>.broadcast();
  final Object? signInError;
  bool signedIn = false;
  int signInCalls = 0;
  String? lastReturnPath;
  @override
  Stream<bool> get authStateChanges => controller.stream;
  @override
  String? get currentUserId => signedIn ? 'user' : null;
  @override
  String? get currentUserDisplayName => signedIn ? '測試使用者' : null;
  @override
  bool get isSignedIn => signedIn;
  @override
  Future<void> signInWithLine({String? returnPath}) async {
    signInCalls += 1;
    lastReturnPath = returnPath;
    if (signInError != null) throw signInError!;
    signedIn = true;
    controller.add(true);
  }

  @override
  Future<void> signOut() async {
    signedIn = false;
    controller.add(false);
  }
}

class _WidgetFinance implements FinanceRepository {
  _WidgetFinance({
    this.data = const AppData(),
    this.cloudExists = true,
    this.localCandidate,
    this.offline = false,
    this.migrationCompleter,
    this.migrationError,
  });

  AppData data;
  final bool cloudExists;
  AppData? localCandidate;
  final bool offline;
  final Completer<void>? migrationCompleter;
  final Object? migrationError;
  InitialMigrationAction? lastMigrationAction;
  int revision = 0;
  @override
  Future<SaveResult> clear() async {
    data = const AppData();
    return SaveResult(revision: ++revision, updatedAt: DateTime.now());
  }

  @override
  Future<FinanceSnapshot> load() async => FinanceSnapshot(
    data: data,
    revision: revision,
    cloudExists: cloudExists,
    localCandidate: localCandidate,
    isOffline: offline,
  );
  @override
  Future<SaveResult> save(AppData data) async {
    this.data = data;
    return SaveResult(revision: ++revision, updatedAt: DateTime.now());
  }

  @override
  Future<FinanceSnapshot> resolveInitialMigration(
    InitialMigrationAction action,
  ) async {
    lastMigrationAction = action;
    await migrationCompleter?.future;
    if (migrationError case final error?) throw error;
    if (action == InitialMigrationAction.uploadLocal ||
        action == InitialMigrationAction.replaceCloud) {
      data = localCandidate ?? data;
    }
    localCandidate = null;
    return load();
  }
}

class _WidgetCsv implements CsvExportService {
  @override
  Future<void> export(String fileName, List<List<Object?>> rows) async {}
}
