import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_error.dart';
import '../auth/auth_service.dart';
import '../models/user_profile.dart';
import '../widgets/error_view.dart';
import '../widgets/profile_sections.dart';
import '../widgets/top_banner.dart';

/// The profile of any 42 user, loaded from GET /v2/users/:login.
/// This file loads the data and arranges the sections; the sections are in widgets/profile_sections.dart.
class ProfileScreen extends StatefulWidget {
  const ProfileScreen({
    super.key,
    required this.api,
    required this.auth,
    required this.myLogin,
    required this.login,
  });

  final ApiClient api;
  final AuthService auth;

  /// The logged-in user, for the banner.
  final String myLogin;

  /// The user whose profile we show (may be someone else, once search exists).
  final String login;

  /// Opens a profile on top of the current screen. The back arrow (or Android's back gesture) returns.
  /// `static`: called on the class itself, `ProfileScreen.open(...)`, without needing an instance.
  static Future<void> open(
    BuildContext context, {
    required ApiClient api,
    required AuthService auth,
    required String myLogin,
    required String login,
  }) => Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) =>
          ProfileScreen(api: api, auth: auth, myLogin: myLogin, login: login),
    ),
  );

  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  late Future<UserProfile> _profile;

  @override
  void initState() {
    super.initState();
    _profile = _load(); // started once, not on every rebuild
  }

  Future<UserProfile> _load() async {
    // encodeComponent: a login with odd characters can't break the URL
    final json = await widget.api.get(
      '/v2/users/${Uri.encodeComponent(widget.login)}',
    );
    return UserProfile.fromJson(json as Map<String, dynamic>);
  }

  // setState with a new Future: FutureBuilder sees it and shows the spinner again
  void _retry() => setState(() => _profile = _load());

  @override
  Widget build(BuildContext context) {
    final isMine = widget.login == widget.myLogin;
    return Scaffold(
      appBar: TopBanner(
        myLogin: widget.myLogin,
        // already on my profile: disable the button instead of stacking a second copy
        onOpenMyProfile: isMine
            ? null
            : () => ProfileScreen.open(
                context,
                api: widget.api,
                auth: widget.auth,
                myLogin: widget.myLogin,
                login: widget.myLogin,
              ),
        onLogout: widget.auth.logout,
      ),
      body: FutureBuilder<UserProfile>(
        future: _profile,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            final error = snapshot.error;
            return error is NotFound
                ? ErrorView(
                    message: 'No 42 user with the login "${widget.login}".',
                  )
                : ErrorView(message: describeError(error), onRetry: _retry);
          }
          return ProfileView(
            profile: snapshot.data!,
            loadPicture: widget.api.getBytes,
          );
        },
      ),
    );
  }
}

/// The loaded profile (public so tests can show it without the network). Stateful because it remembers two choices: the cursus and the project filter.
class ProfileView extends StatefulWidget {
  const ProfileView({super.key, required this.profile, this.loadPicture});

  final UserProfile profile;

  /// Downloads a picture from its URL (ApiClient.getBytes in the app).
  /// Optional, so tests can show the screen without any network.
  final Future<Uint8List> Function(String url)? loadPicture;

  @override
  State<ProfileView> createState() => ProfileViewState();
}

class ProfileViewState extends State<ProfileView> {
  // `late`: this line runs the first time _cursus is read, not when the object is created.
  // That matters because `widget` doesn't exist yet when the object is created.
  late CursusInfo? _cursus = widget.profile.mainCursus;
  var _filter = ProjectFilter.all;

  // Started the first time it's read (during the first build), then kept:
  // a rebuild, e.g. after picking a filter, doesn't download the picture again.
  late final Future<Uint8List>? _picture = _startPicture();

  Future<Uint8List>? _startPicture() {
    final url = widget.profile.imageUrl;
    final load = widget.loadPicture;
    if (url == null || load == null) return null;
    return load(url);
  }

  /// Projects to list: graded, not a sub-project, in the chosen cursus. Newest first.
  List<ProjectResult> get _projects {
    final cursus = _cursus;
    final graded = widget.profile.projects
        .where((p) => p.isGraded && !p.isSubProject)
        .where((p) => cursus == null || p.cursusIds.contains(cursus.id))
        .toList();
    // no date counts as the oldest (year 0), so those go to the end
    final oldest = DateTime(0);
    graded.sort(
      (a, b) => (b.markedAt ?? oldest).compareTo(a.markedAt ?? oldest),
    );
    return graded;
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final cursus = _cursus;
    const gap = SizedBox(height: 24);

    // Two groups of sections. A list of widgets is just a normal Dart list.
    final left = [
      ProfileHeader(profile: profile, picture: _picture),
      gap,
      if (cursus != null) ...[
        LevelSection(
          cursus: profile.cursus,
          selected: cursus,
          onSelect: (c) => setState(() => _cursus = c),
        ),
        gap,
      ],
      DetailsSection(profile: profile),
    ];
    final right = [
      SkillsSection(skills: cursus?.skills ?? const []),
      gap,
      ProjectsSection(
        projects: _projects,
        filter: _filter,
        onFilter: (f) => setState(() => _filter = f),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        // Phone (portrait): one column. Tablet or landscape: two columns side by side.
        if (constraints.maxWidth < 720) {
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [...left, gap, ...right],
          );
        }
        return SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Center(
            // on very wide screens, don't stretch: lines that are too long are hard to read
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1100),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: Column(children: left)),
                  const SizedBox(width: 32),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: right,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
