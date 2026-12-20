// Widget tests: show the profile screen layout with fake data, at phone and tablet sizes.
// A layout that doesn't fit (text overflowing the screen) makes the test fail.
// Run with: flutter test
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftly/models/user_profile.dart';
import 'package:swiftly/screens/profile_screen.dart';

Map<String, dynamic> project(String name, int mark, bool passed, int cursus) =>
    {
      'final_mark': mark,
      'status': 'finished',
      'validated?': passed,
      'marked_at': '2026-0${mark % 9 + 1}-01T00:00:00.000Z',
      'project': {'name': name, 'parent_id': null},
      'cursus_ids': [cursus],
    };

UserProfile profile() => UserProfile.fromJson({
  'login': 'mturgeon',
  'usual_full_name': 'A Person With A Rather Long Name For Testing',
  'email': 'a.very.long.email.address.for.testing@student.42quebec.com',
  'phone': 'hidden',
  'location': null,
  'wallet': 290,
  'correction_point': 5,
  'image': {
    'link': 'https://cdn.intra.42.fr/users/x/mturgeon.jpg',
    'versions': null,
  },
  'campus': [
    {'id': 9, 'name': 'Quebec'},
  ],
  'campus_users': [
    {'campus_id': 9, 'is_primary': true},
  ],
  'cursus_users': [
    {
      'begin_at': '2024-01-01T00:00:00.000Z',
      'grade': null,
      'level': 3.17,
      'skills': [],
      'cursus': {'id': 9, 'name': 'C Piscine', 'slug': 'c-piscine'},
    },
    {
      'begin_at': '2024-03-01T00:00:00.000Z',
      'grade': 'Cadet',
      'level': 8.42,
      'skills': [
        {'id': 1, 'name': 'Unix', 'level': 4.2},
        {'id': 2, 'name': 'Object-oriented programming', 'level': 7.65},
      ],
      'cursus': {'id': 21, 'name': '42cursus', 'slug': '42cursus'},
    },
  ],
  'projects_users': [
    project('Libft', 125, true, 21),
    project('ft_printf', 42, false, 21),
    project('C Piscine Shell 00', 100, true, 9),
  ],
});

Future<void> show(
  WidgetTester tester,
  Size size, {
  Future<Uint8List> Function(String)? loadPicture,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ProfileView(profile: profile(), loadPicture: loadPicture),
      ),
    ),
  );
}

void main() {
  testWidgets('phone: everything fits, 42cursus is shown first', (
    tester,
  ) async {
    await show(
      tester,
      const Size(360, 3000),
    ); // tall, so the whole list is built
    expect(find.text('Level 8 · 42 % · Cadet'), findsOneWidget);
    expect(find.text('4.20 (20 %)'), findsOneWidget);
    expect(find.text('Libft'), findsOneWidget);
    expect(find.text('ft_printf'), findsOneWidget);
    expect(find.text('C Piscine Shell 00'), findsNothing); // other cursus
  });

  testWidgets('filter: Failed shows only failed projects', (tester) async {
    await show(tester, const Size(360, 3000));
    await tester.tap(find.text('Failed'));
    await tester.pump();
    expect(find.text('Libft'), findsNothing);
    expect(find.text('ft_printf'), findsOneWidget);
  });

  testWidgets('picking another cursus changes level and projects', (
    tester,
  ) async {
    await show(tester, const Size(360, 3000));
    await tester.tap(find.text('42cursus'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('C Piscine').last);
    await tester.pumpAndSettle();
    expect(find.text('Level 3 · 17 %'), findsOneWidget);
    expect(find.text('C Piscine Shell 00'), findsOneWidget);
    expect(find.text('No skills in this cursus yet.'), findsOneWidget);
  });

  testWidgets('tablet: two columns, everything fits', (tester) async {
    await show(tester, const Size(1024, 1400));
    // side by side: the skills title is to the right of the level, not below it
    final level = tester.getTopLeft(find.text('Level 8 · 42 % · Cadet'));
    final skills = tester.getTopLeft(find.text('Skills'));
    expect(skills.dx, greaterThan(level.dx));
  });

  testWidgets('picture: downloaded once, shown as an image', (tester) async {
    final asked = <String>[];
    // any bytes will do: the test checks that the picture is used, not what it looks like
    final bytes = Uint8List.fromList([1, 2, 3]);
    await show(
      tester,
      const Size(360, 3000),
      loadPicture: (url) async {
        asked.add(url);
        return bytes;
      },
    );
    await tester.pump(); // let the picture Future finish
    final avatar = tester.widget<CircleAvatar>(find.byType(CircleAvatar));
    expect(avatar.foregroundImage, isA<MemoryImage>());

    await tester.tap(find.text('Failed')); // a rebuild...
    await tester.pump();
    expect(asked, [
      'https://cdn.intra.42.fr/users/x/mturgeon.jpg',
    ]); // ...no second download
  });
}
