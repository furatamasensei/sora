import 'debt.dart';

/// A browser tab cannot schedule a notification: the list still shows due and late debts.
class DebtReminders {
  DebtReminders._();

  static Future<void> sync(Map<String, Debt> debts) async {}

  static Future<void> resync() async {}
}