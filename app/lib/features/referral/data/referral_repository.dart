// The account's referral code and the friend's code it entered (specs/017-referral): one code per account, one entry
// inside seven days of signing up, and the +50% both sides get when the invited friend starts paying.
import '../../../core/network/api_client.dart';

class ReferralInfo {
  const ReferralInfo({
    required this.code,
    required this.joined,
    required this.paid,
    required this.bonus,
    required this.canEnter,
    required this.daysLeft,
    this.friendCode,
  });

  /// The six characters this account shares.
  final String code;

  /// Friends who entered this code.
  final int joined;

  /// Friends who have started paying; each one was worth +50%.
  final int paid;

  /// +50% stacks active this period (0-3).
  final int bonus;

  /// A friend's code may still be entered.
  final bool canEnter;

  /// Whole days left in the entry window.
  final int daysLeft;

  /// The friend's code this account entered, if any.
  final String? friendCode;

  bool get entered => friendCode != null;
  int get bonusPercent => bonus * 50;

  static ReferralInfo fromJson(Map<dynamic, dynamic> j) => ReferralInfo(
    code: j['kode'] as String? ?? '',
    joined: (j['teman'] as num?)?.toInt() ?? 0,
    paid: (j['aktif'] as num?)?.toInt() ?? 0,
    bonus: (j['bonus'] as num?)?.toInt() ?? 0,
    canEnter: j['bisa_isi'] == true,
    daysLeft: (j['sisa_hari'] as num?)?.toInt() ?? 0,
    friendCode: j['kode_teman'] as String?,
  );
}

/// The server refused the code; the page shows [userError] of its response in the app's language.
class ReferralError implements Exception {
  const ReferralError(this.response);
  final ApiResponse response;
}

class ReferralRepository {
  ReferralRepository(this._api);
  final ApiClient _api;

  /// The last page read, so a revisit draws its code and counts at once.
  ReferralInfo? _last;
  ReferralInfo? get snapshot => _last;

  /// Warms the page at sign-in: the device's copy at once, then the network.
  Future<void> prefetch() async {
    if (_last == null) {
      final r = await _api.get('/referral', cachedOnly: true);
      if (r.ok && r.data is Map) _last = ReferralInfo.fromJson(r.data! as Map);
    }
    await fetch();
  }

  /// The account's referral page; null when the server could not be reached and nothing was cached.
  Future<ReferralInfo?> fetch() async {
    final r = await _api.get('/referral');
    if (r.ok && r.data is Map) _last = ReferralInfo.fromJson(r.data! as Map);
    return _last;
  }

  /// Enters a friend's code; the server's refusal is [ReferralError].
  Future<ReferralInfo> redeem(String code) async {
    final r = await _api.send('POST', '/referral/redeem', body: {'kode': code});
    if (r.ok && r.data is Map) return _last = ReferralInfo.fromJson(r.data! as Map);
    throw ReferralError(r);
  }

  void forget() => _last = null;
}
