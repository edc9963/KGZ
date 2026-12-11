import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quick_ledger/presentation/theme.dart';
import 'package:quick_ledger/presentation/forui_theme.dart';
import 'package:quick_ledger/presentation/widgets/common.dart';

Widget _host(
  TextEditingController controller, {
  ValueChanged<String>? onChanged,
}) => MaterialApp(
  theme: buildAppTheme(Brightness.light),
  builder: kgzForuiBuilder,
  home: Scaffold(
    body: MoneyField(controller: controller, onChanged: onChanged),
  ),
);

void main() {
  testWidgets('desktop MoneyField accepts typed digits and filters letters', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final controller = TextEditingController();
    String? changed;
    await tester.pumpWidget(_host(controller, onChanged: (v) => changed = v));

    await tester.enterText(find.byType(TextField), '-12a3.5');
    await tester.pump();

    expect(controller.text, '-123.5');
    expect(changed, '-123.5');
    expect(find.text('小算盤'), findsNothing);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('desktop calculator opens from the suffix icon', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final controller = TextEditingController();
    await tester.pumpWidget(_host(controller));

    await tester.tap(find.bySemanticsLabel('小算盤'));
    await tester.pumpAndSettle();
    expect(find.text('小算盤'), findsOneWidget);
    debugDefaultTargetPlatformOverride = null;
  });

  testWidgets('calculator accepts numeric keypad input and Enter', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(_host(controller));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    for (final key in [
      LogicalKeyboardKey.numpad1,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpadAdd,
      LogicalKeyboardKey.numpad3,
      LogicalKeyboardKey.numpadMultiply,
      LogicalKeyboardKey.numpad2,
      LogicalKeyboardKey.numpadEnter,
    ]) {
      await tester.sendKeyEvent(key);
      await tester.pump();
    }
    await tester.pumpAndSettle();

    // (12 + 3) × 2, evaluated left to right like the on-screen keys.
    expect(controller.text, '30');
    expect(find.text('小算盤'), findsNothing);
  });

  testWidgets('calculator accepts main-row digits and Backspace', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(_host(controller));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();

    await tester.sendKeyEvent(LogicalKeyboardKey.digit4);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
    await tester.sendKeyEvent(LogicalKeyboardKey.digit6);
    await tester.sendKeyEvent(LogicalKeyboardKey.backspace);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();

    expect(controller.text, '45');
  });

  group('amount validation', () {
    test('rejects unreasonable amounts with a message', () {
      expect(validateMoneyInput(''), '請輸入金額');
      expect(validateMoneyInput('1.234'), '金額最多兩位小數');
      expect(validateMoneyInput('-5'), '金額不可為負數');
      expect(validateMoneyInput('0'), '金額需大於 0');
      expect(validateMoneyInput('0.00'), '金額需大於 0');
      expect(validateMoneyInput('123456789012345678901'), '金額過大');
      expect(validateMoneyInput('.'), '請輸入有效的金額');
    });

    test('accepts normal amounts, including thousands separators', () {
      expect(validateMoneyInput('80'), isNull);
      expect(validateMoneyInput('1,234.5'), isNull);
      expect(validateMoneyInput('999,999,999,999.99'), isNull);
      expect(validateMoneyInput('-5', allowNegative: true), isNull);
      expect(validateMoneyInput('', required: false), isNull);
    });
  });

  testWidgets('desktop typing groups thousands and blocks bad input', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        theme: buildAppTheme(Brightness.light),
        builder: kgzForuiBuilder,
        home: Scaffold(
          body: MoneyField(controller: controller, allowNegative: false),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField), '1234567.5');
    await tester.pump();
    expect(controller.text, '1,234,567.5');
    expect(parseMoney(controller.text), 123456750);

    // A third decimal, a minus sign and a 21-digit number are refused.
    await tester.enterText(find.byType(TextField), '1234567.555');
    await tester.pump();
    expect(controller.text, '1,234,567.5');
    await tester.enterText(find.byType(TextField), '-5');
    await tester.pump();
    expect(controller.text, '1,234,567.5');
    await tester.enterText(find.byType(TextField), '123456789012345678901');
    await tester.pump();
    expect(controller.text, '1,234,567.5');
    debugDefaultTargetPlatformOverride = null;
  });

  test('formatter keeps the caret next to the digit just typed', () {
    const formatter = MoneyInputFormatter();
    final result = formatter.formatEditUpdate(
      const TextEditingValue(
        text: '123',
        selection: TextSelection.collapsed(offset: 3),
      ),
      const TextEditingValue(
        text: '1234',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    expect(result.text, '1,234');
    expect(result.selection.baseOffset, 5);
  });
}
