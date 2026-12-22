import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Черновики форм: то, что человек успел ввести, переживает перезапуск приложения
/// (Android закрывает его, пока открыта камера). Лежат там же, где сессия, —
/// в защищённом хранилище. Сбой хранилища форму не роняет: черновика просто не будет.
class Drafts {
  static const _storage = FlutterSecureStorage();
  static String _key(String name) => 'draft:$name';

  static Future<Map<String, dynamic>?> read(String name) async {
    try {
      final raw = await _storage.read(key: _key(name));
      if (raw == null || raw.isEmpty) return null;
      final data = jsonDecode(raw);
      return data is Map ? Map<String, dynamic>.from(data) : null;
    } catch (_) {
      return null;
    }
  }

  static Future<void> write(String name, Map<String, dynamic> data) async {
    try {
      await _storage.write(key: _key(name), value: jsonEncode(data));
    } catch (_) {}
  }

  static Future<void> remove(String name) async {
    try {
      await _storage.delete(key: _key(name));
    } catch (_) {}
  }
}
