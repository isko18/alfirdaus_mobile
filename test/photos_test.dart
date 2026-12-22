import 'dart:convert';
import 'dart:io';

import 'package:alfirdaus/core/api.dart';
import 'package:alfirdaus/core/app_scope.dart';
import 'package:alfirdaus/core/photo_strip.dart';
import 'package:alfirdaus/core/session.dart';
import 'package:alfirdaus/core/theme.dart';
import 'package:alfirdaus/features/fleet/fleet_job_screen.dart';
import 'package:alfirdaus/features/fleet/fleet_logic.dart';
import 'package:alfirdaus/features/fleet/fleet_report_screen.dart';
import 'package:alfirdaus/features/money/my_money_logic.dart';
import 'package:alfirdaus/features/works/work_volumes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Несколько фото к отчёту водителя и расходу: лента миниатюр, что уходит на сервер,
/// разбор списка фото (и одного фото со старого сервера), черновик отчёта.

List<File> _files(int count, {String prefix = 'p'}) => [for (var i = 0; i < count; i++) File('/tmp/$prefix$i.jpg')];

/// Настоящие файлы — их читает отправка multipart.
List<File> _realFiles(int count) {
  final dir = Directory.systemTemp.createTempSync('alfirdaus_photos');
  // Миниатюра может ещё держать файл открытым (Windows) — тогда его уберёт система.
  addTearDown(() {
    try {
      dir.deleteSync(recursive: true);
    } on FileSystemException catch (_) {}
  });
  return [
    for (var i = 0; i < count; i++) File('${dir.path}/shot$i.jpg')..writeAsBytesSync([0xFF, 0xD8, 0xFF, i]),
  ];
}

/// Экран с лентой: держит список так же, как формы.
class _Host extends StatefulWidget {
  const _Host({super.key, required this.pick, this.max = kMaxPhotos, this.already = 0});
  final PhotoPicker pick;
  final int max;
  final int already;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  List<File> photos = const [];

  @override
  Widget build(BuildContext context) => Scaffold(
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            PhotoStrip(
              photos: photos,
              max: widget.max,
              already: widget.already,
              pick: widget.pick,
              onChanged: (value) => setState(() => photos = value),
            ),
          ],
        ),
      );
}

const _job = {
  'id': '9', 'status': 'active', 'equipment_name': 'Экскаватор Hyundai R220', 'task': 'Котлован', 'date': '2025-06-02',
  'started_at': '2025-06-02T08:00:00+06:00', 'hours': '8.5', 'work_done': 'Разработал котлован',
  'fuel_stock_liters': '30.00', 'fuel_bought_liters': '0', 'fuel_price': '0',
};

/// Сданная работа глазами водителя: три фото, отчёт ждёт приёмки.
const _sentJob = {
  'id': '9', 'equipment': '1', 'equipment_name': 'Экскаватор Hyundai R220', 'reg_number': '01KG123ABC', 'ownership': 'own',
  'driver': '7', 'driver_name': 'Азамат Токтогулов', 'object': '5', 'object_name': 'ЖК «Аль Фирдаус», блок А',
  'task': 'Котлован под блок А', 'work_done': 'Разработал котлован под фундамент, 120 м³',
  'status': 'review', 'status_label': 'На приёмке', 'tone': 'warning', 'date': '2025-06-02',
  'started_at': '2025-06-02T08:00:00', 'finished_at': '2025-06-02T17:30:00', 'hours': '8.5',
  'fuel_stock_liters': '30.00', 'fuel_bought_liters': '40.00', 'fuel_liters': '70.00', 'fuel_price': '71.00', 'fuel_cost': '4970.00',
  'has_photo': true, 'note': '', 'mine': true,
  'photos': [
    {'id': 'main', 'name': 'meter.jpg', 'url': '/api/tender/fleet/jobs/9/photo/'},
    {'id': 'a1', 'name': 'check.jpg', 'url': '/api/tender/fleet/jobs/9/photos/a1/'},
    {'id': 'a2', 'name': 'work.jpg', 'url': '/api/tender/fleet/jobs/9/photos/a2/'},
  ],
  'can_report': false, 'can_cancel': false, 'can_decide': false, 'can_edit': false, 'can_delete': false,
};

class _Server {
  /// «МЕТОД путь» → тело запроса текстом (multipart — как пришёл).
  final calls = <String, String>{};

  /// Сколько раз сеть «оборвётся» до ответа.
  int drops = 0;
  Map<String, dynamic> job = _sentJob;

  Future<http.Response> handle(http.Request request) async {
    if (request.method != 'GET' && drops > 0) {
      drops--;
      throw http.ClientException('Connection reset');
    }
    if (request.method != 'GET') calls['${request.method} ${request.url.path}'] = latin1.decode(request.bodyBytes);
    final Object data = request.method == 'GET' ? job : {};
    return http.Response.bytes(utf8.encode(jsonEncode(data)), 200, headers: {'content-type': 'application/json'});
  }
}

int _parts(String body, String name) => 'name="$name"'.allMatches(body).length;

Future<void> _show(WidgetTester tester, Widget screen, {_Server? server, double height = 640}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(360, height);
  addTearDown(tester.view.reset);
  final session = Session();
  final api = http.runWithClient(() => Api(session), () => MockClient((server ?? _Server()).handle));
  await tester.pumpWidget(AppScope(
    session: session,
    api: api,
    child: MaterialApp(theme: buildTheme(), home: screen),
  ));
  await tester.pumpAndSettle();
}

/// Нажатие, за которым идёт настоящее чтение файлов и «сеть».
Future<void> _tapAndWait(WidgetTester tester, Finder finder) async {
  await tester.runAsync(() async {
    await tester.tap(finder);
    await Future<void>.delayed(const Duration(milliseconds: 400));
  });
  await tester.pumpAndSettle();
}

Finder _button(String text) =>
    find.ancestor(of: find.text(text), matching: find.byWidgetPredicate((widget) => widget is FilledButton));

void main() {
  setUpAll(() async {
    await initializeDateFormatting('ru');
    // Настоящий Roboto из поставки Flutter: тестовый шрифт шире и даёт ложные переполнения.
    final fonts = Directory('${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts');
    if (!fonts.existsSync()) return;
    final loader = FontLoader('Roboto');
    for (final name in ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']) {
      final file = File('${fonts.path}/$name');
      if (file.existsSync()) loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
    await loader.load();
  });

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('Список фото', () {
    test('новые добавляются к прежним, повторы и лишние отбрасываются', () {
      final first = appendPhotos(const [], _files(2), room: 10);
      expect(first.photos.length, 2);
      expect(first.cut, 0);

      final second = appendPhotos(first.photos, [..._files(1), ..._files(2, prefix: 'q')], room: 8);
      expect(second.photos.map((f) => f.path), ['/tmp/p0.jpg', '/tmp/p1.jpg', '/tmp/q0.jpg', '/tmp/q1.jpg']);
      expect(second.cut, 0);

      final full = appendPhotos(second.photos, _files(5, prefix: 'r'), room: 2);
      expect(full.photos.length, 6);
      expect(full.cut, 3);
      expect(appendPhotos(full.photos, _files(1, prefix: 's'), room: 0).cut, 1);
    });

    test('фото работы: список с сервера, одно фото старого сервера, без фото', () {
      final photos = jobPhotos(_sentJob);
      expect(photos.map((p) => p['id']), ['main', 'a1', 'a2']);
      expect(photos.first['url'], allOf(startsWith('http'), endsWith('/api/tender/fleet/jobs/9/photo/')));
      expect(photos.last['url'], endsWith('/api/tender/fleet/jobs/9/photos/a2/'));
      expect(jobPhotoRoom(_sentJob), 7);

      // Адреса нет — собираем его по номеру фото.
      final bare = jobPhotos({'id': '9', 'photos': [{'id': 'b7'}, {'id': 'main'}, {}]});
      expect(bare.map((p) => p['url']), [endsWith('/jobs/9/photos/b7/'), endsWith('/jobs/9/photo/')]);

      final legacy = jobPhotos({'id': '4', 'has_photo': true});
      expect(legacy.single['id'], 'main');
      expect(legacy.single['url'], endsWith('/api/tender/fleet/jobs/4/photo/'));
      expect(jobPhotos({'id': '4', 'has_photo': false}), isEmpty);
      expect(jobPhotos({'id': '4', 'has_photo': true, 'photos': []}), isEmpty);
    });

    test('фото досылает водитель, пока работу не приняли', () {
      expect(canChangeJobPhotos({'mine': true, 'status': 'review'}), isTrue);
      expect(canChangeJobPhotos({'mine': true, 'status': 'returned'}), isTrue);
      expect(canChangeJobPhotos({'mine': true, 'status': 'accepted'}), isFalse);
      expect(canChangeJobPhotos({'mine': true, 'status': 'active'}), isFalse);
      expect(canChangeJobPhotos({'mine': false, 'status': 'review'}), isFalse);
      // Сервер сказал сам — верим ему.
      expect(canChangeJobPhotos({'mine': true, 'status': 'review', 'can_add_photos': false}), isFalse);
    });

    test('фото чека: список, одно фото старого сервера, без фото', () {
      final many = expensePhotos({
        'photo': '/media/receipts/1.jpg',
        'photos': [
          {'id': '1', 'name': '1.jpg', 'url': 'https://example.org/media/receipts/1.jpg'},
          {'id': '2', 'name': '2.jpg', 'url': '/media/receipts/2.jpg'},
          {'id': '3', 'name': 'пусто', 'url': ''},
        ],
      });
      expect(many.length, 2);
      expect(many.first, 'https://example.org/media/receipts/1.jpg');
      expect(many.last, allOf(startsWith('http'), endsWith('/media/receipts/2.jpg')));

      expect(expensePhotos({'photo': '/media/receipts/1.jpg'}).single, endsWith('/media/receipts/1.jpg'));
      expect(expensePhotos({'photo': '/media/receipts/1.jpg', 'photos': []}).single, endsWith('/media/receipts/1.jpg'));
      expect(expensePhotos({'photo': null}), isEmpty);
      expect(expensePhotos({}), isEmpty);
    });
  });

  test('отправка файлов: все фото уходят под именем photos, ждём дольше обычного', () async {
    String body = '';
    final api = http.runWithClient(
      () => Api(Session()),
      () => MockClient((request) async {
        body = latin1.decode(request.bodyBytes);
        return http.Response('{}', 200);
      }),
    );
    final dir = Directory.systemTemp.createTempSync('alfirdaus_upload');
    addTearDown(() => dir.deleteSync(recursive: true));
    final files = [for (var i = 0; i < 3; i++) File('${dir.path}/f$i.jpg')..writeAsBytesSync([1, 2, 3])];
    await api.multipart('/api/tender/fleet/jobs/9/report/', fields: {'hours': '8'}, files: {'photos': files});
    expect(_parts(body, 'photos'), 3);
    expect(_parts(body, 'photo'), 0);
    expect(_parts(body, 'hours'), 1);
    expect(Api.uploadTimeout, greaterThanOrEqualTo(const Duration(seconds: 120)));
  });

  testWidgets('лента: фото добавляются, убираются, сверх лимита не берём', (tester) async {
    var batch = _files(2);
    await _show(tester, _Host(pick: (_) async => batch, max: 4));
    expect(find.text('Добавить фото'), findsOneWidget);
    expect(find.textContaining('из 4'), findsNothing);

    await tester.tap(find.text('Добавить фото'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(2));
    expect(find.text('Фото: 2 из 4'), findsOneWidget);

    // Вторая пачка добавляется к первой, а не заменяет её.
    batch = _files(1, prefix: 'q');
    await tester.tap(find.text('Ещё фото'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(3));
    expect(find.text('Фото: 3 из 4'), findsOneWidget);

    await tester.tap(find.byTooltip('Убрать фото').first);
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(2));
    final state = tester.state<_HostState>(find.byType(_Host));
    expect(state.photos.map((f) => f.path), ['/tmp/p1.jpg', '/tmp/q0.jpg']);

    // Из галереи принесли пять — помещаются два, об остальных говорим.
    batch = _files(5, prefix: 'r');
    await tester.tap(find.text('Ещё фото'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(4));
    expect(find.text('Не больше 4 фото — лишние не добавлены.'), findsOneWidget);
    expect(find.text('Фото: 4 из 4 — больше нельзя'), findsOneWidget);
    expect(find.text('Ещё фото'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('лента: десять фото на узком экране переносятся, уже сданные занимают место', (tester) async {
    await _show(tester, _Host(pick: (_) async => _files(12)), height: 800);
    await tester.tap(find.text('Добавить фото'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(10));
    expect(find.text('Фото: 10 из 10 — больше нельзя'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _show(tester, _Host(key: UniqueKey(), pick: (_) async => _files(9), already: 4), height: 800);
    expect(find.text('Уже приложено: 4 из 10'), findsOneWidget);
    await tester.tap(find.text('Добавить фото'));
    await tester.pumpAndSettle();
    expect(find.byType(Image), findsNWidgets(6));
    expect(find.text('Фото: 10 из 10 — больше нельзя'), findsOneWidget);
  });

  testWidgets('отчёт водителя: несколько фото уходят под именем photos', (tester) async {
    final server = _Server();
    final shots = _realFiles(3);
    var batch = shots.take(2).toList();
    await _show(tester, FleetReportScreen(objects: const [], job: _job, pick: (_) async => batch), server: server, height: 1500);

    expect(find.text('Фото счётчика, чека, работы'), findsOneWidget);
    await tester.tap(find.text('Добавить фото'));
    await tester.pumpAndSettle();
    batch = [shots.last];
    await tester.tap(find.text('Ещё фото'));
    await tester.pumpAndSettle();
    expect(find.text('Фото: 3 из 10'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _tapAndWait(tester, _button('Сдать отчёт'));
    final body = server.calls['POST /api/tender/fleet/jobs/9/report/']!;
    expect(_parts(body, 'photos'), 3);
    expect(_parts(body, 'photo'), 0);
    expect(_parts(body, 'work_done'), 1);
    expect(find.text('Отчёт о работе'), findsNothing);
    // Сданный отчёт в черновиках не остаётся.
    expect(await const FlutterSecureStorage().read(key: 'draft:fleet-report-9'), isNull);
  });

  testWidgets('отчёт водителя: связь оборвалась — форма и фото на месте, повтор уходит', (tester) async {
    final server = _Server()..drops = 1;
    final shots = _realFiles(2);
    await _show(tester, FleetReportScreen(objects: const [], job: _job, pick: (_) async => shots), server: server, height: 1500);
    await tester.tap(find.text('Добавить фото'));
    await tester.pumpAndSettle();

    await _tapAndWait(tester, _button('Сдать отчёт'));
    expect(server.calls, isEmpty);
    expect(find.textContaining('Отчёт не ушёл'), findsOneWidget);
    expect(find.text('Фото: 2 из 10'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Разработал котлован'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await _tapAndWait(tester, _button('Отправить ещё раз'));
    expect(_parts(server.calls['POST /api/tender/fleet/jobs/9/report/']!, 'photos'), 2);
    expect(find.text('Отчёт о работе'), findsNothing);
  });

  testWidgets('отчёт водителя: недописанное возвращается после перезапуска', (tester) async {
    final kept = _realFiles(1).single;
    FlutterSecureStorage.setMockInitialValues({
      'draft:fleet-report-9': jsonEncode({
        'status': 'active', 'work': 'Планировка площадки', 'hours': '6,5', 'stock': '12', 'bought': '', 'price': '',
        'note': 'Чек приложил', 'day': '2025-06-03', 'from': '09:15', 'to': '16:00', 'object': '',
        'photos': [kept.path, '/tmp/пропал.jpg'], 'picking': false,
      }),
    });
    await _show(tester, const FleetReportScreen(objects: [], job: _job), height: 1500);
    expect(find.widgetWithText(TextField, 'Планировка площадки'), findsOneWidget);
    expect(find.widgetWithText(TextField, '6,5'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Чек приложил'), findsOneWidget);
    expect(find.text('03.06.2025'), findsOneWidget);
    expect(find.text('09:15'), findsOneWidget);
    // Фото, файл которого исчез, не показываем.
    expect(find.text('Фото: 1 из 10'), findsOneWidget);
    expect(find.text('Вернули то, что вы уже заполнили'), findsOneWidget);

    // Новая правка попадает в черновик сама.
    await tester.enterText(find.widgetWithText(TextField, 'Чек приложил'), 'Чек и счётчик');
    await tester.pump(const Duration(milliseconds: 600));
    final saved = jsonDecode((await const FlutterSecureStorage().read(key: 'draft:fleet-report-9'))!) as Map;
    expect(saved['note'], 'Чек и счётчик');
    expect(saved['photos'], [kept.path]);
  });

  testWidgets('отчёт водителя: черновик от другого состояния работы не подставляется', (tester) async {
    FlutterSecureStorage.setMockInitialValues({
      'draft:fleet-report-9': jsonEncode({'status': 'returned', 'work': 'Старый текст', 'hours': '1'}),
    });
    await _show(tester, const FleetReportScreen(objects: [], job: _job), height: 1500);
    expect(find.widgetWithText(TextField, 'Старый текст'), findsNothing);
    expect(find.widgetWithText(TextField, 'Разработал котлован'), findsOneWidget);
  });

  testWidgets('карточка работы: все фото лентой, водитель досылает и убирает фото', (tester) async {
    final server = _Server();
    final shots = _realFiles(2);
    await _show(tester, FleetJobScreen(job: _sentJob, objects: const [], pick: (_) async => shots), server: server, height: 900);
    expect(find.text('Фото · 3'), findsOneWidget);
    expect(find.byType(NetPhoto), findsNWidgets(3));
    expect(tester.takeException(), isNull);

    server.job = {
      ..._sentJob,
      'photos': [
        ...(_sentJob['photos'] as List),
        {'id': 'a3', 'name': 'n1.jpg', 'url': '/api/tender/fleet/jobs/9/photos/a3/'},
        {'id': 'a4', 'name': 'n2.jpg', 'url': '/api/tender/fleet/jobs/9/photos/a4/'},
      ],
    };
    await _tapAndWait(tester, find.text('Добавить фото'));
    expect(_parts(server.calls['POST /api/tender/fleet/jobs/9/photos/']!, 'photos'), 2);
    expect(find.text('Фото · 5'), findsOneWidget);

    await tester.tap(find.byTooltip('Убрать фото').at(1));
    await tester.pumpAndSettle();
    await _tapAndWait(tester, _button('Убрать'));
    expect(server.calls.containsKey('DELETE /api/tender/fleet/jobs/9/photos/a1/'), isTrue);
  });

  testWidgets('карточка работы: приёмщик видит фото, но не меняет их; старый сервер — одно фото', (tester) async {
    await _show(tester, FleetJobScreen(job: {..._sentJob, 'mine': false, 'can_decide': true}, objects: const []), height: 900);
    expect(find.byType(NetPhoto), findsNWidgets(3));
    expect(find.text('Добавить фото'), findsNothing);
    expect(find.byTooltip('Убрать фото'), findsNothing);

    final legacy = {..._sentJob, 'mine': false}..remove('photos');
    await _show(tester, FleetJobScreen(key: UniqueKey(), job: legacy, objects: const []), height: 900);
    expect(find.text('Фото'), findsOneWidget);
    expect(find.byType(NetPhoto), findsOneWidget);
  });
}
