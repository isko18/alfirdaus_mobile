import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'core/api.dart';
import 'core/app_scope.dart';
import 'core/config.dart';
import 'core/session.dart';
import 'core/theme.dart';
import 'features/auth/login_screen.dart';
import 'features/shell/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('ru');
  final session = Session();
  final api = Api(session);
  runApp(AlfirdausApp(session: session, api: api));
  await session.restore();
}

class AlfirdausApp extends StatelessWidget {
  const AlfirdausApp({super.key, required this.session, required this.api});

  final Session session;
  final Api api;

  @override
  Widget build(BuildContext context) {
    return AppScope(
      session: session,
      api: api,
      child: MaterialApp(
        title: kAppName,
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        locale: const Locale('ru'),
        supportedLocales: const [Locale('ru')],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: ListenableBuilder(
          listenable: session,
          builder: (context, _) {
            if (!session.ready) {
              return const Scaffold(body: Center(child: CircularProgressIndicator(color: Brand.action)));
            }
            // Ключ по аккаунту: после выхода и входа другим человеком вкладки собираются заново.
            return session.loggedIn ? Shell(key: ValueKey(session.profile['id'])) : const LoginScreen();
          },
        ),
      ),
    );
  }
}
