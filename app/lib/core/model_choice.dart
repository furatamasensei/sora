// The model the account's plan lets it run: Max and Ultra pick one from the server's list, everyone else keeps the
// default (the server refuses a model the plan does not pay for anyway).
import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';

const _key = 'model';

/// The model the app asks for; the settings row changes it for Max and Ultra.
final modelChoice = ValueNotifier<String>(soraModel);

/// Reads this device's saved pick at launch.
Future<void> loadModelChoice() async {
  final saved = (await SharedPreferences.getInstance()).getString(_key);
  if (saved != null && saved.isNotEmpty) modelChoice.value = saved;
}

/// Saves a pick and uses it from the next call on.
Future<void> setModelChoice(String model) async {
  modelChoice.value = model;
  await (await SharedPreferences.getInstance()).setString(_key, model);
}