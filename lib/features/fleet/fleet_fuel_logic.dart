import 'package:intl/intl.dart';

import '../../core/format.dart';
import '../stock/pickers.dart';
import 'fleet_logic.dart';

/// Топливо, деньги на топливо и выходы сотрудников — правила и подписи без виджетов.

/// Русское склонение по числу: 1 выход, 2 выхода, 5 выходов.
String plural(num n, String one, String few, String many) {
  final i = n.abs().round();
  final d10 = i % 10;
  final d100 = i % 100;
  if (d10 == 1 && d100 != 11) return one;
  if (d10 >= 2 && d10 <= 4 && (d100 < 12 || d100 > 14)) return few;
  return many;
}

/// «5 выходов».
String daysLabel(dynamic days) {
  final n = (toNum(days) ?? 0).round();
  return '$n ${plural(n, 'выход', 'выхода', 'выходов')}';
}

/// «42 моточаса», «8,5 моточаса», «5 моточасов».
String hoursLabel(dynamic hours) {
  final n = toNum(hours) ?? 0;
  final whole = n == n.roundToDouble();
  return '${number(n, digits: 1)} ${whole ? plural(n, 'моточас', 'моточаса', 'моточасов') : 'моточаса'}';
}

/// Снабженец без техники и без общей истории: ему нужен только экран топлива.
bool isSupplierOnly(Map<String, dynamic> access) =>
    access['can_supply'] == true && access['can_drive'] != true && access['can_see_all'] != true;

/// День не позже сегодняшнего: дата работы или покупки не бывает в будущем.
DateTime pastDay(dynamic value, DateTime now) {
  final d = parseDate(value);
  return d == null || d.isAfter(now) ? now : d;
}

/// Число для поля ввода: без пробелов-разделителей, ноль — пусто. «1200», «12,5».
String fieldNumber(dynamic value) {
  final n = toNum(value) ?? 0;
  if (n == 0) return '';
  if (n == n.roundToDouble()) return '${n.round()}';
  return n.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceAll('.', ',');
}

bool _badNumber(String text) => text.trim().isNotEmpty && (toNum(text) == null || toNum(text)! < 0);

// ---- Взять технику ----------------------------------------------------------------------

/// Проверка формы «Взять в работу»: поле → текст ошибки. [byName] — человек вписан вручную.
Map<String, String> validateTake({
  required String task,
  String stock = '',
  String bought = '',
  String price = '',
  bool byName = false,
  String driverName = '',
}) {
  final errors = <String, String>{};
  if (task.trim().isEmpty) errors['task'] = 'Напишите, какую работу будете делать';
  if (byName && driverName.trim().isEmpty) errors['driver_name'] = 'Впишите имя того, кто работает';
  if (_badNumber(stock)) errors['fuel_stock_liters'] = 'Введите число';
  if (_badNumber(bought)) errors['fuel_bought_liters'] = 'Введите число';
  if ((toNum(bought) ?? 0) > 0 && !errors.containsKey('fuel_bought_liters')) {
    if (_badNumber(price)) {
      errors['fuel_price'] = 'Введите число';
    } else if ((toNum(price) ?? 0) <= 0) {
      errors['fuel_price'] = 'Укажите цену за литр заправки';
    }
  }
  return errors;
}

/// Тело запроса «взять технику». Пустые поля топлива не шлём; цена — только при заправке.
Map<String, dynamic> takeBody({
  required String task,
  required DateTime day,
  String object = '',
  String stock = '',
  String bought = '',
  String price = '',
  String driver = '',
  String driverName = '',
}) {
  final refuel = (toNum(bought) ?? 0) > 0;
  return {
    'task': task.trim(),
    'object': object,
    'date': isoDay(day),
    if ((toNum(stock) ?? 0) > 0) 'fuel_stock_liters': apiNumber(stock),
    if (refuel) 'fuel_bought_liters': apiNumber(bought),
    if (refuel) 'fuel_price': apiNumber(price),
    if (driver.isNotEmpty) 'driver': driver else if (driverName.trim().isNotEmpty) 'driver_name': driverName.trim(),
  };
}

// ---- Правка и удаление работы руководителем ---------------------------------------------

/// «Нет в списке» в выборе «Кто работает»: имя вписывают вручную.
const driverByNameId = '-';

/// Проверка правки работы. У сданной ([reported]) обязательны выполненная работа и моточасы.
Map<String, String> validateJobEdit({
  required bool reported,
  required String task,
  String workDone = '',
  String hours = '',
  String stock = '',
  String bought = '',
  String price = '',
  bool byName = false,
  String driverName = '',
}) {
  final errors = validateTake(task: task, stock: stock, bought: bought, price: price, byName: byName, driverName: driverName);
  if (errors.containsKey('task')) errors['task'] = 'Напишите, какая работа';
  if (reported) {
    final report = validateReport(workDone: workDone, hours: hours, stock: '', bought: '', price: '');
    for (final key in ['work_done', 'hours']) {
      if (report[key] != null) errors[key] = report[key]!;
    }
  }
  return errors;
}

/// Тело правки работы. Водителя шлём, только если его сменили; время — если поменяли его или дату
/// (чего в запросе нет, сервер не трогает). [from] и [to] — «ЧЧ:ММ».
Map<String, dynamic> jobEditBody(
  Map<String, dynamic> job, {
  required String task,
  required DateTime day,
  String object = '',
  String stock = '',
  String bought = '',
  String price = '',
  String driver = '',
  String driverName = '',
  String workDone = '',
  String hours = '',
  String from = '',
  String to = '',
  String note = '',
}) {
  final refuel = (toNum(bought) ?? 0) > 0;
  final was = '${job['driver'] ?? ''}';
  final name = driverName.trim();
  final moved = isoDay(day) != '${job['date'] ?? ''}';
  return {
    'task': task.trim(),
    'object': object,
    'date': isoDay(day),
    if (driver.isNotEmpty && driver != was) 'driver': driver,
    if (driver.isEmpty && name.isNotEmpty && (was.isNotEmpty || name != str(job['driver_name'], ''))) 'driver_name': name,
    'fuel_stock_liters': apiNumber(stock),
    'fuel_bought_liters': apiNumber(bought),
    'fuel_price': refuel ? apiNumber(price) : '0',
    if (isReported(job)) ...{
      'work_done': workDone.trim(),
      'hours': apiNumber(hours),
      if (from.isNotEmpty && (moved || from != clock(job['started_at']))) 'started_at': from,
      if (to.isNotEmpty && (moved || to != clock(job['finished_at']))) 'finished_at': to,
      'note': note.trim(),
    },
  };
}

/// Что случится при удалении работы — текст для подтверждения.
String jobDeleteText(Map<String, dynamic> job) => switch ('${job['status']}') {
      'active' => 'Техника снова станет свободной, записанное топливо вернётся в запас. Вернуть работу будет нельзя.',
      'cancelled' => 'Отменённая работа исчезнет из истории. Вернуть её будет нельзя.',
      'accepted' => 'Моточасы и топливо по ней исчезнут из сводок, путевой лист тоже удалится. Вернуть работу будет нельзя.',
      _ => 'Моточасы и топливо по ней исчезнут из сводок. Вернуть работу будет нельзя.',
    };

// ---- Покупка топлива и выданные деньги --------------------------------------------------

/// Сумма покупки: литры × цена; пока что-то не введено — ноль.
double purchaseSum(String liters, String price) => (toNum(liters) ?? 0) * (toNum(price) ?? 0);

/// Проверка покупки. Снабженец ([manager] = false) обязан выбрать выдачу и уложиться в её остаток [left].
Map<String, String> validatePurchase({
  required String liters,
  required String price,
  required bool manager,
  String advance = '',
  dynamic left,
}) {
  final errors = <String, String>{};
  final l = toNum(liters);
  if (liters.trim().isEmpty) {
    errors['liters'] = 'Укажите литры';
  } else if (l == null || l <= 0) {
    errors['liters'] = 'Введите число больше нуля';
  }
  final p = toNum(price);
  if (price.trim().isEmpty) {
    errors['price'] = 'Укажите цену за литр';
  } else if (p == null || p <= 0) {
    errors['price'] = 'Введите число больше нуля';
  }
  if (!manager) {
    if (advance.isEmpty) {
      errors['advance'] = 'Выберите, на какие деньги куплено топливо';
    } else if (errors.isEmpty && purchaseSum(liters, price) > (toNum(left) ?? 0) + 0.005) {
      errors['advance'] = 'По этой выдаче осталось ${som(left)}. Попросите выдать ещё.';
    }
  }
  return errors;
}

/// Проверка выдачи денег: кому и сколько — обязательно, литры — по желанию.
/// При правке [spent] — сколько по выдаче уже потрачено: меньше этого сумму не поставить.
Map<String, String> validateAdvance({required String recipient, required String amount, String litersPlan = '', dynamic spent}) {
  final errors = <String, String>{};
  if (recipient.isEmpty) errors['recipient'] = 'Выберите, кому выдаёте деньги';
  final a = toNum(amount);
  if (amount.trim().isEmpty) {
    errors['amount'] = 'Укажите сумму';
  } else if (a == null || a <= 0) {
    errors['amount'] = 'Введите число больше нуля';
  } else if (a + 0.005 < (toNum(spent) ?? 0)) {
    errors['amount'] = 'По выдаче уже потрачено ${som(spent)} — меньше поставить нельзя';
  }
  if (_badNumber(litersPlan)) errors['liters_plan'] = 'Введите число';
  return errors;
}

/// Выдачи, на которые можно записать покупку: открытые; снабженцу — только выданные ему.
List<Map<String, dynamic>> usableAdvances(List<Map<String, dynamic>> advances, {required bool manager}) =>
    advances.where((a) => a['closed'] != true && (manager || a['mine'] == true)).toList();

/// Подпись выдачи в списке выбора.
String advanceLabel(Map<String, dynamic> advance, {required bool manager}) =>
    manager ? '${str(advance['recipient_name'])} · ${date(advance['date'])}' : 'Выдано ${date(advance['date'])}';

/// «Куплено 120 из 200 л» или «Куплено 120 л», если план не задан.
String advanceLiters(Map<String, dynamic> advance) {
  final plan = toNum(advance['liters_plan']) ?? 0;
  final bought = number(advance['liters_bought'] ?? 0);
  return plan > 0 ? 'Куплено $bought из ${number(plan)} л' : 'Куплено $bought л';
}

/// «3 покупки».
String purchasesLabel(dynamic count) {
  final n = (toNum(count) ?? 0).round();
  return '$n ${plural(n, 'покупка', 'покупки', 'покупок')}';
}

/// Литры в журнале со знаком: «+200 л» — пришло, «−30 л» — ушло.
String signedLiters(dynamic liters) {
  final n = toNum(liters) ?? 0;
  return '${n < 0 ? '−' : '+'}${number(n.abs())} л';
}

/// Тело запроса для правки выдачи (закрыть / открыть): те же поля, что при создании.
Map<String, dynamic> advanceBody(Map<String, dynamic> advance, {required bool closed}) => {
      'date': '${advance['date'] ?? ''}',
      if (advance['recipient'] != null) 'recipient': '${advance['recipient']}',
      'amount': '${advance['amount'] ?? '0'}',
      'liters_plan': '${advance['liters_plan'] ?? '0'}',
      'note': '${advance['note'] ?? ''}',
      'closed': closed,
    };

/// Тело покупки. При правке ([edit]) выдачу шлём всегда: пустая строка снимает привязку.
Map<String, dynamic> purchaseBody({
  required DateTime day,
  required String liters,
  required String price,
  String note = '',
  String advance = '',
  bool edit = false,
}) =>
    {
      'date': isoDay(day),
      'kind': 'purchase',
      'liters': apiNumber(liters),
      'price': apiNumber(price),
      'note': note.trim(),
      if (edit || advance.isNotEmpty) 'advance': advance,
    };

/// Сколько по выдаче можно потратить на эту покупку. При правке к остатку возвращается
/// сумма самой покупки [row], если она записана на эту же выдачу.
double advanceRoom(Map<String, dynamic> advance, {Map<String, dynamic>? row}) {
  final own = row != null && '${row['advance'] ?? ''}' == '${advance['id']}' ? (toNum(row['amount']) ?? 0) : 0;
  return (toNum(advance['left']) ?? 0) + own;
}

/// Выдачи для покупки: при правке к открытым добавляется та, на которую покупка уже записана,
/// даже если её закрыли.
List<Map<String, dynamic>> purchaseAdvances(List<Map<String, dynamic>> advances, {required bool manager, Map<String, dynamic>? row}) {
  final current = '${row?['advance'] ?? ''}';
  return advances
      .where((a) => (a['closed'] != true || '${a['id']}' == current) && (manager || a['mine'] == true))
      .toList();
}

String _minus(String text) => text.replaceAll('−', '-').replaceAll('–', '-');

/// Литры корректировки для поля: со знаком, «-20», «12,5».
String signedField(dynamic value) {
  final n = toNum(value) ?? 0;
  return n < 0 ? '-${fieldNumber(-n)}' : fieldNumber(n);
}

/// Проверка корректировки запаса: литры со знаком, не ноль; причина обязательна.
Map<String, String> validateCorrection({required String liters, required String note}) {
  final errors = <String, String>{};
  final l = toNum(_minus(liters));
  if (liters.trim().isEmpty) {
    errors['liters'] = 'Укажите литры: с минусом — недостача';
  } else if (l == null || l == 0) {
    errors['liters'] = 'Введите число, не ноль';
  }
  if (note.trim().isEmpty) errors['note'] = 'Напишите причину корректировки';
  return errors;
}

/// Тело корректировки запаса: цены и выдачи у неё нет.
Map<String, dynamic> correctionBody({required DateTime day, required String liters, required String note}) => {
      'date': isoDay(day),
      'kind': 'correction',
      'liters': apiNumber(_minus(liters)),
      'note': note.trim(),
    };

/// Тело правки выдачи из формы. Получателя шлём, только если его сменили; закрытость не трогаем.
Map<String, dynamic> advanceEditBody(
  Map<String, dynamic> advance, {
  required DateTime day,
  required String recipient,
  required String amount,
  String litersPlan = '',
  String note = '',
}) =>
    {
      'date': isoDay(day),
      if (recipient.isNotEmpty && recipient != '${advance['recipient'] ?? ''}') 'recipient': recipient,
      'amount': apiNumber(amount),
      'liters_plan': apiNumber(litersPlan),
      'note': note.trim(),
      'closed': advance['closed'] == true,
    };

/// Текст подтверждения при удалении выдачи: покупки по ней остаются в запасе.
String advanceDeleteText(Map<String, dynamic> advance) {
  final head = '${str(advance['recipient_name'])}, ${som(advance['amount'])} от ${date(advance['date'])}.';
  final n = (toNum(advance['purchases']) ?? 0).round();
  if (n <= 0) return head;
  return '$head ${purchasesLabel(n)} по ней ${plural(n, 'останется', 'останутся', 'останутся')} в запасе топлива, '
      'но ${plural(n, 'потеряет', 'потеряют', 'потеряют')} связь с этой выдачей.';
}

// ---- Выходы и оплата труда ---------------------------------------------------------------

/// Кого показывать в сводке: у кого есть выходы или задана оплата.
List<Map<String, dynamic>> visibleStaff(List<Map<String, dynamic>> rows) =>
    rows.where((r) => (toNum(r['days']) ?? 0) > 0 || r['has_pay'] == true).toList();

/// Показывать ли человеку деньги: сервер их отдал и оплата задана.
bool showsEarned(Map<String, dynamic> row) => row['earned'] != null && row['has_pay'] == true;

/// «12 выходов · 86 моточасов».
String staffLine(Map<String, dynamic> row) => '${daysLabel(row['days'])} · ${hoursLabel(row['hours'])}';

/// «12 выходов · 86 моточасов · начислено 48 000 сом» — деньги только когда их можно показать.
String monthLine(Map<String, dynamic> row) =>
    [staffLine(row), if (showsEarned(row)) 'начислено ${som(row['earned'])}'].join(' · ');

String markSource(dynamic source) => source == 'fleet' ? 'По технике' : 'Отмечен вручную';

/// «7 декабря, пн».
String markDay(dynamic iso) {
  final d = parseDate(iso);
  return d == null ? '—' : DateFormat('d MMMM, EE', 'ru').format(d);
}

/// «12 × 1 500 = 18 000 сом» — выходы на ставку.
String shiftFormula(Map<String, dynamic> row) =>
    '${(toNum(row['days']) ?? 0).round()} × ${number(row['shift_rate'])} = ${som(row['shift_part'])}';

/// Тело оплаты труда: пустое поле — ноль. Оба нуля — оплата снята.
Map<String, dynamic> payBody({required String salary, required String shiftRate}) =>
    {'salary': apiNumber(salary), 'shift_rate': apiNumber(shiftRate)};

/// Оба поля пустые или нулевые: оплата труда у человека убирается.
bool payCleared({required String salary, required String shiftRate}) => (toNum(salary) ?? 0) == 0 && (toNum(shiftRate) ?? 0) == 0;

/// Проверка оплаты труда: оба поля по желанию, но числом и не меньше нуля.
Map<String, String> validatePay({required String salary, required String shiftRate}) => {
      if (_badNumber(salary)) 'salary': 'Введите число',
      if (_badNumber(shiftRate)) 'shift_rate': 'Введите число',
    };
