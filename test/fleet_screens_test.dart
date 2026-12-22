import 'dart:convert';
import 'dart:io';

import 'package:alfirdaus/core/api.dart';
import 'package:alfirdaus/core/app_scope.dart';
import 'package:alfirdaus/core/session.dart';
import 'package:alfirdaus/core/theme.dart';
import 'package:alfirdaus/features/fleet/fleet_job_screen.dart';
import 'package:alfirdaus/features/fleet/fleet_report_screen.dart';
import 'package:alfirdaus/features/fleet/fleet_screen.dart';
import 'package:alfirdaus/features/fleet/fleet_staff_screen.dart';
import 'package:alfirdaus/features/stock/pickers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Экраны спецтехники на телефоне 360 dp с настоящим шрифтом: ничего не вылезает за край,
/// формы шлют на сервер то, что ввели. Сервер подменён ответами из памяти.

const _manager = {
  'can_drive': true, 'can_accept': true, 'can_manage': true, 'can_see_all': true, 'can_open': true, 'is_owner': true,
  'can_supply': true, 'can_fuel': true, 'can_mark': true, 'can_pay': true, 'can_see_pay': true,
};
const _driver = {'can_drive': true, 'can_open': true};
const _supplier = {'can_supply': true, 'can_fuel': true, 'can_open': true};

const _staffRow = {
  'id': '7', 'name': 'Азамат Токтогулов', 'role': 'Водитель', 'days': 12, 'hours': '86.50', 'jobs': 14,
  'marks': [
    {'date': '2026-12-01', 'source': 'fleet', 'hours': '8.50', 'jobs': 2, 'note': '', 'units': 'Экскаватор Hyundai R220, Самосвал HOWO'},
    {'date': '2026-12-02', 'source': 'manual', 'hours': '0', 'jobs': 0, 'note': 'Дежурил на базе', 'units': ''},
  ],
  'salary': '30000.00', 'shift_rate': '1500.00', 'salary_part': '13548.39', 'shift_part': '18000.00', 'earned': '31548.39', 'has_pay': true,
};

Map<String, dynamic> _staff(Map<String, dynamic> access, {bool all = false}) => {
      'date_from': '2026-12-01', 'date_to': '2026-12-14', 'today': '2026-12-14',
      'can_mark': access['can_mark'] == true, 'can_pay': access['can_pay'] == true, 'can_see_pay': access['can_see_pay'] == true,
      'rows': [
        _staffRow,
        if (all) {'id': '8', 'name': 'Гульнара Сыдыкова', 'role': '', 'days': 0, 'hours': '0', 'jobs': 0, 'marks': [], 'salary': '0', 'shift_rate': '0', 'salary_part': '0', 'shift_part': '0', 'earned': '0', 'has_pay': false},
      ],
      'total': {'days': 12, 'hours': '86.50', 'earned': '31548.39'},
    };

Map<String, dynamic> _home(Map<String, dynamic> access) => {
      'access': access,
      'park': [
        {'id': '1', 'name': 'Экскаватор Hyundai R220', 'category': 'Экскаватор', 'reg_number': '01KG123ABC', 'ownership': 'own', 'free': true,
          'state': {'code': 'free', 'label': 'Свободна', 'tone': 'success'}, 'object': null, 'object_name': ''},
      ],
      'mine': [],
      'review': [],
      'objects': [{'id': '5', 'name': 'ЖК «Аль Фирдаус», блок А'}],
      'drivers': access['can_see_all'] == true
          ? [{'id': '7', 'name': 'Азамат Токтогулов', 'driver': true}, {'id': '8', 'name': 'Гульнара Сыдыкова', 'driver': false}]
          : [],
    };

Map<String, dynamic> _fuel(Map<String, dynamic> access, {bool withAdvances = true}) => {
      'stock': {'income_liters': '1200.00', 'used_liters': '1350.00', 'balance_liters': '-150.00', 'purchases_amount': '85200.00', 'price': '71.00', 'negative': true},
      'advances': !withAdvances
          ? []
          : [
              {'id': '3', 'date': '2026-12-07', 'recipient': '8', 'recipient_name': 'Гульнара Сыдыкова', 'amount': '1250000.00', 'liters_plan': '17000.00', 'note': 'На декабрь, заправка «Газпром»',
                'closed': false, 'spent': '1085200.00', 'left': '164800.00', 'liters_bought': '15200.00', 'purchases': 3, 'author': 'Ислам Директоров', 'mine': true, 'can_edit': access['can_manage'] == true},
              {'id': '4', 'date': '2026-11-20', 'recipient': '7', 'recipient_name': 'Азамат Токтогулов', 'amount': '20000.00', 'liters_plan': '0.00', 'note': '',
                'closed': true, 'spent': '0.00', 'left': '20000.00', 'liters_bought': '0.00', 'purchases': 0, 'author': 'Ислам Директоров', 'mine': false, 'can_edit': access['can_manage'] == true},
            ],
      'results': [
        {'id': '11', 'date': '2026-12-08', 'kind': 'purchase', 'kind_label': 'Покупка', 'liters': '1200.00', 'price': '71.00', 'amount': '85200.00', 'note': 'АЗС «Газпром», чек 4411', 'author': 'Гульнара Сыдыкова', 'source': 'operation', 'advance': '3', 'can_edit': true},
        {'id': 'job-9', 'date': '2026-12-08', 'kind': 'usage', 'kind_label': 'Выдано водителю', 'liters': '-130.00', 'price': '71.00', 'amount': '9230.00', 'note': 'Азамат Токтогулов · Экскаватор Hyundai R220', 'author': 'Азамат Токтогулов', 'source': 'job'},
        {'id': '12', 'date': '2026-12-05', 'kind': 'correction', 'kind_label': 'Корректировка', 'liters': '-20.00', 'price': '0', 'amount': '0', 'note': 'Недостача при замере', 'author': 'Ислам Директоров', 'source': 'operation', 'advance': null, 'can_edit': access['can_manage'] == true},
      ],
    };

Map<String, dynamic> _summary(Map<String, dynamic> access) => {
      'total': {'hours': '86.5', 'jobs': 14, 'pending': 2, 'fuel_liters': '950', 'fuel_stock_liters': '600', 'fuel_bought_liters': '350', 'fuel_cost': '67450', 'liters_per_hour': '10.98'},
      'stock': _fuel(access)['stock'],
      'park': {'total': 6, 'own': 4, 'rent': 2, 'busy': 1},
      'drivers': [{'name': 'Азамат Токтогулов', 'jobs': 14, 'days': 12, 'hours': '86.5', 'fuel_liters': '950', 'fuel_cost': '67450'}],
      'equipment': [],
      'objects': [],
      'staff': _staff(access, all: true),
    };

/// Сданная работа на приёмке — такой её видит руководитель.
const _reviewJob = {
  'id': '9', 'equipment': '1', 'equipment_name': 'Экскаватор Hyundai R220', 'reg_number': '01KG123ABC', 'ownership': 'own',
  'driver': '7', 'driver_name': 'Азамат Токтогулов', 'object': '5', 'object_name': 'ЖК «Аль Фирдаус», блок А',
  'task': 'Котлован под блок А', 'work_done': 'Разработал котлован под фундамент, 120 м³',
  'status': 'review', 'status_label': 'На приёмке', 'tone': 'warning', 'date': '2025-06-02',
  'started_at': '2025-06-02T08:00:00', 'finished_at': '2025-06-02T17:30:00', 'hours': '8.5',
  'fuel_stock_liters': '30.00', 'fuel_bought_liters': '40.00', 'fuel_liters': '70.00', 'fuel_price': '71.00', 'fuel_cost': '4970.00',
  'has_photo': false, 'note': 'Грунт вывезен', 'mine': false,
  'can_report': false, 'can_cancel': false, 'can_decide': true, 'can_edit': true, 'can_delete': true,
};

class _Server {
  _Server(this.access, {this.withAdvances = true, this.jobs = const []});
  final Map<String, dynamic> access;
  final bool withAdvances;
  final List<Map<String, dynamic>> jobs;
  final calls = <String, dynamic>{};
  int homeLoads = 0;

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path;
    final job = RegExp(r'^/api/tender/fleet/jobs/([^/]+)/$').firstMatch(path)?.group(1);
    Object? data;
    if (request.method != 'GET') {
      calls['${request.method} $path'] = request.body.isEmpty ? null : jsonDecode(request.body);
      // Правка работы возвращает работу целиком, как настоящий сервер.
      data = request.method == 'PUT' && job != null
          ? {...jobs.firstWhere((j) => j['id'] == job, orElse: () => const {}), ...jsonDecode(request.body) as Map<String, dynamic>}
          : {};
    } else if (job != null) {
      data = jobs.where((j) => j['id'] == job).firstOrNull;
    } else if (path == '/api/tender/fleet/') {
      homeLoads++;
      data = _home(access);
    } else if (path == '/api/tender/fleet/fuel/') {
      data = _fuel(access, withAdvances: withAdvances);
    } else if (path == '/api/tender/fleet/staff/') {
      data = _staff(access);
    } else if (path == '/api/tender/fleet/summary/') {
      data = _summary(access);
    } else if (path == '/api/tender/fleet/jobs/') {
      data = jobs;
    }
    return http.Response.bytes(utf8.encode(jsonEncode(data)), data == null ? 404 : 200, headers: {'content-type': 'application/json'});
  }
}

Future<void> _show(WidgetTester tester, _Server server, Widget screen, {double height = 640}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(360, height);
  addTearDown(tester.view.reset);
  final session = Session();
  final api = http.runWithClient(() => Api(session), () => MockClient(server.handle));
  await tester.pumpWidget(AppScope(
    session: session,
    api: api,
    child: MaterialApp(theme: buildTheme(), home: screen),
  ));
  await tester.pumpAndSettle();
}

/// Вкладки спецтехники — лента с прокруткой: на узком экране последние уезжают за край.
Future<void> _openTab(WidgetTester tester, String label) async {
  await tester.scrollUntilVisible(find.text(label), 80, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(find.text(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(label));
  await tester.pumpAndSettle();
}

Finder _button(String text) => find.widgetWithText(FilledButton, text);
Finder _field(String label) => find.widgetWithText(TextField, label);
Finder _pick(String label) => find.widgetWithText(PickField, label);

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

  testWidgets('руководитель берёт технику за другого человека и сразу пишет заправку', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetScreen());
    expect(find.text('Топливо'), findsOneWidget);

    await tester.tap(_button('Взять в работу'));
    await tester.pumpAndSettle();
    expect(find.text('Кто работает'), findsOneWidget);
    expect(find.text('Я сам'), findsOneWidget);
    expect(find.text('Заправка'), findsOneWidget);
    // Цена появляется только вместе с заправкой.
    expect(_field('Цена за литр, сом *'), findsNothing);

    await tester.enterText(_field('Какую работу будете делать *'), 'Котлован под блок А');
    await tester.ensureVisible(_field('На заправке, л'));
    await tester.enterText(_field('Из запаса, л'), '30');
    await tester.enterText(_field('На заправке, л'), '40,5');
    await tester.pumpAndSettle();
    expect(_field('Цена за литр, сом *'), findsOneWidget);

    await tester.tap(_button('Взять в работу').last);
    await tester.pumpAndSettle();
    expect(find.text('Укажите цену за литр заправки'), findsOneWidget);
    expect(server.calls, isEmpty);

    await tester.ensureVisible(_field('Цена за литр, сом *'));
    await tester.enterText(_field('Цена за литр, сом *'), '71');
    await tester.ensureVisible(_pick('Кто работает'));
    await tester.tap(_pick('Кто работает'));
    await tester.pumpAndSettle();
    expect(find.text('Нет в списке'), findsOneWidget);
    await tester.tap(find.text('Азамат Токтогулов'));
    await tester.pumpAndSettle();

    await tester.tap(_button('Взять в работу').last);
    await tester.pumpAndSettle();
    final body = server.calls['POST /api/tender/fleet/equipment/1/take/'] as Map;
    expect(body['task'], 'Котлован под блок А');
    expect(body['driver'], '7');
    expect(body['fuel_stock_liters'], '30');
    expect(body['fuel_bought_liters'], '40.5');
    expect(body['fuel_price'], '71');
    expect(RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch('${body['date']}'), true);
    expect(find.text('Техника записана: Азамат Токтогулов.'), findsOneWidget);
  });

  testWidgets('человека нет в списке — имя вписывают вручную', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetScreen());
    await tester.tap(_button('Взять в работу'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('Какую работу будете делать *'), 'Вывоз грунта');
    await tester.tap(_pick('Кто работает'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Нет в списке'));
    await tester.pumpAndSettle();
    await tester.tap(_button('Взять в работу').last);
    await tester.pumpAndSettle();
    expect(find.text('Впишите имя того, кто работает'), findsOneWidget);
    await tester.enterText(_field('Имя и фамилия *'), 'Нурбек');
    await tester.tap(_button('Взять в работу').last);
    await tester.pumpAndSettle();
    final body = server.calls['POST /api/tender/fleet/equipment/1/take/'] as Map;
    expect(body['driver_name'], 'Нурбек');
    expect(body.containsKey('driver'), false);
    expect(body.containsKey('fuel_price'), false);
  });

  testWidgets('водитель: в форме нет выбора человека, над «Моими работами» — итог месяца', (tester) async {
    final server = _Server(_driver);
    await _show(tester, server, const FleetScreen());
    expect(find.text('Топливо'), findsNothing);
    await tester.tap(_button('Взять в работу'));
    await tester.pumpAndSettle();
    expect(find.text('Кто работает'), findsNothing);
    expect(find.text('Дата работы'), findsOneWidget);
    await tester.tapAt(const Offset(180, 10));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Мои работы'));
    await tester.pumpAndSettle();
    expect(find.text('В этом месяце'), findsOneWidget);
    expect(find.textContaining('12 выходов · 86,5 моточаса · начислено'), findsOneWidget);
    await tester.tap(find.text('В этом месяце'));
    await tester.pumpAndSettle();
    expect(find.text('Выходы'), findsOneWidget);
    // Водителю — только смотреть.
    expect(find.text('Отметить выход'), findsNothing);
    expect(find.text('Оплата труда'), findsNothing);
    expect(find.byIcon(Icons.delete_outline), findsNothing);
  });

  testWidgets('топливо у руководителя: остаток, выдачи, журнал и обе формы', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetScreen(), height: 1900);
    await _openTab(tester, 'Топливо');
    expect(find.text('Остаток запаса топлива'), findsOneWidget);
    expect(find.textContaining('Запас в минусе'), findsOneWidget);
    expect(find.textContaining('· 3 покупки'), findsOneWidget);
    expect(find.text('Закрыта'), findsOneWidget);
    // Руководитель правит и удаляет любую выдачу; в журнале — покупку и корректировку, но не выдачу водителю.
    expect(find.text('Удалить'), findsNWidgets(2));
    expect(find.text('Изменить'), findsNWidgets(2));
    expect(find.text('Открыть'), findsOneWidget);
    expect(find.text('Закрыть'), findsOneWidget);
    expect(find.byIcon(Icons.edit_outlined), findsNWidgets(2));
    expect(find.byIcon(Icons.delete_outline), findsNWidgets(2));
    expect(find.text('−130 л'), findsOneWidget);

    await tester.tap(find.text('Выдать деньги'));
    await tester.pumpAndSettle();
    await tester.tap(_button('Выдать деньги'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите, кому выдаёте деньги'), findsOneWidget);
    await tester.tap(_pick('Кому *'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Гульнара Сыдыкова').last);
    await tester.pumpAndSettle();
    await tester.enterText(_field('Сумма, сом *'), '50 000');
    await tester.enterText(_field('На сколько литров'), '700');
    await tester.tap(_button('Выдать деньги'));
    await tester.pumpAndSettle();
    final advance = server.calls['POST /api/tender/fleet/advances/'] as Map;
    expect(advance['recipient'], '8');
    expect(advance['amount'], '50000');
    expect(advance['liters_plan'], '700');
    // Сообщение «Деньги выданы» на несколько секунд закрывает низ экрана — ждём, пока уйдёт.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(_button('Внести покупку'));
    await tester.pumpAndSettle();
    expect(find.text('Покупка топлива'), findsOneWidget);
    // Открытая выдача одна — она уже выбрана.
    expect(find.textContaining('Гульнара Сыдыкова · 07.12.2026 · осталось'), findsOneWidget);
    await tester.enterText(_field('Литры *'), '200');
    await tester.enterText(_field('Цена, сом *'), '71,5');
    await tester.pumpAndSettle();
    expect(find.textContaining('Сумма: '), findsOneWidget);
    await tester.tap(_button('Внести покупку').last);
    await tester.pumpAndSettle();
    final purchase = server.calls['POST /api/tender/fleet/fuel/'] as Map;
    expect(purchase, containsPair('kind', 'purchase'));
    expect(purchase, containsPair('liters', '200'));
    expect(purchase, containsPair('price', '71.5'));
    expect(purchase, containsPair('advance', '3'));
  });

  testWidgets('формы топлива помещаются на маленьком экране с клавиатурой', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetScreen(), height: 568);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.tap(_button('Взять в работу'));
    await tester.pumpAndSettle();
    // Кнопка остаётся на экране над клавиатурой.
    expect(tester.getBottomLeft(_button('Взять в работу').last).dy, lessThanOrEqualTo(568 - 280));
    await tester.enterText(_field('Какую работу будете делать *'), 'Котлован');
    await tester.tap(_button('Взять в работу').last);
    await tester.pumpAndSettle();
    expect(server.calls.keys, ['POST /api/tender/fleet/equipment/1/take/']);
    tester.view.resetViewInsets();
  });

  testWidgets('снабженец видит только топливо и покупает на выданные ему деньги', (tester) async {
    final server = _Server(_supplier);
    await _show(tester, server, const FleetScreen(), height: 1400);
    expect(find.text('Техника'), findsNothing);
    expect(find.text('Остаток запаса топлива'), findsOneWidget);
    expect(find.text('Выдать деньги'), findsNothing);
    expect(find.text('Удалить'), findsNothing);
    expect(find.text('Закрыть'), findsNothing);

    await tester.tap(_button('Внести покупку'));
    await tester.pumpAndSettle();
    expect(find.text('На какие деньги *'), findsOneWidget);
    expect(find.textContaining('Выдано 07.12.2026 · осталось'), findsOneWidget);
    // Больше остатка выдачи (164 800 сом) снабженцу внести нельзя.
    await tester.enterText(_field('Литры *'), '3000');
    await tester.enterText(_field('Цена, сом *'), '71');
    await tester.tap(_button('Внести покупку').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('По этой выдаче осталось'), findsOneWidget);
    expect(server.calls, isEmpty);
    await tester.enterText(_field('Литры *'), '300');
    await tester.tap(_button('Внести покупку').last);
    await tester.pumpAndSettle();
    expect((server.calls['POST /api/tender/fleet/fuel/'] as Map)['advance'], '3');
  });

  testWidgets('снабженцу без выданных денег покупку не открываем', (tester) async {
    final server = _Server(_supplier, withAdvances: false);
    await _show(tester, server, const FleetScreen());
    expect(find.text('Вам пока не выдавали денег на топливо.'), findsOneWidget);
    await tester.tap(_button('Внести покупку'));
    await tester.pumpAndSettle();
    expect(find.text('Покупка топлива'), findsNothing);
    expect(find.textContaining('Вам пока не выдали денег на топливо'), findsOneWidget);
  });

  testWidgets('сводка: кто сколько работал и заработал, выходы человека', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetScreen(), height: 1900);
    await _openTab(tester, 'Сводка');
    expect(find.text('Кто сколько работал и заработал'), findsOneWidget);
    expect(find.text('Водитель · 12 выходов · 86,5 моточаса'), findsOneWidget);
    // Без выходов и без оплаты человека в списке нет, пока не попросили показать всех.
    expect(find.text('Гульнара Сыдыкова'), findsNothing);
    await tester.tap(find.text('Показать всех сотрудников · ещё 1'));
    await tester.pumpAndSettle();
    expect(find.text('Гульнара Сыдыкова'), findsOneWidget);

    await tester.tap(find.text('Водитель · 12 выходов · 86,5 моточаса'));
    await tester.pumpAndSettle();
    expect(find.text('Выходы'), findsOneWidget);
    expect(find.text('1 декабря, вт'), findsOneWidget);
    expect(find.text('По технике · Экскаватор Hyundai R220, Самосвал HOWO'), findsOneWidget);
    expect(find.text('Отмечен вручную · Дежурил на базе'), findsOneWidget);
    expect(find.text('Итого начислено'), findsOneWidget);
    expect(_button('Отметить выход'), findsOneWidget);
    // Снять можно только ручную отметку.
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline));
    await tester.pumpAndSettle();
    await tester.tap(_button('Снять'));
    await tester.pumpAndSettle();
    expect(server.calls['POST /api/tender/fleet/staff/7/days/'], {'date': '2026-12-02', 'on': false});

    await tester.tap(find.text('Оплата труда'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '30000'), findsOneWidget);
    await tester.enterText(_field('За выход, сом'), '2000');
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(server.calls['PUT /api/tender/fleet/staff/7/pay/'], {'salary': '30000', 'shift_rate': '2000'});
  });

  testWidgets('выходы на узком экране: длинные строки не ломают вёрстку', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetStaffScreen(userId: '7', name: 'Азамат Токтогулов', dateFrom: '2026-12-01', dateTo: '2026-12-14'));
    expect(find.text('Азамат Токтогулов'), findsOneWidget);
    expect(find.text('Оклад за период'), findsOneWidget);
  });

  testWidgets('отчёт по работе в процессе: дата и топливо уже подставлены', (tester) async {
    final server = _Server(_driver);
    await _show(
      tester,
      server,
      const FleetReportScreen(objects: [], job: {
        'id': '9', 'status': 'active', 'equipment_name': 'Экскаватор Hyundai R220', 'task': 'Котлован', 'date': '2025-06-02',
        'started_at': '2025-06-02T08:00:00+06:00', 'hours': '0.0', 'fuel_stock_liters': '30.00', 'fuel_bought_liters': '1200.00', 'fuel_price': '71.50',
      }),
      height: 1400,
    );
    expect(find.text('02.06.2025'), findsOneWidget);
    expect(find.widgetWithText(TextField, '30'), findsOneWidget);
    expect(find.widgetWithText(TextField, '1200'), findsOneWidget);
    expect(find.widgetWithText(TextField, '71,5'), findsOneWidget);
  });

  // ---- Правка и удаление записей руководителем ----

  testWidgets('руководитель правит сданную работу из истории и удаляет её', (tester) async {
    final server = _Server(_manager, jobs: [_reviewJob]);
    await _show(tester, server, const FleetScreen(), height: 1900);
    await _openTab(tester, 'История');
    await tester.tap(find.text('Разработал котлован под фундамент, 120 м³'));
    await tester.pumpAndSettle();
    expect(find.text('Работа техники'), findsOneWidget);
    // Главные кнопки приёмки на месте, правка и удаление — в меню «Ещё».
    expect(_button('Принять работу'), findsOneWidget);
    expect(find.text('Изменить'), findsNothing);
    await tester.tap(find.byTooltip('Ещё'));
    await tester.pumpAndSettle();
    expect(find.text('Удалить'), findsOneWidget);
    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();

    expect(find.text('Изменить работу'), findsOneWidget);
    expect(find.text('На приёмке — статус не изменится.'), findsOneWidget);
    // Всё подставлено из работы.
    expect(find.widgetWithText(TextField, 'Котлован под блок А'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Разработал котлован под фундамент, 120 м³'), findsOneWidget);
    expect(find.text('02.06.2025'), findsOneWidget);
    expect(find.text('ЖК «Аль Фирдаус», блок А'), findsOneWidget);
    expect(find.text('Азамат Токтогулов'), findsOneWidget);
    expect(find.text('08:00'), findsOneWidget);
    expect(find.text('17:30'), findsOneWidget);
    expect(find.widgetWithText(TextField, '8,5'), findsOneWidget);
    expect(find.widgetWithText(TextField, '30'), findsOneWidget);
    expect(find.widgetWithText(TextField, '40'), findsOneWidget);
    expect(find.widgetWithText(TextField, '71'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Грунт вывезен'), findsOneWidget);

    await tester.enterText(_field('Выполненная работа *'), '');
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Напишите, какую работу выполнили'), findsOneWidget);
    expect(find.text('Проверьте поля, отмеченные красным.'), findsOneWidget);
    expect(server.calls, isEmpty);

    await tester.enterText(_field('Выполненная работа *'), 'Котлован готов, 140 м³');
    await tester.enterText(_field('Моточасы *'), '9,5');
    await tester.ensureVisible(_pick('Кто работает'));
    await tester.tap(_pick('Кто работает'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Гульнара Сыдыкова'));
    await tester.pumpAndSettle();
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(server.calls['PUT /api/tender/fleet/jobs/9/'], {
      'task': 'Котлован под блок А', 'object': '5', 'date': '2025-06-02', 'driver': '8',
      'fuel_stock_liters': '30', 'fuel_bought_liters': '40', 'fuel_price': '71',
      'work_done': 'Котлован готов, 140 м³', 'hours': '9.5', 'note': 'Грунт вывезен',
    });
    // Остаёмся на карточке работы — уже с новыми данными.
    expect(find.text('Работа техники'), findsOneWidget);
    expect(find.text('Работа изменена'), findsOneWidget);
    expect(find.text('Котлован готов, 140 м³'), findsOneWidget);
    expect(find.text('9,5'), findsOneWidget);

    // Назад — список за карточкой перечитывается.
    final loads = server.homeLoads;
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Работа техники'), findsNothing);
    expect(server.homeLoads, loads + 1);

    await tester.tap(find.text('Разработал котлован под фундамент, 120 м³'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Ещё'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Удалить'));
    await tester.pumpAndSettle();
    expect(find.text('Удалить работу?'), findsOneWidget);
    expect(find.textContaining('Моточасы и топливо по ней исчезнут из сводок'), findsOneWidget);
    await tester.tap(_button('Удалить'));
    await tester.pumpAndSettle();
    expect(server.calls.containsKey('DELETE /api/tender/fleet/jobs/9/'), true);
    expect(find.text('Работа техники'), findsNothing);
    expect(find.text('Работа удалена'), findsOneWidget);
  });

  testWidgets('работа без отчёта: в правке только задание, объект, дата, человек и топливо', (tester) async {
    final server = _Server(_manager);
    await _show(
      tester,
      server,
      const FleetJobScreen(objects: [PickOption('5', 'ЖК «Аль Фирдаус», блок А')], drivers: [
        {'id': '7', 'name': 'Азамат Токтогулов', 'driver': true},
      ], job: {
        'id': '4', 'status': 'active', 'status_label': 'В работе', 'tone': 'info', 'equipment_name': 'Самосвал HOWO', 'ownership': 'rent',
        'driver': null, 'driver_name': 'Нурбек', 'object': null, 'object_name': '', 'task': 'Вывоз грунта', 'date': '2025-06-02',
        'started_at': '2025-06-02T08:00:00', 'hours': '0.0', 'fuel_stock_liters': '0.00', 'fuel_bought_liters': '0.00', 'fuel_price': '0.00',
        'can_cancel': true, 'can_report': true, 'can_edit': true, 'can_delete': true,
      }),
      height: 1200,
    );
    await tester.tap(find.byTooltip('Ещё'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();
    expect(_field('Выполненная работа *'), findsNothing);
    expect(_field('Моточасы *'), findsNothing);
    expect(find.text('Начало'), findsNothing);
    expect(find.text('Примечание'), findsNothing);
    // Человек записан именем — оно в поле, в выборе стоит «Нет в списке».
    expect(find.text('Нет в списке'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'Нурбек'), findsOneWidget);

    await tester.enterText(_field('Задание *'), 'Вывоз грунта с блока А');
    await tester.tap(_pick('Объект'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ЖК «Аль Фирдаус», блок А'));
    await tester.pumpAndSettle();
    await tester.tap(_pick('Кто работает'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Азамат Токтогулов'));
    await tester.pumpAndSettle();
    expect(_field('Имя и фамилия *'), findsNothing);
    await tester.enterText(_field('Заправлено на АЗС, л'), '50');
    await tester.pumpAndSettle();
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Укажите цену за литр заправки'), findsOneWidget);
    expect(server.calls, isEmpty);
    await tester.enterText(_field('Цена за литр на АЗС, сом'), '72,5');
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(server.calls['PUT /api/tender/fleet/jobs/4/'], {
      'task': 'Вывоз грунта с блока А', 'object': '5', 'date': '2025-06-02', 'driver': '7',
      'fuel_stock_liters': '0', 'fuel_bought_liters': '50', 'fuel_price': '72.5',
    });
  });

  testWidgets('правка работы помещается на маленьком экране; водителю меню нет', (tester) async {
    final server = _Server(_manager, jobs: [_reviewJob]);
    await _show(tester, server, const FleetJobScreen(objects: [], job: _reviewJob), height: 568);
    await tester.tap(find.byTooltip('Ещё'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Изменить'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView), const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(find.text('Примечание'), findsOneWidget);

    await _show(tester, _Server(_driver), FleetJobScreen(objects: const [], job: {..._reviewJob, 'can_edit': false, 'can_delete': false, 'can_decide': false}));
    expect(find.byTooltip('Ещё'), findsNothing);
  });

  testWidgets('журнал топлива: правка покупки и корректировки', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetScreen(), height: 1900);
    await _openTab(tester, 'Топливо');

    await tester.tap(find.byIcon(Icons.edit_outlined).first);
    await tester.pumpAndSettle();
    expect(find.text('Изменить покупку'), findsOneWidget);
    expect(find.text('Внести покупку'), findsOneWidget); // только кнопка экрана под шторкой
    expect(find.widgetWithText(TextField, '1200'), findsOneWidget);
    expect(find.widgetWithText(TextField, '71'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'АЗС «Газпром», чек 4411'), findsOneWidget);
    expect(find.text('08.12.2026'), findsWidgets);
    // К остатку выдачи (164 800) возвращается сумма самой покупки (85 200).
    final hint = tester.widget<Text>(find.textContaining('Гульнара Сыдыкова · 07.12.2026 · осталось')).data!;
    expect(hint.replaceAll(RegExp(r'\s'), ' '), contains('осталось 250 000 сом'));
    await tester.enterText(_field('Литры *'), '1000');
    await tester.pumpAndSettle();
    final left = tester.widget<Text>(find.textContaining('Останется по выдаче')).data!;
    expect(left.replaceAll(RegExp(r'\s'), ' '), contains('Останется по выдаче: 179 000 сом'));
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(server.calls['PUT /api/tender/fleet/fuel/11/'],
        {'date': '2026-12-08', 'kind': 'purchase', 'liters': '1000', 'price': '71', 'note': 'АЗС «Газпром», чек 4411', 'advance': '3'});
    expect(find.text('Запись изменена'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    // Строку можно открыть и нажатием на неё.
    await tester.tap(find.text('Корректировка'));
    await tester.pumpAndSettle();
    expect(find.text('Изменить корректировку'), findsOneWidget);
    expect(find.widgetWithText(TextField, '-20'), findsOneWidget);
    expect(_field('Цена, сом *'), findsNothing);
    expect(find.text('На какие деньги'), findsNothing);
    await tester.enterText(_field('Причина *'), '');
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.text('Напишите причину корректировки'), findsOneWidget);
    expect(server.calls.containsKey('PUT /api/tender/fleet/fuel/12/'), false);
    await tester.enterText(_field('Причина *'), 'Повторный замер');
    await tester.enterText(_field('Литры *'), '-25,5');
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(server.calls['PUT /api/tender/fleet/fuel/12/'],
        {'date': '2026-12-05', 'kind': 'correction', 'liters': '-25.5', 'note': 'Повторный замер'});
  });

  testWidgets('выдача денег: правка и удаление выдачи с покупками', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetScreen(), height: 1900);
    await _openTab(tester, 'Топливо');

    await tester.tap(find.text('Изменить').first);
    await tester.pumpAndSettle();
    expect(find.text('Изменить выдачу'), findsOneWidget);
    expect(find.textContaining('По ней уже потрачено'), findsOneWidget);
    expect(find.widgetWithText(TextField, '1250000'), findsOneWidget);
    expect(find.widgetWithText(TextField, '17000'), findsOneWidget);
    expect(find.text('07.12.2026'), findsOneWidget);
    // Меньше уже потраченного поставить нельзя.
    await tester.enterText(_field('Сумма, сом *'), '1 000 000');
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(find.textContaining('По выдаче уже потрачено'), findsOneWidget);
    expect(server.calls, isEmpty);
    await tester.enterText(_field('Сумма, сом *'), '1 300 000');
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(server.calls['PUT /api/tender/fleet/advances/3/'],
        {'date': '2026-12-07', 'amount': '1300000', 'liters_plan': '17000', 'note': 'На декабрь, заправка «Газпром»', 'closed': false});
    expect(find.text('Выдача изменена'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Удалить').first);
    await tester.pumpAndSettle();
    expect(find.text('Удалить выдачу?'), findsOneWidget);
    expect(find.textContaining('3 покупки по ней останутся в запасе топлива, но потеряют связь с этой выдачей.'), findsOneWidget);
    await tester.tap(_button('Удалить'));
    await tester.pumpAndSettle();
    expect(server.calls.containsKey('DELETE /api/tender/fleet/advances/3/'), true);
  });

  testWidgets('оплату труда убирают, очистив оба поля', (tester) async {
    final server = _Server(_manager);
    await _show(tester, server, const FleetStaffScreen(userId: '7', name: 'Азамат Токтогулов', dateFrom: '2026-12-01', dateTo: '2026-12-14'), height: 900);
    await tester.tap(find.text('Оплата труда'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Чтобы убрать оплату, очистите оба поля.'), findsOneWidget);
    await tester.enterText(_field('Оклад в месяц, сом'), '');
    await tester.enterText(_field('За выход, сом'), '');
    await tester.tap(_button('Сохранить'));
    await tester.pumpAndSettle();
    expect(server.calls['PUT /api/tender/fleet/staff/7/pay/'], {'salary': '0', 'shift_rate': '0'});
    expect(find.text('Оплата труда убрана'), findsOneWidget);
  });
}
