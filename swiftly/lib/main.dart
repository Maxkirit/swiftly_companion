import 'package:flutter/material.dart';

import 'api/api_client.dart';
import 'auth/auth_service.dart';
import 'screens/home_screen.dart';
import 'screens/login_screen.dart';

void main() {
  // code that runs before runApp (this call is done in runApp) can use android plugins and thus access secure storage
  WidgetsFlutterBinding.ensureInitialized();

  // One AuthService and one ApiClient for the whole app, created outside the widget tree
  // so they live as long as the app does. Screens receive them in their constructor.
  final auth = AuthService();
  final api = ApiClient(auth: auth);
  auth.load(); // reads the saved tokens; status goes from loading to loggedIn or loggedOut

  runApp(MainApp(auth: auth, api: api));
}

// hot reload is r in terminal where app is running
class MainApp extends StatelessWidget {
  const MainApp({super.key, required this.auth, required this.api});

  final AuthService auth;
  final ApiClient api;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      theme: ThemeData(colorSchemeSeed: Colors.red),
      // Rebuilds every time AuthService calls notifyListeners(), and picks the screen from the status.
      // Logging in, logging out, or a refused refresh token all switch the screen from here.
      home: ListenableBuilder(
        listenable: auth,
        builder: (context, _) => switch (auth.status) {
          AuthStatus.loading => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          AuthStatus.loggedOut => LoginScreen(auth: auth),
          AuthStatus.loggedIn => HomeScreen(api: api, auth: auth),
        },
      ),
    );
  }
}
