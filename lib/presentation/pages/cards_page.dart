import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../application/app_store.dart';
import '../../application/providers.dart';
import '../../data/repositories.dart';
import '../../domain/models.dart';
import '../design_tokens.dart';
import '../widgets/common.dart';

class CardsPage extends ConsumerStatefulWidget {
  const CardsPage({
    this.editBillId,
    this.returnOnEditorClose = false,
    super.key,
  });

  final String? editBillId;
  final bool returnOnEditorClose;

  @override
  ConsumerState<CardsPage> createState() => _CardsPageState();
}

class _CardsPageState extends ConsumerState<CardsPage> {
  /// 0 = 卡片, 1 = 信用卡帳單.
  int _tab = 0;
  bool _editorOpened = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.editBillId == null || _editorOpened) return;
    _editorOpened = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final bill = ref
          .read(appStoreProvider)
          .data
          .bills
          .where((item) => item.id == widget.editBillId)
          .firstOrNull;
      if (bill != null) await _showBillDialog(context, bill);
      if (widget.returnOnEditorClose && mounted) Navigator.pop(context);
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(appStoreProvider);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Inside the app shell the page scrolls as a whole, so the lists
        // render at full height there. They used to sit in a fixed 620px box
        // with their own scrollbar — a scroll area inside the page's.
        final bounded = constraints.hasBoundedHeight;
        Widget list(int tab) => tab == 0
            ? _CardsList(
                scrollable: bounded,
                onEdit: (card) => _showCardDialog(context, card),
              )
            : _BillsList(
                scrollable: bounded,
                onEdit: (bill) => _showBillDialog(context, bill),
              );
        final tabView = bounded
            ? IndexedStack(index: _tab, children: [list(0), list(1)])
            : list(_tab);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            PageHeader(
              title: '卡片',
              action: FButton(
                mainAxisSize: MainAxisSize.min,
                onPress: () => _tab == 0
                    ? _showCardDialog(context)
                    : _showBillDialog(context),
                prefix: const Icon(Icons.add),
                child: const Text('新增'),
              ),
            ),
            const SizedBox(height: AppGap.xl),
            // Same width as the workspace tabs above it; stretched across the
            // page it pushed its second tab out of view on narrower screens.
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: KgzTabBar<int>(
                tabs: const [(0, '卡片', null), (1, '信用卡帳單', null)],
                selected: _tab,
                onSelected: (value) => setState(() => _tab = value),
              ),
            ),
            const SizedBox(height: AppGap.lg),
            if (bounded) Expanded(child: tabView) else tabView,
            const SizedBox(height: AppGap.md),
            KgzCard(
              color: context.colors.warnPale,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, color: context.colors.warn),
                    const SizedBox(width: AppGap.md),
                    Expanded(
                      child: Text(
                        '目前待扣款 ${moneyText(store.pendingCardMinor)}，'
                        '包含未入帳單刷卡與帳單未繳餘額。',
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showCardDialog(
    BuildContext context, [
    CreditCard? existing,
  ]) async {
    final store = ref.read(appStoreProvider);
    final name = TextEditingController(text: existing?.name);
    final bank = TextEditingController(text: existing?.bank);
    final lastFour = TextEditingController(text: existing?.lastFour);
    final note = TextEditingController(text: existing?.note);
    var closingDay = existing?.closingDay ?? 15;
    var dueDay = existing?.dueDay ?? 28;
    var debitDay = existing?.autoDebitDay ?? 28;
    var accountId =
        existing?.debitAccountId ?? store.activeAssetAccounts.firstOrNull?.id;
    var active = existing?.isActive ?? true;
    var cardType = existing?.cardType ?? PaymentCardType.credit;
    final formKey = GlobalKey<FormState>();
    await showFDialog<void>(
      useRootNavigator: true,
      context: context,
      builder: (dialogContext, _, _) => StatefulBuilder(
        builder: (context, setState) => KgzDialog(
          title: Text(
            existing == null ? '新增卡片' : '編輯${existing.cardType.label}',
          ),
          content: SizedBox(
            width: 500,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    KgzSelect<PaymentCardType>(
                      value: cardType,
                      label: Text('卡片類別'),
                      items: PaymentCardType.values
                          .map((type) => KgzSelectItem(type, type.label))
                          .toList(),
                      onChanged: existing == null
                          ? (value) => setState(() => cardType = value!)
                          : null,
                    ),
                    const SizedBox(height: AppGap.md),
                    FTextFormField(
                      control: FTextFieldControl.managed(controller: name),
                      label: Text('${cardType.label}名稱'),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? '請輸入名稱'
                          : null,
                    ),
                    const SizedBox(height: AppGap.md),
                    Row(
                      children: [
                        Expanded(
                          child: FTextFormField(
                            control: FTextFieldControl.managed(
                              controller: bank,
                            ),
                            label: Text('發卡銀行'),
                          ),
                        ),
                        const SizedBox(width: AppGap.md),
                        Expanded(
                          child: FTextFormField(
                            control: FTextFieldControl.managed(
                              controller: lastFour,
                            ),
                            label: Text('卡號末四碼'),
                            maxLength: 4,
                            keyboardType: TextInputType.number,
                            validator: (value) =>
                                value?.length == 4 ? null : '請輸入四碼',
                          ),
                        ),
                      ],
                    ),
                    if (cardType == PaymentCardType.credit)
                      const SizedBox(height: AppGap.md),
                    if (cardType == PaymentCardType.credit)
                      Row(
                        children: [
                          for (final entry in [
                            ('結帳日', closingDay),
                            ('繳款截止日', dueDay),
                            ('自動扣款日', debitDay),
                          ])
                            Expanded(
                              child: Padding(
                                padding: EdgeInsets.only(
                                  right: entry.$1 == '自動扣款日' ? 0 : 8,
                                ),
                                child: KgzSelect<int>(
                                  value: entry.$2,
                                  label: Text(entry.$1),
                                  items: List.generate(
                                    31,
                                    (index) => KgzSelectItem(
                                      index + 1,
                                      '${index + 1} 日',
                                    ),
                                  ),
                                  onChanged: (value) => setState(() {
                                    if (entry.$1 == '結帳日') closingDay = value!;
                                    if (entry.$1 == '繳款截止日') dueDay = value!;
                                    if (entry.$1 == '自動扣款日') debitDay = value!;
                                  }),
                                ),
                              ),
                            ),
                        ],
                      ),
                    if (cardType == PaymentCardType.credit)
                      const SizedBox(height: AppGap.md),
                    KgzSelect<String>(
                      value:
                          store.activeAssetAccounts.any(
                            (item) => item.id == accountId,
                          )
                          ? accountId
                          : null,
                      label: Text(
                        cardType == PaymentCardType.debit ? '直接扣款帳戶' : '自動扣款帳戶',
                      ),
                      description: cardType == PaymentCardType.debit
                          ? const Text('使用此金融卡消費時，金額會立即從這個帳戶扣除')
                          : null,
                      items: store.activeAssetAccounts
                          .map(
                            (account) =>
                                KgzSelectItem(account.id, account.name),
                          )
                          .toList(),
                      validator: (value) => value == null ? '請選擇帳戶' : null,
                      onChanged: (value) => setState(() => accountId = value),
                    ),
                    const SizedBox(height: AppGap.md),
                    FTextField(
                      control: FTextFieldControl.managed(controller: note),
                      label: Text('備註'),
                    ),
                    FItem(
                      title: Text('啟用${cardType.label}'),
                      suffix: FSwitch(
                        value: active,
                        onChange: (value) => setState(() => active = value),
                      ),
                      onPress: () =>
                          ((value) =>
                              setState(() => active = value))(!(active)),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            FButton(
              variant: FButtonVariant.ghost,
              mainAxisSize: MainAxisSize.min,
              onPress: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FButton(
              mainAxisSize: MainAxisSize.min,
              onPress: () async {
                if (!formKey.currentState!.validate()) return;
                await store.upsertCard(
                  CreditCard(
                    id: existing?.id ?? store.newId(),
                    userId: store.userId,
                    name: name.text.trim(),
                    bank: bank.text.trim(),
                    lastFour: lastFour.text.trim(),
                    closingDay: closingDay,
                    dueDay: dueDay,
                    autoDebitDay: debitDay,
                    debitAccountId: accountId!,
                    isActive: active,
                    note: note.text.trim(),
                    cardType: cardType,
                    origin: existing?.origin ?? DataOrigin.user,
                  ),
                );
                if (dialogContext.mounted) Navigator.pop(dialogContext);
              },
              child: const Text('儲存'),
            ),
          ],
        ),
      ),
    );
  }

  // Kept temporarily so older deep-link editor behavior remains source
  // compatible while v9 data migrates; all UI entry points use the v9 editor.
  // ignore: unused_element
  Future<void> _showLegacyBillDialog(
    BuildContext context, [
    CardBill? existing,
  ]) async {
    final store = ref.read(appStoreProvider);
    var cardId =
        existing?.cardId ??
        store.data.cards.where((card) => card.isCredit).firstOrNull?.id;
    final now = DateTime.now();
    final month = TextEditingController(
      text:
          existing?.month ??
          '${now.year}-${now.month.toString().padLeft(2, '0')}',
    );
    final adjustment = TextEditingController(
      text: existing == null
          ? '0'
          : (existing.manualAdjustmentMinor / 100).toString(),
    );
    final paid = TextEditingController(
      text: existing == null ? '0' : (existing.paidMinor / 100).toString(),
    );
    final note = TextEditingController(text: existing?.note);
    var dueDate = existing?.dueDate ?? now.add(const Duration(days: 20));
    var debitDate =
        existing?.autoDebitDate ?? now.add(const Duration(days: 21));
    final selected = <String>{...?existing?.chargeIds};
    await showFDialog<void>(
      useRootNavigator: true,
      context: context,
      builder: (dialogContext, _, _) => StatefulBuilder(
        builder: (context, setState) {
          final candidates = <({String id, String label, int amount})>[
            for (final expense in store.data.expenses.where(
              (item) =>
                  item.isCreditCard &&
                  item.cardId == cardId &&
                  store.canAssignChargeToBill(
                    'expense:${item.id}',
                    cardId ?? '',
                    billId: existing?.id,
                  ),
            ))
              (
                id: 'expense:${expense.id}',
                label: '${dateText(expense.date)} ${expense.item}',
                amount: expense.amountMinor,
              ),
            for (final order in store.data.orders.where(
              (item) =>
                  item.cardId == cardId &&
                  store.canAssignChargeToBill(
                    'order:${item.id}',
                    cardId ?? '',
                    billId: existing?.id,
                  ),
            ))
              (
                id: 'order:${order.id}',
                label:
                    '${dateText(order.date)} ${order.name} '
                    '（本人 ${moneyText(order.selfExpenseMinor)}／'
                    '代墊 ${moneyText(order.advanceCardMinor)}）',
                amount: order.totalMinor,
              ),
          ];
          selected.retainAll(candidates.map((item) => item.id).toSet());
          final preview =
              candidates
                  .where((item) => selected.contains(item.id))
                  .fold(0, (sum, item) => sum + item.amount) +
              parseMoney(adjustment.text);
          return KgzDialog(
            title: Text(existing == null ? '新增信用卡帳單' : '編輯信用卡帳單'),
            content: SizedBox(
              width: 560,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    KgzSelect<String>(
                      value:
                          store.data.cards.any(
                            (item) => item.id == cardId && item.isCredit,
                          )
                          ? cardId
                          : null,
                      label: Text('信用卡'),
                      items: store.data.cards
                          .where((card) => card.isCredit)
                          .map((card) => KgzSelectItem(card.id, card.name))
                          .toList(),
                      onChanged: (value) => setState(() {
                        cardId = value;
                        selected.removeWhere(
                          (id) =>
                              value == null ||
                              !store.canAssignChargeToBill(
                                id,
                                value,
                                billId: existing?.id,
                              ),
                        );
                      }),
                    ),
                    const SizedBox(height: AppGap.md),
                    FTextField(
                      control: FTextFieldControl.managed(controller: month),
                      label: Text('帳單月份'),
                      hint: '2026-07',
                    ),
                    const SizedBox(height: AppGap.lg),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        '選擇納入本期的刷卡紀錄',
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    if (candidates.isEmpty)
                      FItem(title: Text('此卡目前沒有刷卡紀錄'))
                    else
                      for (final item in candidates)
                        FItem(
                          prefix: FCheckbox(
                            value: selected.contains(item.id) == true,
                            onChange: (value) => setState(() {
                              value == true
                                  ? selected.add(item.id)
                                  : selected.remove(item.id);
                            }),
                          ),
                          title: Text(item.label),
                          suffix: Text(moneyText(item.amount)),
                          onPress: () => ((value) => setState(() {
                            value == true
                                ? selected.add(item.id)
                                : selected.remove(item.id);
                          }))(!(selected.contains(item.id) == true)),
                        ),
                    MoneyField(
                      controller: adjustment,
                      label: Text('帳單人工調整'),
                      description: Text('回饋或折抵可填負數'),
                      onChanged: (_) => setState(() {}),
                    ),
                    const SizedBox(height: AppGap.md),
                    MoneyField(
                      controller: paid,
                      label: Text('已繳金額'),
                      description: Text('可記錄部分繳款；繳款會扣除自動扣款帳戶'),
                    ),
                    const SizedBox(height: AppGap.md),
                    Row(
                      children: [
                        Expanded(
                          child: _DateField(
                            label: '繳款截止日',
                            date: dueDate,
                            onChanged: (value) =>
                                setState(() => dueDate = value),
                          ),
                        ),
                        const SizedBox(width: AppGap.md),
                        Expanded(
                          child: _DateField(
                            label: '自動扣款日',
                            date: debitDate,
                            onChanged: (value) =>
                                setState(() => debitDate = value),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppGap.md),
                    FTextField(
                      control: FTextFieldControl.managed(controller: note),
                      label: Text('備註'),
                    ),
                    const SizedBox(height: AppGap.md),
                    Align(
                      alignment: Alignment.centerRight,
                      child: Text(
                        '預計帳單金額 ${moneyText(preview)}',
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              FButton(
                variant: FButtonVariant.ghost,
                mainAxisSize: MainAxisSize.min,
                onPress: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FButton(
                mainAxisSize: MainAxisSize.min,
                onPress: cardId == null
                    ? null
                    : () async {
                        await store.upsertBill(
                          CardBill(
                            id: existing?.id ?? store.newId(),
                            userId: store.userId,
                            cardId: cardId!,
                            month: month.text.trim(),
                            chargeIds: selected.toList(),
                            manualAdjustmentMinor: parseMoney(adjustment.text),
                            paidMinor: parseMoney(
                              paid.text,
                            ).clamp(0, preview < 0 ? 0 : preview).toInt(),
                            dueDate: dueDate,
                            autoDebitDate: debitDate,
                            note: note.text.trim(),
                            origin: existing?.origin ?? DataOrigin.user,
                          ),
                        );
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      },
                child: const Text('儲存'),
              ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _showBillDialog(
    BuildContext context, [
    CardBill? existing,
  ]) async {
    final store = ref.read(appStoreProvider);
    var cardId =
        existing?.cardId ??
        store.data.cards.where((card) => card.isCredit).firstOrNull?.id;
    final now = DateTime.now();
    var billMonth =
        existing?.month ??
        '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final selected = <String>{...?existing?.chargeIds};
    final actualAmount = TextEditingController(
      text: existing == null
          ? ''
          : (store.billAmount(existing) / 100).toString(),
    );
    final search = TextEditingController();
    final note = TextEditingController(text: existing?.note);
    final reconciliationNote = TextEditingController(
      text: existing?.reconciliationNote,
    );
    var reason =
        existing?.reconciliationReason ?? CardBillReconciliationReason.none;
    var error = '';
    var initializedCycle = existing != null;

    ({DateTime closingDate, DateTime dueDate, DateTime autoDebitDate}) dates() {
      final card = store.cardById(cardId);
      final parts = billMonth.split('-');
      if (card == null || parts.length != 2) {
        return (
          closingDate: now,
          dueDate: now.add(const Duration(days: 20)),
          autoDebitDate: now.add(const Duration(days: 21)),
        );
      }
      final cursor = store.cardCycleCursorForLabel(
        card,
        int.tryParse(parts[0]) ?? now.year,
        int.tryParse(parts[1]) ?? now.month,
      );
      return store.cardBillingDates(card, cursor.year, cursor.month);
    }

    var dueDate = existing?.dueDate ?? dates().dueDate;
    var debitDate = existing?.autoDebitDate ?? dates().autoDebitDate;

    List<_BillCandidate> candidates() {
      final result = <_BillCandidate>[
        for (final expense in store.data.expenses.where(
          (item) =>
              item.isCreditCard &&
              item.cardId == cardId &&
              store.canAssignChargeToBill(
                'expense:${item.id}',
                cardId ?? '',
                billId: existing?.id,
              ),
        ))
          _BillCandidate(
            id: 'expense:${expense.id}',
            date: expense.date,
            label:
                '${expense.item}${expense.merchant.isEmpty ? '' : '・${expense.merchant}'}',
            detail: expense.category,
            amountMinor: expense.amountMinor,
          ),
        for (final order in store.data.orders.where(
          (item) =>
              item.cardId == cardId &&
              store.canAssignChargeToBill(
                'order:${item.id}',
                cardId ?? '',
                billId: existing?.id,
              ),
        ))
          _BillCandidate(
            id: 'order:${order.id}',
            date: order.date,
            label: order.name,
            detail:
                '代訂・本人 ${moneyText(order.selfExpenseMinor)}／代墊 ${moneyText(order.advanceCardMinor)}',
            amountMinor: order.totalMinor,
          ),
      ];
      result.sort((a, b) => b.date.compareTo(a.date));
      return result;
    }

    bool inCycle(_BillCandidate item) {
      final current = dates().closingDate;
      final previousMonth = DateTime(current.year, current.month - 1);
      final card = store.cardById(cardId);
      if (card == null) return false;
      final previous = store
          .cardBillingDates(card, previousMonth.year, previousMonth.month)
          .closingDate;
      return item.date.isAfter(previous) && !item.date.isAfter(current);
    }

    await showFDialog<void>(
      useRootNavigator: true,
      context: context,
      builder: (dialogContext, _, _) => StatefulBuilder(
        builder: (context, setState) {
          final all = candidates();
          selected.retainAll(all.map((item) => item.id).toSet());
          if (!initializedCycle) {
            selected.addAll(all.where(inCycle).map((item) => item.id));
            initializedCycle = true;
          }
          final query = search.text.trim().toLowerCase();
          final visible = all
              .where(
                (item) =>
                    query.isEmpty ||
                    item.label.toLowerCase().contains(query) ||
                    item.detail.toLowerCase().contains(query),
              )
              .toList();
          final calculated = all
              .where((item) => selected.contains(item.id))
              .fold(0, (sum, item) => sum + item.amountMinor);
          final actual = actualAmount.text.trim().isEmpty
              ? null
              : parseMoney(actualAmount.text);
          final difference = actual == null ? 0 : actual - calculated;
          final paid = existing == null ? 0 : store.paidBillMinor(existing);
          final remaining = actual == null
              ? 0
              : (actual - paid).clamp(0, actual).toInt();
          return KgzDialog(
            title: Text(existing == null ? '新增信用卡帳單' : '編輯信用卡帳單'),
            content: SizedBox(
              width: 680,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    KgzSelect<String>(
                      value: cardId,
                      label: Text('信用卡'),
                      items: [
                        for (final card in store.data.cards.where(
                          (item) => item.isCredit,
                        ))
                          KgzSelectItem(
                            card.id,
                            '${card.name} •${card.lastFour}',
                          ),
                      ],
                      onChanged: existing == null
                          ? (value) => setState(() {
                              cardId = value;
                              selected.clear();
                              initializedCycle = false;
                              dueDate = dates().dueDate;
                              debitDate = dates().autoDebitDate;
                            })
                          : null,
                    ),
                    const SizedBox(height: AppGap.md),
                    KgzValueField(
                      label: '帳單月份',
                      value: billMonth,
                      onTap: () async {
                        final parts = billMonth.split('-');
                        final picked = await showKgzDatePicker(
                          context: context,
                          initialDate: DateTime(
                            int.tryParse(parts.first) ?? now.year,
                            int.tryParse(parts.last) ?? now.month,
                          ),
                          firstDate: DateTime(2000),
                          lastDate: DateTime(now.year + 5, 12, 31),
                          helpText: '選擇帳單月份（日期可任選）',
                        );
                        if (picked != null) {
                          setState(() {
                            billMonth =
                                '${picked.year}-${picked.month.toString().padLeft(2, '0')}';
                            initializedCycle = false;
                            dueDate = dates().dueDate;
                            debitDate = dates().autoDebitDate;
                          });
                        }
                      },
                    ),
                    const SizedBox(height: AppGap.lg),
                    Row(
                      children: [
                        Expanded(
                          child: FTextField(
                            control: FTextFieldControl.managed(
                              controller: search,
                              onChange: (_) => setState(() {}),
                            ),
                            label: Text('搜尋刷卡紀錄'),
                            prefixBuilder: (context, style, variants) =>
                                Padding(
                                  padding: const EdgeInsetsDirectional.only(
                                    start: 10,
                                    end: 2,
                                  ),
                                  child: Icon(Icons.search),
                                ),
                          ),
                        ),
                        const SizedBox(width: AppGap.sm),
                        FButton(
                          variant: FButtonVariant.ghost,
                          mainAxisSize: MainAxisSize.min,
                          onPress: visible.isEmpty
                              ? null
                              : () => setState(
                                  () => selected.addAll(
                                    visible.map((item) => item.id),
                                  ),
                                ),
                          child: const Text('全選'),
                        ),
                        FButton(
                          variant: FButtonVariant.ghost,
                          mainAxisSize: MainAxisSize.min,
                          onPress: visible.isEmpty
                              ? null
                              : () => setState(
                                  () => selected.removeAll(
                                    visible.map((item) => item.id),
                                  ),
                                ),
                          child: const Text('取消全選'),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppGap.sm),
                    Text('本期結帳日 ${dateText(dates().closingDate)}；已自動預選結帳週期內紀錄'),
                    if (visible.isEmpty)
                      FItem(title: Text('沒有符合條件的未入帳紀錄'))
                    else
                      for (final item in visible)
                        FItem(
                          prefix: FCheckbox(
                            value: selected.contains(item.id) == true,
                            onChange: (value) => setState(() {
                              value == true
                                  ? selected.add(item.id)
                                  : selected.remove(item.id);
                            }),
                          ),
                          title: Text(item.label),
                          subtitle: Text(
                            '${dateText(item.date)}・${item.detail}${inCycle(item) ? '' : '・週期外'}',
                          ),
                          suffix: Text(moneyText(item.amountMinor)),
                          onPress: () => ((value) => setState(() {
                            value == true
                                ? selected.add(item.id)
                                : selected.remove(item.id);
                          }))(!(selected.contains(item.id) == true)),
                        ),
                    FDivider(),
                    MoneyField(
                      controller: actualAmount,
                      label: Text('銀行實際帳單總額'),
                      description: Text('依銀行帳單填寫'),
                      onChanged: (_) => setState(() {}),
                    ),
                    if (difference != 0) ...[
                      const SizedBox(height: AppGap.md),
                      KgzSelect<CardBillReconciliationReason>(
                        value: reason == CardBillReconciliationReason.none
                            ? null
                            : reason,
                        label: Text('差異原因'),
                        items: [
                          for (final item
                              in CardBillReconciliationReason.values)
                            if (item != CardBillReconciliationReason.none)
                              KgzSelectItem(item, item.label),
                        ],
                        onChanged: (value) => setState(() => reason = value!),
                      ),
                      const SizedBox(height: AppGap.md),
                      FTextField(
                        control: FTextFieldControl.managed(
                          controller: reconciliationNote,
                        ),
                        label: Text('差異說明'),
                        description: Text(
                          reason == CardBillReconciliationReason.missingOrOther
                              ? '漏登／其他時必填'
                              : '選填',
                        ),
                      ),
                    ],
                    const SizedBox(height: AppGap.md),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        _BillMetric(label: '明細合計', amountMinor: calculated),
                        _BillMetric(label: '核對差額', amountMinor: difference),
                        _BillMetric(label: '已繳', amountMinor: paid),
                        _BillMetric(label: '剩餘待繳', amountMinor: remaining),
                      ],
                    ),
                    const SizedBox(height: AppGap.md),
                    Row(
                      children: [
                        Expanded(
                          child: _DateField(
                            label: '繳款截止日',
                            date: dueDate,
                            onChanged: (value) =>
                                setState(() => dueDate = value),
                          ),
                        ),
                        const SizedBox(width: AppGap.md),
                        Expanded(
                          child: _DateField(
                            label: '自動扣款日',
                            date: debitDate,
                            onChanged: (value) =>
                                setState(() => debitDate = value),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: AppGap.md),
                    FTextField(
                      control: FTextFieldControl.managed(controller: note),
                      label: Text('帳單備註'),
                    ),
                    if (error.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(
                          error,
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            actions: [
              FButton(
                variant: FButtonVariant.ghost,
                mainAxisSize: MainAxisSize.min,
                onPress: () => Navigator.pop(dialogContext),
                child: const Text('取消'),
              ),
              FButton(
                mainAxisSize: MainAxisSize.min,
                onPress: cardId == null
                    ? null
                    : () async {
                        if (actual == null || actual < 0) {
                          setState(() => error = '請輸入銀行實際帳單總額');
                          return;
                        }
                        if (difference != 0 &&
                            reason == CardBillReconciliationReason.none) {
                          setState(() => error = '請選擇帳單差異原因');
                          return;
                        }
                        if (difference != 0 &&
                            reason ==
                                CardBillReconciliationReason.missingOrOther &&
                            reconciliationNote.text.trim().isEmpty) {
                          setState(() => error = '請填寫差異說明');
                          return;
                        }
                        await store.upsertBill(
                          CardBill(
                            id: existing?.id ?? store.newId(),
                            userId: store.userId,
                            cardId: cardId!,
                            month: billMonth,
                            chargeIds: selected.toList(),
                            manualAdjustmentMinor: 0,
                            paidMinor: paid,
                            dueDate: dueDate,
                            autoDebitDate: debitDate,
                            note: note.text.trim(),
                            statementAmountMinor: actual,
                            reconciliationReason: difference == 0
                                ? CardBillReconciliationReason.none
                                : reason,
                            reconciliationNote: reconciliationNote.text.trim(),
                            autoDebitState:
                                existing?.autoDebitState ??
                                CardBillAutoDebitState.pending,
                            paidAt: existing?.paidAt,
                            reminderDismissed:
                                existing?.reminderDismissed ?? false,
                            origin: existing?.origin ?? DataOrigin.user,
                          ),
                        );
                        if (store.lastSyncError case final message?) {
                          // Shown here instead; don't also leave it behind
                          // as the app-wide banner once the dialog closes.
                          store.lastSyncError = null;
                          store.notify();
                          setState(() => error = message);
                          return;
                        }
                        if (dialogContext.mounted) Navigator.pop(dialogContext);
                      },
                child: const Text('儲存'),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _BillMetric extends StatelessWidget {
  const _BillMetric({required this.label, required this.amountMinor});
  final String label;
  final int amountMinor;

  @override
  Widget build(BuildContext context) => FBadge(
    variant: FBadgeVariant.secondary,
    child: Text('$label ${moneyText(amountMinor)}'),
  );
}

class _BillCandidate {
  const _BillCandidate({
    required this.id,
    required this.date,
    required this.label,
    required this.detail,
    required this.amountMinor,
  });

  final String id;
  final DateTime date;
  final String label;
  final String detail;
  final int amountMinor;
}

class _CardsList extends ConsumerWidget {
  const _CardsList({required this.onEdit, this.scrollable = true});
  final ValueChanged<CreditCard> onEdit;

  /// False when the page itself scrolls: the list then takes its full
  /// height instead of scrolling on its own.
  final bool scrollable;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final store = ref.watch(appStoreProvider);
    if (store.data.cards.isEmpty) {
      return const EmptyState(
        icon: Icons.credit_card_outlined,
        title: '還沒有卡片',
        message: '新增信用卡管理帳單，或新增金融卡直接扣指定帳戶。',
      );
    }
    return ListView.separated(
      shrinkWrap: !scrollable,
      physics: scrollable ? null : const NeverScrollableScrollPhysics(),
      itemCount: store.data.cards.length,
      separatorBuilder: (_, __) => const SizedBox(height: AppGap.md),
      itemBuilder: (context, index) {
        final card = store.data.cards[index];
        final records = <_CardChargeRecord>[
          for (final expense in store.data.expenses.where(
            (item) => item.cardId == card.id,
          ))
            _CardChargeRecord(
              id: 'expense:${expense.id}',
              sourceId: expense.id,
              date: expense.date,
              item: expense.item,
              detail: expense.merchant.isEmpty
                  ? '一般消費'
                  : '一般消費・${expense.merchant}',
              amountMinor: expense.amountMinor,
              isOrder: false,
            ),
          for (final order in store.data.orders.where(
            (item) => item.cardId == card.id,
          ))
            _CardChargeRecord(
              id: 'order:${order.id}',
              sourceId: order.id,
              date: order.date,
              item: order.name,
              detail: '代訂刷卡・${order.platform}',
              amountMinor: order.totalMinor,
              isOrder: true,
            ),
        ]..sort((a, b) => b.date.compareTo(a.date));
        final unbilled = card.isCredit ? store.unbilledCardMinor(card.id) : 0;
        return KgzCard(
          child: Padding(
            // Inset like the card's other content; the avatar sat right on
            // the card's left edge.
            padding: const EdgeInsets.symmetric(horizontal: AppGap.lg),
            child: FAccordion(
            key: PageStorageKey('card-${card.id}'),
            children: [
              FAccordionItem(
                // Top-aligned: the avatar used to float at the middle of a
                // four-line block, and the menu button made the name's line
                // taller than the rest, which left a gap above the name.
                title: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    FAvatar.raw(
                      child: Icon(
                        card.isDebit
                            ? Icons.account_balance_wallet
                            : Icons.credit_card,
                      ),
                    ),
                    const SizedBox(width: AppGap.md),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          DefaultTextStyle.merge(
                            style: TextStyle(
                              fontSize: AppFontSize.small,
                              color: context.colors.textMuted,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                '${card.cardType.label}・${card.bank} •${card.lastFour}\n'
                                '${card.isDebit ? '直接扣款' : '${card.closingDay} 日結帳・${card.autoDebitDay} 日自動扣款'}・'
                                '${accountName(store, card.debitAccountId)}'
                                '${card.isCredit ? '\n未入帳 ${moneyText(unbilled, mask: store.data.settings.maskBalances)}' : ''}',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    KgzPopoverMenu<String>(
                      semanticsLabel: '卡片操作',
                      entries: const [
                        KgzMenuEntry('edit', '編輯'),
                        KgzMenuEntry(
                          'delete',
                          '刪除',
                          destructive: true,
                        ),
                      ],
                      onSelected: (value) async {
                        if (value == 'edit') {
                          WidgetsBinding.instance
                              .addPostFrameCallback(
                                (_) => onEdit(card),
                              );
                          return;
                        }
                        if (value == 'delete' &&
                            await confirmDelete(context, '卡片')) {
                          await store.deleteCard(card.id);
                        }
                      },
                    ),
                  ],
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FDivider(),
                      if (records.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 24),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(Icons.receipt_long_outlined),
                              SizedBox(width: AppGap.md),
                              Text('目前沒有刷卡紀錄'),
                            ],
                          ),
                        )
                      else
                        for (final record in records)
                          Builder(
                            builder: (context) {
                              final bill = store.cardBillForCharge(record.id);
                              final status = card.isDebit
                                  ? '已從 ${accountName(store, card.debitAccountId)} 直接扣款'
                                  : bill == null
                                  ? '未入帳'
                                  : '已列入 ${bill.month} 帳單';
                              return FItem(
                                prefix: Icon(
                                  record.isOrder
                                      ? Icons.groups_outlined
                                      : Icons.receipt_long_outlined,
                                ),
                                title: Text(record.item),
                                subtitle: Text(
                                  '${dateText(record.date)}・${record.detail}\n$status',
                                ),
                                suffix: Text(
                                  moneyText(
                                    record.amountMinor,
                                    mask: store.data.settings.maskBalances,
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                onPress: () => context.go(
                                  record.isOrder
                                      ? '/orders/${record.sourceId}'
                                      : '/expenses?edit=${record.sourceId}',
                                ),
                              );
                            },
                          ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          ),
        );
      },
    );
  }
}

class _CardChargeRecord {
  const _CardChargeRecord({
    required this.id,
    required this.sourceId,
    required this.date,
    required this.item,
    required this.detail,
    required this.amountMinor,
    required this.isOrder,
  });

  final String id;
  final String sourceId;
  final DateTime date;
  final String item;
  final String detail;
  final int amountMinor;
  final bool isOrder;
}

class _BillsList extends ConsumerStatefulWidget {
  const _BillsList({required this.onEdit, this.scrollable = true});
  final ValueChanged<CardBill> onEdit;

  /// See [_CardsList.scrollable].
  final bool scrollable;

  @override
  ConsumerState<_BillsList> createState() => _BillsListState();
}

class _BillsListState extends ConsumerState<_BillsList> {
  String? cardFilter;
  int? yearFilter;
  CardBillStatus? statusFilter;

  /// E-statements the server read from Gmail (card-statement-ingest);
  /// optional, so the bill list works the same without them.
  List<CardStatementImport> _statements = const [];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _loadStatements());
  }

  Future<void> _loadStatements() async {
    final store = ref.read(appStoreProvider);
    final repository = store.cardStatements;
    if (repository == null || !store.isSignedIn) return;
    try {
      final items = await repository.list();
      if (mounted) setState(() => _statements = items);
    } catch (_) {
      // Leave the bills as they are; the statement panel is only extra.
    }
  }

  CardStatementImport? _statementFor(CardBill bill) =>
      _statements.where((item) => item.billId == bill.id).firstOrNull ??
      _statements
          .where(
            (item) =>
                item.billId == null &&
                item.cardId == bill.cardId &&
                item.billMonth == bill.month,
          )
          .firstOrNull;

  Future<CardStatementActionResult> _runStatementAction(
    CardStatementImport statement,
    String action,
  ) async {
    final store = ref.read(appStoreProvider);
    final repository = store.cardStatements;
    if (repository == null) {
      return const CardStatementActionResult(ok: false, message: '沒有連線到雲端');
    }
    final result = await repository.act(statement.id, action);
    if (result.ok) {
      // The server changed bills/expenses; take the new snapshot.
      await store.reloadCloud();
      await _loadStatements();
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final store = ref.watch(appStoreProvider);
    if (store.data.bills.isEmpty) {
      return const EmptyState(
        icon: Icons.calendar_month_outlined,
        title: '還沒有帳單',
        message: '將未入帳單刷卡紀錄組成本期帳單。',
      );
    }
    final years =
        store.data.bills
            .map((item) => int.tryParse(item.month.split('-').first))
            .whereType<int>()
            .toSet()
            .toList()
          ..sort((a, b) => b.compareTo(a));
    final bills =
        store.data.bills
            .where(
              (bill) =>
                  (cardFilter == null || bill.cardId == cardFilter) &&
                  (yearFilter == null ||
                      bill.month.startsWith('$yearFilter-')) &&
                  (statusFilter == null ||
                      store.billStatus(bill) == statusFilter),
            )
            .toList()
          ..sort((a, b) => b.dueDate.compareTo(a.dueDate));
    final Widget list = bills.isEmpty
              ? const Padding(
                  padding: EdgeInsets.symmetric(vertical: AppGap.xxl),
                  child: Center(child: Text('沒有符合篩選條件的帳單')),
                )
              : ListView.separated(
                  shrinkWrap: !widget.scrollable,
                  physics: widget.scrollable
                      ? null
                      : const NeverScrollableScrollPhysics(),
                  itemCount: bills.length,
                  separatorBuilder: (_, __) => const SizedBox(height: AppGap.md),
                  itemBuilder: (context, index) {
                    final bill = bills[index];
                    final amount = store.billAmount(bill);
                    final outstanding = store.outstandingBillMinor(bill);
                    final status = store.billStatus(bill);
                    final paid =
                        status == CardBillStatus.paid ||
                        status == CardBillStatus.noPayment;
                    final card = store.cardById(bill.cardId);
                    final balance = card == null
                        ? 0
                        : store.accountBalance(card.debitAccountId);
                    final insufficient = outstanding > balance;
                    final now = DateTime.now();
                    final dueDays = DateTime(
                      bill.dueDate.year,
                      bill.dueDate.month,
                      bill.dueDate.day,
                    ).difference(DateTime(now.year, now.month, now.day)).inDays;
                    // Same rule as the 已逾期 filter: only an unpaid bill
                    // past its due date counts as overdue.
                    final overdueDays = store.billOverdueDays(bill, now: now);
                    return KgzCard(
                      child: FTappable(
                        onPress: () => _showDetails(context, store, bill),
                        child: Padding(
                          padding: const EdgeInsets.all(18),
                          child: LayoutBuilder(
                            builder: (context, constraints) {
                              final summary = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${card?.name ?? '信用卡'} ${bill.month}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  Text(
                                    '截止 ${dateText(bill.dueDate)}・自動扣款 ${dateText(bill.autoDebitDate)}',
                                  ),
                                  Text(
                                    status == CardBillStatus.paid
                                        ? bill.paidAt == null
                                              ? '已繳清'
                                              : '已繳清・${dateText(bill.paidAt!)}'
                                        : status == CardBillStatus.noPayment
                                        ? '本期無需繳款'
                                        : overdueDays != null
                                        ? '已逾期 $overdueDays 天'
                                        : dueDays < 0
                                        ? '已過截止日'
                                        : dueDays == 0
                                        ? '今天截止'
                                        : '距截止 $dueDays 天',
                                    style: overdueDays != null
                                        ? TextStyle(
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.error,
                                          )
                                        : null,
                                  ),
                                  if (_statementFor(bill) case final statement?)
                                    _StatementBadge(
                                      statement: statement,
                                      calculatedMinor: store
                                          .calculatedBillAmount(bill),
                                    ),
                                  if (insufficient && !paid)
                                    Text(
                                      '扣款帳戶餘額可能不足',
                                      style: TextStyle(
                                        color: Theme.of(
                                          context,
                                        ).colorScheme.error,
                                      ),
                                    ),
                                ],
                              );
                              final trailing = Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Text(
                                        moneyText(amount),
                                        style: const TextStyle(
                                          fontSize: 18,
                                          fontWeight: FontWeight.w900,
                                        ),
                                      ),
                                      Text(
                                        '${status.label}・未繳 ${moneyText(outstanding)}',
                                      ),
                                    ],
                                  ),
                                  KgzPopoverMenu<String>(
                                    semanticsLabel: '更多操作',
                                    entries: [
                                      KgzMenuEntry('edit', '編輯帳單'),
                                      if (!paid)
                                        KgzMenuEntry('payment', '新增繳款'),
                                      if (!paid)
                                        KgzMenuEntry('pay', '確認自動扣款成功'),
                                      if (!paid)
                                        KgzMenuEntry('failed', '標記扣款失敗'),
                                      KgzMenuEntry(
                                        'delete',
                                        '刪除',
                                        destructive: true,
                                      ),
                                    ],
                                    onSelected: (value) async {
                                      if (value == 'edit') {
                                        WidgetsBinding.instance
                                            .addPostFrameCallback(
                                              (_) => widget.onEdit(bill),
                                            );
                                      } else if (value == 'payment') {
                                        await _showPayment(
                                          context,
                                          store,
                                          bill,
                                        );
                                      } else if (value == 'pay') {
                                        await store.payBill(bill.id);
                                      } else if (value == 'failed') {
                                        await store.markBillAutoDebitFailed(
                                          bill.id,
                                        );
                                      } else if (value == 'delete') {
                                        final confirmed = await confirmDelete(
                                          context,
                                          '帳單',
                                        );
                                        if (confirmed) {
                                          await store.deleteBill(bill.id);
                                        }
                                      }
                                    },
                                  ),
                                ],
                              );
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  FAvatar.raw(
                                    style: FAvatarStyleDelta.delta(
                                      backgroundColor: paid
                                          ? context.colors.incomePale
                                          : context.colors.warnPale,
                                    ),
                                    child: Icon(
                                      paid
                                          ? Icons.check
                                          : Icons.notifications_none,
                                      color: paid
                                          ? context.colors.income
                                          : context.colors.warn,
                                    ),
                                  ),
                                  const SizedBox(width: AppGap.lg),
                                  Expanded(
                                    child: constraints.maxWidth < 620
                                        ? Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              summary,
                                              const SizedBox(height: AppGap.sm),
                                              trailing,
                                            ],
                                          )
                                        : Row(
                                            children: [
                                              Expanded(child: summary),
                                              trailing,
                                            ],
                                          ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
                );
    return Column(
      mainAxisSize: widget.scrollable ? MainAxisSize.max : MainAxisSize.min,
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 190,
              child: KgzSelect<String?>(
                value: cardFilter,
                hint: '所有信用卡',
                items: [
                  const KgzSelectItem(null, '所有信用卡'),
                  for (final card in store.data.cards.where(
                    (item) => item.isCredit,
                  ))
                    KgzSelectItem(card.id, card.name),
                ],
                onChanged: (value) => setState(() => cardFilter = value),
              ),
            ),
            SizedBox(
              width: 150,
              child: KgzSelect<int?>(
                value: yearFilter,
                hint: '所有年份',
                items: [
                  const KgzSelectItem(null, '所有年份'),
                  for (final year in years) KgzSelectItem(year, '$year 年'),
                ],
                onChanged: (value) => setState(() => yearFilter = value),
              ),
            ),
            SizedBox(
              width: 150,
              child: KgzSelect<CardBillStatus?>(
                value: statusFilter,
                hint: '所有狀態',
                items: [
                  const KgzSelectItem(null, '所有狀態'),
                  for (final status in CardBillStatus.values)
                    KgzSelectItem(status, status.label),
                ],
                onChanged: (value) => setState(() => statusFilter = value),
              ),
            ),
          ],
        ),
        const SizedBox(height: AppGap.md),
        if (widget.scrollable)
          Expanded(child: list)
        else
          list,
      ],
    );
  }

  Future<void> _showPayment(
    BuildContext context,
    AppStore store,
    CardBill bill, [
    FinancialTransaction? existing,
  ]) async {
    final amount = TextEditingController(
      text: ((existing?.amountMinor ?? store.outstandingBillMinor(bill)) / 100)
          .toString(),
    );
    final note = TextEditingController(text: existing?.note);
    var date = existing?.date ?? DateTime.now();
    var accountId = existing?.impacts
        .where((item) => item.amountMinor < 0)
        .map((item) => item.accountId)
        .where((id) => store.activeAssetAccounts.any((item) => item.id == id))
        .firstOrNull;
    accountId ??= store.cardById(bill.cardId)?.debitAccountId;
    var error = '';
    await showFDialog<void>(
      useRootNavigator: true,
      context: context,
      builder: (dialogContext, _, _) => StatefulBuilder(
        builder: (context, setState) => KgzDialog(
          title: Text(existing == null ? '新增繳款' : '編輯繳款'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                MoneyField(
                  controller: amount,
                  label: Text('繳款金額'),
                  description: Text(
                    '剩餘 ${moneyText(store.outstandingBillMinor(bill))}',
                  ),
                ),
                const SizedBox(height: AppGap.md),
                KgzSelect<String>(
                  value: accountId,
                  label: Text('扣款帳戶'),
                  items: [
                    for (final account in store.activeAssetAccounts)
                      KgzSelectItem(account.id, account.name),
                  ],
                  onChanged: (value) => setState(() => accountId = value),
                ),
                const SizedBox(height: AppGap.md),
                _DateField(
                  label: '繳款日期',
                  date: date,
                  onChanged: (value) => setState(() => date = value),
                ),
                const SizedBox(height: AppGap.md),
                FTextField(
                  control: FTextFieldControl.managed(controller: note),
                  label: Text('備註'),
                ),
                if (error.isNotEmpty)
                  Text(
                    error,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
              ],
            ),
          ),
          actions: [
            FButton(
              variant: FButtonVariant.ghost,
              mainAxisSize: MainAxisSize.min,
              onPress: () => Navigator.pop(dialogContext),
              child: const Text('取消'),
            ),
            FButton(
              mainAxisSize: MainAxisSize.min,
              onPress: accountId == null
                  ? null
                  : () async {
                      await store.upsertBillPayment(
                        billId: bill.id,
                        paymentId: existing?.id ?? store.newId(),
                        amountMinor: parseMoney(amount.text),
                        date: date,
                        accountId: accountId!,
                        note: note.text,
                      );
                      if (store.lastSyncError != null) {
                        setState(() => error = store.lastSyncError!);
                        return;
                      }
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                    },
              child: const Text('儲存'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showDetails(
    BuildContext context,
    AppStore store,
    CardBill bill,
  ) async {
    await showFDialog<void>(
      useRootNavigator: true,
      context: context,
      builder: (dialogContext, _, _) {
        final payments = store.billPayments(bill.id);
        final statement = _statementFor(bill);
        return KgzDialog(
          title: Text(
            '${store.cardById(bill.cardId)?.name ?? '信用卡'} ${bill.month}',
          ),
          content: SizedBox(
            width: 620,
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (statement != null) ...[
                    _StatementSection(
                      statement: statement,
                      calculatedMinor: store.calculatedBillAmount(bill),
                      canWrite: store.canWrite,
                      onAction: (action) =>
                          _runStatementAction(statement, action),
                    ),
                    FDivider(),
                  ],
                  Text('銀行實際總額 ${moneyText(store.billAmount(bill))}'),
                  Text('明細合計 ${moneyText(store.calculatedBillAmount(bill))}'),
                  Text(
                    '核對差額 ${moneyText(store.reconciliationDifference(bill))}・${bill.reconciliationReason.label}',
                  ),
                  if (bill.reconciliationNote.isNotEmpty)
                    Text(bill.reconciliationNote),
                  FDivider(),
                  if (statement != null && statement.lines.isNotEmpty)
                    _ReconciliationTable(
                      statement: statement,
                      charges: [
                        for (final id in bill.chargeIds)
                          _statementCharge(store, id),
                      ],
                    )
                  else ...[
                    Text(
                      '帳單明細',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    for (final id in bill.chargeIds)
                      FItem(
                        title: Text(_chargeLabel(store, id)),
                        subtitle: id.startsWith('expense:statement-')
                            ? const Text('電子帳單補登')
                            : null,
                        suffix: Text(moneyText(_chargeAmount(store, id))),
                      ),
                  ],
                  FDivider(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '繳款紀錄',
                          style: Theme.of(context).textTheme.titleSmall,
                        ),
                      ),
                      FButton(
                        variant: FButtonVariant.ghost,
                        mainAxisSize: MainAxisSize.min,
                        onPress: store.outstandingBillMinor(bill) == 0
                            ? null
                            : () async {
                                Navigator.pop(dialogContext);
                                await _showPayment(context, store, bill);
                              },
                        prefix: const Icon(Icons.add),
                        child: const Text('新增繳款'),
                      ),
                    ],
                  ),
                  if (payments.isEmpty)
                    FItem(title: Text('尚無繳款紀錄'))
                  else
                    for (final payment in payments)
                      FItem(
                        title: Text(moneyText(payment.amountMinor)),
                        subtitle: Text(
                          '${dateText(payment.date)}${payment.note.isEmpty ? '' : '・${payment.note}'}',
                        ),
                        suffix: KgzPopoverMenu<String>(
                          semanticsLabel: '更多操作',
                          entries: const [
                            KgzMenuEntry('edit', '編輯'),
                            KgzMenuEntry('delete', '刪除', destructive: true),
                          ],
                          onSelected: (value) async {
                            Navigator.pop(dialogContext);
                            if (value == 'edit') {
                              await _showPayment(context, store, bill, payment);
                            } else if (value == 'delete') {
                              await store.deleteBillPayment(
                                bill.id,
                                payment.id,
                              );
                            }
                          },
                        ),
                      ),
                ],
              ),
            ),
          ),
          actions: [
            FButton(
              variant: FButtonVariant.ghost,
              mainAxisSize: MainAxisSize.min,
              onPress: () => Navigator.pop(dialogContext),
              child: const Text('關閉'),
            ),
          ],
        );
      },
    );
  }

  StatementCharge _statementCharge(AppStore store, String id) {
    DateTime? date;
    if (id.startsWith('expense:')) {
      final sourceId = id.substring('expense:'.length);
      date = store.data.expenses
          .where((item) => item.id == sourceId)
          .map((item) => item.date)
          .firstOrNull;
    } else if (id.startsWith('order:')) {
      final sourceId = id.substring('order:'.length);
      date = store.data.orders
          .where((item) => item.id == sourceId)
          .map((item) => item.date)
          .firstOrNull;
    }
    return StatementCharge(
      id: id,
      date: date ?? DateTime(1970),
      amountMinor: _chargeAmount(store, id),
      label: _chargeLabel(store, id),
    );
  }

  String _chargeLabel(AppStore store, String id) {
    if (id.startsWith('expense:')) {
      final sourceId = id.substring('expense:'.length);
      return store.data.expenses
              .where((item) => item.id == sourceId)
              .map((item) => '${dateText(item.date)} ${item.item}')
              .firstOrNull ??
          '已刪除的支出';
    }
    final sourceId = id.substring('order:'.length);
    return store.data.orders
            .where((item) => item.id == sourceId)
            .map((item) => '${dateText(item.date)} ${item.name}')
            .firstOrNull ??
        '已刪除的代訂';
  }

  int _chargeAmount(AppStore store, String id) {
    if (id.startsWith('expense:')) {
      final sourceId = id.substring('expense:'.length);
      return store.data.expenses
              .where((item) => item.id == sourceId)
              .map((item) => item.amountMinor)
              .firstOrNull ??
          0;
    }
    final sourceId = id.substring('order:'.length);
    return store.data.orders
            .where((item) => item.id == sourceId)
            .map((item) => item.totalMinor)
            .firstOrNull ??
        0;
  }
}

/// 對帳勾稽: the bill's charges split into typed-in and booked-from-the-
/// statement, each ticked off against a statement line (or not), plus the
/// statement lines KGZ has no charge for.
class _ReconciliationTable extends StatelessWidget {
  const _ReconciliationTable({required this.statement, required this.charges});

  final CardStatementImport statement;
  final List<StatementCharge> charges;

  static int _sum(Iterable<StatementCharge> items) =>
      items.fold(0, (total, item) => total + item.amountMinor);

  static String _short(DateTime? date) =>
      date == null ? '' : '${date.month}/${date.day}';

  @override
  Widget build(BuildContext context) {
    final result = reconcileStatement(statement.lines, charges);
    final typed = [for (final c in charges) if (!c.fromStatement) c];
    final booked = [for (final c in charges) if (c.fromStatement) c];
    final ok = context.colors.income;
    final warn = context.colors.warn;
    final titleStyle = Theme.of(context).textTheme.titleSmall;

    Widget chargeRow(StatementCharge charge) {
      final line = result.matched[charge.id];
      return FItem(
        prefix: Icon(
          line == null ? Icons.help_outline : Icons.check_circle,
          size: 18,
          color: line == null ? warn : ok,
        ),
        title: Text(charge.label),
        subtitle: Text(
          line == null
              ? '帳單上沒有這筆（可能是下期才入帳，或金額不同）'
              : '對到帳單 ${_short(line.date)} ${line.description}',
          style: TextStyle(color: line == null ? warn : null),
        ),
        suffix: Text(moneyText(charge.amountMinor)),
      );
    }

    final typedMatched = typed.where((c) => result.matched.containsKey(c.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('對帳勾稽', style: titleStyle),
        Text(
          '手動輸入 ${typed.length} 筆 ${moneyText(_sum(typed))}・'
          '電子帳單補登 ${booked.length} 筆 ${moneyText(_sum(booked))}',
        ),
        Text(
          '已勾稽 ${result.matched.length}/${charges.length} 筆'
          '（手動輸入 ${typedMatched.length}/${typed.length}）・'
          '帳單有、快記帳沒有 ${result.unmatchedLines.length} 筆',
        ),
        const SizedBox(height: AppGap.sm),
        Text('手動輸入（${typed.length}）', style: titleStyle),
        if (typed.isEmpty)
          FItem(title: const Text('沒有手動輸入的消費'))
        else
          for (final charge in typed) chargeRow(charge),
        if (booked.isNotEmpty) ...[
          const SizedBox(height: AppGap.sm),
          Text('電子帳單補登（${booked.length}）', style: titleStyle),
          for (final charge in booked) chargeRow(charge),
        ],
        if (result.unmatchedLines.isNotEmpty) ...[
          const SizedBox(height: AppGap.sm),
          Text(
            '帳單有、快記帳沒有（${result.unmatchedLines.length}）',
            style: titleStyle,
          ),
          for (final line in result.unmatchedLines)
            FItem(
              prefix: Icon(Icons.add_circle_outline, size: 18, color: warn),
              title: Text('${_short(line.date)} ${line.description}'),
              subtitle: switch (line.kind) {
                'installment' => const Text('分期'),
                'fee' => const Text('費用'),
                'refund' => const Text('退款／回饋（快記帳不記負數支出）'),
                _ => null,
              },
              suffix: Text(moneyText(line.amountMinor)),
            ),
        ],
      ],
    );
  }
}

/// One line on a bill card: what the bank's e-statement says.
class _StatementBadge extends StatelessWidget {
  const _StatementBadge({
    required this.statement,
    required this.calculatedMinor,
  });

  final CardStatementImport statement;
  final int calculatedMinor;

  @override
  Widget build(BuildContext context) {
    final difference = statement.newChargesMinor - calculatedMinor;
    final (text, color) = switch (statement.status) {
      'applied' => ('已依${statement.bankName}電子帳單核對', context.colors.income),
      'dismissed' => (
        '${statement.bankName}電子帳單 ${moneyText(statement.newChargesMinor)}（已略過）',
        context.colors.textMuted,
      ),
      _ when difference == 0 => (
        '${statement.bankName}電子帳單 ${moneyText(statement.newChargesMinor)}・與明細一致',
        context.colors.income,
      ),
      _ => (
        '${statement.bankName}電子帳單 ${moneyText(statement.newChargesMinor)}・差 ${moneyText(difference)}・待確認',
        context.colors.warn,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.receipt_long_outlined, size: 16, color: color),
          const SizedBox(width: AppGap.xs),
          Flexible(
            child: Text(
              text,
              style: TextStyle(color: color, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

/// The bank's e-statement for a bill, with the same actions as the LINE
/// message: 補上漏記的／以帳單金額核對／先不要.
class _StatementSection extends StatefulWidget {
  const _StatementSection({
    required this.statement,
    required this.calculatedMinor,
    required this.canWrite,
    required this.onAction,
  });

  final CardStatementImport statement;
  final int calculatedMinor;
  final bool canWrite;
  final Future<CardStatementActionResult> Function(String action) onAction;

  @override
  State<_StatementSection> createState() => _StatementSectionState();
}

class _StatementSectionState extends State<_StatementSection> {
  bool _busy = false;
  bool _done = false;
  String? _message;
  bool _messageIsError = false;

  Future<void> _run(String action) async {
    setState(() {
      _busy = true;
      _message = null;
    });
    final result = await widget.onAction(action);
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = result.ok;
      _message = result.ok ? '${result.message}\n關閉後重新打開帳單即可看到更新後的明細。' : result.message;
      _messageIsError = !result.ok;
    });
  }

  String _lineText(CardStatementLine line) {
    final date = line.date == null ? '' : '${line.date!.month}/${line.date!.day} ';
    final suffix = switch (line.kind) {
      'installment' => '（分期）',
      'fee' => '（費用）',
      'refund' => '（退款）',
      _ => '',
    };
    return '・$date${line.description} ${moneyText(line.amountMinor)}$suffix';
  }

  List<Widget> _list(String title, List<CardStatementLine> lines, int limit) => [
    if (lines.isNotEmpty) ...[
      const SizedBox(height: AppGap.sm),
      Text(
        '$title（${lines.length} 筆）',
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
      for (final line in lines.take(limit)) Text(_lineText(line)),
      if (lines.length > limit) Text('…另外 ${lines.length - limit} 筆'),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final statement = widget.statement;
    final difference = statement.newChargesMinor - widget.calculatedMinor;
    final pending = statement.isPending && !_done;
    final fillable = statement.fillableCount;
    final due = statement.dueDate;
    final missingInLedger = [
      for (final line in statement.missingInLedger)
        if (line.kind != 'payment') line,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Icon(Icons.receipt_long_outlined, size: 18),
            const SizedBox(width: AppGap.sm),
            Expanded(
              child: Text(
                '${statement.bankName}電子帳單',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            Text(switch (statement.status) {
              'applied' => '已核對',
              'dismissed' => '已略過',
              _ => '待確認',
            }),
          ],
        ),
        Text(
          '銀行本期新增 ${moneyText(statement.newChargesMinor)}'
          '${due == null ? '' : '・繳款截止 ${dateText(due)}'}',
        ),
        if (statement.carryoverMinor != 0)
          Text(
            '應繳總額 ${moneyText(statement.totalDueMinor)}，含上期未繳清 ${moneyText(statement.carryoverMinor)}',
          ),
        if (!statement.balanced)
          Text(
            '帳單明細加總跟應繳金額對不上，解析可能有誤，請以紙本／銀行 App 為準。',
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
        if (statement.status == 'parsed')
          Text(
            difference == 0
                ? '跟快記帳明細一致'
                : '快記帳明細 ${moneyText(widget.calculatedMinor)}・差 ${moneyText(difference)}',
          ),
        // With every statement line available, the 對帳勾稽 table below
        // shows these per charge instead.
        if (statement.status == 'parsed' && statement.lines.isEmpty) ...[
          ..._list('帳單有、快記帳沒有', missingInLedger, 12),
          ..._list('快記帳有、帳單沒有', statement.missingOnStatement, 6),
        ],
        if (statement.filledCount != null)
          Text('已從帳單補登 ${statement.filledCount} 筆'),
        if (_message != null) ...[
          const SizedBox(height: AppGap.sm),
          Text(
            _message!,
            style: TextStyle(
              color: _messageIsError
                  ? Theme.of(context).colorScheme.error
                  : null,
            ),
          ),
        ],
        if (pending) ...[
          const SizedBox(height: AppGap.md),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (fillable > 0)
                FButton(
                  mainAxisSize: MainAxisSize.min,
                  onPress: _busy || !widget.canWrite ? null : () => _run('fill'),
                  child: Text('補上漏記的 $fillable 筆'),
                ),
              FButton(
                mainAxisSize: MainAxisSize.min,
                onPress: _busy || !widget.canWrite ? null : () => _run('apply'),
                child: const Text('以帳單金額核對'),
              ),
              FButton(
                variant: FButtonVariant.ghost,
                mainAxisSize: MainAxisSize.min,
                onPress: _busy || !widget.canWrite ? null : () => _run('dismiss'),
                child: const Text('先不要'),
              ),
            ],
          ),
          const SizedBox(height: AppGap.xs),
          Text(
            fillable > 0
                ? '「補上漏記的」會新增帳單有、快記帳沒有的消費（自動猜分類），補完一致就自動核對；「以帳單金額核對」只把帳單金額設成銀行的數字。'
                : '「以帳單金額核對」會把帳單金額設成銀行的數字，差額記入核對差額。',
            style: TextStyle(color: context.colors.textMuted, fontSize: AppFontSize.caption),
          ),
        ],
      ],
    );
  }
}

class _DateField extends StatelessWidget {
  const _DateField({
    required this.label,
    required this.date,
    required this.onChanged,
  });
  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) => KgzValueField(
    label: label,
    value: dateText(date),
    onTap: () async {
      final value = await showKgzDatePicker(
        context: context,
        initialDate: date,
        firstDate: DateTime(2000),
        lastDate: DateTime.now().add(const Duration(days: 730)),
      );
      if (value != null) onChanged(value);
    },
  );
}
