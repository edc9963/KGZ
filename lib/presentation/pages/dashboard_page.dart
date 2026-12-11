import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../application/app_store.dart';
import '../../application/providers.dart';
import '../../domain/financial_reports.dart';
import '../../domain/models.dart';
import '../design_tokens.dart';
import '../transaction_display.dart';
import '../widgets/common.dart';

class DashboardPage extends ConsumerStatefulWidget {
  const DashboardPage({super.key});

  @override
  ConsumerState<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends ConsumerState<DashboardPage> {
  bool? _otherExpanded;

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(appStoreProvider);
    final settings = store.data.settings;
    final mask = settings.maskBalances;
    final width = MediaQuery.sizeOf(context).width;
    final desktop = width >= 1100;
    // Phones (top bar) and desktops (sidebar) already have a 隱藏金額
    // toggle in the app shell; only the tablet rail lacks one.
    final showMaskToggle = width >= 600 && width < 1024;
    _otherExpanded ??= false;
    final records = transactionDisplayRecords(store);
    // Each of these is read more than once below (net worth is itself built
    // from the deposit/investment/receivables/card figures, and the "其他
    // 財務摘要" section repeats several of them again), so they're computed
    // once here and reused instead of calling the store getter again at
    // each call site.
    final netWorth = store.netWorthMinor;
    final currentMonthIncome = store.currentMonthIncomeDefaultMinor;
    final currentMonthExpense = store.currentMonthExpenseDefaultMinor;
    final pendingCard = store.pendingCardDefaultMinor;
    final depositTotal = store.depositTotalMinor;
    final investmentValue = store.investmentValueMinor;
    final receivables = store.receivablesDefaultMinor;
    final collectionResult = store.currentMonthCollectionResultDefaultMinor;
    final currency = settings.defaultCurrency;
    final now = DateTime.now();
    final monthBalance = currentMonthIncome - currentMonthExpense;
    final spentRatio = currentMonthIncome <= 0
        ? (currentMonthExpense > 0 ? 1.0 : 0.0)
        : currentMonthExpense / currentMonthIncome;
    final daysInMonth = DateTime(now.year, now.month + 1, 0).day;
    final daysLeft = daysInMonth - now.day;
    // Pace figures that the hero doesn't already show: the average spend per
    // elapsed day, and where the month lands if that pace holds.
    final dailyExpense = currentMonthExpense ~/ now.day;
    final projectedExpense = dailyExpense * daysInMonth;
    final spentPercent = (spentRatio * 100).round();
    final monthSpending = <String, int>{};
    for (final record in records) {
      if (record.isIncome ||
          record.currency != currency ||
          record.date.year != now.year ||
          record.date.month != now.month) {
        continue;
      }
      monthSpending.update(
        record.category,
        (value) => value + record.amountMinor,
        ifAbsent: () => record.amountMinor,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          dockAction: false,
          title: '財務總覽',
          subtitle: DateFormat('yyyy 年 M 月', 'zh_TW').format(DateTime.now()),
          action: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (showMaskToggle)
                FTooltip(
                  tipBuilder: (context, _) => Text(mask ? '顯示金額' : '隱藏金額'),
                  child: FButton.icon(
                    variant: FButtonVariant.secondary,
                    onPress: () => store.updateSettings(
                      settings.copyWith(maskBalances: !mask),
                    ),
                    semanticsLabel: mask ? '顯示金額' : '隱藏金額',
                    child: Icon(
                      mask
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                    ),
                  ),
                ),
              if (desktop) ...[
                if (showMaskToggle) const SizedBox(width: AppGap.md),
                FButton(
                  mainAxisSize: MainAxisSize.min,
                  onPress: store.canWrite
                      ? () => context.go('/expenses?create=expense')
                      : null,
                  prefix: const Icon(Icons.add),
                  child: const Text('記一筆'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: AppGap.xxl),
        if (store.currenciesMissingFx.isNotEmpty) ...[
          InfoNote(
            '缺少 ${store.currenciesMissingFx.join('、')} 對 '
            '${settings.defaultCurrency} 匯率，相關資產未納入總額。',
            warn: true,
            icon: Icons.currency_exchange,
          ),
          const SizedBox(height: AppGap.lg),
        ],
        // Figma "本月剩餘預算" hero: this month's income minus spending, how
        // much of the income is already spent, and the days left.
        HeroMetricCard(
          label: '本月結餘',
          value: moneyText(monthBalance, currency: currency, mask: mask),
          badge: StatusPill(
            spentRatio <= .8 ? '● 節奏良好' : '● 支出偏高',
            tone: spentRatio <= .8 ? PillTone.ok : PillTone.warn,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text(
                    // Spending is measured against this month's income (there
                    // is no budget setting), so say so — a bare "已花費 151%"
                    // didn't tell what it was a percentage of.
                    currentMonthIncome <= 0
                        ? '本月尚無收入'
                        : spentPercent > 100
                        ? '支出為收入的 $spentPercent%（超出 ${spentPercent - 100}%）'
                        : '支出為收入的 $spentPercent%',
                    style: TextStyle(
                      color: context.colors.textMuted,
                      fontSize: AppFontSize.small,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '距月底 $daysLeft 天',
                    style: TextStyle(
                      color: context.colors.textMuted,
                      fontSize: AppFontSize.small,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppGap.sm),
              KgzProgressBar(
                value: spentRatio,
                color: spentRatio > .8 ? context.colors.chartA : null,
              ),
              const SizedBox(height: AppGap.md),
              Row(
                children: [
                  Expanded(
                    child: _HeroFigure(
                      label: '收入',
                      value:
                          '+ ${moneyText(currentMonthIncome, currency: currency, mask: mask)}',
                      color: context.colors.income,
                    ),
                  ),
                  _HeroFigure(
                    label: '支出',
                    value:
                        '− ${moneyText(currentMonthExpense, currency: currency, mask: mask)}',
                    color: context.colors.expense,
                    end: true,
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: AppGap.md),
        ResponsiveGrid(
          minWidth: 160,
          spacing: 12,
          children: [
            SummaryCard(
              label: '淨資產',
              value: moneyText(
                netWorth,
                currency: settings.defaultCurrency,
                mask: mask,
              ),
              compactValue: compactMoneyText(
                netWorth,
                currency: settings.defaultCurrency,
                mask: mask,
              ),
              icon: Icons.auto_graph_rounded,
              tone: context.colors.assetFigure,
              onTap: () => context.go('/reports'),
            ),
            SummaryCard(
              label: '日均支出',
              value: moneyText(
                dailyExpense,
                currency: settings.defaultCurrency,
                mask: mask,
              ),
              compactValue: compactMoneyText(
                dailyExpense,
                currency: settings.defaultCurrency,
                mask: mask,
              ),
              caption: '本月前 ${now.day} 天平均',
              icon: Icons.today_outlined,
              tone: context.colors.expense,
              onTap: () => context.go('/expenses'),
            ),
            SummaryCard(
              label: '月底預估支出',
              value: moneyText(
                projectedExpense,
                currency: settings.defaultCurrency,
                mask: mask,
              ),
              compactValue: compactMoneyText(
                projectedExpense,
                currency: settings.defaultCurrency,
                mask: mask,
              ),
              caption: currentMonthIncome > 0 &&
                      projectedExpense > currentMonthIncome
                  ? '照目前速度會超出收入'
                  : '照目前速度推估',
              icon: Icons.query_stats_rounded,
              tone: currentMonthIncome > 0 &&
                      projectedExpense > currentMonthIncome
                  ? context.colors.warn
                  : context.colors.text,
              onTap: () => context.go('/reports'),
            ),
            SummaryCard(
              label: '信用卡待繳',
              value: moneyText(
                pendingCard,
                currency: settings.defaultCurrency,
                mask: mask,
              ),
              compactValue: compactMoneyText(
                pendingCard,
                currency: settings.defaultCurrency,
                mask: mask,
              ),
              icon: Icons.credit_card_outlined,
              tone: context.colors.liability,
              onTap: () => context.go('/cards'),
            ),
          ],
        ),
        const SizedBox(height: AppGap.md),
        _SpendingCard(store: store, spending: monthSpending, mask: mask),
        const SizedBox(height: AppGap.md),
        KgzCollapsibleCard(
          title: '其他財務摘要',
          subtitle: '存款、投資、代墊與代收結果',
          initiallyExpanded: _otherExpanded!,
          onExpansionChanged: (expanded) => _otherExpanded = expanded,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ResponsiveGrid(
                minWidth: 180,
                spacing: 12,
                children: [
                  SummaryCard(
                    label: '存款合計',
                    value: moneyText(
                      depositTotal,
                      currency: settings.defaultCurrency,
                      mask: mask,
                    ),
                    compactValue: compactMoneyText(
                      depositTotal,
                      currency: settings.defaultCurrency,
                      mask: mask,
                    ),
                    icon: Icons.account_balance_wallet_outlined,
                    tone: context.colors.assetFigure,
                    onTap: () => context.go('/accounts'),
                  ),
                  SummaryCard(
                    label: '投資現值',
                    value: moneyText(
                      investmentValue,
                      currency: settings.defaultCurrency,
                      mask: mask,
                    ),
                    compactValue: compactMoneyText(
                      investmentValue,
                      currency: settings.defaultCurrency,
                      mask: mask,
                    ),
                    icon: Icons.trending_up_rounded,
                    tone: context.colors.assetFigure,
                    onTap: () => context.go('/investments'),
                  ),
                  SummaryCard(
                    label: '代墊應收款',
                    value: moneyText(
                      receivables,
                      currency: settings.defaultCurrency,
                      mask: mask,
                    ),
                    compactValue: compactMoneyText(
                      receivables,
                      currency: settings.defaultCurrency,
                      mask: mask,
                    ),
                    icon: Icons.handshake_outlined,
                    tone: context.colors.warn,
                    onTap: () => context.go('/orders'),
                  ),
                  SummaryCard(
                    label: collectionResult >= 0 ? '本月代收收益' : '本月代收損失',
                    value: moneyText(
                      collectionResult.abs(),
                      currency: settings.defaultCurrency,
                      mask: mask,
                    ),
                    compactValue: compactMoneyText(
                      collectionResult.abs(),
                      currency: settings.defaultCurrency,
                      mask: mask,
                    ),
                    icon: collectionResult >= 0
                        ? Icons.trending_up
                        : Icons.trending_down,
                    tone: collectionResult >= 0
                        ? context.colors.income
                        : context.colors.expense,
                    onTap: () => context.go('/orders'),
                  ),
                ],
              ),
              Align(
                alignment: Alignment.centerRight,
                child: FButton(
                  variant: FButtonVariant.ghost,
                  mainAxisSize: MainAxisSize.min,
                  onPress: () => context.go('/reports'),
                  prefix: const Icon(
                    Icons.insert_chart_outlined_rounded,
                  ),
                  child: const Text('查看完整報表'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: AppGap.md),
        LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 850;
            final reminder = _ReminderCard(
              reminders: store.reminders,
              onAcknowledge: store.canWrite
                  ? (billId) => store.acknowledgeBillReminder(billId)
                  : null,
            );
            final activity = _RecentActivityCard(records: records, mask: mask);
            if (!wide) {
              return Column(
                children: [reminder, const SizedBox(height: AppGap.lg), activity],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 4, child: reminder),
                const SizedBox(width: AppGap.lg),
                Expanded(flex: 6, child: activity),
              ],
            );
          },
        ),
        if (store.data.accounts.isEmpty) ...[
          const SizedBox(height: AppGap.xl),
          KgzCard(
            color: context.colors.assetPale,
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Icon(
                    Icons.tips_and_updates_outlined,
                    color: context.colors.asset,
                  ),
                  const SizedBox(width: AppGap.lg),
                  const Expanded(child: Text('新增第一個帳戶，開始掌握收支與資產。')),
                  FButton(
                    mainAxisSize: MainAxisSize.min,
                    onPress: () => context.go('/accounts'),
                    child: const Text('新增帳戶'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _RecentActivityCard extends StatelessWidget {
  const _RecentActivityCard({required this.records, required this.mask});

  final List<TransactionDisplayRecord> records;
  final bool mask;

  @override
  Widget build(BuildContext context) => SectionCard(
    title: '最近紀錄',
    actionLabel: '查看全部',
    onAction: () => context.go('/expenses'),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (records.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 32),
            child: Center(child: Text('還沒有收支紀錄')),
          )
        else
          for (final (index, record) in records.take(5).indexed) ...[
            if (index > 0) const KgzListDivider(indent: 52, endIndent: 0),
            KgzListRow(
              padding: const EdgeInsets.symmetric(vertical: 10),
              prefix: CategoryAvatar(category: record.category),
              title: Row(
                children: [
                  Flexible(
                    child: Text(
                      record.item,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: AppGap.sm),
                  CategoryBadge(category: record.category),
                ],
              ),
              subtitle: Text(dateText(record.date)),
              suffix: Text(
                '${record.isIncome ? '+' : '-'}${moneyText(record.amountMinor, currency: record.currency, mask: mask)}',
                style: TextStyle(
                  fontWeight: FontWeight.w800,
                  color: record.isIncome
                      ? context.colors.income
                      : context.colors.expense,
                ),
              ),
            ),
          ],
      ],
    ),
  );
}

class _ReminderCard extends StatelessWidget {
  const _ReminderCard({required this.reminders, this.onAcknowledge});
  final List<ReminderItem> reminders;
  // Called with a reminder's `billId` when the user confirms they've seen
  // it; null while the user can't write (read-only session).
  final ValueChanged<String>? onAcknowledge;

  @override
  Widget build(BuildContext context) => SectionCard(
    title: '今日待處理',
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (reminders.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Row(
              children: [
                Icon(Icons.check_circle_outline, color: context.colors.income),
                const SizedBox(width: AppGap.md),
                const Text('今天沒有待處理提醒'),
              ],
            ),
          )
        else
          for (final reminder in reminders)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: KgzCard(
                color: reminder.isWarning
                    ? context.colors.warnPale
                    : context.colors.accentPale,
                child: Semantics(
                  button: true,
                  label: '前往處理${reminder.title}',
                  child: FTappable(
                    onPress: () => context.go(switch (reminder.destination) {
                      ReminderDestination.cards => '/cards',
                      ReminderDestination.expenses => '/expenses',
                    }),
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Row(
                        children: [
                          Icon(
                            reminder.isWarning
                                ? Icons.warning_amber_rounded
                                : Icons.notifications_none,
                            color: reminder.isWarning
                                ? context.colors.warn
                                : context.colors.accent,
                          ),
                          const SizedBox(width: AppGap.md),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  reminder.title,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                Text(reminder.subtitle),
                                if (reminder.isWarning)
                                  Text(
                                    '扣款帳戶餘額可能不足',
                                    style: TextStyle(
                                      color: context.colors.warn,
                                      fontSize: AppFontSize.caption,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (reminder.billId != null && onAcknowledge != null)
                            FTooltip(
                              tipBuilder: (context, _) => Text('已確認，這筆帳單不用再提醒'),
                              child: FButton.icon(
                                variant: FButtonVariant.ghost,
                                onPress: () => onAcknowledge!(reminder.billId!),
                                semanticsLabel: '已確認，這筆帳單不用再提醒',
                                child: const Icon(Icons.check_circle_outline),
                              ),
                            ),
                          const Icon(Icons.chevron_right),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
      ],
    ),
  );
}

/// Small label + colored figure under the dashboard hero's progress bar.
class _HeroFigure extends StatelessWidget {
  const _HeroFigure({
    required this.label,
    required this.value,
    required this.color,
    this.end = false,
  });

  final String label;
  final String value;
  final Color color;
  final bool end;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: TextStyle(color: context.colors.textMuted, fontSize: AppFontSize.caption),
      ),
      Text(
        value,
        style: TextStyle(
          color: color,
          fontWeight: FontWeight.w800,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    ],
  );
}

/// Figma "支出分析": a donut of this month's spending by category group
/// beside a bar per group, in the same groups and colors as the 報表 pie.
class _SpendingCard extends StatelessWidget {
  const _SpendingCard({
    required this.store,
    required this.spending,
    required this.mask,
  });

  final AppStore store;
  final Map<String, int> spending;
  final bool mask;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final slices = expenseGroupSlices(spending);
    final total = slices.fold<int>(0, (sum, item) => sum + item.amountMinor);
    final largest = slices.fold<int>(
      0,
      (most, item) => math.max(most, item.amountMinor),
    );
    return SectionCard(
      title: '支出分析',
      actionLabel: '本月',
      onAction: () => context.go('/reports'),
      child: total <= 0
          ? Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  '本月還沒有支出',
                  style: TextStyle(color: colors.textMuted),
                ),
              ),
            )
          : Row(
              children: [
                SizedBox.square(
                  dimension: 120,
                  child: CustomPaint(
                    painter: _DonutPainter([
                      for (final slice in slices)
                        (
                          slice.amountMinor / total,
                          expenseSliceColor(store, slice.label, colors),
                        ),
                    ]),
                    child: Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            slices.first.label,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: AppFontSize.small,
                            ),
                          ),
                          Text(
                            '${(slices.first.amountMinor * 100 / total).round()}%',
                            style: const TextStyle(
                              fontWeight: FontWeight.w900,
                              fontSize: AppFontSize.body,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: AppGap.xl),
                Expanded(
                  child: Column(
                    children: [
                      for (final slice in slices)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            children: [
                              SizedBox(
                                width: 56,
                                child: Text(
                                  slice.label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: AppFontSize.small),
                                ),
                              ),
                              Expanded(
                                child: KgzProgressBar(
                                  value: slice.amountMinor / largest,
                                  height: 8,
                                  color: expenseSliceColor(
                                    store,
                                    slice.label,
                                    colors,
                                  ),
                                ),
                              ),
                              const SizedBox(width: AppGap.md),
                              Text(
                                mask
                                    ? '••••'
                                    : '${(slice.amountMinor * 100 / total).round()}%',
                                style: const TextStyle(
                                  fontSize: AppFontSize.small,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.parts);

  /// Each slice's share of the whole ring and its color; the shares add up to
  /// 1, so the ring is always closed.
  final List<(double, Color)> parts;

  @override
  void paint(Canvas canvas, Size size) {
    const stroke = 18.0;
    final rect = (Offset.zero & size).deflate(stroke / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke;
    // A hairline between slices; a lone slice has no neighbour to part from.
    final gap = parts.length > 1 ? .04 : 0.0;
    var start = -math.pi / 2;
    for (final (fraction, color) in parts) {
      final sweep = fraction * math.pi * 2;
      canvas.drawArc(
        rect,
        start,
        math.max(sweep - gap, .01),
        false,
        paint..color = color,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter oldDelegate) =>
      !listEquals(oldDelegate.parts, parts);
}
