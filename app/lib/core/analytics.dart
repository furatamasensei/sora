// What people do in the app, for product decisions: event names and small fixed values only (a tool's name, a
// screen, a mode). Never what they say, type or store: no message text, transcripts, notes, contacts, email or place.
// Google Analytics for Firebase on Android; nothing on a computer (no SDK there).
import 'dart:io' show Platform;

import 'package:firebase_analytics/firebase_analytics.dart';
import 'package:flutter/widgets.dart';

abstract interface class Analytics {
  /// One thing that happened: `name` and fixed-vocabulary `params`.
  void event(String name, [Map<String, Object> params]);

  /// A trait of the account kept on its later events (subscription state, platform, …); null clears it.
  void user(String name, String? value);

  /// Logs a screen view each time the router changes page; null where analytics is off.
  NavigatorObserver? get screens;
}

/// Analytics off (computers, tests).
class NoAnalytics implements Analytics {
  const NoAnalytics();
  @override
  void event(String name, [Map<String, Object> params = const {}]) {}
  @override
  void user(String name, String? value) {}
  @override
  NavigatorObserver? get screens => null;
}

class FirebaseAnalyticsSink implements Analytics {
  FirebaseAnalyticsSink() : _fa = FirebaseAnalytics.instance;
  final FirebaseAnalytics _fa;

  /// Google Analytics on Android (Firebase is set up in main), off elsewhere.
  static Analytics forPlatform() => Platform.isAndroid ? FirebaseAnalyticsSink() : const NoAnalytics();

  @override
  void event(String name, [Map<String, Object> params = const {}]) => _fa.logEvent(name: name, parameters: params);

  @override
  void user(String name, String? value) => _fa.setUserProperty(name: name, value: value);

  @override
  late final NavigatorObserver screens = FirebaseAnalyticsObserver(analytics: _fa);
}
