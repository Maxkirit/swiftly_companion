import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiClient {
  const ApiClient({required this.baseUrl});

  final String baseUrl;

  // promise to return a map of key string and value dynamic (json type in flutter)
  Future<Map<String, dynamic>> get(
    String path, {
    Map<String, String>? queryParameters,
  }) async {
    final response = await http.get(_buildUri(path, queryParameters));
    if (response.statusCode != 200) {
      throw Exception('GET $path failed with ${response.statusCode}');
    }
    return jsonDecode(response.body) as Map<String, dynamic>;
  }

  // Shared by every HTTP method: joins baseUrl + path and adds ?key=value pairs.
  Uri _buildUri(String path, Map<String, String>? queryParameters) {
    final uri = Uri.parse('$baseUrl$path');
    if (queryParameters == null || queryParameters.isEmpty) return uri;
    return uri.replace(queryParameters: queryParameters);
  }
}
