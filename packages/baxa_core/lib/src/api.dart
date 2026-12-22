import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'i18n.dart';

typedef Json = Map<String, dynamic>;

const apiUrl = String.fromEnvironment('API_URL', defaultValue: 'https://api.baxachef.uz');

class ApiException implements Exception {
  ApiException(this.code, [this.details = const {}, this.status = 0]);
  final String code;
  final Json details;
  final int status;

  String get text {
    final name = details['name'];
    if (code == 'item_unavailable' && name is Map) return tr('err_item_unavailable_name', {'name': localized(name)});
    if (code == 'min_order') return tr('err_min_order', {'sum': '${details['min_order']}'});
    return hasText('err_$code') ? tr('err_$code') : tr('err_server');
  }

  @override
  String toString() => 'ApiException($code, $status)';
}

class Api {
  Api({http.Client? client}) : _client = client ?? http.Client();
  final http.Client _client;
  String? token;

  /// Sessiya serverda yopilganda chaqiriladi.
  void Function()? onUnauthorized;

  Map<String, String> get _headers => {if (token != null) 'authorization': 'Bearer $token'};

  Future<dynamic> get(String path, [Map<String, String>? query]) =>
      _send(() => _client.get(Uri.parse('$apiUrl$path').replace(queryParameters: query), headers: _headers));
  Future<dynamic> post(String path, [Json body = const {}]) => _write('POST', path, body);
  Future<dynamic> put(String path, Json body) => _write('PUT', path, body);
  Future<dynamic> delete(String path) => _send(() => _client.delete(Uri.parse('$apiUrl$path'), headers: _headers));

  Future<dynamic> _write(String method, String path, Json body) => _send(() async {
        final request = http.Request(method, Uri.parse('$apiUrl$path'))
          ..headers.addAll({..._headers, 'content-type': 'application/json'})
          ..body = jsonEncode(body);
        return http.Response.fromStream(await _client.send(request));
      });

  Future<String> uploadImage(List<int> bytes) async {
    final r = await _send(() async {
      final request = http.MultipartRequest('POST', Uri.parse('$apiUrl/upload'))
        ..headers.addAll(_headers)
        ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: 'photo.jpg'));
      return http.Response.fromStream(await _client.send(request));
    }, seconds: 60);
    return r['image'] as String;
  }

  Future<dynamic> _send(Future<http.Response> Function() run, {int seconds = 20}) async {
    final http.Response r;
    try {
      r = await run().timeout(Duration(seconds: seconds));
    } catch (_) {
      throw ApiException('network');
    }
    dynamic body;
    try {
      body = jsonDecode(utf8.decode(r.bodyBytes));
    } catch (_) {
      throw ApiException('server', const {}, r.statusCode);
    }
    if (r.statusCode == 200) return body;
    final details = body is Json ? body : <String, dynamic>{};
    final code = details['error'] as String? ?? 'server';
    if (code == 'unauthorized' && token != null) onUnauthorized?.call();
    throw ApiException(code, details, r.statusCode);
  }
}

String imageUrl(String path) => '$apiUrl$path';
