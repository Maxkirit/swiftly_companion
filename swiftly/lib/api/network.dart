import 'dart:async';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'api_error.dart';

const requestTimeout = Duration(seconds: 10);

/// Runs one HTTP request with a 10 s timeout, and turns every "no answer" failure into NetworkError.
/// The caller only has to deal with a response or an ApiError.
Future<http.Response> send(Future<http.Response> Function() request) async {
  try {
    return await request().timeout(requestTimeout);
  } on TimeoutException catch (e) {
    throw NetworkError(e);
  } on http.ClientException catch (e) {
    throw NetworkError(e); // connection refused, reset...
  } on IOException catch (e) {
    throw NetworkError(e); // no internet, DNS, TLS
  }
}
