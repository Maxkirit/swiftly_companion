// Widget tests for the search on the home screen. A fake ApiClient answers instead of 42.
// Run with: flutter test
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftly/api/api_client.dart';
import 'package:swiftly/api/api_error.dart';
import 'package:swiftly/auth/auth_service.dart';
import 'package:swiftly/screens/home_screen.dart';

/// Answers /v2/me with "mturgeon", and every other user with 404.
/// Remembers the paths asked, so a test can check which login was searched.
class FakeApi implements ApiClient {
  final paths = <String>[];

  @override
  Future<dynamic> get(String path, {Map<String, String>? query}) async {
    paths.add(path);
    if (path == '/v2/me') return {'login': 'mturgeon'};
    throw const NotFound();
  }

  @override
  Future<Uint8List> getBytes(String url) => throw UnimplementedError();
}

Future<FakeApi> showHome(WidgetTester tester) async {
  final api = FakeApi();
  await tester.pumpWidget(
    MaterialApp(
      home: HomeScreen(api: api, auth: AuthService()),
    ),
  );
  await tester.pumpAndSettle(); // let /v2/me finish
  return api;
}

void main() {
  testWidgets('an empty search shows an error and stays on the home screen', (
    tester,
  ) async {
    await showHome(tester);

    await tester.enterText(find.byType(TextField), '   ');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    expect(find.text('Enter a login'), findsOneWidget);
    expect(find.text('Search a 42 student'), findsOneWidget);

    // typing again hides the error
    await tester.enterText(find.byType(TextField), 'm');
    await tester.pump();
    expect(find.text('Enter a login'), findsNothing);
  });

  testWidgets('a search trims, lowercases and opens that profile', (
    tester,
  ) async {
    final api = await showHome(tester);

    await tester.enterText(find.byType(TextField), '  MTurgeon2 ');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();

    expect(api.paths.last, '/v2/users/mturgeon2');
    // the fake says this user doesn't exist: the profile screen shows it
    expect(find.text('No 42 user with the login "mturgeon2".'), findsOneWidget);
  });
}
