// Ways the login itself can fail. Only the login screen deals with these.
sealed class AuthError implements Exception {
  const AuthError();
}

/// The user closed the browser before finishing. Not really an error: show nothing.
class LoginCancelled extends AuthError {
  const LoginCancelled();
}

/// The user clicked "deny" on 42's page.
class LoginDenied extends AuthError {
  const LoginDenied();
}

/// Anything else. `code` is the Worker's ?error= value (bad_state, exchange_failed, ...),
/// or one of ours: invalid_otc, network, bad_response.
class LoginFailed extends AuthError {
  const LoginFailed(this.code);
  final String code;

  @override
  String toString() => 'LoginFailed($code)';
}
