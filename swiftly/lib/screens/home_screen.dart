import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../auth/auth_service.dart';
import '../widgets/error_view.dart';
import '../widgets/top_banner.dart';
import 'profile_screen.dart';

/// First screen after login. Loads who is logged in (GET /v2/me) for the banner.
/// The search will go in the body later.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key, required this.api, required this.auth});

  final ApiClient api;
  final AuthService auth;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  late Future<dynamic> _me;

  @override
  void initState() {
    super.initState();
    _me = widget.api.get('/v2/me'); // started once, not on every rebuild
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
      child: Text(
        'Welcome, $myLogin!\nSearch is coming next.',
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.titleLarge,
      ),
    );
  }
}
