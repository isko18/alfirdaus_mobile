import 'package:flutter/widgets.dart';

import 'api.dart';
import 'session.dart';

/// Общие службы приложения: сессия и клиент API. Достаются через `AppScope.of(context)`.
class AppScope extends InheritedWidget {
  const AppScope({super.key, required this.session, required this.api, required super.child});

  final Session session;
  final Api api;

  static AppScope of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<AppScope>();
    assert(scope != null, 'AppScope не найден');
    return scope!;
  }

  static Api apiOf(BuildContext context) => of(context).api;

  @override
  bool updateShouldNotify(AppScope oldWidget) => false;
}
