// Every way an API call can fail.
//
// `sealed` means: all subclasses are in this file, and nowhere else. So when you write
//   switch (error) { case NotFound(): ... case Unauthorized(): ... }
// the compiler knows the full list and refuses to build if you forget one case.
sealed class ApiError implements Exception {
  const ApiError();
}

/// 404: e.g. a login that doesn't exist.
class NotFound extends ApiError {
  const NotFound();
}

/// We have no usable token anymore (the refresh token was refused too).
/// By the time you see this, you are already logged out and the app shows the login screen.
class Unauthorized extends ApiError {
  const Unauthorized();
}

/// 429: still too many requests after our retries.
class RateLimited extends ApiError {
  const RateLimited(this.retryAfter);
  final Duration retryAfter;
}

/// No answer: no internet, DNS failure, or the 10 s timeout.
class NetworkError extends ApiError {
  const NetworkError(this.cause);
  final Object cause;

  @override
  String toString() => 'NetworkError($cause)';
}

/// 5xx, or a 4xx not covered above.
class ServerError extends ApiError {
  const ServerError(this.statusCode);
  final int statusCode;

  @override
  String toString() => 'ServerError($statusCode)';
}
