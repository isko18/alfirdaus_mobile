import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'config.dart';
import 'session.dart';

/// Ошибка запроса: текст уже человеческий (из `detail` или первого поля ответа).
class ApiException implements Exception {
  ApiException(this.message, {this.status, this.data, this.offline = false});
  final String message;
  final int? status;

  /// Ответа не было: нет сети или сервер молчит. Запрос можно повторить.
  final bool offline;

  /// Разобранное тело ответа: по нему форма показывает ошибку под своим полем.
  final dynamic data;

  /// Ошибка сервера по полю [key] (`{"amount": ["…"]}`) или null, если её нет.
  String? field(String key) {
    final value = data is Map ? (data as Map)[key] : null;
    final first = value is List ? (value.isEmpty ? null : value.first) : value;
    final text = first is String ? first.trim() : '';
    return text.isEmpty ? null : text;
  }

  bool get isForbidden => status == 403;
  bool get isUnauthorized => status == 401;

  @override
  String toString() => message;
}

/// Клиент API BuildOS. Токен — в заголовке `Authorization: Bearer`, при 401 один раз
/// обновляется по refresh-токену и запрос повторяется. Ответы — JSON в UTF-8.
class Api {
  Api(this.session);

  final Session session;
  final http.Client _http = http.Client();
  static const _timeout = Duration(seconds: 30);

  /// Несколько фото по мобильной сети за полминуты не уходят — отправке файлов даём больше.
  static const uploadTimeout = Duration(seconds: 120);

  Uri uri(String path, [Map<String, dynamic>? query]) {
    final clean = <String, String>{};
    query?.forEach((key, value) {
      if (value == null) return;
      final text = '$value';
      if (text.isEmpty) return;
      clean[key] = text;
    });
    final base = Uri.parse(kBaseUrl);
    final normalized = path.startsWith('/') ? path : '/api/building/$path';
    return base.replace(path: normalized, queryParameters: clean.isEmpty ? null : clean);
  }

  Map<String, String> _headers({bool json = true}) => {
        if (json) 'Content-Type': 'application/json',
        'Accept': 'application/json',
        'Accept-Language': 'ru',
        if (session.accessToken != null) 'Authorization': 'Bearer ${session.accessToken}',
      };

  Future<dynamic> get(String path, {Map<String, dynamic>? query}) =>
      _send(() => _http.get(uri(path, query), headers: _headers()), idempotent: true);

  Future<dynamic> post(String path, {Object? body, Map<String, dynamic>? query}) =>
      _send(() => _http.post(uri(path, query), headers: _headers(), body: jsonEncode(body ?? {})));

  Future<dynamic> patch(String path, {Object? body}) =>
      _send(() => _http.patch(uri(path), headers: _headers(), body: jsonEncode(body ?? {})));

  Future<dynamic> put(String path, {Object? body}) =>
      _send(() => _http.put(uri(path), headers: _headers(), body: jsonEncode(body ?? {})));

  Future<dynamic> delete(String path) => _send(() => _http.delete(uri(path), headers: _headers()));

  /// multipart/form-data: поля и файлы (фото с камеры, документы).
  Future<dynamic> multipart(
    String path, {
    String method = 'POST',
    Map<String, String> fields = const {},
    Map<String, List<File>> files = const {},
  }) {
    return _send(() async {
      final request = http.MultipartRequest(method, uri(path));
      request.headers.addAll(_headers(json: false));
      request.fields.addAll(fields);
      for (final entry in files.entries) {
        for (final file in entry.value) {
          request.files.add(await http.MultipartFile.fromPath(entry.key, file.path));
        }
      }
      return http.Response.fromStream(await _http.send(request));
    }, timeout: uploadTimeout);
  }

  Future<dynamic> _send(
    Future<http.Response> Function() call, {
    bool retried = false,
    bool idempotent = false,
    bool netRetried = false,
    Duration timeout = _timeout,
  }) async {
    http.Response response;
    try {
      response = await call().timeout(timeout);
    } on TimeoutException {
      throw ApiException('Сервер долго не отвечает. Попробуйте ещё раз.', offline: true);
    } on Exception catch (error) {
      if (error is! SocketException && error is! http.ClientException) rethrow;
      // Мобильная сеть рвёт соединения: чтение (GET) один раз повторяем сами.
      if (idempotent && !netRetried) {
        await Future<void>.delayed(const Duration(milliseconds: 600));
        return _send(call, retried: retried, idempotent: true, netRetried: true, timeout: timeout);
      }
      throw ApiException('Нет связи с сервером. Проверьте интернет.', offline: true);
    }

    if (response.statusCode == 401 && !retried && session.refreshToken != null) {
      final ok = await session.refresh();
      if (ok) return _send(call, retried: true, idempotent: idempotent, netRetried: netRetried, timeout: timeout);
    }
    if (response.statusCode == 401) {
      await session.expire();
      throw ApiException('Сессия закончилась, войдите снова.', status: 401);
    }

    final text = utf8.decode(response.bodyBytes);
    dynamic data;
    if (text.isNotEmpty) {
      try {
        data = jsonDecode(text);
      } catch (_) {
        data = text;
      }
    }
    if (response.statusCode >= 200 && response.statusCode < 300) return data;
    throw ApiException(errorText(data, response.statusCode), status: response.statusCode, data: data);
  }

  /// Текст ошибки из ответа DRF: `detail`, `non_field_errors` или первое поле.
  static String errorText(dynamic data, int status) {
    String? pick(dynamic value) {
      if (value == null) return null;
      if (value is String) return value.trim().isEmpty ? null : value;
      if (value is List && value.isNotEmpty) return pick(value.first);
      if (value is Map) {
        for (final key in ['detail', 'message', 'error', 'non_field_errors']) {
          final found = pick(value[key]);
          if (found != null) return found;
        }
        for (final entry in value.entries) {
          final found = pick(entry.value);
          if (found != null) return found;
        }
      }
      return null;
    }

    final found = data is String && data.trimLeft().startsWith('<') ? null : pick(data);
    if (found != null) return found;
    if (status == 403) return 'Нет доступа к этому разделу.';
    if (status == 404) return 'Не найдено.';
    if (status >= 500) return 'Ошибка на сервере. Попробуйте позже.';
    return 'Не удалось выполнить запрос ($status).';
  }
}

/// Список из ответа: и простой массив, и постраничный `{results: [...]}`.
List<Map<String, dynamic>> asList(dynamic data) {
  final raw = data is Map ? (data['results'] ?? data['items'] ?? data['data'] ?? const []) : data;
  if (raw is! List) return const [];
  return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}

Map<String, dynamic> asMap(dynamic data) => data is Map ? Map<String, dynamic>.from(data) : <String, dynamic>{};
