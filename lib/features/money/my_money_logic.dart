import '../../core/format.dart';
import '../../core/widgets.dart';
import '../works/work_field_logic.dart' show mediaUrl;

/// «Мои деньги» — разбор карточки `employee-money/me/` и сборка запросов.
/// Без виджетов: то же самое проверяют тесты.

/// Вкладки карточки — те же и в том же порядке, что в веб-версии.
const moneyTabs = <(String, String)>[
  ('account', 'Счёт'),
  ('payouts', 'Авансы и выплаты'),
  ('requests', 'Заявки на аванс'),
  ('salary', 'Зарплата'),
  ('expenses', 'Прочие расходы'),
];

/// Что просят в заявке — коды и подписи сервера (`AdvanceRequest.Kind`).
const advanceKinds = <(String, String, String)>[
  ('salary_advance', 'Аванс по зарплате', 'Аванс вычтут из зарплаты за месяц.'),
  ('expense_money', 'Деньги на расходы', 'Деньги придут на ваш счёт — на закупки и расходы по работе.'),
];

/// Показатель плитки: подпись, значение и тон.
typedef MoneyFigure = ({String label, String value, Tone tone});

/// Счёт словами. Минус на счёте — не «−900», а «Компания должна вам 900»:
/// по одному знаку не понять, кто кому должен.
MoneyFigure walletFigure(Map<String, dynamic> wallet) {
  final balance = toNum(wallet['balance']) ?? 0;
  if (balance < 0) {
    final owes = toNum(wallet['company_owes']) ?? 0;
    return (label: 'Компания должна вам', value: money(owes > 0 ? owes : -balance), tone: Tone.warning);
  }
  return (label: 'На счёте', value: money(balance), tone: Tone.neutral);
}

/// «На счёте 4 100 сом» / «Компания должна вам 900 сом» — одной строкой.
String walletText(Map<String, dynamic> wallet) {
  final figure = walletFigure(wallet);
  return '${figure.label} ${figure.value}';
}

/// Из чего сложился счёт: получено, потрачено и — если было — возвращено в кассу.
String walletBreakdown(Map<String, dynamic> wallet) => [
      'получено ${money(wallet['received'] ?? 0)}',
      'потрачено ${money(wallet['spent'] ?? 0)}',
      if ((toNum(wallet['returned']) ?? 0) > 0) 'возвращено ${money(wallet['returned'])}',
    ].join(' · ');

const _months = [
  'Январь', 'Февраль', 'Март', 'Апрель', 'Май', 'Июнь',
  'Июль', 'Август', 'Сентябрь', 'Октябрь', 'Ноябрь', 'Декабрь',
];

/// «2026-12» → «Декабрь 2026».
String monthLabel(dynamic month) {
  final parts = '$month'.split('-');
  final y = parts.isNotEmpty ? int.tryParse(parts[0]) : null;
  final m = parts.length > 1 ? int.tryParse(parts[1]) : null;
  if (y == null || m == null || m < 1 || m > 12) return str(month, '');
  return '${_months[m - 1]} $y';
}

/// «2026-12» + сдвиг в месяцах.
String shiftMonth(String month, int delta) {
  final parts = month.split('-');
  final d = DateTime(int.parse(parts[0]), int.parse(parts[1]) + delta, 1);
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';
}

String monthOf(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}';

/// Зарплата за месяц словами: к выплате, переплата или просто «выплачено», когда
/// табеля нет (начисленное тогда неизвестно — `available: false`).
MoneyFigure salaryFigure(Map<String, dynamic> salary) {
  final period = monthLabel(salary['month']).toLowerCase();
  final balance = salaryToPay(salary);
  if (salary['available'] != true || balance == null) {
    return (label: 'Выплачено зарплаты за $period', value: money(salary['paid'] ?? 0), tone: Tone.neutral);
  }
  if (balance < 0) return (label: 'Переплата по зарплате за $period', value: money(-balance), tone: Tone.warning);
  return (label: 'Зарплата к выплате за $period', value: money(balance), tone: Tone.neutral);
}

/// Сколько ещё получит за месяц: `to_pay` нового сервера, у старого — `balance`.
/// null — начисленное неизвестно (табель не ведётся).
double? salaryToPay(Map<String, dynamic> salary) => toNum(salary['to_pay']) ?? toNum(salary['balance']);

/// Строка блока зарплаты: подпись, значение и пояснение мелким шрифтом под значением.
typedef SalaryLine = ({String label, String value, String hint});

/// Блок зарплаты за месяц: начислено, авансы, выплачено и сколько ещё получит.
/// Старый сервер авансы отдельно не считает (`advances` / `paid_salary` нет) — тогда
/// прежние три строки: начислено, выплачено, к выплате. Табеля нет — без начисленного.
/// [current] — текущий месяц «ГГГГ-ММ»: «в этом месяце» пишем только про него.
List<SalaryLine> salaryLines(Map<String, dynamic> salary, {String? current}) {
  final available = salary['available'] == true;
  final earned = toNum(salary['earned']);
  final advances = toNum(salary['advances']);
  final paidSalary = toNum(salary['paid_salary']);
  final toPay = salaryToPay(salary);
  SalaryLine line(String label, dynamic value, [String hint = '']) => (label: label, value: money(value), hint: hint);

  if (advances == null || paidSalary == null) {
    return [
      if (available) line('Начислено', earned ?? 0),
      line('Выплачено', salary['paid'] ?? 0),
      if (available && toPay != null) line(toPay < 0 ? 'Переплата' : 'К выплате', toPay.abs()),
    ];
  }
  final self = toNum(salary['self_advances']) ?? 0;
  final thisMonth = '${salary['month']}' == (current ?? monthOf(DateTime.now()));
  return [
    if (available && earned != null) line('Начислено за месяц', earned),
    line('Авансы', advances, self > 0 ? 'в т.ч. взято самостоятельно: ${money(self)}' : ''),
    line('Выплачено', paidSalary),
    if (available && toPay != null)
      line(toPay < 0 ? 'Переплата' : (thisMonth ? 'К получению в этом месяце' : 'К получению за месяц'), toPay.abs()),
  ];
}

// ---------- Аванс из своего счёта ----------

const selfAdvanceLabel = 'Аванс из своего счёта';

/// Сколько можно взять авансом самому: деньги на своём счёте, если руководство это
/// разрешило (`self_advance.enabled`). Нельзя или нечего — 0.
double selfAdvanceAvailable(Map<String, dynamic> card) {
  final self = card['self_advance'];
  if (self is! Map || self['enabled'] != true) return 0;
  final available = toNum(self['available']) ?? 0;
  return available > 0 ? available : 0;
}

/// Кнопку «Взять аванс» показываем, только когда брать разрешено и есть что.
bool canSelfAdvance(Map<String, dynamic> card) => selfAdvanceAvailable(card) > 0;

String selfAdvanceHint(num available) =>
    'На вашем счёте ${money(available)}. Аванс спишется со счёта и зачтётся в зарплату.';

String? selfAdvanceProblem({required String amount, required num available}) {
  if (amount.trim().isEmpty) return 'Укажите сумму.';
  final text = amountText(amount);
  if (text == null) return 'Сумма должна быть больше нуля.';
  // Сравниваем в копейках: «4100,50» и 4100.5 — одно и то же.
  if ((double.parse(text) * 100).round() > (available * 100).round()) {
    return 'На счёте только ${money(available)} — больше взять нельзя.';
  }
  return null;
}

/// Вся доступная сумма для поля ввода: «4100» или «4100,50».
String selfAdvanceAll(num available) =>
    available == available.roundToDouble() ? '${available.round()}' : available.toStringAsFixed(2).replaceAll('.', ',');

/// Тело `POST employee-money/me/self-advance/`.
Map<String, dynamic> selfAdvanceBody({required String amount, String comment = ''}) => {
      'amount': amountText(amount) ?? amount.trim(),
      if (comment.trim().isNotEmpty) 'comment': comment.trim(),
    };

bool _isSelfAdvance(Map<String, dynamic> row) =>
    row['is_self_advance'] == true || '${row['kind']}' == 'self_advance' || '${row['type']}' == 'self_advance';

/// Название выплаты в списке: свой аванс подписываем сами, остальное — словами сервера.
String payoutTitle(Map<String, dynamic> row) =>
    _isSelfAdvance(row) ? selfAdvanceLabel : str(row['kind_display'], 'Выплата');

/// Название строки выписки по счёту.
String ledgerTitle(Map<String, dynamic> row) => _isSelfAdvance(row) ? selfAdvanceLabel : str(row['title']);

// ---------- Статья расхода (ДДС) ----------

/// Статьи расхода из `meta.expense_items`: дочерние уже названы «Раздел — статья».
List<Map<String, dynamic>> expenseItems(Map<String, dynamic> meta) {
  final raw = meta['expense_items'];
  if (raw is! List) return const [];
  return raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList();
}

/// Поле статьи в форме: нужно, если сервер её требует или хотя бы есть из чего выбрать.
bool expenseItemShown({required bool required, required List<Map<String, dynamic>> items}) =>
    required || items.isNotEmpty;

/// Статья обязательна у прочего расхода; расходу по закупке сервер ставит «Материалы» сам.
bool expenseItemNeeded({required bool required, required String procurement}) => required && procurement.isEmpty;

String? expenseItemProblem({required bool required, required String item, required String procurement}) =>
    expenseItemNeeded(required: required, procurement: procurement) && item.isEmpty ? 'Выберите статью расхода' : null;

/// Статья расхода строки — `cash_flow_item: {id, name}`; нет — пусто.
String expenseItemName(Map<String, dynamic> row) =>
    row['cash_flow_item'] is Map ? str((row['cash_flow_item'] as Map)['name'], '') : '';

/// Заявка: ждёт — жёлтая, одобрена — синяя, выдана — зелёная, отклонена — красная.
Tone requestTone(dynamic status) => switch ('$status') {
      'pending' => Tone.warning,
      'approved' => Tone.info,
      'paid' => Tone.good,
      'rejected' => Tone.danger,
      _ => Tone.neutral,
    };

const _requestLabels = {
  'pending': 'Ждёт решения',
  'approved': 'Одобрена',
  'paid': 'Выдана',
  'rejected': 'Отклонена',
  'cancelled': 'Отменена',
};

String requestStatusLabel(Map<String, dynamic> row) =>
    str(row['status_display'], _requestLabels['${row['status']}'] ?? str(row['status']));

Tone expenseTone(dynamic status) => switch ('$status') {
      'pending' => Tone.warning,
      'approved' => Tone.good,
      'rejected' => Tone.danger,
      _ => Tone.neutral,
    };

const _expenseLabels = {'pending': 'На проверке', 'approved': 'Принят', 'rejected': 'Отклонён'};

String expenseStatusLabel(Map<String, dynamic> row) =>
    str(row['status_display'], _expenseLabels['${row['status']}'] ?? str(row['status']));

/// Свою заявку отменяют, пока по ней нет решения — право говорит сервер (`can.cancel`).
bool requestCanCancel(Map<String, dynamic> row) => row['can'] is Map && (row['can'] as Map)['cancel'] == true;

/// Строка выписки со знаком: «+5 000 сом» — пришло на счёт, «−1 200 сом» — ушло.
String ledgerAmount(Map<String, dynamic> row) {
  final income = toNum(row['amount_in']);
  if (income != null) return '+${money(income)}';
  return '−${money(row['amount_out'] ?? 0)}';
}

bool ledgerIncome(Map<String, dynamic> row) => toNum(row['amount_in']) != null;

/// К чему отнесён расход: объект, работа, закупка — что указано.
String expensePlace(Map<String, dynamic> row) => [
      str(row['residential_complex_name'], ''),
      str(row['work_entry_title'], ''),
      str(row['procurement_title'], ''),
    ].where((s) => s.isNotEmpty).join(' · ');

/// Сумма из поля ввода: «1 200,5» → «1200.50»; пусто, не число или не больше нуля — null.
String? amountText(String raw) {
  final n = toNum(raw.trim());
  if (n == null || n <= 0 || !n.isFinite) return null;
  return n.toStringAsFixed(2);
}

/// Пункты выбора из `employee-money/meta/` по выбранному объекту: работа или закупка
/// чужого объекта в списке только мешала бы. Объект не выбран — показываем все.
List<Map<String, dynamic>> ofObject(List<Map<String, dynamic>> rows, String objectId) =>
    objectId.isEmpty ? rows : rows.where((row) => '${row['residential_complex']}' == objectId).toList();

String? expenseProblem({required String title, required String amount, required DateTime day, DateTime? today}) {
  if (title.trim().isEmpty) return 'Напишите, на что потрачено.';
  if (amount.trim().isEmpty) return 'Укажите сумму.';
  if (amountText(amount) == null) return 'Сумма должна быть больше нуля.';
  final now = today ?? DateTime.now();
  if (DateTime(day.year, day.month, day.day).isAfter(DateTime(now.year, now.month, now.day))) {
    return 'Дата не может быть в будущем.';
  }
  return null;
}

String _iso(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Поля `POST employee-money/expenses/`. Объект, работу и закупку шлём, только если
/// выбрали: с закупкой сервер считает расход оплатой закупки, без неё — прочим.
/// Строки подходят и для JSON, и для multipart (когда приложены фото чека — файлы `photos`).
Map<String, String> expenseFields({
  required String title,
  required String amount,
  required DateTime day,
  String object = '',
  String work = '',
  String procurement = '',
  String item = '',
  String comment = '',
}) =>
    {
      'title': title.trim(),
      'amount': amountText(amount) ?? amount.trim(),
      'date': _iso(day),
      if (object.isNotEmpty) 'residential_complex': object,
      if (work.isNotEmpty) 'work_entry': work,
      if (procurement.isNotEmpty) 'procurement': procurement,
      if (item.isNotEmpty) 'cash_flow_item': item,
      if (comment.trim().isNotEmpty) 'comment': comment.trim(),
    };

/// Адреса фото чека. Новый сервер отдаёт список `photos`, старый — одно `photo`.
List<String> expensePhotos(Map<String, dynamic> row) {
  final raw = row['photos'];
  final urls = <String>[
    if (raw is List)
      for (final photo in raw)
        if (photo is Map && str(photo['url'], '').isNotEmpty)
          mediaUrl(photo['url'])
        else if (photo is String && photo.trim().isNotEmpty)
          mediaUrl(photo.trim()),
  ];
  if (urls.isEmpty && str(row['photo'], '').isNotEmpty) urls.add(mediaUrl(row['photo']));
  return urls;
}

String? advanceProblem({required String amount}) {
  if (amount.trim().isEmpty) return 'Укажите сумму.';
  if (amountText(amount) == null) return 'Сумма должна быть больше нуля.';
  return null;
}

/// Тело `POST employee-money/requests/`: что нужно (`kind`), сколько и зачем (`comment`).
Map<String, dynamic> advanceBody({required String kind, required String amount, String reason = ''}) => {
      'kind': kind,
      'amount': amountText(amount) ?? amount.trim(),
      'comment': reason.trim(),
    };
