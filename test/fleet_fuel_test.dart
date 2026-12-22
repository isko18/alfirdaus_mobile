import 'package:alfirdaus/features/fleet/fleet_fuel_logic.dart';
import 'package:alfirdaus/features/fleet/fleet_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Пробелы-разделители у чисел бывают неразрывными — в сравнении приводим к обычным.
String plain(String text) => text.replaceAll(RegExp(r'\s'), ' ');

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  test('снабженец топлива без других прав попадает в спецтехнику, как водитель', () {
    expect(isDriverOnly({'role': '', 'can_supply_fuel': true}), true);
    expect(isDriverOnly({'role': '', 'can_supply_fuel': true, 'can_drive_equipment': true}), true);
    expect(isDriverOnly({'role': '', 'can_supply_fuel': true, 'can_view_tenders': true}), false);
    expect(isDriverOnly({'role': '', 'can_supply_fuel': true, 'can_accept_equipment': true}), false);
    expect(isDriverOnly({'role': 'admin', 'can_supply_fuel': true}), false);
    expect(canUseFleet({'role': '', 'can_supply_fuel': true}), true);
    expect(canUseFleet({'role': '', 'can_supply_fuel': false}), false);
  });

  test('только топливо — снабженцу без техники и без общей истории', () {
    expect(isSupplierOnly({'can_supply': true, 'can_fuel': true}), true);
    expect(isSupplierOnly({'can_supply': true, 'can_drive': true}), false);
    expect(isSupplierOnly({'can_supply': true, 'can_see_all': true, 'can_manage': true}), false);
    expect(isSupplierOnly({'can_drive': true}), false);
  });

  test('склонение: выход, выхода, выходов', () {
    expect(daysLabel(1), '1 выход');
    expect(daysLabel(2), '2 выхода');
    expect(daysLabel(5), '5 выходов');
    expect(daysLabel(11), '11 выходов');
    expect(daysLabel(12), '12 выходов');
    expect(daysLabel(21), '21 выход');
    expect(daysLabel(22), '22 выхода');
    expect(daysLabel(0), '0 выходов');
    expect(daysLabel(null), '0 выходов');
    expect(daysLabel(111), '111 выходов');
    expect(purchasesLabel(3), '3 покупки');
    expect(purchasesLabel(1), '1 покупка');
  });

  test('моточасы словами', () {
    expect(hoursLabel('1.0'), '1 моточас');
    expect(hoursLabel('42.00'), '42 моточаса');
    expect(hoursLabel(86), '86 моточасов');
    expect(hoursLabel('8.5'), '8,5 моточаса');
    expect(hoursLabel(null), '0 моточасов');
  });

  test('число для поля ввода — без разделителей, ноль пуст', () {
    expect(fieldNumber('30000.00'), '30000');
    expect(fieldNumber('71.50'), '71,5');
    expect(fieldNumber('0.00'), '');
    expect(fieldNumber(null), '');
    expect(fieldNumber('12.25'), '12,25');
  });

  test('число для API: запятая и любые пробелы', () {
    expect(apiNumber('30 000,5'), '30000.5');
    expect(apiNumber('30 000'), '30000');
    expect(apiNumber('  '), '0');
  });

  test('дата не в будущем', () {
    final now = DateTime(2026, 12, 14, 10);
    expect(pastDay('2026-12-07', now), DateTime(2026, 12, 7));
    expect(pastDay('2027-01-01', now), now);
    expect(pastDay(null, now), now);
    expect(pastDay('', now), now);
  });

  test('взять технику: проверка формы', () {
    expect(validateTake(task: ' '), {'task': 'Напишите, какую работу будете делать'});
    expect(validateTake(task: 'Котлован'), isEmpty);
    expect(validateTake(task: 'Котлован', stock: '30', bought: '40', price: '71,5'), isEmpty);
    expect(validateTake(task: 'Котлован', bought: '40')['fuel_price'], 'Укажите цену за литр заправки');
    expect(validateTake(task: 'Котлован', bought: '40', price: '0')['fuel_price'], isNotNull);
    expect(validateTake(task: 'Котлован', bought: '40', price: 'абв')['fuel_price'], 'Введите число');
    // Цена без заправки не нужна и не проверяется.
    expect(validateTake(task: 'Котлован', price: 'абв'), isEmpty);
    expect(validateTake(task: 'Котлован', stock: '-5')['fuel_stock_liters'], 'Введите число');
    expect(validateTake(task: 'Котлован', bought: 'x').keys, ['fuel_bought_liters']);
    expect(validateTake(task: 'Котлован', byName: true)['driver_name'], isNotNull);
    expect(validateTake(task: 'Котлован', byName: true, driverName: 'Азамат'), isEmpty);
  });

  test('взять технику: тело запроса', () {
    final day = DateTime(2026, 12, 7);
    expect(takeBody(task: ' Котлован ', day: day), {'task': 'Котлован', 'object': '', 'date': '2026-12-07'});
    expect(takeBody(task: 'Котлован', day: day, object: '5', stock: '30', bought: '40,5', price: '71', driver: '17'), {
      'task': 'Котлован',
      'object': '5',
      'date': '2026-12-07',
      'fuel_stock_liters': '30',
      'fuel_bought_liters': '40.5',
      'fuel_price': '71',
      'driver': '17',
    });
    // Без заправки цену не шлём; имя вручную — когда человека нет в списке.
    final byName = takeBody(task: 'Котлован', day: day, price: '71', driverName: ' Азамат ');
    expect(byName.containsKey('fuel_price'), false);
    expect(byName.containsKey('fuel_bought_liters'), false);
    expect(byName['driver_name'], 'Азамат');
    expect(byName.containsKey('driver'), false);
  });

  test('покупка топлива: сумма и проверка', () {
    expect(purchaseSum('200', '71,5'), 14300);
    expect(purchaseSum('', '71'), 0);
    expect(validatePurchase(liters: '', price: '', manager: true).keys, containsAll(['liters', 'price']));
    expect(validatePurchase(liters: '0', price: '-1', manager: true).keys, containsAll(['liters', 'price']));
    expect(validatePurchase(liters: '200', price: '71', manager: true), isEmpty);
    // Снабженец: выдача обязательна и сумма — в пределах остатка.
    expect(validatePurchase(liters: '200', price: '71', manager: false)['advance'], 'Выберите, на какие деньги куплено топливо');
    expect(validatePurchase(liters: '200', price: '71', manager: false, advance: '3', left: '14200.00'), isEmpty);
    expect(plain(validatePurchase(liters: '200', price: '71', manager: false, advance: '3', left: '10000.00')['advance']!),
        'По этой выдаче осталось 10 000 сом. Попросите выдать ещё.');
    // Руководителю остаток выдачи не мешает.
    expect(validatePurchase(liters: '200', price: '71', manager: true, advance: '3', left: '10000.00'), isEmpty);
  });

  test('выдача денег: проверка', () {
    expect(validateAdvance(recipient: '', amount: '').keys, containsAll(['recipient', 'amount']));
    expect(validateAdvance(recipient: '4', amount: '0')['amount'], isNotNull);
    expect(validateAdvance(recipient: '4', amount: '50 000', litersPlan: 'много')['liters_plan'], 'Введите число');
    expect(validateAdvance(recipient: '4', amount: '50000', litersPlan: '700'), isEmpty);
    expect(validateAdvance(recipient: '4', amount: '50000'), isEmpty);
  });

  test('выдачи: на какие можно купить, подписи и правка', () {
    final advances = [
      {'id': '1', 'closed': false, 'mine': true, 'recipient': '4', 'recipient_name': 'Бакыт', 'date': '2026-12-07', 'amount': '50000.00', 'liters_plan': '700.00', 'liters_bought': '120.00', 'note': 'На неделю'},
      {'id': '2', 'closed': true, 'mine': true},
      {'id': '3', 'closed': false, 'mine': false, 'recipient': null, 'liters_plan': '0.00', 'liters_bought': '0'},
    ];
    expect(usableAdvances(advances, manager: false).map((a) => a['id']), ['1']);
    expect(usableAdvances(advances, manager: true).map((a) => a['id']), ['1', '3']);
    expect(advanceLabel(advances[0], manager: true), 'Бакыт · 07.12.2026');
    expect(advanceLabel(advances[0], manager: false), 'Выдано 07.12.2026');
    expect(advanceLiters(advances[0]), 'Куплено 120 из 700 л');
    expect(advanceLiters(advances[2]), 'Куплено 0 л');
    expect(advanceBody(advances[0], closed: true),
        {'date': '2026-12-07', 'recipient': '4', 'amount': '50000.00', 'liters_plan': '700.00', 'note': 'На неделю', 'closed': true});
    // Получателя уже нет — поле не шлём, сервер оставит прежнего.
    expect(advanceBody(advances[2], closed: false).containsKey('recipient'), false);
  });

  test('литры в журнале со знаком', () {
    expect(signedLiters('200.00'), '+200 л');
    expect(signedLiters('-30.50'), '−30,5 л');
  });

  test('сводка по людям: кого показываем и что пишем', () {
    final rows = [
      {'id': '1', 'days': 12, 'hours': '86.0', 'has_pay': true, 'earned': '48000.00', 'shift_rate': '1500.00', 'shift_part': '18000.00'},
      {'id': '2', 'days': 0, 'hours': '0', 'has_pay': true, 'earned': '30000.00'},
      {'id': '3', 'days': 0, 'hours': '0', 'has_pay': false, 'earned': '0'},
      {'id': '4', 'days': 3, 'hours': '0', 'has_pay': false, 'earned': null},
    ];
    expect(visibleStaff(rows).map((r) => r['id']), ['1', '2', '4']);
    expect(staffLine(rows[0]), '12 выходов · 86 моточасов');
    expect(plain(monthLine(rows[0])), '12 выходов · 86 моточасов · начислено 48 000 сом');
    // Деньги скрыты (null) или оплата не задана — строка без суммы.
    expect(monthLine(rows[3]), '3 выхода · 0 моточасов');
    expect(monthLine(rows[2]), '0 выходов · 0 моточасов');
    expect(showsEarned(rows[1]), true);
    expect(showsEarned(rows[2]), false);
    expect(showsEarned(rows[3]), false);
    expect(plain(shiftFormula(rows[0])), '12 × 1 500 = 18 000 сом');
  });

  test('выход: откуда и какой день', () {
    expect(markSource('fleet'), 'По технике');
    expect(markSource('manual'), 'Отмечен вручную');
    expect(markDay('2026-12-07'), '7 декабря, пн');
    expect(markDay(null), '—');
  });

  test('оплата труда: только числа не меньше нуля', () {
    expect(validatePay(salary: '', shiftRate: ''), isEmpty);
    expect(validatePay(salary: '30 000', shiftRate: '1500'), isEmpty);
    expect(validatePay(salary: 'много', shiftRate: '-1').keys, ['salary', 'shift_rate']);
  });

  // ---- Правка и удаление записей руководителем ----

  const reportedJob = {
    'id': '9', 'status': 'review', 'driver': '7', 'driver_name': 'Азамат Токтогулов', 'object': '5', 'task': 'Котлован',
    'work_done': 'Разработал котлован', 'date': '2026-12-08', 'started_at': '2026-12-08T08:00:00', 'finished_at': '2026-12-08T17:30:00',
    'hours': '8.5', 'fuel_stock_liters': '30.00', 'fuel_bought_liters': '40.00', 'fuel_price': '71.00', 'note': '',
  };

  test('правка работы: проверка полей', () {
    expect(validateJobEdit(reported: false, task: 'Котлован'), isEmpty);
    expect(validateJobEdit(reported: false, task: ' '), {'task': 'Напишите, какая работа'});
    // У работы без отчёта выполненную работу и моточасы не спрашиваем.
    expect(validateJobEdit(reported: false, task: 'Котлован', workDone: '', hours: ''), isEmpty);
    expect(validateJobEdit(reported: true, task: 'Котлован', workDone: '', hours: '').keys, ['work_done', 'hours']);
    expect(validateJobEdit(reported: true, task: 'Котлован', workDone: 'Сделал', hours: '25')['hours'], 'За одну работу не больше 24 моточасов');
    expect(validateJobEdit(reported: true, task: 'Котлован', workDone: 'Сделал', hours: '8,5'), isEmpty);
    expect(validateJobEdit(reported: false, task: 'Котлован', bought: '40')['fuel_price'], 'Укажите цену за литр заправки');
    expect(validateJobEdit(reported: false, task: 'Котлован', byName: true, driverName: ' ')['driver_name'], isNotNull);
  });

  test('правка сданной работы: без изменений водителя и времени их не шлём', () {
    final body = jobEditBody(reportedJob,
        task: ' Котлован под блок А ', day: DateTime(2026, 12, 8), object: '5', stock: '30', bought: '40', price: '71',
        driver: '7', workDone: 'Разработал котлован, 120 м³', hours: '9,5', from: '08:00', to: '17:30', note: ' Грунт вывезен ');
    expect(body, {
      'task': 'Котлован под блок А', 'object': '5', 'date': '2026-12-08',
      'fuel_stock_liters': '30', 'fuel_bought_liters': '40', 'fuel_price': '71',
      'work_done': 'Разработал котлован, 120 м³', 'hours': '9.5', 'note': 'Грунт вывезен',
    });
  });

  test('правка сданной работы: новое время, другой водитель, без объекта и заправки', () {
    final body = jobEditBody(reportedJob,
        task: 'Котлован', day: DateTime(2026, 12, 8), stock: '', bought: '', price: '71',
        driver: '8', workDone: 'Сделал', hours: '8', from: '09:00', to: '17:30');
    expect(body['driver'], '8');
    expect(body['object'], '');
    expect(body['started_at'], '09:00');
    expect(body.containsKey('finished_at'), false);
    expect(body['fuel_stock_liters'], '0');
    expect(body['fuel_bought_liters'], '0');
    // Без заправки цена обнуляется.
    expect(body['fuel_price'], '0');
    // Сменили дату — время шлём целиком, чтобы оно переехало на новый день.
    final moved = jobEditBody(reportedJob,
        task: 'Котлован', day: DateTime(2026, 12, 7), driver: '7', workDone: 'Сделал', hours: '8', from: '08:00', to: '17:30');
    expect(moved['date'], '2026-12-07');
    expect(moved['started_at'], '08:00');
    expect(moved['finished_at'], '17:30');
  });

  test('правка работы без отчёта: только задание, объект, дата, человек и топливо', () {
    const active = {'id': '4', 'status': 'active', 'driver': null, 'driver_name': 'Нурбек', 'date': '2026-12-08', 'task': 'Вывоз грунта'};
    final same = jobEditBody(active, task: 'Вывоз грунта', day: DateTime(2026, 12, 8), driverName: 'Нурбек', hours: '8', workDone: 'x', note: 'y');
    expect(same.keys, ['task', 'object', 'date', 'fuel_stock_liters', 'fuel_bought_liters', 'fuel_price']);
    expect(jobEditBody(active, task: 'Вывоз грунта', day: DateTime(2026, 12, 8), driverName: ' Нурбек Асанов ')['driver_name'], 'Нурбек Асанов');
    expect(jobEditBody(active, task: 'Вывоз грунта', day: DateTime(2026, 12, 8), driver: '7')['driver'], '7');
    // Был сотрудник, стал «человек со стороны» — имя шлём, даже если совпало.
    final byName = jobEditBody(reportedJob, task: 'Котлован', day: DateTime(2026, 12, 8), driverName: 'Азамат Токтогулов');
    expect(byName['driver_name'], 'Азамат Токтогулов');
    expect(byName.containsKey('driver'), false);
  });

  test('удаление работы: что случится — по статусу', () {
    expect(jobDeleteText({'status': 'accepted'}), contains('путевой лист тоже удалится'));
    expect(jobDeleteText({'status': 'review'}), contains('исчезнут из сводок'));
    expect(jobDeleteText({'status': 'review'}), isNot(contains('путевой лист')));
    expect(jobDeleteText({'status': 'active'}), contains('Техника снова станет свободной'));
    expect(jobDeleteText({'status': 'cancelled'}), contains('исчезнет из истории'));
  });

  test('правка покупки: остаток выдачи возвращает её собственную сумму', () {
    const open = {'id': '3', 'left': '164800.00', 'closed': false, 'mine': true};
    const closed = {'id': '4', 'left': '20000.00', 'closed': true, 'mine': true};
    const row = {'id': '11', 'advance': '3', 'amount': '85200.00'};
    expect(advanceRoom(open), 164800);
    expect(advanceRoom(open, row: row), 250000);
    expect(advanceRoom(closed, row: row), 20000);
    expect(advanceRoom(open, row: {'id': '12', 'advance': null, 'amount': '500'}), 164800);
    // Правка в пределах «остаток + своя сумма» проходит, сверх — нет.
    expect(validatePurchase(liters: '3500', price: '71', manager: false, advance: '3', left: advanceRoom(open, row: row)), isEmpty);
    expect(validatePurchase(liters: '3600', price: '71', manager: false, advance: '3', left: advanceRoom(open, row: row)).keys, ['advance']);
    // Закрытая выдача остаётся в выборе, только если покупка уже записана на неё.
    expect(purchaseAdvances([open, closed], manager: true).map((a) => a['id']), ['3']);
    expect(purchaseAdvances([open, closed], manager: true, row: {'advance': '4'}).map((a) => a['id']), ['3', '4']);
    expect(purchaseAdvances([open, {...closed, 'mine': false}], manager: false, row: {'advance': '4'}).map((a) => a['id']), ['3']);
  });

  test('тело покупки: при правке выдача уходит всегда, пустая — снять привязку', () {
    final day = DateTime(2026, 12, 8);
    expect(purchaseBody(day: day, liters: '1 200', price: '71,5', note: ' чек 4411 ', advance: '3'),
        {'date': '2026-12-08', 'kind': 'purchase', 'liters': '1200', 'price': '71.5', 'note': 'чек 4411', 'advance': '3'});
    expect(purchaseBody(day: day, liters: '200', price: '71').containsKey('advance'), false);
    expect(purchaseBody(day: day, liters: '200', price: '71', edit: true)['advance'], '');
  });

  test('корректировка запаса: литры со знаком и обязательная причина', () {
    expect(signedField('-20.00'), '-20');
    expect(signedField('12.50'), '12,5');
    expect(validateCorrection(liters: '-20', note: 'Недостача при замере'), isEmpty);
    expect(validateCorrection(liters: '−20,5', note: 'Недостача'), isEmpty);
    expect(validateCorrection(liters: '', note: '').keys, ['liters', 'note']);
    expect(validateCorrection(liters: '0', note: 'x')['liters'], 'Введите число, не ноль');
    expect(validateCorrection(liters: 'мало', note: 'x').keys, ['liters']);
    expect(validateCorrection(liters: '15', note: ' ')['note'], 'Напишите причину корректировки');
    expect(correctionBody(day: DateTime(2026, 12, 5), liters: '−25,5', note: ' Недостача '),
        {'date': '2026-12-05', 'kind': 'correction', 'liters': '-25.5', 'note': 'Недостача'});
  });

  test('правка выдачи: сумма не меньше потраченного, получатель — только если сменили', () {
    const advance = {'id': '3', 'date': '2026-12-07', 'recipient': '8', 'recipient_name': 'Гульнара Сыдыкова', 'amount': '1250000.00',
      'liters_plan': '17000.00', 'note': '', 'closed': true, 'spent': '1085200.00', 'purchases': 3};
    expect(validateAdvance(recipient: '8', amount: '1 100 000', spent: advance['spent']), isEmpty);
    expect(plain(validateAdvance(recipient: '8', amount: '1 000 000', spent: advance['spent'])['amount']!),
        'По выдаче уже потрачено 1 085 200 сом — меньше поставить нельзя');
    expect(validateAdvance(recipient: '8', amount: '100'), isEmpty);
    final body = advanceEditBody(advance, day: DateTime(2026, 12, 6), recipient: '8', amount: '1 300 000', litersPlan: '', note: ' На декабрь ');
    expect(body, {'date': '2026-12-06', 'amount': '1300000', 'liters_plan': '0', 'note': 'На декабрь', 'closed': true});
    expect(advanceEditBody(advance, day: DateTime(2026, 12, 6), recipient: '7', amount: '1')['recipient'], '7');
  });

  test('удаление выдачи: покупки остаются в запасе без привязки', () {
    const advance = {'recipient_name': 'Гульнара Сыдыкова', 'amount': '50000.00', 'date': '2026-12-07'};
    expect(plain(advanceDeleteText({...advance, 'purchases': 0})), 'Гульнара Сыдыкова, 50 000 сом от 07.12.2026.');
    expect(plain(advanceDeleteText({...advance, 'purchases': 3})),
        'Гульнара Сыдыкова, 50 000 сом от 07.12.2026. 3 покупки по ней останутся в запасе топлива, но потеряют связь с этой выдачей.');
    expect(advanceDeleteText({...advance, 'purchases': 1}), contains('1 покупка по ней останется в запасе топлива, но потеряет связь'));
    expect(advanceDeleteText({...advance, 'purchases': 5}), contains('5 покупок по ней останутся'));
  });

  test('оплата труда: пустые поля — нули, так оплату убирают', () {
    expect(payBody(salary: '', shiftRate: ''), {'salary': '0', 'shift_rate': '0'});
    expect(payBody(salary: '30 000', shiftRate: '1500,5'), {'salary': '30000', 'shift_rate': '1500.5'});
    expect(payCleared(salary: '', shiftRate: ''), true);
    expect(payCleared(salary: '0', shiftRate: ' '), true);
    expect(payCleared(salary: '', shiftRate: '1500'), false);
  });
}
