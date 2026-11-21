import 'dart:convert';

import 'package:equatable/equatable.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Who is signed in, for the avatar and the profile page (not a secret: kept in plain preferences).
class Profile extends Equatable {
  const Profile(this.name, this.email, this.photo);
  final String name, email;
  final String? photo;

  static Profile? fromJson(String? s) {
    if (s == null) return null;
    final m = jsonDecode(s) as Map;
    return Profile(m['name'] as String, m['email'] as String, m['photo'] as String?);
  }

  String toJson() => jsonEncode({'name': name, 'email': email, 'photo': photo});

  @override
  List<Object?> get props => [name, email, photo];
}

/// The saved profile.
class ProfileStore {
  const ProfileStore();
  static const _key = 'profile';

  Future<Profile?> read() async => Profile.fromJson((await SharedPreferences.getInstance()).getString(_key));
  Future<void> write(Profile p) async => (await SharedPreferences.getInstance()).setString(_key, p.toJson());
  Future<void> clear() async => (await SharedPreferences.getInstance()).remove(_key);
}
