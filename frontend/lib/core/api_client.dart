import 'dart:convert';
import 'package:http/http.dart' as http;

class ApiException implements Exception {
  final int statusCode;
  final String message;

  const ApiException(this.statusCode, this.message);

  @override
  String toString() => message;
}

class ApiClient {
  static const String _configuredBase = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: '',
  );

  final http.Client _http;
  String? _accessToken;
  void Function()? onUnauthorized;

  ApiClient({http.Client? httpClient}) : _http = httpClient ?? http.Client();

  void setAccessToken(String? token) {
    _accessToken = token;
  }

  String resolveUrl(String path) {
    final base = _configuredBase.endsWith('/')
        ? _configuredBase.substring(0, _configuredBase.length - 1)
        : _configuredBase;
    return '$base$path';
  }

  Uri _buildUri(String path, [Map<String, String?>? query]) {
    final cleanQuery = <String, String>{};
    if (query != null) {
      for (final entry in query.entries) {
        if (entry.value != null && entry.value!.trim().isNotEmpty) {
          cleanQuery[entry.key] = entry.value!.trim();
        }
      }
    }
    final base = _configuredBase.endsWith('/')
        ? _configuredBase.substring(0, _configuredBase.length - 1)
        : _configuredBase;
    final full = '$base$path';
    final parsed = Uri.parse(full);
    return cleanQuery.isEmpty
        ? parsed
        : parsed.replace(queryParameters: {...parsed.queryParameters, ...cleanQuery});
  }

  Map<String, String> _headers({bool jsonBody = false}) {
    final headers = <String, String>{
      'Accept': 'application/json',
    };
    if (jsonBody) {
      headers['Content-Type'] = 'application/json; charset=utf-8';
    }
    if (_accessToken != null && _accessToken!.isNotEmpty) {
      headers['Authorization'] = 'Bearer $_accessToken';
    }
    return headers;
  }

  Future<dynamic> get(String path, {Map<String, String?>? query}) async {
    final res = await _http.get(_buildUri(path, query), headers: _headers());
    return _decodeResponse(res);
  }

  Future<dynamic> post(String path, {Object? body, Map<String, String?>? query}) async {
    final res = await _http.post(
      _buildUri(path, query),
      headers: _headers(jsonBody: body != null),
      body: body != null ? jsonEncode(body) : null,
    );
    return _decodeResponse(res);
  }

  Future<dynamic> put(String path, {Object? body}) async {
    final res = await _http.put(
      _buildUri(path),
      headers: _headers(jsonBody: true),
      body: jsonEncode(body ?? const {}),
    );
    return _decodeResponse(res);
  }

  Future<dynamic> patch(String path, {Object? body}) async {
    final res = await _http.patch(
      _buildUri(path),
      headers: _headers(jsonBody: true),
      body: jsonEncode(body ?? const {}),
    );
    return _decodeResponse(res);
  }

  dynamic _decodeResponse(http.Response res) {
    if (res.statusCode == 204) {
      return null;
    }
    final rawText = utf8.decode(res.bodyBytes);
    dynamic parsed;
    if (rawText.isNotEmpty) {
      try {
        parsed = jsonDecode(rawText);
      } catch (_) {
        parsed = rawText;
      }
    }

    if (res.statusCode >= 200 && res.statusCode < 300) {
      return parsed;
    }

    if (res.statusCode == 401 && _accessToken != null) {
      onUnauthorized?.call();
    }

    String errorMsg = 'Falha na requisição (HTTP ${res.statusCode})';
    if (parsed is Map<String, dynamic>) {
      final detail = parsed['detail']?.toString();
      final errors = parsed['errors'];
      if (errors is Map && errors.isNotEmpty) {
        final fieldMsgs = errors.entries.map((e) => '${e.key}: ${e.value}').join('; ');
        errorMsg = '${detail ?? "Erro de validação"} ($fieldMsgs)';
      } else if (detail != null && detail.isNotEmpty) {
        errorMsg = detail;
      } else if (parsed['title'] != null) {
        errorMsg = parsed['title'].toString();
      }
    }
    throw ApiException(res.statusCode, errorMsg);
  }
}
