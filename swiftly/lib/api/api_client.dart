import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../auth/auth_service.dart';
import '../config.dart';
import 'api_error.dart';
import 'network.dart';

/// Calls the 42 API. Screens use only this class: they never see a token.
///
/// Every request goes through the same steps (the "wrapper"):
///   1. get a valid token from AuthService (renewed first if it expires soon)
///   2. send it with a 10 s timeout
///   3. 401: renew once and retry once
///   4. 429: wait and retry, at most 2 times
/// and every failure comes out as an ApiError.
class ApiClient {
  // `this._auth`: the caller writes `auth:`, and the value goes straight into the private field
  ApiClient({
    required this._auth,
    http.Client? client,
    this._wait = Future.delayed,
    Random? random,
  }) : _client = client ?? http.Client(),
       _random = random ?? Random();

  final AuthService _auth;
  final http.Client _client;
  // tests replace it, so they don't really sleep
  final Future<void> Function(Duration) _wait;
  final Random _random;

  static const _maxRateLimitRetries = 2;

  /// GET apiUrl + path. Returns the decoded JSON: a Map for one object, a List for a list.
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    final uri = Uri.parse('$apiUrl$path').replace(queryParameters: query);
    final res = await _send(uri);
    return jsonDecode(res.body);
  }

  /// Downloads a file from 42, e.g. a profile picture, and returns its raw bytes.
  /// 42's picture server (cdn.intra.42.fr) refuses requests without the token (403),
  /// so pictures go through the same wrapper as API calls.
  Future<Uint8List> getBytes(String url) async {
    final uri = Uri.parse(url);
    // Our token must never be sent anywhere else: the URL comes from API data, and
    // anyone receiving the token could act as the user.
    if (uri.scheme != 'https' || !uri.host.endsWith('.intra.42.fr')) {
      throw ArgumentError.value(url, 'url', 'not a 42 address');
    }
    final res = await _send(uri);
    return res.bodyBytes;
  }

  /// The wrapper itself: sends a GET with the token, and handles 401 / 429 / errors.
  /// Returns only a successful (2xx) response.
  Future<http.Response> _send(Uri uri) async {
    var renewed = false;
    var rateLimitRetries = 0;

    // Each turn of the loop is one attempt. `continue` = try again, `return`/`throw` = done.
    while (true) {
      final token = await _auth.getValidToken();
      final res = await send(
        () => _client.get(uri, headers: {'Authorization': 'Bearer $token'}),
      );
      final code = res.statusCode;

      if (code >= 200 && code < 300) return res;

      if (code == 401) {
        if (renewed) {
          // A brand new token was refused too: something is really wrong, start over at login
          await _auth.logout();
          throw const Unauthorized();
        }
        renewed = true;
        await _auth.renewAfterRejection(token);
        continue;
      }

      if (code == 404) throw const NotFound();

      if (code == 429) {
        // 42 allows 2 requests/s. Retry-After says how many seconds to wait.
        final retryAfter = Duration(
          seconds: int.tryParse(res.headers['retry-after'] ?? '') ?? 1,
        );
        if (rateLimitRetries == _maxRateLimitRetries) {
          throw RateLimited(retryAfter);
        }
        rateLimitRetries++;
        // + 0–300 ms of random "jitter", so several waiting requests don't all retry at the same instant
        await _wait(retryAfter + Duration(milliseconds: _random.nextInt(301)));
        continue;
      }

      throw ServerError(code);
    }
  }
}
