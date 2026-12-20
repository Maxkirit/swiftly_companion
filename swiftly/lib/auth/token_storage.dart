import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// The three things we keep after a login.
class Tokens {
  const Tokens({
    required this.accessToken,
    required this.refreshToken,
    required this.expiresAt,
  });

  /// Builds Tokens from the Worker's JSON ({access_token, refresh_token, expires_in}).
  /// expires_in is "seconds from now", so we turn it into a date using the phone's clock.
  factory Tokens.fromJson(Map<String, dynamic> json) => Tokens(
    accessToken: json['access_token'] as String,
    refreshToken: json['refresh_token'] as String,
    expiresAt: DateTime.now().add(Duration(seconds: json['expires_in'] as int)),
  );

  final String accessToken;
  final String refreshToken;
  final DateTime expiresAt;

  /// True if the access token is dead or dies within the next 60 s.
  /// The margin covers a request that starts now and reaches 42 a bit later.
  bool get isExpiringSoon =>
      DateTime.now().isAfter(expiresAt.subtract(const Duration(seconds: 60)));
}

/// Reads and writes Tokens in the phone's encrypted storage (Android Keystore).
/// Only AuthService uses this class.
class TokenStorage {
  const TokenStorage();

  static const _storage = FlutterSecureStorage();
  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';
  static const _expiresKey = 'expires_at';

  Future<void> save(Tokens tokens) async {
    await _storage.write(key: _accessKey, value: tokens.accessToken);
    await _storage.write(key: _refreshKey, value: tokens.refreshToken);
    await _storage.write(
      key: _expiresKey,
      value: tokens.expiresAt.toIso8601String(),
    );
  }

  /// null if nothing is saved, or if what is saved is incomplete.
  Future<Tokens?> read() async {
    final access = await _storage.read(key: _accessKey);
    final refresh = await _storage.read(key: _refreshKey);
    final expires = DateTime.tryParse(
      await _storage.read(key: _expiresKey) ?? '',
    );
    if (access == null || refresh == null || expires == null) return null;
    return Tokens(
      accessToken: access,
      refreshToken: refresh,
      expiresAt: expires,
    );
  }

  Future<void> clear() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _expiresKey);
  }
}
