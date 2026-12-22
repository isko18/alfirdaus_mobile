import 'dart:convert';
import 'dart:io';

import 'package:alfirdaus/core/api.dart';
import 'package:alfirdaus/core/app_scope.dart';
import 'package:alfirdaus/core/session.dart';
import 'package:alfirdaus/core/theme.dart';
import 'package:alfirdaus/features/money/my_money_screen.dart';
import 'package:alfirdaus/features/stock/pickers.dart';
import 'package:alfirdaus/features/works/work_create_screen.dart';
import 'package:alfirdaus/features/works/work_detail_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';

/// «Простой режим» на телефоне 360 dp с настоящим шрифтом: работа с одним названием,
/// объёмы и замечания в карточке работы, «Мои деньги». Ничего не вылезает за край,
/// формы шлют на сервер то, что ввели. Сервер подменён ответами из памяти.

const _rules = [
  {'key': 'safety', 'label': 'Техника безопасности соблюдена'},
  {'key': 'technology', 'label': 'Работа выполнена по проекту и технологии'},
  {'key': 'cleanup', 'label': 'Рабочее место убрано, материал сложен'},
];

const _volumeRemark = {
  'id': 'r1', 'text': 'Шов неровный, переложить верхний ряд у оси Б', 'status': 'open', 'status_display': 'Открыто',
  'volume': 'v1', 'volume_label': '07.12.2026 · Кладка перегородок, 2 этаж', 'volume_date': '2026-12-07',
  'author_name': 'Прорабов Тимур', 'created_at': '2026-12-08T09:30:00+06:00', 'fixed_at': null, 'fixed_by_name': '',
  'can_edit': true, 'can_fix': true,
};

const _workRemark = {
  'id': 'r2', 'text': 'Убрать строительный мусор с лестничной клетки', 'status': 'fixed', 'status_display': 'Устранено',
  'volume': null, 'volume_label': '', 'volume_date': null,
  'author_name': 'Прорабов Тимур', 'created_at': '2026-12-05T10:00:00+06:00',
  'fixed_at': '2026-12-06T12:00:00+06:00', 'fixed_by_name': 'Прорабов Тимур', 'can_edit': false, 'can_fix': true,
};

const _volume = {
  'id': 'v1', 'work_entry': 'w1', 'date': '2026-12-07', 'name': 'Кладка перегородок, 2 этаж',
  'quantity': '12.5', 'unit': 'м³', 'note': 'Оси А–В, раствор М100',
  'rules': [
    {'key': 'safety', 'label': 'Техника безопасности соблюдена', 'checked': true},
    {'key': 'technology', 'label': 'Работа выполнена по проекту и технологии', 'checked': true},
    {'key': 'cleanup', 'label': 'Рабочее место убрано, материал сложен', 'checked': false},
  ],
  'photos': [],
  'author_name': 'Асанов Бакыт', 'author_kind': 'employee', 'created_at': '2026-12-07T18:05:00+06:00',
  'remarks': [_volumeRemark], 'can_edit': true, 'can_delete': true,
};

const _work = {
  'id': 'w1', 'title': 'Кладка перегородок 2 этажа', 'work_status': 'in_progress',
  'residential_complex': 'o1', 'residential_complex_name': 'ЖК «Аль Фирдаус», блок А',
  // Этап у старой записи есть — показывать его всё равно нельзя.
  'stage': 's1', 'stage_name': 'Этап 3. Коробка', 'estimate_item_name': 'Кладочные работы',
  'executor_kind': 'subcontractor', 'executor_kind_display': 'Субподрядчик',
  'contractor': 'c1', 'contractor_name': 'ОсОО «СтенаСтрой»',
  'contract_amount': null, 'items': [], 'photos': [], 'files': [], 'approvers_detail': [],
  'created_at': '2026-12-01T09:00:00+06:00', 'created_by_display': 'Ислам Директоров',
};

const _card = {
  'employee': {'id': 'u1', 'name': 'Асанов Бакыт'},
  'is_self': true,
  'wallet': {'balance': '-900.00', 'received': '5000.00', 'spent': '5900.00', 'returned': '0.00', 'company_owes': '900.00'},
  'ledger': {
    'opening_balance': '0.00', 'closing_balance': '-900.00',
    'rows': [
      {'id': 'p1', 'type': 'payout', 'date': '2026-12-01', 'title': 'Получено на расходы', 'note': 'Главная касса', 'amount_in': '5000.00', 'amount_out': null, 'balance': '5000.00'},
      {'id': 'e1', 'type': 'expense', 'date': '2026-12-03', 'title': 'Цемент М500, 20 мешков с доставкой до объекта', 'note': 'Закупка', 'amount_in': null, 'amount_out': '5900.00', 'status': 'approved', 'balance': '-900.00'},
    ],
  },
  'payouts': [
    {'id': 'p1', 'kind': 'expense_money', 'kind_display': 'На расходы', 'date': '2026-12-01', 'amount': '5000.00', 'cashbox_name': 'Главная касса', 'comment': 'На цемент', 'created_by_name': 'Ислам Директоров'},
  ],
  'expenses': [
    {'id': 'e1', 'kind': 'procurement', 'kind_display': 'Закупка', 'status': 'approved', 'status_display': 'Принят', 'date': '2026-12-03', 'amount': '5900.00',
      'title': 'Цемент М500, 20 мешков с доставкой до объекта', 'comment': '', 'photo': null, 'residential_complex_name': 'ЖК «Аль Фирдаус», блок А',
      'work_entry_title': 'Кладка перегородок 2 этажа', 'procurement_title': 'Закупка № 14', 'decision_note': '', 'can': {'edit': true, 'delete': true}},
    {'id': 'e2', 'kind': 'other', 'kind_display': 'Прочий расход', 'status': 'rejected', 'status_display': 'Отклонён', 'date': '2026-12-04', 'amount': '1200.00',
      'title': 'Обед бригаде', 'comment': '', 'photo': null, 'residential_complex_name': '', 'work_entry_title': '', 'procurement_title': '',
      'decision_note': 'Обеды компания не оплачивает', 'can': {'edit': false, 'delete': false}},
  ],
  'requests': [
    {'id': 'q1', 'kind': 'salary_advance', 'kind_display': 'Аванс по зарплате', 'amount': '10000.00', 'comment': 'До зарплаты',
      'status': 'pending', 'status_display': 'Ждёт решения', 'decided_by_name': '', 'decision_note': '', 'created_at': '2026-12-10T10:00:00+06:00',
      'can': {'cancel': true, 'decide': false, 'pay': false}},
    {'id': 'q2', 'kind': 'expense_money', 'kind_display': 'Деньги на расходы', 'amount': '5000.00', 'comment': '',
      'status': 'paid', 'status_display': 'Выдана', 'decided_by_name': 'Ислам Директоров', 'decision_note': '', 'created_at': '2026-11-30T10:00:00+06:00',
      'can': {'cancel': false, 'decide': false, 'pay': false}},
  ],
  'pending_requests': 1,
  'salary': {
    'available': true, 'month': '2026-12', 'date_from': '2026-12-01', 'date_to': '2026-12-31', 'earned': '31548.39', 'paid': '10000.00', 'balance': '21548.39',
    'salary': '30000.00', 'shift_rate': '1500.00', 'days': 12, 'hours': '86.50', 'has_pay': true,
    'marks': [
      {'date': '2026-12-01', 'source': 'fleet', 'hours': '8.50', 'jobs': 2, 'note': '', 'units': 'Экскаватор Hyundai R220, Самосвал HOWO'},
      {'date': '2026-12-02', 'source': 'manual', 'hours': '0', 'jobs': 0, 'note': 'Дежурил на базе', 'units': ''},
    ],
  },
  'can': {'add_expense': true, 'request_advance': true},
};

class _Server {
  /// Тела запросов на запись: JSON — разобранный, multipart — как пришёл (текстом).
  final calls = <String, dynamic>{};
  bool canReview = true;

  /// Карточка «Моих денег» и справочники формы расхода — тест подменяет их под новый сервер.
  Map<String, dynamic> card = _card;
  Map<String, dynamic> meta = {
    'complexes': [{'id': 'o1', 'name': 'ЖК «Аль Фирдаус», блок А'}],
    'works': [],
    'procurements': [],
  };

  /// Отказы сервера: «МЕТОД путь» → тело ответа 400 (один раз).
  final refuse = <String, Object>{};

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path.replaceFirst('/api/building/', '');
    Object? data;
    final refusal = refuse.remove('${request.method} $path');
    if (refusal != null) {
      return http.Response.bytes(utf8.encode(jsonEncode(refusal)), 400, headers: {'content-type': 'application/json'});
    }
    if (request.method != 'GET') {
      // У multipart кодировка в заголовке не названа — тело читаем как UTF-8 сами.
      final text = utf8.decode(request.bodyBytes);
      final json = (request.headers['content-type'] ?? '').contains('application/json');
      calls['${request.method} $path'] = text.isEmpty ? null : (json ? jsonDecode(text) : text);
      data = {'id': 'new'};
    } else if (path == 'work-entries/w1/') {
      data = _work;
    } else if (path == 'work-entries/w1/approvals/') {
      data = [];
    } else if (path == 'work-entries/w1/volumes/') {
      data = {'results': [_volume], 'count': 1, 'can_add': true, 'can_add_remark': canReview, 'rules': _rules};
    } else if (path == 'work-entries/w1/remarks/') {
      data = {'results': [_workRemark, _volumeRemark], 'count': 2, 'open_count': 1, 'can_add': canReview};
    } else if (path == 'counterparties/picker/') {
      data = {
        'results': [
          {'id': 'cp1', 'name': 'ОсОО «СтенаСтрой»', 'roles': [{'role': 'contractor', 'id': 'c1'}]},
        ],
      };
    } else if (path == 'employee-money/me/') {
      data = card;
    } else if (path == 'employee-money/meta/') {
      data = meta;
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

/// Главная кнопка по подписи — и простая, и с иконкой (`FilledButton.icon` — свой подкласс).
Finder _button(String text) =>
    find.ancestor(of: find.text(text), matching: find.byWidgetPredicate((widget) => widget is FilledButton));
Finder _textButton(String text) =>
    find.ancestor(of: find.text(text), matching: find.byWidgetPredicate((widget) => widget is TextButton));
Finder _field(String label) => find.widgetWithText(TextField, label);

/// Значение поля multipart из сырого тела запроса.
/// (У полей с кириллицей после имени идут ещё строки заголовка — их пропускаем.)
String? _part(String body, String name) =>
    RegExp('name="$name"\\r\\n(?:[^\\r\\n]+\\r\\n)*\\r\\n(.*?)\\r\\n--', dotAll: true).firstMatch(body)?.group(1);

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

  testWidgets('новая работа: хватает названия, этап и смету не спрашивают', (tester) async {
    final server = _Server();
    await _show(tester, server, const WorkCreateScreen(objects: [{'id': 'o1', 'name': 'ЖК «Аль Фирдаус», блок А'}]));
    expect(find.text('Название работы'), findsOneWidget);
    expect(find.textContaining('Этап'), findsNothing);
    expect(find.textContaining('мет'), findsNothing);
    expect(find.textContaining('Подрядчик'), findsNothing);
    // Своими силами — выбирают ответственного и бригаду; субподрядчика — только когда работу делает он.
    expect(find.text('Ответственный'), findsOneWidget);
    expect(find.text('Бригада'), findsOneWidget);
    expect(find.text('Субподрядчик'), findsOneWidget); // только кнопка выбора «Кто делает»

    await tester.tap(_button('Завести работу'));
    await tester.pumpAndSettle();
    expect(find.text('Напишите название работы.'), findsOneWidget);
    expect(server.calls, isEmpty);

    await tester.enterText(find.byType(TextField).first, 'Кладка перегородок');
    await tester.tap(find.text('Субподрядчик'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(PickField, 'Субподрядчик'), findsOneWidget);

    await tester.tap(_button('Завести работу'));
    await tester.pumpAndSettle();
    final body = server.calls['POST work-entries/'] as Map<String, dynamic>;
    expect(body['title'], 'Кладка перегородок');
    expect(body['residential_complex'], 'o1');
    expect(body['executor_kind'], 'subcontractor');
    expect(body['contractor'], isNull);
    expect(body['items'], isEmpty);
    expect(body.containsKey('stage'), isFalse);
  });

  testWidgets('карточка работы: кто делает — без этапа и сметы, три вкладки', (tester) async {
    final server = _Server();
    await _show(tester, server, const WorkDetailScreen(workId: 'w1'));
    expect(find.text('Субподрядчик: ОсОО «СтенаСтрой»'), findsOneWidget);
    expect(find.textContaining('Этап 3'), findsNothing);
    expect(find.textContaining('Кладочные работы'), findsNothing);
    expect(find.textContaining('сметы'), findsNothing);
    // Число неустранённых замечаний — значком на вкладке.
    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);

    await tester.tap(find.text('Объёмы'));
    await tester.pumpAndSettle();
    expect(find.text('Кладка перегородок, 2 этаж'), findsOneWidget);
    expect(find.text('12,5 м³'), findsOneWidget);
    expect(find.text('Рабочее место убрано, материал сложен'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle), findsNWidgets(2));
    expect(find.byIcon(Icons.cancel), findsOneWidget);
    expect(find.textContaining('Шов неровный'), findsOneWidget);
    expect(_button('Добавить объём'), findsOneWidget);
  });

  testWidgets('новый объём: правила галочками из ответа сервера, поля уходят в multipart', (tester) async {
    final server = _Server();
    await _show(tester, server, const WorkDetailScreen(workId: 'w1'), height: 900);
    await tester.tap(find.text('Объёмы'));
    await tester.pumpAndSettle();
    await tester.tap(_button('Добавить объём'));
    await tester.pumpAndSettle();
    expect(find.text('Правила, которым следовали'), findsOneWidget);
    expect(find.byType(CheckboxListTile), findsNWidgets(3));

    await tester.tap(_button('Записать объём'));
    await tester.pumpAndSettle();
    expect(find.text('Укажите наименование.'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'Стяжка пола');
    await tester.enterText(_field('Количество'), '40,5');
    await tester.enterText(_field('Ед. изм.'), 'м²');
    await tester.tap(find.text('Техника безопасности соблюдена'));
    await tester.tap(find.text('Рабочее место убрано, материал сложен'));
    await tester.pumpAndSettle();
    await tester.tap(_button('Записать объём'));
    await tester.pumpAndSettle();

    final body = server.calls['POST work-entries/w1/volumes/'] as String;
    expect(_part(body, 'name'), 'Стяжка пола');
    expect(_part(body, 'quantity'), '40.5');
    expect(_part(body, 'unit'), 'м²');
    expect(_part(body, 'date'), matches(r'^\d{4}-\d{2}-\d{2}$'));
    expect(_part(body, 'rule_safety'), 'true');
    expect(_part(body, 'rule_technology'), 'false');
    expect(_part(body, 'rule_cleanup'), 'true');
    expect(_part(body, 'note'), isNull);
    // Форма закрылась, список объёмов снова на экране.
    expect(find.text('Новый объём'), findsNothing);
  });

  testWidgets('замечания: добавить к работе и к объёму, отметить исправленным', (tester) async {
    final server = _Server();
    await _show(tester, server, const WorkDetailScreen(workId: 'w1'));
    await tester.tap(find.text('Замечания'));
    await tester.pumpAndSettle();
    expect(find.text('К объёму: 07.12.2026 · Кладка перегородок, 2 этаж'), findsOneWidget);
    expect(find.text('К работе'), findsOneWidget);
    expect(find.text('не устранено: 1'), findsOneWidget);

    await tester.tap(find.text('Отметить исправленным'));
    await tester.pumpAndSettle();
    await tester.tap(_button('Исправлено'));
    await tester.pumpAndSettle();
    expect(server.calls['PATCH work-remarks/r1/'], {'status': 'fixed'});

    await tester.tap(_button('Добавить замечание'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Нет ограждения проёма');
    await tester.tap(_button('Добавить замечание').last);
    await tester.pumpAndSettle();
    expect(server.calls['POST work-entries/w1/remarks/'], {'text': 'Нет ограждения проёма'});

    await tester.tap(find.text('Объёмы'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(_textButton('Замечание'));
    await tester.pumpAndSettle();
    await tester.tap(_textButton('Замечание'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Не убрано');
    await tester.tap(_button('Добавить замечание'));
    await tester.pumpAndSettle();
    expect(server.calls['POST work-entries/w1/remarks/'], {'text': 'Не убрано', 'volume': 'v1'});
  });

  testWidgets('исполнителю замечания не пишутся и не закрываются', (tester) async {
    final server = _Server()..canReview = false;
    await _show(tester, server, const WorkDetailScreen(workId: 'w1'));
    await tester.tap(find.text('Объёмы'));
    await tester.pumpAndSettle();
    expect(_textButton('Замечание'), findsNothing);
    await tester.tap(find.text('Замечания'));
    await tester.pumpAndSettle();
    expect(_button('Добавить замечание'), findsNothing);
  });

  testWidgets('мои деньги: минус на счёте — «Компания должна вам», все вкладки помещаются', (tester) async {
    final server = _Server();
    await _show(tester, server, const MyMoneyScreen());
    expect(find.text('Компания должна вам'), findsOneWidget);
    expect(find.text('Заявки ждут решения'), findsOneWidget);
    expect(find.text('Зарплата к выплате за декабрь 2026'), findsOneWidget);
    expect(find.text('Получено на расходы'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Заявка на аванс'), findsOneWidget);
    expect(_button('Добавить расход'), findsOneWidget);

    for (final (tab, sample) in [
      ('Авансы и выплаты', 'На расходы'),
      ('Заявки на аванс', 'Ждёт решения'),
      ('Зарплата', 'Ставка за выход'),
      ('Прочие расходы', 'Причина: Обеды компания не оплачивает'),
    ]) {
      await tester.ensureVisible(find.widgetWithText(ChoiceChip, tab));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, tab));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.textContaining(sample), 120, scrollable: find.byType(Scrollable).first);
      expect(find.textContaining(sample), findsWidgets);
    }
  });

  testWidgets('мои деньги: заявка на аванс, отмена заявки и расход', (tester) async {
    final server = _Server();
    await _show(tester, server, const MyMoneyScreen(tab: 'requests'), height: 800);

    await tester.scrollUntilVisible(find.text('Отменить'), 120, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('Отменить'));
    await tester.pumpAndSettle();
    await tester.tap(_button('Отменить заявку'));
    await tester.pumpAndSettle();
    expect(server.calls.containsKey('POST employee-money/requests/q1/cancel/'), isTrue);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Заявка на аванс'));
    await tester.pumpAndSettle();
    await tester.tap(_button('Отправить заявку'));
    await tester.pumpAndSettle();
    expect(find.text('Укажите сумму.'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Деньги на расходы'));
    await tester.enterText(_field('Сумма, сом *'), '5 000');
    await tester.enterText(_field('Зачем'), 'На арматуру');
    await tester.tap(_button('Отправить заявку'));
    await tester.pumpAndSettle();
    expect(server.calls['POST employee-money/requests/'], {'kind': 'expense_money', 'amount': '5000.00', 'comment': 'На арматуру'});

    await tester.tap(_button('Добавить расход'));
    await tester.pumpAndSettle();
    await tester.enterText(_field('На что потрачено *'), 'Перчатки');
    await tester.enterText(_field('Сумма, сом *'), '300');
    await tester.tap(_button('Записать расход'));
    await tester.pumpAndSettle();
    final expense = server.calls['POST employee-money/expenses/'] as Map<String, dynamic>;
    expect(expense['title'], 'Перчатки');
    expect(expense['amount'], '300.00');
    expect(expense['date'], matches(r'^\d{4}-\d{2}-\d{2}$'));
    expect(expense.keys, unorderedEquals(['title', 'amount', 'date']));
  });

  testWidgets('расход: статья обязательна, по закупке — нет, отказ сервера — под полем', (tester) async {
    final server = _Server()
      ..meta = {
        'complexes': [],
        'works': [],
        'procurements': [{'id': 'pr1', 'title': 'Закупка № 14', 'residential_complex': 'o1'}],
        'expense_items': [
          {'id': 'i1', 'name': 'Административные расходы', 'parent': null},
          {'id': 'i2', 'name': 'Административные расходы — ГСМ и транспорт', 'parent': 'i1'},
        ],
        'expense_item_required': true,
      };
    await _show(tester, server, const MyMoneyScreen(tab: 'expenses'), height: 800);
    // Статья расхода — второй строкой в списке расходов.
    expect(find.textContaining('Материалы'), findsNothing);

    await tester.tap(_button('Добавить расход'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(PickField, 'Статья расхода *'), findsOneWidget);
    await tester.enterText(_field('На что потрачено *'), 'Бензин');
    await tester.enterText(_field('Сумма, сом *'), '1500');
    await tester.tap(_button('Записать расход'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите статью расхода'), findsOneWidget);
    expect(server.calls, isEmpty);

    // Выбрали закупку — статья больше не обязательна.
    await tester.tap(find.widgetWithText(PickField, 'Закупка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Закупка № 14'));
    await tester.pumpAndSettle();
    expect(find.text('Выберите статью расхода'), findsNothing);
    expect(find.widgetWithText(PickField, 'Статья расхода'), findsOneWidget);
    expect(find.text('Материалы (по закупке)'), findsOneWidget);
    await tester.tap(find.widgetWithText(PickField, 'Закупка'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Не закупка — прочий расход').last);
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(PickField, 'Статья расхода *'));
    await tester.pumpAndSettle();
    expect(find.text('Без статьи'), findsNothing);
    await tester.tap(find.text('Административные расходы — ГСМ и транспорт'));
    await tester.pumpAndSettle();

    server.refuse['POST employee-money/expenses/'] = {
      'cash_flow_item': ['Укажите статью ДДС — на что ушли деньги.'],
    };
    await tester.tap(_button('Записать расход'));
    await tester.pumpAndSettle();
    expect(find.text('Укажите статью ДДС — на что ушли деньги.'), findsOneWidget);
    expect(find.text('Добавить расход'), findsWidgets); // форма осталась открытой

    await tester.tap(_button('Записать расход'));
    await tester.pumpAndSettle();
    final expense = server.calls['POST employee-money/expenses/'] as Map<String, dynamic>;
    expect(expense['cash_flow_item'], 'i2');
    expect(expense['title'], 'Бензин');
    expect(find.text('Записать расход'), findsNothing);
  });

  testWidgets('расход: статья в списке; старый сервер без статей — поля нет', (tester) async {
    final server = _Server()
      ..card = {
        ..._card,
        'expenses': [
          {...(_card['expenses'] as List)[1] as Map<String, dynamic>, 'cash_flow_item': {'id': 'i2', 'name': 'Питание бригады'}},
        ],
      };
    await _show(tester, server, const MyMoneyScreen(tab: 'expenses'), height: 800);
    await tester.scrollUntilVisible(find.textContaining('Питание бригады'), 120, scrollable: find.byType(Scrollable).first);
    expect(find.textContaining('Питание бригады'), findsOneWidget);

    await tester.tap(_button('Добавить расход'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Статья расхода'), findsNothing);
  });

  testWidgets('взять аванс: счёт пуст или сервер не разрешил — кнопки нет', (tester) async {
    final server = _Server()
      ..card = {
        ..._card,
        'self_advance': {'enabled': true, 'available': '0.00'},
        'can': {'add_expense': true, 'request_advance': true, 'self_advance': true},
      };
    await _show(tester, server, const MyMoneyScreen(), height: 800);
    expect(find.text('Взять аванс'), findsNothing);
    expect(find.widgetWithText(OutlinedButton, 'Заявка на аванс'), findsOneWidget);
  });

  testWidgets('взять аванс: кнопка только когда есть что брать, сумма не больше счёта', (tester) async {
    final rich = _Server()
      ..card = {
        ..._card,
        'wallet': {'balance': '4100.00', 'received': '5000.00', 'spent': '900.00', 'returned': '0.00', 'company_owes': '0.00'},
        'self_advance': {'enabled': true, 'available': '4100.00'},
        'payouts': [
          {'id': 'p9', 'kind': 'self_advance', 'kind_display': 'Аванс', 'is_self_advance': true, 'date': '2026-12-12', 'amount': '1000.00', 'cashbox_name': '', 'comment': '', 'created_by_name': ''},
        ],
        'salary': {
          ...(_card['salary'] as Map<String, dynamic>),
          'advances': '6000.00', 'self_advances': '1000.00', 'paid_salary': '4000.00', 'to_pay': '21548.39',
        },
        'can': {'add_expense': true, 'request_advance': true, 'self_advance': true},
      };
    await _show(tester, rich, const MyMoneyScreen(tab: 'salary'), height: 800);
    // Три действия: авансы рядом, расход под ними — всё помещается на 360 dp.
    expect(find.widgetWithText(OutlinedButton, 'Взять аванс'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Заявка на аванс'), findsOneWidget);
    expect(_button('Добавить расход'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Авансы'), 120, scrollable: find.byType(Scrollable).first);
    expect(find.text('Начислено за месяц'), findsOneWidget);
    expect(find.textContaining('в т.ч. взято самостоятельно'), findsOneWidget);
    expect(find.textContaining('К получению'), findsOneWidget);

    await tester.tap(find.widgetWithText(OutlinedButton, 'Взять аванс'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Аванс спишется со счёта и зачтётся в зарплату.'), findsOneWidget);
    await tester.tap(_button('Взять аванс'));
    await tester.pumpAndSettle();
    expect(find.text('Укажите сумму.'), findsOneWidget);
    await tester.enterText(_field('Сумма, сом *'), '5000');
    await tester.tap(_button('Взять аванс'));
    await tester.pumpAndSettle();
    expect(find.textContaining('больше взять нельзя'), findsOneWidget);
    expect(rich.calls, isEmpty);

    await tester.tap(_textButton('Всё'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '4100'), findsOneWidget);
    rich.refuse['POST employee-money/me/self-advance/'] = {
      'amount': ['На счёте только 3 000 сом — аванс больше взять нельзя.'],
    };
    await tester.tap(_button('Взять аванс'));
    await tester.pumpAndSettle();
    expect(find.text('На счёте только 3 000 сом — аванс больше взять нельзя.'), findsOneWidget);

    await tester.enterText(_field('Сумма, сом *'), '3000');
    await tester.enterText(_field('Комментарий'), 'До зарплаты');
    await tester.tap(_button('Взять аванс'));
    await tester.pumpAndSettle();
    expect(rich.calls['POST employee-money/me/self-advance/'], {'amount': '3000.00', 'comment': 'До зарплаты'});
    // Форма закрылась, открыта вкладка выплат — свой аванс подписан понятно.
    expect(find.text('Аванс взят'), findsOneWidget);
    expect(find.text('Аванс из своего счёта'), findsOneWidget);
  });
}
