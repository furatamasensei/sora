import 'package:flutter/rendering.dart';
import 'package:intl/intl.dart' show NumberFormat;
import 'package:material_ui/material_ui.dart';

/// Rupiah amounts written the way the app's current language writes numbers (grouping, separators).
extension MoneyFormat on BuildContext {
  String get _locale => Localizations.localeOf(this).toLanguageTag();

  /// A full amount for the user: Rp1.234.567 / Rp1,234,567 / Rp 1 234 567.
  String money(num v) => NumberFormat.currency(locale: _locale, symbol: 'Rp', decimalDigits: 0).format(v);

  /// A full amount shortened to fit a narrow spot: Rp1,5 jt / Rp850 rb / Rp120万.
  String moneyCompact(num v) => NumberFormat.compactCurrency(locale: _locale, symbol: 'Rp').format(v);

  /// A grouped number without its symbol, for a field being typed.
  String grouped(num v) => NumberFormat.decimalPattern(_locale).format(v);

  /// A short amount for an axis: 1,5 jt / 850 rb / 120万.
  String moneyShort(num v) => NumberFormat.compact(locale: _locale).format(v);
}

/// A Rupiah amount at its own size: written out when it fits the width, else shortened (Rp1,5 jt), never scaled
/// down (a scaled-down amount looked smaller than its neighbours).
class MoneyText extends LeafRenderObjectWidget {
  const MoneyText(this.value, {super.key, this.style});
  final num value;
  final TextStyle? style;

  @override
  RenderMoneyText createRenderObject(BuildContext context) => RenderMoneyText(
    context.money(value),
    context.moneyCompact(value),
    DefaultTextStyle.of(context).style.merge(style),
    MediaQuery.textScalerOf(context),
    Directionality.of(context),
  );

  @override
  void updateRenderObject(BuildContext context, RenderMoneyText renderObject) => renderObject.set(
    context.money(value),
    context.moneyCompact(value),
    DefaultTextStyle.of(context).style.merge(style),
    MediaQuery.textScalerOf(context),
    Directionality.of(context),
  );
}

/// Measures the full amount at layout and paints it, or the short one when it does not fit. Its own painter, not a
/// LayoutBuilder: it also sizes under intrinsic layout (the debts' IntrinsicHeight).
class RenderMoneyText extends RenderBox {
  RenderMoneyText(String full, String short, TextStyle style, TextScaler scaler, TextDirection dir) {
    set(full, short, style, scaler, dir);
  }

  final _full = TextPainter(maxLines: 1);
  final _short = TextPainter(maxLines: 1, ellipsis: '…');
  TextPainter? _shown;

  /// The text painted now (tests read it).
  String get shown => (_shown?.text as TextSpan?)?.text ?? '';

  void set(String full, String short, TextStyle style, TextScaler scaler, TextDirection dir) {
    for (final (p, t) in [(_full, full), (_short, short)]) {
      p
        ..text = TextSpan(text: t, style: style)
        ..textScaler = scaler
        ..textDirection = dir;
    }
    markNeedsLayout();
    markNeedsSemanticsUpdate();
  }

  double get _fullWidth => (_full..layout()).width;

  @override
  double computeMinIntrinsicWidth(double height) => (_short..layout()).width;
  @override
  double computeMaxIntrinsicWidth(double height) => _fullWidth;
  @override
  double computeMinIntrinsicHeight(double width) => (_full..layout()).height;
  @override
  double computeMaxIntrinsicHeight(double width) => (_full..layout()).height;

  Size _measure(BoxConstraints c) {
    final p = _fullWidth <= c.maxWidth ? _full : _short;
    p.layout(maxWidth: c.maxWidth.isFinite ? c.maxWidth : double.infinity);
    _shown = p;
    return c.constrain(p.size);
  }

  @override
  Size computeDryLayout(BoxConstraints constraints) {
    final p = _fullWidth <= constraints.maxWidth ? _full : _short;
    return constraints.constrain((p..layout(maxWidth: constraints.maxWidth)).size);
  }

  @override
  void performLayout() => size = _measure(constraints);

  @override
  double? computeDistanceToActualBaseline(TextBaseline baseline) => _shown?.computeDistanceToActualBaseline(baseline);

  @override
  void paint(PaintingContext context, Offset offset) => _shown?.paint(context.canvas, offset);

  @override
  void describeSemanticsConfiguration(SemanticsConfiguration config) {
    super.describeSemanticsConfiguration(config);
    // a screen reader hears the whole amount, shortened on screen or not
    config
      ..isSemanticBoundary = true
      ..label = (_full.text as TextSpan?)?.text ?? ''
      ..textDirection = _full.textDirection;
  }

  @override
  void dispose() {
    _full.dispose();
    _short.dispose();
    super.dispose();
  }
}
