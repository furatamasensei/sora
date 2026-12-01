import 'package:flutter/widgets.dart';
import 'package:sora/core/analytics.dart';

/// Analytics that only remembers what it was told, as "name {params}".
class RecordingAnalytics implements Analytics {
  final events = <String>[];
  final users = <String, String?>{};
  @override
  void event(String name, [Map<String, Object> params = const {}]) => events.add(params.isEmpty ? name : '$name $params');
  @override
  void user(String name, String? value) => users[name] = value;
  @override
  NavigatorObserver? get screens => null;
}
