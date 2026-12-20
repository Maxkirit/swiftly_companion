// Unit tests for UserProfile.fromJson, using the example responses from the 42 docs
// (docs/42-api.md). Run with: flutter test
import 'package:flutter_test/flutter_test.dart';
import 'package:swiftly/models/user_profile.dart';

Map<String, dynamic> cursusUser(String slug, String begin, num level) => {
  'begin_at': begin,
  'grade': 'Cadet',
  'level': level,
  'skills': [
    {'id': 1, 'name': 'Unix', 'level': 4.2},
  ],
  'cursus_id': 1,
  'cursus': {'id': 1, 'name': slug, 'slug': slug},
};

// Shortened GET /v2/users/2 example from the docs
Map<String, dynamic> andre() => {
  'id': 2,
  'email': 'andre@example.com',
  'login': 'andre',
  'usual_full_name': 'Juliette Aubin',
  'displayname': 'André Aubin',
  'phone': null,
  'image': {
    'link': 'https://cdn.intra.42.fr/users/1/andre.jpg',
    'versions': {'medium': 'https://cdn.intra.42.fr/users/1/medium_andre.jpg'},
  },
  'correction_point': 4,
  'location': null,
  'wallet': 0,
  'cursus_users': [
    cursusUser('piscine-c', '2017-05-14T21:37:50.172Z', 0),
    cursusUser('42cursus', '2016-01-01T00:00:00.000Z', 8.42),
  ],
  'projects_users': [
    {
      'final_mark': 100,
      'status': 'finished',
      'validated?': true,
      'project': {'name': 'Libft', 'parent_id': null},
      'cursus_ids': [21],
    },
    {
      'final_mark': null,
      'status': 'in_progress',
      'validated?': null,
      'project': {'name': 'Quarter Finals', 'parent_id': 4},
      'cursus_ids': [1],
    },
  ],
  'campus': [
    {'id': 1, 'name': 'Cluj'},
    {'id': 9, 'name': 'Quebec'},
  ],
  'campus_users': [
    {'campus_id': 1, 'is_primary': false},
    {'campus_id': 9, 'is_primary': true},
  ],
};

void main() {
  test('reads the profile fields', () {
    final p = UserProfile.fromJson(andre());
    expect(p.login, 'andre');
    expect(p.displayName, 'Juliette Aubin');
    expect(p.imageUrl, 'https://cdn.intra.42.fr/users/1/medium_andre.jpg');
    expect(p.campus, 'Quebec'); // the primary one, not the first one
    expect(p.correctionPoints, 4);
    expect(p.cursus.first.skills.single.name, 'Unix');
  });

  test('main cursus is 42cursus even if another one is newer', () {
    expect(UserProfile.fromJson(andre()).mainCursus!.slug, '42cursus');
  });

  test('projects: graded or not, sub-project or not', () {
    final [libft, quarter] = UserProfile.fromJson(andre()).projects;
    expect(libft.isGraded, isTrue);
    expect(libft.finalMark, 100);
    expect(quarter.isGraded, isFalse);
    expect(quarter.isSubProject, isTrue);
  });

  test('survives a user with no picture, campus or cursus', () {
    final json = andre()
      ..['image'] = {'link': null, 'versions': <String, dynamic>{}}
      ..['campus'] = []
      ..['campus_users'] = []
      ..['cursus_users'] = [];
    final p = UserProfile.fromJson(json);
    expect(p.imageUrl, isNull);
    expect(p.campus, isNull);
    expect(p.mainCursus, isNull);
  });

  test('splitLevel avoids floating point surprises', () {
    expect(splitLevel(8.42), (whole: 8, percent: 42));
    expect(splitLevel(0), (whole: 0, percent: 0));
    expect(splitLevel(12.999), (whole: 13, percent: 0));
  });
}
