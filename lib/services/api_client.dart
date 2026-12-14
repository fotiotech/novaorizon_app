import "dart:convert";

import "package:http/http.dart" as http;
import "package:http_parser/http_parser.dart";

import "../config.dart";

class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final Map<String, List<String>> fieldErrors;

  const ApiException(
    this.message, {
    this.statusCode,
    this.fieldErrors = const {},
  });

  @override
  String toString() => message;
}

class ApiClient {
  ApiClient({String? baseUrl}) : baseUrl = baseUrl ?? AppConfig.apiBaseUrl;

  final String baseUrl;
  /// Active UI language; appended as `locale` to public catalog GETs so the
  /// API returns localized product content.
  static String defaultLocale = "en";
  String? _token;
  String? _cartSessionId;
  final http.Client _client = http.Client();

  void setToken(String? token) => _token = token;

  void setCartSession(String? sessionId) => _cartSessionId = sessionId;

  Future<dynamic> get(String path) => _send("GET", _localizedPath(path));

  String _localizedPath(String path) {
    if (!path.startsWith("/api/catalog/")) return path;
    if (path.contains("locale=")) return path;
    final separator = path.contains("?") ? "&" : "?";
    return "$path${separator}locale=$defaultLocale";
  }

  Future<dynamic> post(String path, {Map<String, dynamic>? body}) =>
      _send("POST", path, body: body);

  Future<dynamic> patch(String path, {Map<String, dynamic>? body}) =>
      _send("PATCH", path, body: body);

  Future<dynamic> delete(String path, {Map<String, dynamic>? body}) =>
      _send("DELETE", path, body: body);

  Future<dynamic> uploadMultipart(
    String path, {
    required List<int> bytes,
    required String filename,
    required String mimeType,
  }) async {
    final uri = Uri.parse("${baseUrl.replaceAll(RegExp(r"/+$"), "")}$path");
    final request = http.MultipartRequest("POST", uri)
      ..headers.addAll({
        "Accept": "application/json",
        "x-auth-audience": "client",
        if (_token != null && _token!.isNotEmpty)
          "Authorization": "Bearer $_token",
        if (_cartSessionId != null && _cartSessionId!.isNotEmpty)
          "Cookie": "cart_sid=$_cartSessionId",
      })
      ..files.add(
        http.MultipartFile.fromBytes(
          "file",
          bytes,
          filename: filename,
          contentType: MediaType.parse(mimeType),
        ),
      );

    try {
      final streamed = await _client
          .send(request)
          .timeout(const Duration(seconds: 120));
      final response = await http.Response.fromStream(streamed)
          .timeout(const Duration(seconds: 120));
      final decoded = response.body.isEmpty
          ? <String, dynamic>{}
          : jsonDecode(response.body);
      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (decoded is Map<String, dynamic> && decoded.containsKey("data")) {
          return decoded["data"];
        }
        return decoded;
      }

      var message = "Upload failed";
      if (decoded is Map<String, dynamic>) {
        final error = decoded["error"] ?? decoded["message"];
        if (error is String && error.isNotEmpty) message = error;
        final fieldErrors = decoded["fieldErrors"];
        if (fieldErrors is Map) {
          for (final value in fieldErrors.values) {
            if (value is List && value.isNotEmpty) {
              message = value.first.toString();
              break;
            }
          }
        }
      }
      throw ApiException(message, statusCode: response.statusCode);
    } on http.ClientException {
      throw const ApiException(
        "Cannot reach the Novaorizon API. Check your connection.",
      );
    } on FormatException {
      throw const ApiException("The server returned an invalid response.");
    }
  }

  Future<dynamic> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse("${baseUrl.replaceAll(RegExp(r"/+$"), "")}$path");
    final headers = <String, String>{
      "Accept": "application/json",
      "Content-Type": "application/json",
      "x-auth-audience": "client",
      if (_token != null && _token!.isNotEmpty)
        "Authorization": "Bearer $_token",
      if (_cartSessionId != null && _cartSessionId!.isNotEmpty)
        "Cookie": "cart_sid=$_cartSessionId",
    };

    try {
      late final http.Response response;
      if (method == "GET") {
        response = await _client
            .get(uri, headers: headers)
            .timeout(const Duration(seconds: 20));
      } else if (method == "PATCH") {
        response = await _client
            .patch(uri, headers: headers, body: jsonEncode(body ?? const {}))
            .timeout(const Duration(seconds: 20));
      } else if (method == "DELETE") {
        response = await _client
            .delete(
              uri,
              headers: headers,
              body: body == null ? null : jsonEncode(body),
            )
            .timeout(const Duration(seconds: 20));
      } else {
        response = await _client
            .post(uri, headers: headers, body: jsonEncode(body ?? const {}))
            .timeout(const Duration(seconds: 20));
      }

      final text = response.body;
      final decoded = text.isEmpty ? <String, dynamic>{} : jsonDecode(text);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (decoded is Map<String, dynamic> && decoded.containsKey("data")) {
          return decoded["data"];
        }
        return decoded;
      }

      String message = "Request failed";
      final fieldErrors = <String, List<String>>{};
      if (decoded is Map<String, dynamic>) {
        if (decoded["error"] is String &&
            (decoded["error"] as String).isNotEmpty) {
          message = decoded["error"] as String;
        }
        final raw = decoded["fieldErrors"];
        if (raw is Map) {
          for (final entry in raw.entries) {
            final value = entry.value;
            if (value is List) {
              fieldErrors[entry.key.toString()] = value
                  .map((e) => e.toString())
                  .toList();
            } else if (value is String) {
              fieldErrors[entry.key.toString()] = [value];
            }
          }
          if (fieldErrors.isNotEmpty) {
            message = fieldErrors.values.expand((e) => e).first;
          }
        }
      }
      throw ApiException(
        message,
        statusCode: response.statusCode,
        fieldErrors: fieldErrors,
      );
    } on http.ClientException {
      throw const ApiException(
        "Cannot reach the Novaorizon API. Check your connection.",
      );
    } on FormatException {
      throw const ApiException("The server returned an invalid response.");
    }
  }
}
