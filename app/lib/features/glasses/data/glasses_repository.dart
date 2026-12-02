import 'package:equatable/equatable.dart';

import '../../../core/network/api_client.dart';

/// A pair of glasses on the account.
class PairedGlasses extends Equatable {
  const PairedGlasses(this.id, this.pairedAt);
  final String id;

  /// Unix seconds; a re-pairing changes it.
  final int pairedAt;

  DateTime get pairedOn => DateTime.fromMillisecondsSinceEpoch(pairedAt * 1000);

  @override
  List<Object?> get props => [id, pairedAt];
}

/// The server refused; the page shows [userError] of its response in the app's language.
class GlassesFailure implements Exception {
  const GlassesFailure(this.response);
  final ApiResponse response;
  @override
  String toString() => 'server refused (${response.status})';
}

/// The account's glasses on the Sorarin server: listing, unpairing, one-time pairing codes.
class GlassesRepository {
  GlassesRepository(this._api);
  final ApiClient _api;

  Future<List<PairedGlasses>> devices() async {
    final r = await _api.get('/devices');
    if (!r.ok || r.data is! List) throw GlassesFailure(r);
    return [
      for (final d in r.data as List)
        if (d is Map) PairedGlasses('${d['id']}', (d['paired_at'] as num?)?.toInt() ?? 0),
    ];
  }

  Future<void> unpair(String id) async {
    final r = await _api.send('DELETE', '/devices/$id');
    if (r.status != 204) throw GlassesFailure(r);
  }

  /// A one-time code for the pairing QR and how long it lasts.
  Future<({String code, Duration expiresIn})> pairCode() async {
    final r = await _api.send('POST', '/devices/pair-code');
    final b = r.data;
    if (!r.ok || b is! Map || b['code'] is! String) throw GlassesFailure(r);
    return (code: b['code'] as String, expiresIn: Duration(seconds: (b['expires_in'] as num?)?.toInt() ?? 600));
  }
}
