import 'package:geolocator/geolocator.dart';
import 'package:permission_handler/permission_handler.dart';

import '../phone_tool.dart';

/// One position fix when something needs it (Sora's nearby search): the location icon shows only
/// while it is taken, never all day. Hidden from the model: core decides when a position is needed.
/// Contract: specs/001-location-on-demand/contracts/lokasi_sekarang.md.
class LocationTool extends PhoneTool {
  LocationTool({Future<bool> Function()? granted, Future<(double, double)?> Function()? current, Future<(double, double)?> Function()? lastKnown})
    : _granted = granted ?? (() => Permission.locationWhenInUse.isGranted),
      _current = current ?? _gpsNow,
      _lastKnown = lastKnown ?? _gpsLast;

  final Future<bool> Function() _granted;
  final Future<(double, double)?> Function() _current;
  final Future<(double, double)?> Function() _lastKnown;

  static Future<(double, double)?> _gpsNow() async {
    try {
      final p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(accuracy: LocationAccuracy.medium, timeLimit: Duration(seconds: 8)),
      );
      return (p.latitude, p.longitude);
    } catch (_) {
      return null; // no signal in time (indoors) or location off: the last known one may still do
    }
  }

  static Future<(double, double)?> _gpsLast() async {
    final p = await Geolocator.getLastKnownPosition();
    return p == null ? null : (p.latitude, p.longitude);
  }

  @override
  String get name => 'current_location';
  @override
  String get description => "The user's current position."; // l10n-ignore: tool spec or result for the model
  @override
  Map<String, dynamic> get properties => const {};
  @override
  bool get hidden => true;
  @override
  List<String> get permissions => const ['Lokasi'];

  /// A position at once for a chat turn: the last known one (no GPS wait), else a fresh fix; null without
  /// permission.
  Future<(double, double)?> quick() async {
    if (!await _granted()) return null;
    return await _lastKnown() ?? await _current();
  }

  /// The fix, or null (no permission, no position).
  Future<(double, double)?> fix() async {
    if (!await _granted()) return null;
    return await _current() ?? await _lastKnown();
  }

  @override
  Future<String> run(ToolArgs args) async {
    if (!await _granted()) throw 'location permission not granted'; // l10n-ignore: tool spec or result for the model
    final f = await _current() ?? await _lastKnown();
    if (f == null) throw 'location not available'; // l10n-ignore: tool spec or result for the model
    return '${f.$1.toStringAsFixed(6)},${f.$2.toStringAsFixed(6)}';
  }
}
