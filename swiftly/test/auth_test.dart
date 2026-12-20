// Unit tests for AuthService and ApiClient. No real network, browser or phone storage:
// MockClient answers HTTP requests, FakeStorage keeps tokens in a variable, and a fake
// `authenticate` plays the browser. Run with: flutter test
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:swiftly/api/api_client.dart';
import 'package:swiftly/api/api_error.dart';
import 'package:swiftly/auth/auth_error.dart';
import 'package:swiftly/auth/auth_service.dart';
import 'package:swiftly/auth/token_storage.dart';

class FakeStorage implements TokenStorage {
  Tokens? saved;
  @override
  Future<void> save(Tokens tokens) async => saved = tokens;
  @override
  Future<Tokens?> read() async => saved;
  @override
  Future<void> clear() async => saved = null;
}

Tokens tokens(String name, {Duration validFor = const Duration(hours: 2)}) =>
    Tokens(
      accessToken: 'access-$name',
      refreshToken: 'refresh-$name',
      expiresAt: DateTime.now().add(validFor),
    );

http.Response jsonResponse(Object body, [int status = 200]) =>
    http.Response(jsonEncode(body), status);

Map<String, dynamic> tokenJson(String name) => {
  'access_token': 'access-$name',
  'refresh_token': 'refresh-$name',
  'expires_in': 7200,
};

/// An AuthService already logged in with `start` tokens.
Future<(AuthService, FakeStorage)> loggedIn(
  Tokens start,
  MockClient client,
) async {
  final storage = FakeStorage()..saved = start;
  final auth = AuthService(storage: storage, client: client);
  await auth.load();
  return (auth, storage);
}

/// Storage that fails on read, like Android sometimes does after a reinstall.
class BrokenStorage extends FakeStorage {
  @override
  Future<Tokens?> read() async => throw PlatformException(code: 'decrypt');
}

void main() {
  test('load() ends logged out (not stuck loading) if storage fails', () async {
    final auth = AuthService(
      storage: BrokenStorage(),
      client: MockClient((_) async => fail('no HTTP call expected')),
    );
    await auth.load();
    expect(auth.status, AuthStatus.loggedOut);
  });

  group('login', () {
    test('sends a challenge, then trades otc + verifier for tokens', () async {
      String? challenge;
      final storage = FakeStorage();
      final client = MockClient((req) async {
        expect(req.url.path, '/token');
        final body = jsonDecode(req.body) as Map<String, dynamic>;
        expect(body['otc'], 'the-otc');
        // the same check the Worker does: hash(verifier) must equal the challenge sent at /login
        final hash = base64Url
            .encode(sha256.convert(ascii.encode(body['verifier'])).bytes)
            .replaceAll('=', '');
        expect(hash, challenge);
        return jsonResponse(tokenJson('new'));
      });
      final auth = AuthService(
        storage: storage,
        client: client,
        authenticate: ({required url, required callbackUrlScheme}) async {
          expect(callbackUrlScheme, 'swiftlycompanion42');
          challenge = Uri.parse(url).queryParameters['challenge'];
          expect(challenge, hasLength(43));
          return 'swiftlycompanion42://callback?otc=the-otc';
        },
      );

      await auth.login();

      expect(auth.status, AuthStatus.loggedIn);
      expect(storage.saved?.refreshToken, 'refresh-new');
    });

    test('maps the redirect errors and a closed browser', () async {
      AuthService authWith(Authenticate a) => AuthService(
        storage: FakeStorage(),
        client: MockClient((_) async => fail('no HTTP call expected')),
        authenticate: a,
      );

      await expectLater(
        authWith(
          ({required url, required callbackUrlScheme}) async =>
              'swiftlycompanion42://callback?error=denied',
        ).login(),
        throwsA(isA<LoginDenied>()),
      );
      await expectLater(
        authWith(
          ({required url, required callbackUrlScheme}) async =>
              'swiftlycompanion42://callback?error=bad_state',
        ).login(),
        throwsA(isA<LoginFailed>().having((e) => e.code, 'code', 'bad_state')),
      );
      await expectLater(
        authWith(
          ({required url, required callbackUrlScheme}) async =>
              throw PlatformException(code: 'CANCELED'),
        ).login(),
        throwsA(isA<LoginCancelled>()),
      );
    });
  });

  group('renewal', () {
    test(
      'two requests needing a renewal at the same time share ONE /refresh',
      () async {
        var refreshCalls = 0;
        final client = MockClient((req) async {
          refreshCalls++;
          expect(jsonDecode(req.body)['refresh_token'], 'refresh-old');
          return jsonResponse(tokenJson('new'));
        });
        final (auth, storage) = await loggedIn(
          tokens('old', validFor: Duration.zero),
          client,
        );

        // both start before either finishes
        final results = await Future.wait([
          auth.getValidToken(),
          auth.getValidToken(),
        ]);

        expect(refreshCalls, 1);
        expect(results, ['access-new', 'access-new']);
        expect(
          storage.saved?.refreshToken,
          'refresh-new',
        ); // rotated token saved
      },
    );

    test('a refused refresh token logs out', () async {
      final client = MockClient(
        (_) async => jsonResponse({'error': 'invalid_grant'}, 401),
      );
      final (auth, storage) = await loggedIn(
        tokens('old', validFor: Duration.zero),
        client,
      );

      await expectLater(auth.getValidToken(), throwsA(isA<Unauthorized>()));
      expect(auth.status, AuthStatus.loggedOut);
      expect(storage.saved, isNull);
    });

    test('a Worker problem does NOT log out', () async {
      final client = MockClient(
        (_) async => jsonResponse({'error': 'refresh_failed'}, 502),
      );
      final (auth, _) = await loggedIn(
        tokens('old', validFor: Duration.zero),
        client,
      );

      await expectLater(auth.getValidToken(), throwsA(isA<ServerError>()));
      expect(auth.status, AuthStatus.loggedIn);
    });
  });

  group('ApiClient', () {
    test('401: renews once and retries with the new token', () async {
      final seen = <String>[];
      final client = MockClient((req) async {
        if (req.url.path == '/refresh') return jsonResponse(tokenJson('new'));
        seen.add(req.headers['Authorization']!);
        return seen.length == 1
            ? http.Response('', 401)
            : jsonResponse({'login': 'mturgeon'});
      });
      final (auth, _) = await loggedIn(tokens('old'), client);
      final api = ApiClient(auth: auth, client: client);

      expect(await api.get('/v2/me'), {'login': 'mturgeon'});
      expect(seen, ['Bearer access-old', 'Bearer access-new']);
    });

    test('401 twice: logs out', () async {
      final client = MockClient((req) async {
        if (req.url.path == '/refresh') return jsonResponse(tokenJson('new'));
        return http.Response('', 401);
      });
      final (auth, _) = await loggedIn(tokens('old'), client);
      final api = ApiClient(auth: auth, client: client);

      await expectLater(api.get('/v2/me'), throwsA(isA<Unauthorized>()));
      expect(auth.status, AuthStatus.loggedOut);
    });

    test('429: waits Retry-After + jitter, gives up after 2 retries', () async {
      var calls = 0;
      final waits = <Duration>[];
      final client = MockClient((_) async {
        calls++;
        return http.Response('', 429, headers: {'retry-after': '3'});
      });
      final (auth, _) = await loggedIn(tokens('old'), client);
      final api = ApiClient(
        auth: auth,
        client: client,
        wait: (d) async => waits.add(d),
      );

      await expectLater(api.get('/v2/me'), throwsA(isA<RateLimited>()));
      expect(calls, 3); // the first try + 2 retries
      for (final w in waits) {
        expect(w.inMilliseconds, inInclusiveRange(3000, 3300));
      }
    });

    test('getBytes: sends the token to 42\'s picture server', () async {
      final client = MockClient((req) async {
        expect(req.url.host, 'cdn.intra.42.fr');
        expect(req.headers['Authorization'], 'Bearer access-old');
        return http.Response.bytes([1, 2, 3], 200);
      });
      final (auth, _) = await loggedIn(tokens('old'), client);
      final api = ApiClient(auth: auth, client: client);

      expect(
        await api.getBytes('https://cdn.intra.42.fr/users/x/medium_a.jpg'),
        [1, 2, 3],
      );
    });

    test('getBytes: never sends the token outside 42', () async {
      final client = MockClient((_) async => fail('no HTTP call expected'));
      final (auth, _) = await loggedIn(tokens('old'), client);
      final api = ApiClient(auth: auth, client: client);

      for (final url in [
        'https://evil.example.com/a.jpg',
        'https://intra.42.fr.evil.com/a.jpg', // looks like 42, isn't
        'http://cdn.intra.42.fr/a.jpg', // not https
      ]) {
        expect(() => api.getBytes(url), throwsArgumentError);
      }
    });

    test('404 and 500 and no connection', () async {
      final answers = [
        () => http.Response('', 404),
        () => http.Response('', 500),
        () => throw http.ClientException('connection refused'),
      ];
      final client = MockClient((_) async => answers.removeAt(0)());
      final (auth, _) = await loggedIn(tokens('old'), client);
      final api = ApiClient(auth: auth, client: client);

      await expectLater(api.get('/v2/users/nobody'), throwsA(isA<NotFound>()));
      await expectLater(
        api.get('/v2/me'),
        throwsA(
          isA<ServerError>().having((e) => e.statusCode, 'statusCode', 500),
        ),
      );
      await expectLater(api.get('/v2/me'), throwsA(isA<NetworkError>()));
    });
  });
}
