/// Адрес сервера. По умолчанию — боевой alfirdaus.buildos.kg; для стенда:
/// `flutter run --dart-define=BASE_URL=http://10.0.2.2:4410`.
const String kBaseUrl = String.fromEnvironment(
  'BASE_URL',
  defaultValue: 'https://alfirdaus.buildos.kg',
);

/// Адрес веб-версии для разделов, открываемых внутри приложения. На стенде веба нет —
/// можно указать отдельно: `--dart-define=WEB_URL=http://10.0.2.2:4411`.
const String kWebUrl = String.fromEnvironment('WEB_URL', defaultValue: kBaseUrl);

const String kAppName = 'Аль Фирдаус';
