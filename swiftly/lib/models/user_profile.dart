// The data the profile screen shows, built from GET /v2/users/:login (docs/42-api.md).
//
// The API gives us raw JSON: a Map<String, dynamic> where any key can be missing or null.
// We read it once, here, and turn it into typed classes. The screens then never touch JSON
// and can't misspell a key: `profile.wallet` is checked by the compiler, `json['walet']` is not.

/// A 42 user, with only the fields the profile screen needs.
class UserProfile {
  const UserProfile({
    required this.login,
    required this.displayName,
    required this.email,
    required this.phone,
    required this.location,
    required this.imageUrl,
    required this.campus,
    required this.wallet,
    required this.correctionPoints,
    required this.cursus,
    required this.projects,
  });

  final String login;
  final String displayName;
  final String? email;

  /// null, or the string "hidden" when the user chose not to show it.
  final String? phone;

  /// The computer the user is logged in at (e.g. "e1r2p3"), null when not at school.
  final String? location;
  final String? imageUrl;

  /// Name of the primary campus.
  final String? campus;
  final int wallet;
  final int correctionPoints;

  /// One entry per cursus the user is in (e.g. "C Piscine" and "42cursus").
  final List<CursusInfo> cursus;
  final List<ProjectResult> projects;

  /// `factory`: a constructor that can run code before building the object (here: read the JSON).
  factory UserProfile.fromJson(Map<String, dynamic> json) {
    // `as Map<String, dynamic>?` = "this is a Map, or null". If 42 sends something else, it throws.
    final image = json['image'] as Map<String, dynamic>?;
    final versions = image?['versions'] as Map<String, dynamic>?;

    return UserProfile(
      login: json['login'] as String,
      displayName:
          (json['usual_full_name'] ?? json['displayname'] ?? json['login'])
              as String,
      email: json['email'] as String?,
      phone: json['phone'] as String?,
      location: json['location'] as String?,
      // `??` = "if the left side is null, use the right side"
      imageUrl: (versions?['medium'] ?? image?['link']) as String?,
      campus: _primaryCampus(json),
      wallet: json['wallet'] as int? ?? 0,
      correctionPoints: json['correction_point'] as int? ?? 0,
      cursus: _list(json['cursus_users'], CursusInfo.fromJson),
      projects: _list(json['projects_users'], ProjectResult.fromJson),
    );
  }

  /// The cursus to show first: 42cursus if the user has it, otherwise the most recent one.
  CursusInfo? get mainCursus {
    if (cursus.isEmpty) return null;
    for (final c in cursus) {
      if (c.slug == '42cursus') return c;
    }
    // copy (`[...cursus]`) before sorting, so the original list is never changed
    final byNewest = [...cursus]
      ..sort((a, b) => b.beginAt.compareTo(a.beginAt));
    return byNewest.first;
  }

  /// `campus_users` says which campus is primary (by id), `campus` has the names.
  static String? _primaryCampus(Map<String, dynamic> json) {
    final links = (json['campus_users'] as List?) ?? const [];
    final campuses = (json['campus'] as List?) ?? const [];
    final primary = links.cast<Map<String, dynamic>>().where(
      (link) => link['is_primary'] == true,
    );
    final primaryId = primary.isEmpty ? null : primary.first['campus_id'];
    for (final c in campuses.cast<Map<String, dynamic>>()) {
      if (primaryId == null || c['id'] == primaryId) {
        return c['name'] as String?;
      }
    }
    return null;
  }
}

/// The user's progress in one cursus: level, grade and skills.
class CursusInfo {
  const CursusInfo({
    required this.id,
    required this.name,
    required this.slug,
    required this.level,
    required this.grade,
    required this.beginAt,
    required this.skills,
  });

  final int id;
  final String name;
  final String slug;

  /// e.g. 8.42 = level 8, 42 % of the way to level 9.
  final double level;
  final String? grade;
  final DateTime beginAt;
  final List<Skill> skills;

  factory CursusInfo.fromJson(Map<String, dynamic> json) {
    final cursus = json['cursus'] as Map<String, dynamic>;
    return CursusInfo(
      id: cursus['id'] as int,
      name: cursus['name'] as String,
      slug: cursus['slug'] as String,
      // `num`: JSON can give 8 (int) or 8.42 (double); toDouble() accepts both
      level: (json['level'] as num? ?? 0).toDouble(),
      grade: json['grade'] as String?,
      beginAt: DateTime.parse(json['begin_at'] as String),
      skills: _list(json['skills'], Skill.fromJson),
    );
  }
}

/// A skill in a cursus. NOT CONFIRMED YET: the docs never show a skill (every example
/// list is empty). `name` + `level` is what we expect; check it on a real response.
class Skill {
  const Skill({required this.name, required this.level});

  final String name;
  final double level;

  factory Skill.fromJson(Map<String, dynamic> json) => Skill(
    name: json['name'] as String,
    level: (json['level'] as num? ?? 0).toDouble(),
  );
}

/// One project of the user, graded or not.
class ProjectResult {
  const ProjectResult({
    required this.name,
    required this.status,
    required this.finalMark,
    required this.validated,
    required this.cursusIds,
    required this.isSubProject,
    required this.markedAt,
  });

  final String name;

  /// e.g. "in_progress", "creating_group", probably "finished" once graded.
  final String status;
  final int? finalMark;

  /// true = passed, false = failed, null = not graded yet.
  final bool? validated;
  final List<int> cursusIds;

  /// A part of a bigger project (e.g. one day of a piscine): 42 sets `parent_id` for these.
  final bool isSubProject;

  /// When it was graded. null if it isn't yet (or if 42 doesn't send it).
  final DateTime? markedAt;

  /// Graded, passed or failed: what the subject calls "completed, including failed ones".
  bool get isGraded => validated != null;

  factory ProjectResult.fromJson(Map<String, dynamic> json) {
    final project = json['project'] as Map<String, dynamic>;
    return ProjectResult(
      name: project['name'] as String,
      status: json['status'] as String? ?? '',
      finalMark: json['final_mark'] as int?,
      validated: json['validated?'] as bool?,
      cursusIds: ((json['cursus_ids'] as List?) ?? const []).cast<int>(),
      isSubProject: project['parent_id'] != null,
      // tryParse: null instead of a crash if the date is missing or malformed
      markedAt: DateTime.tryParse(json['marked_at'] as String? ?? ''),
    );
  }
}

/// A level as the screen shows it: 8.42 -> (whole: 8, percent: 42).
/// Works in hundredths, so 8.42 doesn't come out as 41 % because of floating point (8.42 is stored as 8.41999…).
({int whole, int percent}) splitLevel(double level) {
  final hundredths = (level * 100).round();
  return (whole: hundredths ~/ 100, percent: hundredths % 100);
}

/// Reads a JSON list (or null) into a list of typed objects.
/// `T Function(Map<String, dynamic>)` = "a function that takes a Map and returns a T",
/// e.g. `Skill.fromJson`. `<T>` makes the same helper work for skills, projects and cursus.
List<T> _list<T>(Object? raw, T Function(Map<String, dynamic>) fromJson) =>
    ((raw as List?) ?? const [])
        .cast<Map<String, dynamic>>()
        .map(fromJson)
        .toList();
