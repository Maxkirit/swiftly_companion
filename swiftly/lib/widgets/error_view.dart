import 'package:flutter/material.dart';

import '../api/api_error.dart';

/// A centered error message, with a Retry button when `onRetry` is given.
class ErrorView extends StatelessWidget {
  const ErrorView({super.key, required this.message, this.onRetry});

  final String message;

  /// null = no Retry button (e.g. retrying a login that doesn't exist won't help).
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.error_outline,
              size: 48,
              color: Theme.of(context).colorScheme.error,
            ),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            if (onRetry != null) ...[
              const SizedBox(height: 16),
              OutlinedButton(onPressed: onRetry, child: const Text('Retry')),
            ],
          ],
        ),
      ),
    );
  }
}

/// A message for any error a FutureBuilder can give us.
String describeError(Object? error) =>
    error is ApiError ? describe(error) : 'Unexpected error: $error';

/// A message for every ApiError. No `default` case: the compiler checks we covered them all.
String describe(ApiError error) => switch (error) {
  NotFound() => 'Not found.',
  Unauthorized() => 'Your session has ended. Please log in again.',
  RateLimited() => 'Too many requests, try again in a moment.',
  NetworkError() => 'No connection to 42. Check your internet.',
  ServerError(:final statusCode) =>
    '42 had a problem ($statusCode). Try again later.',
};
