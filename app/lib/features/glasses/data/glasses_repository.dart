import 'package:equatable/equatable.dart';

import '../../../core/network/api_client.dart';

/// A pair of glasses on the account.
class PairedGlasses extends Equatable {
  const PairedGlasses(this.id, this.pairedAt);
  final String id;

  /// Unix seconds; a re-pairing changes it.
  final int pairedAt;

  String get pairedDate {
    final d = DateTime.fromMillisecondsSinceEpoch(pairedAt * 1000);
    return '${d.day}/${d.month}/${d.year}';
  }

  @override
  List<Object?> get props => [id, pairedAt];
}

/// A refusal from the server, worded for the user.
class GlassesFailure implements Exception {
  const GlassesFailure(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The account's glasses on the Sorarin server: listing, unpairing, one-time pairing codes.
class GlassesRepository {
  GlassesRepository(this._api);
  final ApiClient _api;

  Future<List<PairedGlasses>> devices() async {
    final r = await _api.get('/devices');
    if (!r.ok || r.data is! List) throw GlassesFailure(r.error);
    return [
      for (final d in r.data as List)
        if (d is Map) PairedGlasses('${d['id']}', (d['paired_at'] as num?)?.toInt() ?? 0),
    ];
  }

  Future<void> unpair(String id) async {
    final r = await _api.send('DELETE', '/devices/$id');
    if (r.status != 204) throw GlassesFailure(r.error);
  }

  /// A one-time code for the pairing QR and how long it lasts.
  Future<({String code, Duration expiresIn})> pairCode() async {
    final r = await _api.send('POST', '/devices/pair-code');
    final b = r.data;
    if (!r.ok || b is! Map || b['code'] is! String) throw GlassesFailure(r.error);
    return (code: b['code'] as String, expiresIn: Duration(seconds: (b['expires_in'] as num?)?.toInt() ?? 600));
  }
}
