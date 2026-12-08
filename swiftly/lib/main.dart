import 'package:flutter/material.dart';

import 'api_client.dart';
import 'token_storage.dart';

void main() {
  runApp(const MainApp());
}

// hot reload is r in terminal where app is running
class MainApp extends StatelessWidget {
  const MainApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.red),
      home: Scaffold(
        appBar: AppBar(title: Text('Hello World!, the world is smaaaall')),
        body: const Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [LoginButton(), SizedBox(height: 16), TokenTestButtons()],
          ),
        ),
      ),
    );
  }
}

class LoginButton extends StatelessWidget {
  const LoginButton({super.key});

  static const _api = ApiClient(baseUrl: 'https://httpbin.org');

  @override
  Widget build(BuildContext context) {
    return ElevatedButton(
      onPressed: () async {
        // TODO: replace with the 42 OAuth flow
        try {
          final data = await _api.get(
            '/get',
            queryParameters: {'hello': 'world'},
          );
          debugPrint('Response: $data');
        } catch (e) {
          debugPrint('Request failed: $e');
        }
      },
      child: const Text('Log in with 42 Intra'),
    );
  }
}

// Temporary: checks that tokens survive an app restart.
class TokenTestButtons extends StatelessWidget {
  const TokenTestButtons({super.key});

  static const _tokens = TokenStorage();

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        OutlinedButton(
          onPressed: () async {
            await _tokens.saveAccessToken('abc123');
            debugPrint('Saved token');
          },
          child: const Text('Save'),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () async {
            final token = await _tokens.readAccessToken();
            debugPrint('Read token: $token');
          },
          child: const Text('Read'),
        ),
        const SizedBox(width: 8),
        OutlinedButton(
          onPressed: () async {
            await _tokens.clear();
            debugPrint('Cleared token');
          },
          child: const Text('Clear'),
        ),
      ],
    );
  }
}
