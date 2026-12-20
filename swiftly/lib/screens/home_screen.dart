import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/auth_service.dart';
import '../widgets/error_view.dart';
import '../widgets/top_banner.dart';
import 'profile_screen.dart';

/// First screen after login. Loads who is logged in (GET /v2/me) for the banner,
/// and lets you search a login: the profile screen then loads it (and says if it doesn't exist).
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.api, required this.auth});

  final ApiClient api;
  final AuthService auth;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<dynamic> _me;

  /// Holds the text typed in the search field. We read it when Search is pressed.
  final _search = TextEditingController();

  /// The message under the field ("Enter a login"), or null for none.
  String? _searchError;

  @override
  void initState() {
    super.initState();
    _me = widget.api.get('/v2/me'); // started once, not on every rebuild
  }

  @override
  void dispose() {
    _search.dispose(); // a controller must be freed when the screen goes away
    super.dispose();
  }

  void _submit(String myLogin) {
    // phone keyboards like to add a capital letter or a trailing space; 42 logins are lowercase
    final login = _search.text.trim().toLowerCase();
    if (login.isEmpty) {
      setState(() => _searchError = 'Enter a login');
      return;
    }
    // An unknown login is handled by the profile screen (404 → "No 42 user…")
    ProfileScreen.open(
      context,
      api: widget.api,
      auth: widget.auth,
      myLogin: myLogin,
      login: login,
    );
  }

  void _retry() => setState(() => _me = widget.api.get('/v2/me'));

  @override
  Widget build(BuildContext context) {
    // The FutureBuilder wraps the whole Scaffold, because the banner needs the login too.
    return FutureBuilder(
      future: _me,
      builder: (context, snapshot) {
        final me = snapshot.data as Map<String, dynamic>?;
        final myLogin = me?['login'] as String?;
        return Scaffold(
          appBar: TopBanner(
            myLogin: myLogin,
            onOpenMyProfile: myLogin == null
                ? null
                : () => ProfileScreen.open(
                    context,
                    api: widget.api,
                    auth: widget.auth,
                    myLogin: myLogin,
                    login: myLogin,
                  ),
            onLogout: widget.auth.logout,
          ),
          body: _body(snapshot, myLogin),
        );
      },
    );
  }

  Widget _body(AsyncSnapshot<dynamic> snapshot, String? myLogin) {
    if (snapshot.connectionState != ConnectionState.done) {
      return const Center(child: CircularProgressIndicator());
    }
    if (snapshot.hasError) {
      return ErrorView(message: describeError(snapshot.error), onRetry: _retry);
    }
    return Center(
      // scrolls when the keyboard leaves little room (small phone, landscape)
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          // don't stretch the field across a whole tablet
          constraints: const BoxConstraints(maxWidth: 400),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Search a 42 student',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 24),
              TextField(
                controller: _search,
                autocorrect: false,
                textInputAction:
                    TextInputAction.search, // keyboard shows a search key
                decoration: InputDecoration(
                  labelText: 'Login',
                  border: const OutlineInputBorder(),
                  errorText: _searchError,
                ),
                // typing again hides the error
                onChanged: (_) {
                  if (_searchError != null) setState(() => _searchError = null);
                },
                onSubmitted: (_) =>
                    _submit(myLogin!), // the keyboard's Enter key
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: () => _submit(myLogin!),
                icon: const Icon(Icons.search),
                label: const Text('Search'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
