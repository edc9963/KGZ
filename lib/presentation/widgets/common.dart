import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:forui/forui.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart';

import '../../application/app_store.dart';
import '../design_tokens.dart';
import 'kgz_layout.dart';

export 'kgz_layout.dart';

String moneyText(int minor, {String currency = 'TWD', bool mask = false}) {
  if (mask) return '$currency ••••••';
  final digits = currency == 'TWD' || currency == 'JPY' ? 0 : 2;
  return NumberFormat.currency(
    locale: 'zh_TW',
    symbol: currency == 'TWD' ? r'NT$' : currency,
    decimalDigits: digits,
  ).format(minor / 100);
}

String compactMoneyText(
  int minor, {
  String currency = 'TWD',
  bool mask = false,
}) {
  if (mask) return '$currency ••••••';
  final major = minor / 100;
  if (major.abs() < 10000) {
    return moneyText(minor, currency: currency);
  }
  final divisor = major.abs() >= 100000000 ? 100000000 : 10000;
  final unit = divisor == 100000000 ? '億' : '萬';
  final scaled = major.abs() / divisor;
  final truncated = (scaled * 10).floor() / 10;
  final amount = NumberFormat('0.#', 'zh_TW').format(truncated);
  final sign = minor < 0 ? '-' : '';
  final symbol = currency == 'TWD' ? r'NT$' : currency;
  return '$sign$symbol$amount$unit';
}

String dateText(DateTime date) => DateFormat('yyyy/MM/dd').format(date);

int parseMoney(String text) =>
    ((double.tryParse(text.replaceAll(',', '')) ?? 0) * 100).round();

/// Largest amount a money field accepts: 12 integer digits
/// (NT\$999,999,999,999.99), far beyond any real record but well inside
/// the integer minor units the ledger stores.
const maxMoneyIntegerDigits = 12;

/// Validates an amount typed into a [MoneyField]: required, at most two
/// decimals, at most [maxMoneyIntegerDigits] integer digits and — unless
/// [allowZero]/[allowNegative] — greater than zero. Returns the message to
/// show, or null when the amount is fine.
String? validateMoneyInput(
  String? text, {
  bool required = true,
  bool allowZero = false,
  bool allowNegative = false,
}) {
  final raw = (text ?? '').replaceAll(',', '').trim();
  if (raw.isEmpty) return required ? '請輸入金額' : null;
  final match = RegExp(r'^(-?)(\d*)(?:\.(\d*))?$').firstMatch(raw);
  if (match == null || '${match[2]}${match[3] ?? ''}'.isEmpty) {
    return '請輸入有效的金額';
  }
  if ((match[3] ?? '').length > 2) return '金額最多兩位小數';
  final integer = match[2]!.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  if (integer.length > maxMoneyIntegerDigits) return '金額過大';
  final minor = parseMoney(raw);
  if (minor < 0 && !allowNegative) return '金額不可為負數';
  if (minor == 0 && !allowZero) return '金額需大於 0';
  return null;
}

/// Groups the integer part with thousands separators while typing and
/// refuses edits that would make an invalid amount (a second '.', a '-'
/// that isn't leading, a third decimal or more than
/// [maxMoneyIntegerDigits] integer digits). The caret keeps its place
/// relative to the digits around it.
class MoneyInputFormatter extends TextInputFormatter {
  const MoneyInputFormatter({this.allowNegative = true});

  final bool allowNegative;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final raw = newValue.text.replaceAll(',', '');
    if (raw.isEmpty) return newValue.copyWith(text: '');
    final match = RegExp(
      allowNegative ? r'^(-?)(\d*)(\.\d{0,2})?$' : r'^()(\d*)(\.\d{0,2})?$',
    ).firstMatch(raw);
    if (match == null) return oldValue;
    final sign = match[1]!;
    final integer = match[2]!;
    final fraction = match[3] ?? '';
    if (integer.length > maxMoneyIntegerDigits) return oldValue;
    final grouped = integer.replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final text = '$sign$grouped$fraction';
    // Count the non-comma characters before the caret, then find the same
    // spot in the regrouped text.
    final caret = newValue.selection.baseOffset.clamp(0, newValue.text.length);
    final significant = newValue.text
        .substring(0, caret)
        .replaceAll(',', '')
        .length;
    var offset = 0;
    var seen = 0;
    while (offset < text.length && seen < significant) {
      if (text[offset] != ',') seen += 1;
      offset += 1;
    }
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: offset),
    );
  }
}

double parseQuantity(String text) =>
    double.tryParse(text.replaceAll(',', '')) ?? 0;

/// Page title block from the Figma redesign: a small muted
/// "KGZ / workspace" breadcrumb, a heavy 26px title and a muted subtitle.
class PageHeader extends StatelessWidget {
  const PageHeader({
    required this.title,
    this.subtitle,
    this.action,
    this.dockAction = true,
    this.breadcrumb,
    super.key,
  });

  final String title;
  final String? subtitle;
  final Widget? action;
  final bool dockAction;

  /// Workspace name shown as "KGZ / [breadcrumb]" above the title.
  final String? breadcrumb;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final scope = WorkspaceScope.maybeOf(context);
      final phone = constraints.maxWidth < AppBreakpoints.mobile;
      // Phones already show the brand bar and the bottom navigation, so the
      // "KGZ / workspace" path only costs vertical space there.
      final crumb = phone ? null : breadcrumb ?? scope?.label;
      final tabs = scope?.tabs;
      final dock =
          constraints.maxWidth < AppBreakpoints.mobile &&
          scope?.mobileActions != null &&
          dockAction;
      if (scope?.mobileActions != null &&
          TickerMode.valuesOf(context).enabled) {
        final route = ModalRoute.of(context);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!context.mounted ||
              !TickerMode.valuesOf(context).enabled ||
              (route != null && !route.isCurrent)) {
            return;
          }
          final controller = scope!.mobileActions!;
          final next = dock ? action : null;
          if (!controller.value.containsKey(scope.path) ||
              controller.value[scope.path] != next) {
            controller.value = {...controller.value, scope.path: next};
          }
        });
      }
      final heading = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (crumb != null) ...[
            Text(
              'KGZ  /  $crumb',
              style: TextStyle(
                color: context.colors.textMuted,
                fontSize: AppFontSize.caption,
                letterSpacing: .4,
              ),
            ),
            const SizedBox(height: AppGap.xxs),
          ],
          Text(
            title,
            style: Theme.of(
              context,
            ).textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w900),
          ),
          if (subtitle?.isNotEmpty == true) ...[
            const SizedBox(height: AppGap.xs),
            Text(
              subtitle!,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: context.colors.textMuted),
            ),
          ],
        ],
      );
      final Widget header;
      if (constraints.maxWidth < AppBreakpoints.mobile &&
          action != null &&
          !dock &&
          dockAction) {
        header = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            heading,
            const SizedBox(height: AppGap.lg),
            Align(alignment: Alignment.centerLeft, child: action!),
          ],
        );
      } else {
        header = Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: heading),
            if (action != null && !dock) ...[
              const SizedBox(width: AppGap.lg),
              Flexible(child: action!),
            ],
          ],
        );
      }
      if (tabs == null) return header;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          SizedBox(height: phone ? 12 : 16),
          tabs,
        ],
      );
    },
  );
}

class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(40),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: context.colors.accentPale,
              borderRadius: BorderRadius.circular(AppRadius.lg),
            ),
            child: Icon(icon, size: 32, color: context.colors.accent),
          ),
          const SizedBox(height: AppGap.lg),
          Text(
            title,
            textAlign: TextAlign.center,
            style: Theme.of(
              context,
            ).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: AppGap.sm),
          Text(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(color: context.colors.textMuted),
          ),
          if (action != null) ...[const SizedBox(height: AppGap.lg), action!],
        ],
      ),
    ),
  );
}

class SummaryCard extends StatelessWidget {
  const SummaryCard({
    required this.label,
    required this.value,
    required this.icon,
    this.compactValue,
    this.tone,
    this.caption,
    this.onTap,
    super.key,
  });

  final String label;
  final String value;
  final String? compactValue;
  final IconData icon;
  final Color? tone;
  final String? caption;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final color = tone ?? context.colors.text;
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 200;
        final valueStyle =
            (compact
                    ? Theme.of(context).textTheme.titleLarge
                    : Theme.of(context).textTheme.headlineSmall)
                ?.copyWith(fontWeight: FontWeight.w800, color: color);
        final valuePainter = TextPainter(
          text: TextSpan(text: value, style: valueStyle),
          maxLines: 1,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
        )..layout();
        final valueWidth = constraints.maxWidth - (compact ? 28 : 40);
        const minimumFullValueScale = .64;
        final useCompactValue =
            compact &&
            compactValue != null &&
            valuePainter.width * minimumFullValueScale > valueWidth;
        final shownValue = useCompactValue ? compactValue! : value;
        final content = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.all(compact ? 14 : 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: context.colors.textMuted,
                            fontSize: AppFontSize.small,
                          ),
                        ),
                      ),
                      const SizedBox(width: AppGap.sm),
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: color.withValues(alpha: .12),
                          borderRadius: BorderRadius.circular(AppRadius.sm),
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(compact ? 5 : 6),
                          child: Icon(
                            icon,
                            color: color,
                            size: compact ? 15 : 17,
                          ),
                        ),
                      ),
                      if (onTap != null) ...[
                        const SizedBox(width: AppGap.xs),
                        Icon(
                          Icons.chevron_right,
                          size: compact ? 16 : 18,
                          color: context.colors.textMuted,
                        ),
                      ],
                    ],
                  ),
                  SizedBox(height: compact ? 8 : 12),
                  SizedBox(
                    width: double.infinity,
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(shownValue, maxLines: 1, style: valueStyle),
                    ),
                  ),
                  if (caption != null) ...[
                    const SizedBox(height: AppGap.sm),
                    Text(
                      caption!,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: context.colors.textMuted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        );
        return Semantics(
          button: onTap != null,
          label:
              '${onTap == null ? '' : '查看'}$label，$value${caption == null ? '' : '，$caption'}',
          excludeSemantics: true,
          child: KgzCard(onTap: onTap, child: content),
        );
      },
    );
  }
}

class CategoryBadge extends StatelessWidget {
  const CategoryBadge({required this.category, super.key});

  final String category;

  @override
  Widget build(BuildContext context) {
    final visual = categoryVisual(category, context.colors);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: visual.pale,
        borderRadius: BorderRadius.circular(AppRadius.sm),
      ),
      child: Text(
        category,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: visual.color,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class CategoryAvatar extends StatelessWidget {
  const CategoryAvatar({required this.category, super.key});

  final String category;

  @override
  Widget build(BuildContext context) {
    final visual = categoryVisual(category, context.colors);
    return FAvatar.raw(
      style: FAvatarStyleDelta.delta(backgroundColor: visual.pale),
      child: Icon(visual.icon, color: visual.color, size: 20),
    );
  }
}

/// Curated color-palette picker for a bookkeeping category: a row of
/// tappable swatches (one per [categoryColorOptions] entry) plus a trailing
/// swatch that opens [_CustomColorDialog] for picking any RGB color via a
/// saturation/value field, a hue slider and a hex code field. The result is
/// always reported back through [onChanged] as a category `colorKey` value —
/// either a preset key (e.g. `'teal'`) or a `#RRGGBB` hex string for a custom
/// pick — see [resolveCategoryColorKey] for how that key is turned back into
/// a [Color] everywhere else in the app (including the reports pie chart).
class CategoryColorPicker extends StatelessWidget {
  const CategoryColorPicker({
    required this.value,
    required this.onChanged,
    super.key,
  });

  final String value;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final customColor = categoryColorOptions.containsKey(value)
        ? null
        : parseHexColor(value);
    return Wrap(
      spacing: 12,
      runSpacing: 12,
      children: [
        for (final entry in categoryColorOptions.entries)
          _ColorSwatch(
            color: entry.value,
            selected: value == entry.key,
            onTap: () => onChanged(entry.key),
          ),
        _ColorSwatch(
          color: customColor,
          selected: customColor != null,
          isCustom: true,
          onTap: () async {
            final picked = await showFDialog<Color>(
              useRootNavigator: true,
              context: context,
              builder: (_, _, _) => _CustomColorDialog(
                initial: customColor ?? categoryColorOptions.values.first,
              ),
            );
            if (picked != null) onChanged(colorToHex(picked));
          },
        ),
      ],
    );
  }
}

Color _iconColorFor(Color background) =>
    ThemeData.estimateBrightnessForColor(background) == Brightness.dark
    ? Colors.white
    : Colors.black87;

class _ColorSwatch extends StatelessWidget {
  const _ColorSwatch({
    required this.onTap,
    this.color,
    this.selected = false,
    this.isCustom = false,
  });

  final Color? color;
  final bool selected;
  final bool isCustom;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => FTappable(
    onPress: onTap,
    selected: selected,
    semanticsLabel: isCustom ? '自訂顏色' : null,
    child: Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: color,
        gradient: color == null
            ? const SweepGradient(
                colors: [
                  Color(0xFFE4765B),
                  Color(0xFFB8893E),
                  Color(0xFF719681),
                  Color(0xFF2A9D8F),
                  Color(0xFF568EAE),
                  Color(0xFF9277A6),
                  Color(0xFFBC7182),
                  Color(0xFFE4765B),
                ],
              )
            : null,
        border: Border.all(
          color: selected ? context.colors.text : context.colors.border,
          width: selected ? 2.5 : 1,
        ),
      ),
      alignment: Alignment.center,
      child: color == null
          ? const Icon(Icons.colorize, size: 16, color: Colors.white)
          : selected
          ? Icon(Icons.check, size: 16, color: _iconColorFor(color!))
          : null,
    ),
  );
}

/// Full RGB custom-color picker shown from [CategoryColorPicker]'s trailing
/// swatch: a saturation/value field, a hue slider, and a hex code field, all
/// kept in sync with an internal [HSVColor]. Pops the chosen [Color] on
/// confirm, or null on cancel.
class _CustomColorDialog extends StatefulWidget {
  const _CustomColorDialog({required this.initial});

  final Color initial;

  @override
  State<_CustomColorDialog> createState() => _CustomColorDialogState();
}

class _CustomColorDialogState extends State<_CustomColorDialog> {
  late HSVColor _hsv;
  late final TextEditingController _hexController;

  @override
  void initState() {
    super.initState();
    _hsv = HSVColor.fromColor(widget.initial);
    _hexController = TextEditingController(
      text: colorToHex(widget.initial).substring(1),
    );
  }

  @override
  void dispose() {
    _hexController.dispose();
    super.dispose();
  }

  Color get _color => _hsv.toColor();

  void _updateFromHsv(HSVColor next) {
    setState(() {
      _hsv = next;
      _hexController.text = colorToHex(next.toColor()).substring(1);
    });
  }

  void _updateFromHex(String text) {
    final parsed = parseHexColor(text);
    if (parsed == null) return;
    setState(() => _hsv = HSVColor.fromColor(parsed));
  }

  @override
  Widget build(BuildContext context) => KgzDialog(
    title: const Text('自訂顏色'),
    content: SizedBox(
      width: 320,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _SaturationValueField(
            hue: _hsv.hue,
            saturation: _hsv.saturation,
            value: _hsv.value,
            onChanged: (s, v) =>
                _updateFromHsv(_hsv.withSaturation(s).withValue(v)),
          ),
          const SizedBox(height: AppGap.lg),
          _HueSlider(
            hue: _hsv.hue,
            onChanged: (h) => _updateFromHsv(_hsv.withHue(h)),
          ),
          const SizedBox(height: AppGap.lg),
          Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: _color,
                  shape: BoxShape.circle,
                  border: Border.all(color: context.colors.border),
                ),
              ),
              const SizedBox(width: AppGap.md),
              Expanded(
                child: FTextField(
                  control: FTextFieldControl.managed(
                    controller: _hexController,
                    onChange: (value) => _updateFromHex(value.text),
                  ),
                  label: Text('色碼'),
                  prefixBuilder: (context, style, variants) => Padding(
                    padding: const EdgeInsetsDirectional.only(
                      start: 12,
                      end: 4,
                    ),
                    child: Text(
                      '#',
                      style: TextStyle(
                        color: context.theme.colors.mutedForeground,
                      ),
                    ),
                  ),
                  maxLength: 6,
                  textCapitalization: TextCapitalization.characters,
                ),
              ),
            ],
          ),
        ],
      ),
    ),
    actions: [
      FButton(
        variant: FButtonVariant.ghost,
        mainAxisSize: MainAxisSize.min,
        onPress: () => Navigator.pop(context),
        child: const Text('取消'),
      ),
      FButton(
        mainAxisSize: MainAxisSize.min,
        onPress: () => Navigator.pop(context, _color),
        child: const Text('選擇'),
      ),
    ],
  );
}

/// Drag-to-pick saturation/value square for a fixed [hue]: horizontal axis
/// is saturation (white → fully-saturated hue), vertical axis is value
/// (that hue → black).
class _SaturationValueField extends StatelessWidget {
  const _SaturationValueField({
    required this.hue,
    required this.saturation,
    required this.value,
    required this.onChanged,
  });

  final double hue;
  final double saturation;
  final double value;
  final void Function(double saturation, double value) onChanged;

  @override
  Widget build(BuildContext context) {
    final hueColor = HSVColor.fromAHSV(1, hue, 1, 1).toColor();
    return LayoutBuilder(
      builder: (context, constraints) {
        void handle(Offset local) {
          final width = constraints.maxWidth;
          const height = 160.0;
          final s = (local.dx / width).clamp(0.0, 1.0);
          final v = 1 - (local.dy / height).clamp(0.0, 1.0);
          onChanged(s, v);
        }

        return GestureDetector(
          onPanDown: (details) => handle(details.localPosition),
          onPanUpdate: (details) => handle(details.localPosition),
          child: SizedBox(
            height: 160,
            width: double.infinity,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(AppRadius.sm),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Container(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [Colors.white, hueColor],
                      ),
                    ),
                  ),
                  const DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Colors.transparent, Colors.black],
                      ),
                    ),
                  ),
                  Positioned(
                    left: saturation * constraints.maxWidth - 8,
                    top: (1 - value) * 160 - 8,
                    child: IgnorePointer(
                      child: _Thumb(
                        color: HSVColor.fromAHSV(
                          1,
                          hue,
                          saturation,
                          value,
                        ).toColor(),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Drag-to-pick hue strip across the full spectrum, driving
/// [_SaturationValueField]'s background hue.
class _HueSlider extends StatelessWidget {
  const _HueSlider({required this.hue, required this.onChanged});

  final double hue;
  final ValueChanged<double> onChanged;

  static final _hueColors = List.generate(
    7,
    (i) => HSVColor.fromAHSV(1, i * 60.0, 1, 1).toColor(),
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      void handle(Offset local) {
        final h = (local.dx / constraints.maxWidth).clamp(0.0, 1.0) * 360;
        onChanged(h.clamp(0.0, 359.9));
      }

      return GestureDetector(
        onPanDown: (details) => handle(details.localPosition),
        onPanUpdate: (details) => handle(details.localPosition),
        child: SizedBox(
          height: 28,
          width: double.infinity,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(AppRadius.md),
                child: Container(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(colors: _hueColors),
                  ),
                ),
              ),
              Positioned(
                left: (hue / 360) * constraints.maxWidth - 4,
                top: -2,
                bottom: -2,
                child: IgnorePointer(
                  child: Container(
                    width: 8,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(AppRadius.xs),
                      color: Colors.white,
                      border: Border.all(color: Colors.black26),
                      boxShadow: const [
                        BoxShadow(color: Colors.black38, blurRadius: 2),
                      ],
                    ),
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

class _Thumb extends StatelessWidget {
  const _Thumb({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 16,
    height: 16,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: color,
      border: Border.all(color: Colors.white, width: 2),
      boxShadow: const [BoxShadow(color: Colors.black38, blurRadius: 3)],
    ),
  );
}

class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid({
    required this.children,
    this.minWidth = 230,
    this.spacing = 16,
    this.mobileSpacing = 12,
    this.mobileColumns = 2,
    super.key,
  });

  final List<Widget> children;
  final double minWidth;
  final double spacing;
  final double mobileSpacing;
  final int mobileColumns;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      if (children.isEmpty) return const SizedBox.shrink();
      final mobile = constraints.maxWidth < AppBreakpoints.mobile;
      final effectiveSpacing = mobile ? mobileSpacing : spacing;
      final columns = mobile
          ? mobileColumns.clamp(1, children.length)
          : (constraints.maxWidth / minWidth).floor().clamp(
              1,
              children.length.clamp(1, 4),
            );
      final width =
          ((constraints.maxWidth - effectiveSpacing * (columns - 1)) / columns)
              .clamp(0.0, double.infinity);
      return Wrap(
        spacing: effectiveSpacing,
        runSpacing: effectiveSpacing,
        children: children
            .map((child) => SizedBox(width: width, child: child))
            .toList(),
      );
    },
  );
}

Future<bool> confirmDelete(BuildContext context, String label) async =>
    await showFDialog<bool>(
      useRootNavigator: true,
      context: context,
      builder: (context, _, _) => KgzDialog(
        title: Text('刪除$label？'),
        content: const Text('相關金額將立即重新計算，此動作無法復原。'),
        actions: [
          FButton(
            variant: FButtonVariant.ghost,
            mainAxisSize: MainAxisSize.min,
            onPress: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          FButton(
            variant: FButtonVariant.destructive,
            mainAxisSize: MainAxisSize.min,
            onPress: () {
              HapticFeedback.mediumImpact();
              Navigator.pop(context, true);
            },
            child: const Text('刪除'),
          ),
        ],
      ),
    ) ??
    false;

/// Short confirmation toast (forui [showFToast]) after a successful save.
void showSaved(BuildContext context, [String message = '已儲存']) {
  HapticFeedback.lightImpact();
  showNotice(context, message, icon: FLucideIcons.circleCheck);
}

/// App-wide toast for brief feedback; replaces Material snack bars.
void showNotice(
  BuildContext context,
  String message, {
  IconData icon = FLucideIcons.info,
  bool error = false,
}) {
  showFToast(
    context: context,
    icon: Icon(error ? FLucideIcons.circleAlert : icon),
    variant: error ? FToastVariant.destructive : FToastVariant.primary,
    title: Text(message),
  );
}

/// forui field prefix showing a short muted text such as a currency symbol.
Widget Function(BuildContext, FTextFieldStyle, Set<FTextFieldVariant>)
fieldPrefixText(String text) =>
    (context, style, variants) => Padding(
      padding: const EdgeInsetsDirectional.only(start: 12, end: 4),
      child: Text(
        text,
        style: TextStyle(color: context.theme.colors.mutedForeground),
      ),
    );

String accountName(AppStore store, String? id) =>
    store.accountById(id)?.name ?? '未指定';

/// Free-text item name field (forui [FTextFormField]) with a menu of
/// [suggestions] — the names previously used under the selected category —
/// so repeat entries can be picked instead of retyped.
class ItemNameField extends StatelessWidget {
  const ItemNameField({
    super.key,
    required this.controller,
    required this.suggestions,
    this.label,
    this.description,
    this.hint,
    this.autofocus = false,
    this.textInputAction,
    this.validator,
  });

  final TextEditingController controller;
  final List<String> suggestions;
  final Widget? label;
  final Widget? description;
  final String? hint;
  final bool autofocus;
  final TextInputAction? textInputAction;
  final FormFieldValidator<String>? validator;

  @override
  Widget build(BuildContext context) => FTextFormField(
    control: FTextFieldControl.managed(controller: controller),
    label: label,
    description: description,
    hint: hint,
    autofocus: autofocus,
    textInputAction: textInputAction,
    validator: validator ?? (_) => null,
    suffixBuilder: suggestions.isEmpty
        ? null
        : (context, style, variants) => KgzPopoverMenu<String>(
            semanticsLabel: '選擇常用項目',
            icon: const Icon(FLucideIcons.chevronDown),
            maxHeight: 320,
            entries: [for (final name in suggestions) KgzMenuEntry(name, name)],
            onSelected: (value) {
              HapticFeedback.selectionClick();
              controller.value = TextEditingValue(
                text: value,
                selection: TextSelection.collapsed(offset: value.length),
              );
            },
          ),
  );
}

/// The money-amount input used across the app, on forui's
/// [FTextFormField]. Tapping the field (or its calculator icon) opens a
/// small calculator so the user can add/subtract/multiply/divide their way
/// to the amount instead of typing it digit by digit.
class MoneyField extends StatelessWidget {
  const MoneyField({
    required this.controller,
    this.label,
    this.description,
    this.hint,
    this.prefixText,
    this.suffix,
    this.contentTextStyle,
    this.validator,
    this.onChanged,
    this.autofocus = false,
    this.enabled = true,
    this.readOnly = false,
    this.textAlign = TextAlign.start,
    this.keyboardType,
    this.inputFormatters,
    this.textInputAction,
    this.allowNegative = true,
    this.autovalidateMode = AutovalidateMode.disabled,
    super.key,
  });

  final TextEditingController controller;

  /// Whether a leading '-' may be typed (balance corrections need it;
  /// expense and income amounts don't).
  final bool allowNegative;

  /// Pass [AutovalidateMode.onUserInteraction] to show [validator]'s message
  /// while typing instead of only on save.
  final AutovalidateMode autovalidateMode;
  final Widget? label;
  final Widget? description;
  final String? hint;

  /// Short text in front of the amount, e.g. a currency code.
  final String? prefixText;

  /// Extra trailing widget, shown before the calculator button.
  final Widget? suffix;

  /// Size/weight override for the typed amount (e.g. the hero amount in
  /// quick entry). Only `fontSize` and `fontWeight` are applied.
  final TextStyle? contentTextStyle;
  final FormFieldValidator<String>? validator;
  final ValueChanged<String>? onChanged;
  final bool autofocus;
  final bool enabled;
  final bool readOnly;
  final TextAlign textAlign;

  // On touch devices the calculator pop-up replaces the on-screen keyboard
  // entirely and these are ignored; on desktop the field accepts typing
  // (including the numeric keypad) and these are applied as usual.
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? inputFormatters;
  final TextInputAction? textInputAction;

  bool get _calculatorEnabled => enabled && !readOnly;

  /// Desktop users (including the web app on a Windows/macOS/Linux
  /// browser) have a physical keyboard, so the field takes typed digits
  /// directly and the calculator moves to the suffix button. Phones and
  /// tablets keep tap-to-open-calculator, which avoids the soft keyboard.
  static bool get _acceptsTyping => switch (defaultTargetPlatform) {
    TargetPlatform.windows ||
    TargetPlatform.macOS ||
    TargetPlatform.linux => true,
    _ => false,
  };

  static final _amountCharacters = FilteringTextInputFormatter.allow(
    RegExp(r'[0-9.,\-]'),
  );

  Future<void> _openCalculator(BuildContext context) async {
    if (!_calculatorEnabled) return;
    final result = await showMoneyCalculator(
      context,
      initialValue: controller.text,
    );
    if (result == null) return;
    controller.value = TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: result.length),
    );
    onChanged?.call(result);
  }

  @override
  Widget build(BuildContext context) {
    final calculatorButton = _calculatorEnabled
        ? FTooltip(
            tipBuilder: (context, _) => const Text('小算盤'),
            child: FButton.icon(
              variant: FButtonVariant.ghost,
              onPress: () => _openCalculator(context),
              semanticsLabel: '小算盤',
              child: const Icon(FLucideIcons.calculator),
            ),
          )
        : null;
    final trailing = [?suffix, ?calculatorButton];
    final style = contentTextStyle == null
        ? const FTextFieldStyleDelta.context()
        : FTextFieldStyleDelta.delta(
            contentTextStyle: FVariantsDelta.delta([
              FVariantOperation.all(
                TextStyleDelta.delta(
                  fontSize: contentTextStyle!.fontSize,
                  fontWeight: contentTextStyle!.fontWeight,
                ),
              ),
            ]),
          );
    final typing = _acceptsTyping;
    return FTextFormField(
      control: FTextFieldControl.managed(
        controller: controller,
        onChange: typing && onChanged != null
            ? (value) => onChanged!(value.text)
            : null,
      ),
      style: style,
      label: label,
      description: description,
      hint: hint,
      readOnly: typing ? readOnly : true,
      showCursor: typing ? null : true,
      enableInteractiveSelection: typing,
      enabled: enabled,
      autofocus: autofocus,
      textAlign: textAlign,
      keyboardType: typing
          ? keyboardType ??
                const TextInputType.numberWithOptions(
                  decimal: true,
                  signed: true,
                )
          : null,
      inputFormatters: typing
          ? [
              _amountCharacters,
              MoneyInputFormatter(allowNegative: allowNegative),
              ...?inputFormatters,
            ]
          : null,
      textInputAction: typing ? textInputAction : null,
      validator: validator ?? (_) => null,
      autovalidateMode: autovalidateMode,
      onTap: typing || readOnly ? null : () => _openCalculator(context),
      prefixBuilder: prefixText == null ? null : fieldPrefixText(prefixText!),
      suffixBuilder: trailing.isEmpty
          ? null
          : (context, style, variants) =>
                Row(mainAxisSize: MainAxisSize.min, children: trailing),
    );
  }
}

/// Shows the mini calculator used by [MoneyField] and returns the
/// confirmed amount as a plain decimal string (e.g. `1234.5`), or null if
/// the user dismissed it without confirming.
Future<String?> showMoneyCalculator(
  BuildContext context, {
  String? initialValue,
}) {
  final compact = MediaQuery.sizeOf(context).width < 600;
  if (compact) {
    return showFSheet<String>(
      useRootNavigator: true,
      context: context,
      side: FLayout.btt,
      mainAxisMaxRatio: null,
      builder: (context) => DecoratedBox(
        decoration: BoxDecoration(
          color: context.theme.colors.background,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(AppRadius.xl)),
          border: Border(top: BorderSide(color: context.theme.colors.border)),
        ),
        child: _MoneyCalculatorSheet(initialValue: initialValue),
      ),
    );
  }
  return showFDialog<String>(
    useRootNavigator: true,
    context: context,
    builder: (context, style, animation) => FDialog(
      animation: animation,
      constraints: const BoxConstraints(maxWidth: 360),
      builder: (context, style) =>
          _MoneyCalculatorSheet(initialValue: initialValue),
    ),
  );
}

enum _CalcOp { add, subtract, multiply, divide }

extension on _CalcOp {
  String get symbol => switch (this) {
    _CalcOp.add => '+',
    _CalcOp.subtract => '−',
    _CalcOp.multiply => '×',
    _CalcOp.divide => '÷',
  };
}

class _MoneyCalculatorSheet extends StatefulWidget {
  const _MoneyCalculatorSheet({this.initialValue});

  final String? initialValue;

  @override
  State<_MoneyCalculatorSheet> createState() => _MoneyCalculatorSheetState();
}

class _MoneyCalculatorSheetState extends State<_MoneyCalculatorSheet> {
  late String _display;
  double? _accumulator;
  _CalcOp? _pendingOp;
  bool _justEvaluatedOrOperated = true;
  bool _overwriteOnNextDigit = true;

  @override
  void initState() {
    super.initState();
    final seed = double.tryParse(
      (widget.initialValue ?? '').replaceAll(',', '').trim(),
    );
    _display = seed == null || seed == 0 ? '0' : _formatNumber(seed);
  }

  String _formatNumber(double value) {
    if (value == value.roundToDouble() && value.abs() < 1e15) {
      return value.toStringAsFixed(0);
    }
    var text = value.toStringAsFixed(2);
    text = text.replaceFirst(RegExp(r'0$'), '');
    text = text.replaceFirst(RegExp(r'\.$'), '');
    return text;
  }

  double get _currentValue => double.tryParse(_display) ?? 0;

  double _compute(double a, _CalcOp op, double b) => switch (op) {
    _CalcOp.add => a + b,
    _CalcOp.subtract => a - b,
    _CalcOp.multiply => a * b,
    _CalcOp.divide => b == 0 ? 0 : a / b,
  };

  void _pressDigit(String digit) {
    setState(() {
      if (_overwriteOnNextDigit) {
        _display = digit == '.' ? '0.' : digit;
      } else if (digit == '.') {
        if (!_display.contains('.')) _display += '.';
      } else if (_display == '0') {
        _display = digit;
      } else {
        _display += digit;
      }
      _overwriteOnNextDigit = false;
      _justEvaluatedOrOperated = false;
    });
  }

  void _pressOperator(_CalcOp op) {
    setState(() {
      if (_pendingOp != null && !_justEvaluatedOrOperated) {
        _accumulator = _compute(_accumulator ?? 0, _pendingOp!, _currentValue);
      } else {
        _accumulator = _currentValue;
      }
      _pendingOp = op;
      _display = _formatNumber(_accumulator!);
      _overwriteOnNextDigit = true;
      _justEvaluatedOrOperated = true;
    });
  }

  void _pressEquals() {
    setState(() {
      if (_pendingOp != null) {
        _accumulator = _compute(_accumulator ?? 0, _pendingOp!, _currentValue);
        _display = _formatNumber(_accumulator!);
        _pendingOp = null;
      }
      _overwriteOnNextDigit = true;
      _justEvaluatedOrOperated = true;
    });
  }

  void _pressClear() {
    setState(() {
      _display = '0';
      _accumulator = null;
      _pendingOp = null;
      _overwriteOnNextDigit = true;
      _justEvaluatedOrOperated = true;
    });
  }

  void _pressBackspace() {
    setState(() {
      if (_overwriteOnNextDigit || _display.length <= 1) {
        _display = '0';
        _overwriteOnNextDigit = true;
      } else {
        _display = _display.substring(0, _display.length - 1);
      }
    });
  }

  void _pressSign() {
    setState(() {
      if (_display == '0') return;
      _display = _display.startsWith('-')
          ? _display.substring(1)
          : '-$_display';
    });
  }

  void _confirm() {
    if (_pendingOp != null) {
      _accumulator = _compute(_accumulator ?? 0, _pendingOp!, _currentValue);
      _display = _formatNumber(_accumulator!);
    }
    Navigator.pop(context, _display == '0' ? '0' : _display);
  }

  static final _numpadDigits = {
    LogicalKeyboardKey.numpad0: '0',
    LogicalKeyboardKey.numpad1: '1',
    LogicalKeyboardKey.numpad2: '2',
    LogicalKeyboardKey.numpad3: '3',
    LogicalKeyboardKey.numpad4: '4',
    LogicalKeyboardKey.numpad5: '5',
    LogicalKeyboardKey.numpad6: '6',
    LogicalKeyboardKey.numpad7: '7',
    LogicalKeyboardKey.numpad8: '8',
    LogicalKeyboardKey.numpad9: '9',
    LogicalKeyboardKey.numpadDecimal: '.',
  };

  /// Physical-keyboard input for the calculator: main-row and numeric
  /// keypad digits, `+ - * /` (keypad or main row), Enter to confirm,
  /// `=` to evaluate, Backspace to delete and Delete/`c` to clear.
  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final numpadDigit = _numpadDigits[key];
    if (numpadDigit != null) {
      _pressDigit(numpadDigit);
      return KeyEventResult.handled;
    }
    if (key == LogicalKeyboardKey.numpadAdd) {
      _pressOperator(_CalcOp.add);
    } else if (key == LogicalKeyboardKey.numpadSubtract) {
      _pressOperator(_CalcOp.subtract);
    } else if (key == LogicalKeyboardKey.numpadMultiply) {
      _pressOperator(_CalcOp.multiply);
    } else if (key == LogicalKeyboardKey.numpadDivide) {
      _pressOperator(_CalcOp.divide);
    } else if (key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter) {
      _confirm();
    } else if (key == LogicalKeyboardKey.backspace) {
      _pressBackspace();
    } else if (key == LogicalKeyboardKey.delete) {
      _pressClear();
    } else {
      final character = event.character;
      if (character == null) return KeyEventResult.ignored;
      if (RegExp(r'^[0-9]$').hasMatch(character)) {
        _pressDigit(character);
      } else if (character == '.' || character == ',') {
        _pressDigit('.');
      } else if (character == '+') {
        _pressOperator(_CalcOp.add);
      } else if (character == '-') {
        _pressOperator(_CalcOp.subtract);
      } else if (character == '*' || character == 'x' || character == 'X') {
        _pressOperator(_CalcOp.multiply);
      } else if (character == '/') {
        _pressOperator(_CalcOp.divide);
      } else if (character == '=') {
        _pressEquals();
      } else if (character == 'c' || character == 'C') {
        _pressClear();
      } else {
        return KeyEventResult.ignored;
      }
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final expression = _pendingOp == null
        ? ''
        : '${_formatNumber(_accumulator ?? 0)} ${_pendingOp!.symbol}';
    return Focus(
      autofocus: true,
      onKeyEvent: _handleKey,
      child: _buildContent(context, expression),
    );
  }

  Widget _buildContent(BuildContext context, String expression) {
    // Scrolls rather than overflowing on short windows: the pending
    // expression line (e.g. "12 +") makes the panel taller mid-calculation,
    // which pushed the 確定 button past a 600px-tall window.
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '小算盤',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                FTooltip(
                  tipBuilder: (context, _) => Text('關閉'),
                  child: FButton.icon(
                    variant: FButtonVariant.ghost,
                    onPress: () => Navigator.pop(context),
                    semanticsLabel: '關閉',
                    child: const Icon(Icons.close),
                  ),
                ),
              ],
            ),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
              decoration: BoxDecoration(
                color: context.colors.subtle,
                borderRadius: BorderRadius.circular(AppRadius.md),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (expression.isNotEmpty)
                    Text(
                      expression,
                      style: TextStyle(color: context.colors.textMuted),
                    ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      _display,
                      style: Theme.of(context).textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w800),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: AppGap.lg),
            _CalculatorGrid(
              onDigit: _pressDigit,
              onOperator: _pressOperator,
              onEquals: _pressEquals,
              onClear: _pressClear,
              onBackspace: _pressBackspace,
              onSign: _pressSign,
            ),
            const SizedBox(height: AppGap.lg),
            FButton(
              mainAxisSize: MainAxisSize.min,
              onPress: _confirm,
              child: const Text('確定帶入金額'),
            ),
          ],
        ),
      ),
    );
  }
}

class _CalculatorGrid extends StatelessWidget {
  const _CalculatorGrid({
    required this.onDigit,
    required this.onOperator,
    required this.onEquals,
    required this.onClear,
    required this.onBackspace,
    required this.onSign,
  });

  final ValueChanged<String> onDigit;
  final ValueChanged<_CalcOp> onOperator;
  final VoidCallback onEquals;
  final VoidCallback onClear;
  final VoidCallback onBackspace;
  final VoidCallback onSign;

  @override
  Widget build(BuildContext context) {
    Widget button(
      String label, {
      VoidCallback? onPressed,
      Color? background,
      Color? foreground,
      int flex = 1,
    }) => Expanded(
      flex: flex,
      child: SizedBox(
        height: 54,
        child: FTappable(
          onPress: onPressed,
          semanticsLabel: label,
          builder: (context, variants, child) => DecoratedBox(
            decoration: BoxDecoration(
              color: variants.contains(FTappableVariant.pressed)
                  ? Color.alphaBlend(
                      context.colors.text.withValues(alpha: .08),
                      background ?? context.colors.subtle,
                    )
                  : background ?? context.colors.subtle,
              borderRadius: BorderRadius.circular(AppRadius.md),
            ),
            child: child,
          ),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                fontSize: 18,
                fontWeight: FontWeight.w700,
                color: foreground ?? context.colors.text,
              ),
            ),
          ),
        ),
      ),
    );
    Widget spacer() => const SizedBox(width: AppGap.md);
    Widget rowGap() => const SizedBox(height: AppGap.md);

    final accent = context.colors.accent;
    final onAccent = context.colors.onPrimary;
    final error = context.colors.expense;
    final opBg = accent.withValues(alpha: .12);

    return Column(
      children: [
        Row(
          children: [
            button('C', onPressed: onClear, foreground: error),
            spacer(),
            button('±', onPressed: onSign),
            spacer(),
            button('⌫', onPressed: onBackspace),
            spacer(),
            button(
              '÷',
              onPressed: () => onOperator(_CalcOp.divide),
              background: opBg,
              foreground: accent,
            ),
          ],
        ),
        rowGap(),
        Row(
          children: [
            button('7', onPressed: () => onDigit('7')),
            spacer(),
            button('8', onPressed: () => onDigit('8')),
            spacer(),
            button('9', onPressed: () => onDigit('9')),
            spacer(),
            button(
              '×',
              onPressed: () => onOperator(_CalcOp.multiply),
              background: opBg,
              foreground: accent,
            ),
          ],
        ),
        rowGap(),
        Row(
          children: [
            button('4', onPressed: () => onDigit('4')),
            spacer(),
            button('5', onPressed: () => onDigit('5')),
            spacer(),
            button('6', onPressed: () => onDigit('6')),
            spacer(),
            button(
              '−',
              onPressed: () => onOperator(_CalcOp.subtract),
              background: opBg,
              foreground: accent,
            ),
          ],
        ),
        rowGap(),
        Row(
          children: [
            button('1', onPressed: () => onDigit('1')),
            spacer(),
            button('2', onPressed: () => onDigit('2')),
            spacer(),
            button('3', onPressed: () => onDigit('3')),
            spacer(),
            button(
              '+',
              onPressed: () => onOperator(_CalcOp.add),
              background: opBg,
              foreground: accent,
            ),
          ],
        ),
        rowGap(),
        Row(
          children: [
            button('0', onPressed: () => onDigit('0'), flex: 2),
            spacer(),
            button('.', onPressed: () => onDigit('.')),
            spacer(),
            button(
              '=',
              onPressed: onEquals,
              background: accent,
              foreground: onAccent,
            ),
          ],
        ),
      ],
    );
  }
}

/// Date picker dialog on forui's [FCalendar], replacing Material's
/// `showDatePicker` (same parameters). Tapping a day confirms it; the result
/// is a local date at midnight, or null when dismissed.
Future<DateTime?> showKgzDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  required DateTime firstDate,
  required DateTime lastDate,
  String? helpText,
}) {
  DateTime day(DateTime value) => DateTime(value.year, value.month, value.day);
  return showFDialog<DateTime>(
    useRootNavigator: true,
    context: context,
    builder: (context, style, animation) => FDialog(
      animation: animation,
      constraints: const BoxConstraints(minWidth: 300, maxWidth: 360),
      builder: (context, style) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                helpText ?? '選擇日期',
                style: style.titleTextStyle.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            const SizedBox(height: AppGap.sm),
            FCalendar.grid(
              selectionControl: FDateSelectionControl.managedSingle(
                initial: day(initialDate),
                toggleable: false,
              ),
              control: FGridCalendarControl(
                start: day(firstDate),
                end: day(lastDate),
                initial: day(initialDate),
              ),
              onDayPress: (value) => Navigator.pop(context, day(value)),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: FButton(
                variant: FButtonVariant.ghost,
                mainAxisSize: MainAxisSize.min,
                onPress: () => Navigator.pop(context),
                child: const Text('取消'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
