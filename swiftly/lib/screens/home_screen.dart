import 'package:flutter/material.dart';

import '../api/api_client.dart';
import '../api/api_error.dart';
import '../auth/auth_service.dart';

/// Temporary main screen: proves the whole chain works by showing who is logged in (GET /v2/me).
/// The real search and profile screens come later.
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Swiftly Companion'),
        actions: [
          IconButton(
            tooltip: 'Log out',
            icon: const Icon(Icons.logout),
            onPressed: widget.auth.logout,
          ),
        ],
      ),
      body: Center(
        // FutureBuilder rebuilds when the Future finishes: loading -> data or error
        child: FutureBuilder(
          future: _me,
          builder: (context, snapshot) {
            if (snapshot.connectionState != ConnectionState.done) {
              return const CircularProgressIndicator();
            }
            if (snapshot.hasError) {
              final error = snapshot.error;
              return Text(
                error is ApiError
                    ? describe(error)
                    : 'Unexpected error: $error',
              );
            }
            final me = snapshot.data as Map<String, dynamic>;
            return Text(
              'Logged in as ${me['login']}',
              style: Theme.of(context).textTheme.titleLarge,
            );
          },
        ),
      ),
    );
  }
}

/// A message for every ApiError. No `default` case: the compiler checks we covered them all.
String describe(ApiError error) => switch (error) {
  NotFound() => 'Not found.',
  Unauthorized() => 'Your session has ended. Please log in again.',
  RateLimited() => 'Too many requests, try again in a moment.',
  NetworkError() => 'No connection to 42. Check your internet.',
  ServerError(:final statusCode) =>
    '42 had a problem ($statusCode). Try again later.',
};
