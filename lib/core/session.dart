import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;

import 'api.dart';
import 'config.dart';

/// Вход и токены. Сервер отдаёт токены в Set-Cookie (как браузеру): приложение забирает их
/// оттуда, хранит в защищённом хранилище и шлёт в заголовке Authorization. Те же куки
/// ставятся во встроенный браузер, чтобы веб-разделы открывались без второго входа.
class Session extends ChangeNotifier {
  static const _storage = FlutterSecureStorage();

  String? accessToken;
  String? refreshToken;
  String? accessCookieName;
  String? refreshCookieName;
  Map<String, dynamic> profile = const {};
  bool ready = false;

  bool get loggedIn => accessToken != null;
  String get displayName {
    final name = '${profile['first_name'] ?? ''} ${profile['last_name'] ?? ''}'.trim();
    return name.isNotEmpty ? name : ((profile['email'] as String?)?.isNotEmpty == true
        ? profile['email'] as String
        : (profile['phone_number'] as String? ?? ''));
  }

  String get companyName => (profile['company_name'] as String?) ?? kAppName;
  bool flag(String key) => profile[key] == true;
  bool get isOwnerLike {
    final role = '${profile['role'] ?? ''}';
    return role == 'owner' || role == 'admin' || profile['is_superuser'] == true;
  }

  Future<void> restore() async {
    try {
      final raw = await _storage.read(key: 'session');
      if (raw != null) {
        final data = jsonDecode(raw) as Map<String, dynamic>;
        accessToken = data['access'] as String?;
        refreshToken = data['refresh'] as String?;
        accessCookieName = data['access_name'] as String?;
        refreshCookieName = data['refresh_name'] as String?;
        profile = Map<String, dynamic>.from((data['profile'] as Map?) ?? const {});
      }
    } catch (_) {
      await _storage.delete(key: 'session');
    }
    ready = true;
    notifyListeners();
    if (refreshToken != null) {
      // Профиль мог поменяться (права, имя) — обновляем тихо.
      await refresh();
      await reloadProfile();
    }
  }

  Future<void> _persist() => _storage.write(
        key: 'session',
        value: jsonEncode({
          'access': accessToken,
          'refresh': refreshToken,
          'access_name': accessCookieName,
          'refresh_name': refreshCookieName,
          'profile': profile,
        }),
      );

  /// Куки из ответа: `name=value; Path=/; HttpOnly, name2=value2; ...`.
  void _takeCookies(http.Response response) {
    final header = response.headers['set-cookie'];
    if (header == null) return;
    final matches = RegExp(r'(?:^|,\s*)([A-Za-z0-9_\-]+)=([^;,]*)').allMatches(header);
    for (final m in matches) {
      final name = m.group(1)!;
      final value = m.group(2)!;
      if (value.isEmpty) continue;
      if (name.endsWith('access_token')) {
        accessCookieName = name;
        accessToken = value;
      } else if (name.endsWith('refresh_token')) {
        refreshCookieName = name;
        refreshToken = value;
      }
    }
  }

  Future<void> login(String email, String password) async {
    final http.Response response;
    try {
      response = await http
          .post(
            Uri.parse('$kBaseUrl/api/building/local/login/'),
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({'email': email.trim(), 'password': password}),
          )
          .timeout(const Duration(seconds: 30));
    } catch (_) {
      throw ApiException('Нет связи с сервером. Проверьте интернет.');
    }
    final text = utf8.decode(response.bodyBytes);
    dynamic data;
    try {
      data = jsonDecode(text);
    } catch (_) {}
    if (response.statusCode != 200) {
      throw ApiException(Api.errorText(data, response.statusCode), status: response.statusCode);
    }
    accessToken = null;
    refreshToken = null;
    _takeCookies(response);
    if (accessToken == null) {
      throw ApiException('Сервер не выдал доступ. Обратитесь к администратору.');
    }
    profile = asMap(data);
    await _loadTenderAccess();
    await _persist();
    notifyListeners();
  }

  /// Права продукта (тендеры, спецтехника) живут отдельно от профиля: подмешиваем их флагами,
  /// как это делает веб-версия. Сбой запроса не срывает вход — просто флагов не будет.
  Future<void> _loadTenderAccess() async {
    if (accessToken == null) return;
    try {
      final response = await http.get(
        Uri.parse('$kBaseUrl/api/tender/me/'),
        headers: {'Accept': 'application/json', 'Authorization': 'Bearer $accessToken'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return;
      final flags = asMap(jsonDecode(utf8.decode(response.bodyBytes)))
        ..removeWhere((key, value) => !key.startsWith('can_') || value is! bool);
      profile = {...profile, ...flags};
    } catch (_) {}
  }

  bool _refreshing = false;

  Future<bool> refresh() async {
    if (refreshToken == null) return false;
    if (_refreshing) {
      while (_refreshing) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      return accessToken != null;
    }
    _refreshing = true;
    try {
      final response = await http
          .post(
            Uri.parse('$kBaseUrl/api/building/local/token/refresh/'),
            headers: {'Content-Type': 'application/json', 'Accept': 'application/json'},
            body: jsonEncode({'refresh': refreshToken}),
          )
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        _takeCookies(response);
        await _persist();
        return true;
      }
      if (response.statusCode == 401) {
        await expire();
      }
      return false;
    } catch (_) {
      // Нет сети — не выкидываем человека, попробуем позже.
      return accessToken != null;
    } finally {
      _refreshing = false;
    }
  }

  Future<void> reloadProfile() async {
    if (accessToken == null) return;
    try {
      final response = await http.get(
        Uri.parse('$kBaseUrl/api/building/local/profile/'),
        headers: {'Accept': 'application/json', 'Authorization': 'Bearer $accessToken'},
      ).timeout(const Duration(seconds: 20));
      if (response.statusCode == 200) {
        profile = asMap(jsonDecode(utf8.decode(response.bodyBytes)));
        await _loadTenderAccess();
        await _persist();
        notifyListeners();
      }
    } catch (_) {}
  }

  Future<void> logout() async {
    final token = accessToken;
    if (token != null) {
      try {
        await http.post(
          Uri.parse('$kBaseUrl/api/building/local/logout/'),
          headers: {'Authorization': 'Bearer $token'},
        ).timeout(const Duration(seconds: 10));
      } catch (_) {}
    }
    await expire();
  }

  Future<void> expire() async {
    accessToken = null;
    refreshToken = null;
    profile = const {};
    await _storage.delete(key: 'session');
    notifyListeners();
  }
}
