import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

/// Rupiah amounts written the way the app's current language writes numbers (grouping, separators).
extension MoneyFormat on BuildContext {
  String get _locale => Localizations.localeOf(this).toLanguageTag();

  /// A full amount for the user: Rp1.234.567 / Rp1,234,567 / Rp 1 234 567.
  String money(num v) => NumberFormat.currency(locale: _locale, symbol: 'Rp', decimalDigits: 0).format(v);

  /// A grouped number without its symbol, for a field being typed.
  String grouped(num v) => NumberFormat.decimalPattern(_locale).format(v);

  /// A short amount for an axis: 1,5 jt / 850 rb / 120万.
  String moneyShort(num v) => NumberFormat.compact(locale: _locale).format(v);
}
