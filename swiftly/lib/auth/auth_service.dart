import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_web_auth_2/flutter_web_auth_2.dart';
import 'package:http/http.dart' as http;

import '../api/api_error.dart';
import '../api/network.dart';
import '../config.dart';
import 'auth_error.dart';
import 'token_storage.dart';

enum AuthStatus { loading, loggedOut, loggedIn }

/// The shape of FlutterWebAuth2.authenticate. Tests pass a fake one, so they never open a browser.
typedef Authenticate = Future<String> Function({
  required String url,
  required String callbackUrlScheme,
});

/// Owns the tokens: login, keeping the access token fresh, logout.
///
/// It is a ChangeNotifier: widgets can listen to it and rebuild when `status` changes.
/// That is how the app switches between the login screen and the main screen.
class AuthService extends ChangeNotifier {
  // `this._storage`: the caller writes `storage:`, and the value goes straight into the private field
  AuthService({
    this._storage = const TokenStorage(),
    http.Client? client,
    this._authenticate = FlutterWebAuth2.authenticate,
  }) : _client = client ?? http.Client();

  final TokenStorage _storage;
  final http.Client _client;
  final Authenticate _authenticate;

  AuthStatus _status = AuthStatus.loading;
  AuthStatus get status => _status;

  /// The in-memory copy of secure storage
  Tokens? _tokens;

  /// The renewal in progress, if there is one. See _renew().
  Future<Tokens>? _renewal;

  /// At startup: logged in if tokens were saved (tries a refresh)
  ///
  /// It must always end with a status, or the app stays on the loading spinner forever.
  /// If storage can't be read we wipe it and start logged out: the user just logs in again.
  Future<void> load() async {
    try {
      _tokens = await _storage.read();
    } catch (e) {
      debugPrint(
        'could not read saved tokens: $e',
      ); // the error only, never the values
      _tokens = null;
      await _storage.clear().catchError(
        (_) {},
      ); // best effort: a failing clear must not block either
    }
    _setStatus(_tokens == null ? AuthStatus.loggedOut : AuthStatus.loggedIn);
  }

  // ---------------------------------------------------------------- login

  /// Opens 42's login page in a browser tab and waits until it redirects back to the app.
  /// Throws an AuthError if it doesn't end with tokens.
  Future<void> login() async {
    // Our PKCE-like secret: the verifier stays in this function, only its hash leaves the phone.
    final verifier = _randomB64url(32);
    final challenge = _b64url(sha256.convert(ascii.encode(verifier)).bytes);

    final String redirect;
    try {
      redirect = await _authenticate(
        url: '$workerUrl/login?challenge=$challenge',
        callbackUrlScheme: callbackScheme,
      );
    } on PlatformException catch (e) {
      // CANCELED: the user closed the browser tab
      throw e.code == 'CANCELED'
          ? const LoginCancelled()
          : LoginFailed('browser');
    }

    // redirect is swiftlycompanion42://callback?otc=... or ...?error=...
    final query = Uri.parse(redirect).queryParameters;
    final error = query['error'];
    if (error == 'denied') throw const LoginDenied();
    if (error != null) throw LoginFailed(error);
    final otc = query['otc'];
    if (otc == null) throw const LoginFailed('bad_response');

    // Trade the otc + verifier for the tokens
    final http.Response res;
    try {
      res = await send(
        () => _client.post(
          Uri.parse('$workerUrl/token'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'otc': otc, 'verifier': verifier}),
        ),
      );
    } on NetworkError {
      throw const LoginFailed('network');
    }
    if (res.statusCode == 401) throw const LoginFailed('invalid_otc');
    if (res.statusCode != 200) throw LoginFailed('token_${res.statusCode}');

    await _setTokens(Tokens.fromJson(jsonDecode(res.body)));
    _setStatus(AuthStatus.loggedIn);
  }

  // ---------------------------------------------------------------- tokens for requests

  /// The access token to put in the next request, renewed first if it expires within 60 s.
  Future<String> getValidToken() async {
    final tokens = _tokens;
    if (tokens == null) throw const Unauthorized();
    if (!tokens.isExpiringSoon) return tokens.accessToken;
    return (await _renew()).accessToken;
  }

  /// Called by ApiClient when 42 answered 401 to a request made with `rejected`.
  Future<String> renewAfterRejection(String rejected) async {
    final tokens = _tokens;
    if (tokens == null) throw const Unauthorized();
    // Another request already renewed while this one was in flight: just use the new token.
    if (tokens.accessToken != rejected) return tokens.accessToken;
    return (await _renew()).accessToken;
  }

  /// One renewal at a time. 42 rotates refresh tokens: once one is used, it is dead.
  /// If two requests renewed in parallel with the same refresh token, the second would
  /// get invalid_grant and log the user out. So the first caller starts the renewal and
  /// stores its Future; every caller that comes while it runs awaits that same Future.
  Future<Tokens> _renew() {
    return _renewal ??= _refresh().whenComplete(() => _renewal = null);
  }

  Future<Tokens> _refresh() async {
    final res = await send(
      () => _client.post(
        Uri.parse('$workerUrl/refresh'),
        headers: {'Content-Type': 'application/json'},
        body: jsonEncode({'refresh_token': _tokens!.refreshToken}),
      ),
    ); // NetworkError goes up to the caller: no internet is no reason to log out

    if (res.statusCode == 200) {
      final tokens = Tokens.fromJson(jsonDecode(res.body));
      await _setTokens(
        tokens,
      ); // saves the NEW refresh token: the old one is dead now
      return tokens;
    }
    if (res.statusCode == 401) {
      // The refresh token itself was refused: only a new login can fix that
      await logout();
      throw const Unauthorized();
    }
    throw ServerError(
      res.statusCode,
    ); // the Worker or 42 has a problem: stay logged in
  }

  // ---------------------------------------------------------------- logout

  /// Forgets the tokens. The 42 session in the browser stays, so logging in again is one tap.
  Future<void> logout() async {
    _tokens = null;
    await _storage.clear();
    _setStatus(AuthStatus.loggedOut);
  }

  // ---------------------------------------------------------------- helpers

  /// Storage first, then memory: if the app is killed in between, storage is still right.
  Future<void> _setTokens(Tokens tokens) async {
    await _storage.save(tokens);
    _tokens = tokens;
  }

  void _setStatus(AuthStatus status) {
    _status = status;
    notifyListeners(); // tells every listening widget to rebuild
  }

  static String _randomB64url(int byteCount) {
    final random = Random.secure(); // a cryptographic random generator, not the usual Random()
    return _b64url(List.generate(byteCount, (_) => random.nextInt(256)));
  }

  /// base64url without padding, the same format the Worker expects (43 characters for 32 bytes)
  static String _b64url(List<int> bytes) =>
      base64Url.encode(bytes).replaceAll('=', '');
}
