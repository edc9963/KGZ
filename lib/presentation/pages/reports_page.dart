import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../application/providers.dart';
import '../../domain/financial_reports.dart';
import '../design_tokens.dart';
import '../transaction_display.dart';
import '../widgets/common.dart';

enum _ReportTab { summary, balance, profitLoss, cashFlow }

/// How the 期間支出分析 pie groups the period's expenses.
enum _ExpenseGrouping { category, payment }

enum _PeriodPreset {
  currentMonth,
  recentSixMonths,
  previousMonth,
  currentYear,
  previousYear,
  custom,
}

class ReportsPage extends ConsumerStatefulWidget {
  const ReportsPage({super.key});

  @override
  ConsumerState<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends ConsumerState<ReportsPage> {
  _ReportTab _tab = _ReportTab.summary;
  _PeriodPreset _preset = _PeriodPreset.currentMonth;
  int _assetTouched = -1;
  int _expenseTouched = -1;

  /// Label of the expense slice (a category or a payment method, per
  /// [_expenseGrouping]) whose transactions are listed under the pie chart
  /// (null = nothing selected).
  String? _expenseSelected;
  _ExpenseGrouping _expenseGrouping = _ExpenseGrouping.category;
  late DateTime _customStart;
  late DateTime _customEnd;

  @override
  void initState() {
    super.initState();
    final now = DateTime.now();
    _customStart = DateTime(now.year, now.month, 1);
    _customEnd = now;
  }

  ReportPeriod get _period {
    final now = DateTime.now();
    return switch (_preset) {
      _PeriodPreset.currentMonth => ReportPeriod(
        start: DateTime(now.year, now.month, 1),
        end: now,
      ),
      _PeriodPreset.recentSixMonths => ReportPeriod(
        start: DateTime(now.year, now.month - 5, 1),
        end: now,
      ),
      _PeriodPreset.previousMonth => ReportPeriod(
        start: DateTime(now.year, now.month - 1, 1),
        end: DateTime(now.year, now.month, 1).subtract(const Duration(days: 1)),
      ),
      _PeriodPreset.currentYear => ReportPeriod(
        start: DateTime(now.year, 1, 1),
        end: now,
      ),
      _PeriodPreset.previousYear => ReportPeriod(
        start: DateTime(now.year - 1, 1, 1),
        end: DateTime(now.year - 1, 12, 31),
      ),
      _PeriodPreset.custom => ReportPeriod(
        start: _customStart,
        end: _customEnd,
      ),
    };
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(appStoreProvider);
    final service = FinancialReportService(
      store.data,
      liveNetWorth: store.netWorthBreakdown,
    );
    final snapshot = service.build(_period);
    final netWorthTrend = service.netWorthTrend(_period.end);
    final currency = store.data.settings.defaultCurrency;
    final mask = store.data.settings.maskBalances;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PageHeader(
          dockAction: false,
          title: '財務報表',
          action: FTooltip(
            tipBuilder: (context, _) => Text(mask ? '顯示金額' : '隱藏金額'),
            child: FButton.icon(
              variant: FButtonVariant.secondary,
              onPress: () => store.updateSettings(
                store.data.settings.copyWith(maskBalances: !mask),
              ),
              semanticsLabel: mask ? '顯示金額' : '隱藏金額',
              child: Icon(
                mask
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
          ),
        ),
        const SizedBox(height: AppGap.xl),
        _periodControls(),
        const SizedBox(height: AppGap.lg),
        LayoutBuilder(
          builder: (context, constraints) => KgzTabBar<_ReportTab>(
            tabs: const [
              (_ReportTab.summary, '總覽', null),
              (_ReportTab.balance, '資產負債', null),
              (_ReportTab.profitLoss, '收支損益', null),
              (_ReportTab.cashFlow, '現金流', null),
            ],
            selected: _tab,
            onSelected: (value) => setState(() => _tab = value),
          ),
        ),
        if (snapshot.issues.isNotEmpty) ...[
          const SizedBox(height: AppGap.lg),
          _issues(snapshot),
        ],
        const SizedBox(height: AppGap.xl),
        switch (_tab) {
          _ReportTab.summary => _summary(
            snapshot,
            netWorthTrend,
            currency,
            mask,
          ),
          _ReportTab.balance => _balanceSheet(snapshot, currency, mask),
          _ReportTab.profitLoss => _profitLoss(snapshot, currency, mask),
          _ReportTab.cashFlow => _cashFlow(snapshot, currency, mask),
        },
        const SizedBox(height: AppGap.lg),
        FAccordion(
          children: [
            FAccordionItem(
              title: Text('報表說明'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text('供個人財務管理使用，非 IFRS／GAAP 法定財報。'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _periodControls() => LayoutBuilder(
    builder: (context, constraints) {
      final mobile = constraints.maxWidth < AppBreakpoints.mobile;
      // forui select rather than Material's DropdownMenu: the app shell has
      // no Material ancestor, so the DropdownMenu's TextField asserted
      // whenever 報表 was the first page shown (direct link / refresh).
      final periodMenu = SizedBox(
        width: mobile ? constraints.maxWidth : 220,
        child: KgzSelect<_PeriodPreset>(
          value: _preset,
          label: const Text('報表期間'),
          items: const [
            KgzSelectItem(_PeriodPreset.currentMonth, '本月'),
            KgzSelectItem(_PeriodPreset.recentSixMonths, '近 6 個月'),
            KgzSelectItem(_PeriodPreset.previousMonth, '上月'),
            KgzSelectItem(_PeriodPreset.currentYear, '今年'),
            KgzSelectItem(_PeriodPreset.previousYear, '去年'),
            KgzSelectItem(_PeriodPreset.custom, '自訂期間'),
          ],
          onChanged: (value) {
            if (value != null) setState(() => _preset = value);
          },
        ),
      );
      final startButton = FButton(
        variant: FButtonVariant.outline,
        mainAxisSize: MainAxisSize.min,
        onPress: () => _pickDate(start: true),
        prefix: const Icon(Icons.calendar_today_outlined),
        child: Text('起 ${dateText(_customStart)}'),
      );
      final endButton = FButton(
        variant: FButtonVariant.outline,
        mainAxisSize: MainAxisSize.min,
        onPress: () => _pickDate(start: false),
        prefix: const Icon(Icons.event_outlined),
        child: Text('迄 ${dateText(_customEnd)}'),
      );
      final cutoff = Text(
        '資產負債截止 ${dateText(_period.end)}',
        style: TextStyle(color: context.colors.textMuted),
      );
      if (!mobile) {
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            periodMenu,
            if (_preset == _PeriodPreset.custom) startButton,
            if (_preset == _PeriodPreset.custom) endButton,
            cutoff,
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          periodMenu,
          if (_preset == _PeriodPreset.custom) ...[
            const SizedBox(height: AppGap.md),
            if (constraints.maxWidth >= 300)
              Row(
                children: [
                  Expanded(child: startButton),
                  const SizedBox(width: AppGap.md),
                  Expanded(child: endButton),
                ],
              )
            else ...[
              startButton,
              const SizedBox(height: AppGap.md),
              endButton,
            ],
          ],
          const SizedBox(height: AppGap.sm),
          cutoff,
        ],
      );
    },
  );

  Future<void> _pickDate({required bool start}) async {
    final initial = start ? _customStart : _customEnd;
    final picked = await showKgzDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(2000),
      lastDate: DateTime.now().add(const Duration(days: 365)),
    );
    if (picked == null) return;
    setState(() {
      if (start) {
        _customStart = picked;
        if (_customEnd.isBefore(picked)) _customEnd = picked;
      } else {
        _customEnd = picked;
        if (_customStart.isAfter(picked)) _customStart = picked;
      }
    });
  }

  // A dedicated caution amber, distinct from the liability tone (used for
  // actual liability amounts) — lightened in dark mode for legibility, and
  // its card background blended against the current surface instead of a
  // hardcoded pale hex, so it stays readable in both themes.
  Widget _issues(FinancialReportSnapshot snapshot) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final warning = isDark ? const Color(0xFFE0B34D) : context.colors.warn;
    return KgzCard(
      color: Color.alphaBlend(
        warning.withValues(alpha: .14),
        context.colors.surface,
      ),
      child: FAccordion(
        children: [
          FAccordionItem(
            title: Row(
              children: [
                Icon(Icons.info_outline, color: warning),
                const SizedBox(width: AppGap.md),
                Expanded(child: Text('有 ${snapshot.issues.length} 項估值或資料品質提示')),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final issue in snapshot.issues)
                  FItem(
                    prefix: const Icon(Icons.circle, size: 8),
                    title: Text(issue.message),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _summary(
    FinancialReportSnapshot data,
    List<NetWorthTrendPoint> netWorthTrend,
    String currency,
    bool mask,
  ) => Column(
    children: [
      HeroMetricCard(
        label: '淨資產',
        value: moneyText(data.netWorth, currency: currency, mask: mask),
        compactValue: compactMoneyText(
          data.netWorth,
          currency: currency,
          mask: mask,
        ),
        icon: Icons.account_balance_wallet_outlined,
        tone: context.colors.assetFigure,
      ),
      const SizedBox(height: AppGap.md),
      ResponsiveGrid(
        children: [
          SummaryCard(
            label: '本期收入',
            value: moneyText(data.totalIncome, currency: currency, mask: mask),
            compactValue: compactMoneyText(
              data.totalIncome,
              currency: currency,
              mask: mask,
            ),
            icon: Icons.south_west_rounded,
            tone: context.colors.income,
          ),
          SummaryCard(
            label: '本期支出',
            value: moneyText(
              data.totalExpenses,
              currency: currency,
              mask: mask,
            ),
            compactValue: compactMoneyText(
              data.totalExpenses,
              currency: currency,
              mask: mask,
            ),
            icon: Icons.north_east_rounded,
            tone: context.colors.expense,
          ),
          SummaryCard(
            label: '本期餘絀',
            value: moneyText(data.netIncome, currency: currency, mask: mask),
            compactValue: compactMoneyText(
              data.netIncome,
              currency: currency,
              mask: mask,
            ),
            icon: Icons.balance_outlined,
            tone: data.netIncome >= 0
                ? context.colors.asset
                : context.colors.expense,
          ),
        ],
      ),
      const SizedBox(height: AppGap.lg),
      // 期間支出分析 (with the tap-to-expand transaction list) comes before the
      // 淨資產趨勢 chart.
      LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final byPayment = _expenseGrouping == _ExpenseGrouping.payment;
          final charts = <Widget>[
            _pieCard(
              '期間支出分析',
              byPayment ? data.paymentAllocation : data.expenseAllocation,
              currency,
              mask,
              asset: false,
              byPayment: byPayment,
              headerAction: SizedBox(
                width: 210,
                child: KgzTabBar<_ExpenseGrouping>(
                  tabs: const [
                    (_ExpenseGrouping.category, '類別', null),
                    (_ExpenseGrouping.payment, '支付方式', null),
                  ],
                  selected: _expenseGrouping,
                  onSelected: (value) => setState(() {
                    _expenseGrouping = value;
                    _expenseSelected = null;
                    _expenseTouched = -1;
                  }),
                ),
              ),
              details: byPayment ? data.paymentDetails : data.expenseDetails,
              selectedLabel: _expenseSelected,
              onSelect: (label) => setState(
                () =>
                    _expenseSelected = _expenseSelected == label ? null : label,
              ),
            ),
            _cashFlowCard(data, currency, mask),
          ];
          return wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: charts[0]),
                    const SizedBox(width: AppGap.lg),
                    Expanded(child: charts[1]),
                  ],
                )
              : Column(
                  children: [
                    charts[0],
                    const SizedBox(height: AppGap.lg),
                    charts[1],
                  ],
                );
        },
      ),
      const SizedBox(height: AppGap.lg),
      LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final charts = <Widget>[
            _netWorthCard(netWorthTrend, currency, mask),
            _pieCard('資產配置', data.assetAllocation, currency, mask, asset: true),
          ];
          return wide
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: charts[0]),
                    const SizedBox(width: AppGap.lg),
                    Expanded(child: charts[1]),
                  ],
                )
              : Column(
                  children: [
                    charts[0],
                    const SizedBox(height: AppGap.lg),
                    charts[1],
                  ],
                );
        },
      ),
      const SizedBox(height: AppGap.lg),
      _barCard(
        data.monthlyTrend.length <= 6
            ? data.monthlyTrend
            : data.monthlyTrend.sublist(data.monthlyTrend.length - 6),
        currency,
        mask,
      ),
    ],
  );

  Widget _netWorthCard(
    List<NetWorthTrendPoint> points,
    String currency,
    bool mask,
  ) {
    final values = points.map((item) => item.amountMinor.toDouble()).toList();
    final rawMin = values.isEmpty
        ? 0.0
        : values.reduce((a, b) => a < b ? a : b);
    final rawMax = values.isEmpty
        ? 1.0
        : values.reduce((a, b) => a > b ? a : b);
    final spread = (rawMax - rawMin).abs();
    final padding = spread == 0 ? rawMax.abs() * .1 + 1 : spread * .15;
    return KgzCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (context, constraints) {
                final title = Text(
                  '淨資產趨勢',
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                );
                final latest = points.isEmpty
                    ? null
                    : Text(
                        constraints.maxWidth < AppBreakpoints.mobile
                            ? compactMoneyText(
                                points.last.amountMinor,
                                currency: currency,
                                mask: mask,
                              )
                            : moneyText(
                                points.last.amountMinor,
                                currency: currency,
                                mask: mask,
                              ),
                        style: TextStyle(
                          color: context.colors.asset,
                          fontWeight: FontWeight.w800,
                        ),
                      );
                if (constraints.maxWidth < AppBreakpoints.mobile) {
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      title,
                      if (latest != null) ...[
                        const SizedBox(height: AppGap.xs),
                        latest,
                      ],
                    ],
                  );
                }
                return Row(
                  children: [title, const Spacer(), if (latest != null) latest],
                );
              },
            ),
            const SizedBox(height: AppGap.sm),
            Row(
              children: [
                Icon(Icons.circle, color: context.colors.asset, size: 10),
                const SizedBox(width: AppGap.sm),
                Text(
                  '資產扣除負債',
                  style: TextStyle(color: context.colors.textMuted),
                ),
              ],
            ),
            const SizedBox(height: AppGap.lg),
            Semantics(
              label:
                  '近 6 個月淨資產：${points.map((item) => '${item.month.month} 月 ${moneyText(item.amountMinor, currency: currency, mask: mask)}').join('，')}',
              child: SizedBox(
                height: MediaQuery.sizeOf(context).width < AppBreakpoints.mobile
                    ? 240
                    : 300,
                child: LineChart(
                  LineChartData(
                    minX: 0,
                    maxX: (points.length - 1).clamp(1, 100).toDouble(),
                    minY: rawMin - padding,
                    maxY: rawMax + padding,
                    gridData: const FlGridData(
                      show: true,
                      drawVerticalLine: false,
                    ),
                    borderData: FlBorderData(show: false),
                    lineTouchData: LineTouchData(enabled: !mask),
                    titlesData: FlTitlesData(
                      topTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      rightTitles: const AxisTitles(
                        sideTitles: SideTitles(showTitles: false),
                      ),
                      leftTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: !mask,
                          reservedSize: 54,
                          getTitlesWidget: (value, meta) => Text(
                            NumberFormat.compact(
                              locale: 'zh_TW',
                            ).format(value / 100),
                            style: const TextStyle(fontSize: 10),
                          ),
                        ),
                      ),
                      bottomTitles: AxisTitles(
                        sideTitles: SideTitles(
                          showTitles: true,
                          getTitlesWidget: (value, meta) {
                            final index = value.toInt();
                            if (index < 0 || index >= points.length) {
                              return const SizedBox.shrink();
                            }
                            return Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: Text(
                                '${points[index].month.month}月',
                                style: const TextStyle(
                                  fontSize: AppFontSize.micro,
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ),
                    lineBarsData: [
                      LineChartBarData(
                        spots: [
                          for (var i = 0; i < points.length; i++)
                            FlSpot(
                              i.toDouble(),
                              points[i].amountMinor.toDouble(),
                            ),
                        ],
                        color: context.colors.asset,
                        barWidth: 3,
                        isCurved: false,
                        dotData: const FlDotData(show: true),
                        belowBarData: BarAreaData(
                          show: true,
                          color: context.colors.assetPale.withValues(alpha: .7),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _cashFlowCard(
    FinancialReportSnapshot data,
    String currency,
    bool mask,
  ) {
    int total(List<StatementLine> lines) =>
        lines.fold(0, (sum, line) => sum + line.amountMinor);
    final rows = <(String, int, Color)>[
      ('營業活動', total(data.operatingCashFlow), context.colors.income),
      ('投資活動', total(data.investingCashFlow), context.colors.chartB),
      ('融資活動', total(data.financingCashFlow), context.colors.liability),
      ('其他活動', total(data.otherCashFlow) + data.fxEffect, context.colors.warn),
    ];
    final maxAmount = rows.fold<int>(
      1,
      (value, row) => row.$2.abs() > value ? row.$2.abs() : value,
    );
    final mobile = MediaQuery.sizeOf(context).width < AppBreakpoints.mobile;
    return KgzCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '現金流摘要',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppGap.xxl),
            for (final row in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 18),
                child: Row(
                  children: [
                    SizedBox(width: mobile ? 64 : 74, child: Text(row.$1)),
                    SizedBox(width: mobile ? 8 : 10),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, constraints) => Align(
                          alignment: Alignment.centerLeft,
                          child: Container(
                            height: 12,
                            width:
                                constraints.maxWidth * row.$2.abs() / maxAmount,
                            decoration: BoxDecoration(
                              color: row.$3,
                              borderRadius: BorderRadius.circular(AppRadius.xs),
                            ),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: mobile ? 8 : 12),
                    SizedBox(
                      width: mobile ? 82 : 112,
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerRight,
                        child: Text(
                          mask
                              ? '$currency ••••••'
                              : '${row.$2 >= 0 ? '+' : '-'}${mobile ? compactMoneyText(row.$2.abs(), currency: currency) : moneyText(row.$2.abs(), currency: currency)}',
                          textAlign: TextAlign.end,
                          maxLines: 1,
                          style: TextStyle(
                            color: row.$2 >= 0
                                ? context.colors.income
                                : context.colors.expense,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            FDivider(),
            FItem(
              title: const Text(
                '本期現金變動',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              suffix: SizedBox(
                width: mobile ? 140 : 200,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerRight,
                  child: Text(
                    moneyText(data.cashChange, currency: currency, mask: mask),
                    maxLines: 1,
                    style: TextStyle(
                      color: data.cashChange >= 0
                          ? context.colors.asset
                          : context.colors.expense,
                      fontSize: 18,
                      fontWeight: FontWeight.w900,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _pieCard(
    String title,
    List<ChartSlice> slices,
    String currency,
    bool mask, {
    required bool asset,
    bool byPayment = false,
    Widget? headerAction,
    Map<String, List<ExpenseDetail>> details = const {},
    String? selectedLabel,
    ValueChanged<String>? onSelect,
  }) {
    // Asset and payment-method slices use the theme's pie palette; each
    // slice's percentage label picks white or dark text to suit its fill
    // (see titleStyle below).
    final assetColors = pieChartPalette(context);
    Color sliceColor(int index) {
      if (asset || byPayment) return assetColors[index % assetColors.length];
      return expenseSliceColor(
        ref.read(appStoreProvider),
        slices[index].label,
        context.colors,
      );
    }

    final total = slices.fold(0, (sum, item) => sum + item.amountMinor);
    final touched = asset ? _assetTouched : _expenseTouched;
    // Index of the slice whose transactions are currently expanded (a period
    // change can drop the selected category, in which case nothing is shown).
    final selected = selectedLabel == null
        ? -1
        : slices.indexWhere((slice) => slice.label == selectedLabel);
    Widget chart() => PieChart(
      PieChartData(
        centerSpaceRadius: 44,
        sectionsSpace: 2,
        pieTouchData: PieTouchData(
          touchCallback: (event, response) {
            final index = response?.touchedSection?.touchedSectionIndex ?? -1;
            if (onSelect != null &&
                event is FlTapUpEvent &&
                index >= 0 &&
                index < slices.length) {
              onSelect(slices[index].label);
            }
            final next = event.isInterestedForInteractions ? index : -1;
            if (next == touched) return;
            setState(() {
              if (asset) {
                _assetTouched = next;
              } else {
                _expenseTouched = next;
              }
            });
          },
        ),
        sections: [
          for (var i = 0; i < slices.length; i++)
            PieChartSectionData(
              color: sliceColor(i),
              value: slices[i].amountMinor.toDouble(),
              radius: touched == i || selected == i ? 80 : 72,
              title: '${(slices[i].amountMinor / total * 100).round()}%',
              titleStyle: TextStyle(
                color: pieLabelColor(sliceColor(i)),
                fontWeight: FontWeight.w800,
                fontSize: AppFontSize.caption,
              ),
            ),
        ],
      ),
    );
    Widget legendRow(int i, {required bool compact}) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: FTappable(
        onPress: onSelect == null ? null : () => onSelect(slices[i].label),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          decoration: BoxDecoration(
            color: selected == i
                ? sliceColor(i).withValues(alpha: .14)
                : Colors.transparent,
            borderRadius: BorderRadius.circular(AppRadius.sm),
          ),
          child: Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(
                  color: sliceColor(i),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: AppGap.sm),
              Expanded(
                child: Text(
                  slices[i].label,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontWeight: selected == i ? FontWeight.w800 : null,
                  ),
                ),
              ),
              Text(
                compact
                    ? compactMoneyText(
                        slices[i].amountMinor,
                        currency: currency,
                        mask: mask,
                      )
                    : moneyText(
                        slices[i].amountMinor,
                        currency: currency,
                        mask: mask,
                      ),
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              if (onSelect != null) ...[
                const SizedBox(width: AppGap.xs),
                Icon(
                  selected == i
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 18,
                  color: context.colors.textMuted,
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return KgzCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  title,
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                ),
                ?headerAction,
              ],
            ),
            const SizedBox(height: AppGap.lg),
            if (total <= 0)
              const SizedBox(
                height: 260,
                child: EmptyState(
                  icon: Icons.pie_chart_outline,
                  title: '尚無可繪製資料',
                  message: '新增收支或資產後將顯示圖表。',
                ),
              )
            else
              Semantics(
                label:
                    '$title：${slices.map((item) => '${item.label} ${moneyText(item.amountMinor, currency: currency, mask: mask)}').join('，')}',
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final mobile = constraints.maxWidth < AppBreakpoints.mobile;
                    if (mobile) {
                      return Column(
                        children: [
                          // Tall enough for the enlarged (radius 80 + 44
                          // hole) selected slice, so it doesn't spill over
                          // the header's 類別／支付方式 toggle.
                          SizedBox(height: 260, child: chart()),
                          const SizedBox(height: AppGap.md),
                          for (var i = 0; i < slices.length; i++)
                            legendRow(i, compact: true),
                        ],
                      );
                    }
                    return SizedBox(
                      height: 260,
                      child: Row(
                        children: [
                          Expanded(child: chart()),
                          const SizedBox(width: AppGap.lg),
                          Expanded(
                            child: ListView.builder(
                              itemCount: slices.length,
                              itemBuilder: (context, i) =>
                                  legendRow(i, compact: false),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
            if (touched >= 0 && touched < slices.length) ...[
              const SizedBox(height: AppGap.md),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(AppRadius.sm),
                ),
                child: Text(
                  '${slices[touched].label}：${moneyText(slices[touched].amountMinor, currency: currency, mask: mask)}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ],
            if (onSelect != null && total > 0 && selected >= 0) ...[
              const SizedBox(height: AppGap.lg),
              _expenseDetailPanel(
                slices[selected].label,
                details[slices[selected].label] ?? const [],
                sliceColor(selected),
                currency,
                mask,
                onClose: () => onSelect(slices[selected].label),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// The 日期／項目／金額 list shown under the expense pie chart for the
  /// selected category. Scrolls inside a capped height so a long period
  /// (e.g. 今年) does not push the rest of the page far down.
  Widget _expenseDetailPanel(
    String label,
    List<ExpenseDetail> items,
    Color color,
    String currency,
    bool mask, {
    required VoidCallback onClose,
  }) {
    final muted = context.colors.textMuted;
    final total = items.fold(0, (sum, item) => sum + item.amountMinor);
    final headerStyle = TextStyle(
      color: muted,
      fontSize: AppFontSize.caption,
      fontWeight: FontWeight.w700,
    );
    const dateWidth = 84.0;
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Theme.of(
          context,
        ).colorScheme.surfaceContainerHighest.withValues(alpha: .5),
        borderRadius: BorderRadius.circular(AppRadius.md),
        border: Border.all(color: color.withValues(alpha: .4)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 6, 6, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 10,
                height: 10,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: AppGap.sm),
              Expanded(
                child: Text(
                  '$label 消費明細・${items.length} 筆',
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              FTooltip(
                tipBuilder: (context, _) => Text('收合明細'),
                child: FButton.icon(
                  size: FButtonSizeVariant.sm,
                  variant: FButtonVariant.ghost,
                  onPress: onClose,
                  semanticsLabel: '收合明細',
                  child: const Icon(Icons.close_rounded, size: 18),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                SizedBox(
                  width: dateWidth,
                  child: Text('日期', style: headerStyle),
                ),
                Expanded(child: Text('項目', style: headerStyle)),
                Text('金額', style: headerStyle),
              ],
            ),
          ),
          FDivider(),
          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Text('本期間無明細', style: TextStyle(color: muted)),
            )
          else
            ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 340),
              child: ListView.separated(
                shrinkWrap: true,
                padding: const EdgeInsets.only(right: 8),
                itemCount: items.length,
                separatorBuilder: (context, index) => FDivider(),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: dateWidth,
                          child: Text(
                            dateText(item.date),
                            style: TextStyle(
                              color: muted,
                              fontSize: AppFontSize.small,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            item.item,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        const SizedBox(width: AppGap.sm),
                        Text(
                          moneyText(
                            item.amountMinor,
                            currency: currency,
                            mask: mask,
                          ),
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          FDivider(),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: Row(
              children: [
                const Expanded(
                  child: Text(
                    '合計',
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                ),
                Text(
                  moneyText(total, currency: currency, mask: mask),
                  style: const TextStyle(fontWeight: FontWeight.w900),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _barCard(List<MonthlyReportPoint> points, String currency, bool mask) {
    final maxValue = points.fold<int>(
      0,
      (value, item) => [
        value,
        item.incomeMinor,
        item.expenseMinor,
      ].reduce((a, b) => a > b ? a : b),
    );
    return KgzCard(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '近 6 個月收入／支出',
              style: Theme.of(
                context,
              ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: AppGap.sm),
            Row(
              children: [
                Icon(Icons.square, color: context.colors.income, size: 14),
                const Text(' 收入   '),
                Icon(Icons.square, color: context.colors.expense, size: 14),
                const Text(' 支出'),
              ],
            ),
            const SizedBox(height: AppGap.lg),
            SizedBox(
              height: MediaQuery.sizeOf(context).width < AppBreakpoints.mobile
                  ? 240
                  : 300,
              child: BarChart(
                BarChartData(
                  maxY: maxValue <= 0 ? 1 : maxValue * 1.2,
                  gridData: const FlGridData(
                    show: true,
                    drawVerticalLine: false,
                  ),
                  borderData: FlBorderData(show: false),
                  barTouchData: BarTouchData(enabled: !mask),
                  titlesData: FlTitlesData(
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: !mask,
                        reservedSize: 52,
                        getTitlesWidget: (value, meta) => Text(
                          NumberFormat.compact(
                            locale: 'zh_TW',
                          ).format(value / 100),
                          style: const TextStyle(fontSize: 10),
                        ),
                      ),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        getTitlesWidget: (value, meta) {
                          final index = value.toInt();
                          if (index < 0 ||
                              index >= points.length ||
                              index.isOdd) {
                            return const SizedBox.shrink();
                          }
                          return Padding(
                            padding: const EdgeInsets.only(top: 8),
                            child: Text(
                              '${points[index].month.month}月',
                              style: const TextStyle(
                                fontSize: AppFontSize.micro,
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  barGroups: [
                    for (var i = 0; i < points.length; i++)
                      BarChartGroupData(
                        x: i,
                        barsSpace: 3,
                        barRods: [
                          BarChartRodData(
                            toY: points[i].incomeMinor.toDouble(),
                            color: context.colors.income,
                            width: 9,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(AppRadius.xs),
                            ),
                          ),
                          BarChartRodData(
                            toY: points[i].expenseMinor.toDouble(),
                            color: context.colors.expense,
                            width: 9,
                            borderRadius: const BorderRadius.vertical(
                              top: Radius.circular(AppRadius.xs),
                            ),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _balanceSheet(
    FinancialReportSnapshot data,
    String currency,
    bool mask,
  ) => Column(
    children: [
      _statementCard('資產', data.assets, data.totalAssets, currency, mask),
      const SizedBox(height: AppGap.lg),
      _statementCard(
        '負債',
        data.liabilities,
        data.totalLiabilities,
        currency,
        mask,
      ),
      const SizedBox(height: AppGap.lg),
      _totalCard(
        '淨資產',
        data.netWorth,
        currency,
        mask,
        data.balanceSheetBalances,
      ),
    ],
  );

  Widget _profitLoss(
    FinancialReportSnapshot data,
    String currency,
    bool mask,
  ) => Column(
    children: [
      _statementCard('收入', data.income, data.totalIncome, currency, mask),
      const SizedBox(height: AppGap.lg),
      _statementCard('支出', data.expenses, data.totalExpenses, currency, mask),
      const SizedBox(height: AppGap.lg),
      _totalCard('本期餘絀', data.netIncome, currency, mask, true),
    ],
  );

  Widget _cashFlow(FinancialReportSnapshot data, String currency, bool mask) =>
      Column(
        children: [
          _statementCard(
            '營業活動',
            data.operatingCashFlow,
            _sum(data.operatingCashFlow),
            currency,
            mask,
            signed: true,
          ),
          const SizedBox(height: AppGap.lg),
          _statementCard(
            '投資活動',
            data.investingCashFlow,
            _sum(data.investingCashFlow),
            currency,
            mask,
            signed: true,
          ),
          const SizedBox(height: AppGap.lg),
          _statementCard(
            '籌資活動',
            data.financingCashFlow,
            _sum(data.financingCashFlow),
            currency,
            mask,
            signed: true,
          ),
          const SizedBox(height: AppGap.lg),
          _statementCard(
            '其他調整',
            [
              ...data.otherCashFlow,
              if (data.fxEffect != 0)
                StatementLine(label: '匯率換算影響', amountMinor: data.fxEffect),
            ],
            _sum(data.otherCashFlow) + data.fxEffect,
            currency,
            mask,
            signed: true,
          ),
          const SizedBox(height: AppGap.lg),
          _totalCard(
            '現金淨變動',
            data.cashChange,
            currency,
            mask,
            data.cashFlowBalances,
          ),
        ],
      );

  int _sum(List<StatementLine> lines) =>
      lines.fold(0, (sum, line) => sum + line.amountMinor);

  Widget _statementCard(
    String title,
    List<StatementLine> lines,
    int total,
    String currency,
    bool mask, {
    bool signed = false,
  }) => KgzCard(
    child: Padding(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: AppGap.md),
          if (lines.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                '本期間無資料',
                style: TextStyle(color: context.colors.textMuted),
              ),
            )
          else
            for (final line in lines)
              _statementLine(line, currency, mask, signed: signed),
          FDivider(),
          Row(
            children: [
              Expanded(
                child: Text(
                  '$title合計',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                moneyText(total, currency: currency, mask: mask),
                style: const TextStyle(fontWeight: FontWeight.w900),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _statementLine(
    StatementLine line,
    String currency,
    bool mask, {
    required bool signed,
  }) {
    final value = signed && line.amountMinor > 0
        ? '+${moneyText(line.amountMinor, currency: currency, mask: mask)}'
        : moneyText(line.amountMinor, currency: currency, mask: mask);
    if (line.children.isEmpty) {
      return FItem(
        title: Text(
          '${line.label}${line.estimated ? ' ・ 推估' : ''}',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        suffix: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 160),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(
              value,
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      );
    }
    return FAccordion(
      children: [
        FAccordionItem(
          title: Text(
            '${line.label}${line.estimated ? ' ・ 推估' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          child: Padding(
            padding: const EdgeInsets.only(left: 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final child in line.children)
                  _statementLine(child, currency, mask, signed: signed),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // A dedicated success teal for the "balanced" state, distinct from the
  // income tone (used for actual amounts) — its card background blended
  // against the current surface instead of a hardcoded pale hex, so it
  // stays readable in both themes.
  Widget _totalCard(
    String label,
    int value,
    String currency,
    bool mask,
    bool balanced,
  ) {
    final success = context.colors.income;
    return KgzCard(
      color: balanced
          ? Color.alphaBlend(
              success.withValues(alpha: .14),
              context.colors.surface,
            )
          : Theme.of(context).colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Row(
          children: [
            Icon(
              balanced ? Icons.check_circle_outline : Icons.error_outline,
              color: balanced ? success : Theme.of(context).colorScheme.error,
            ),
            const SizedBox(width: AppGap.md),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ),
            Flexible(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerRight,
                child: Text(
                  moneyText(value, currency: currency, mask: mask),
                  style: Theme.of(
                    context,
                  ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w900),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
