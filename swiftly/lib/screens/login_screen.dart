import 'package:flutter/material.dart';

import '../auth/auth_error.dart';
import '../auth/auth_service.dart';

/// One button. On success there is nothing to do here: AuthService switches to loggedIn,
/// and the app (main.dart) swaps this screen for the home screen.
class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key, required this.auth});

  final AuthService auth;

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  // Local UI state: only this screen cares, so setState is the right tool here
  bool _busy = false;
  String? _message;

  Future<void> _login() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await widget.auth.login();
    } on AuthError catch (e) {
      // sealed class: if a new AuthError is added one day, this switch stops compiling until it's handled
      final message = switch (e) {
        LoginCancelled() => null,
        LoginDenied() => 'You need to allow access on 42 to use the app.',
        LoginFailed(:final code) => 'Login failed ($code). Please try again.',
      };
      if (mounted) setState(() => _message = message);
    } finally {
      // mounted: false if this screen is already gone (it is, after a successful login)
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Swiftly Companion',
                style: Theme.of(context).textTheme.headlineMedium,
              ),
              const SizedBox(height: 32),
              FilledButton(
                onPressed: _busy
                    ? null
                    : _login, // null = disabled, so no double tap
                child: _busy
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Log in with 42'),
              ),
              if (_message != null) ...[
                const SizedBox(height: 16),
                Text(
                  _message!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
