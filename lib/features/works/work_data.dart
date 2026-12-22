import '../../core/format.dart';
import '../../core/widgets.dart';

/// Статусы работы — те же подписи, что в веб-версии (раздел «Строительные работы»).
const workStatusLabels = <String, String>{
  'draft': 'Черновик',
  'planned': 'Запланировано',
  'in_progress': 'В работе',
  'waiting_materials': 'Ожидает материалы',
  'paused': 'Приостановлено',
  'pending_approval': 'На проверке',
  'rework': 'На доработке',
  'handed_over': 'Сдана',
  'completed': 'Завершено',
  'cancelled': 'Отменено',
};

/// Отбор по статусу чипами — порядок как в полосе статусов веба.
const workStatusFilters = <(String, String)>[
  ('', 'Все'),
  ('in_progress', 'В работе'),
  ('planned', 'Запланировано'),
  ('pending_approval', 'На проверке'),
  ('rework', 'На доработке'),
  ('paused', 'Приостановлены'),
  ('waiting_materials', 'Ждут материалы'),
  ('handed_over', 'Сданы'),
  ('completed', 'Завершены'),
  ('draft', 'Черновики'),
  ('cancelled', 'Отменены'),
];

String workStatusLabel(dynamic status) => workStatusLabels['$status'] ?? str(status);

Tone workStatusTone(dynamic status) => switch ('$status') {
      'in_progress' => Tone.info,
      'pending_approval' => Tone.info,
      'planned' || 'waiting_materials' => Tone.warning,
      'rework' || 'cancelled' => Tone.danger,
      'handed_over' || 'completed' => Tone.good,
      _ => Tone.neutral,
    };

/// Работа закрыта — действия по ней не предлагаем.
bool workClosed(Map<String, dynamic> entry) =>
    const ['completed', 'cancelled'].contains('${entry['work_status']}');

/// Работу делает субподрядчик? У записей, заведённых до появления отметки, поле
/// `executor_kind` пустое — тогда судим как раньше: субподрядчик указан, значит, делает он.
bool workBySubcontractor(Map<String, dynamic> entry) {
  final kind = '${entry['executor_kind'] ?? ''}';
  if (kind == 'subcontractor') return true;
  if (kind == 'company') return false;
  return entry['contractor'] != null || str(entry['contractor_name'], '').isNotEmpty;
}

/// Кто делает: подпись сервера (`executor_kind_display`), а если её нет —
/// «Субподрядчик» или «Своими силами». Имя субподрядчика и бригада — рядом.
String workDoer(Map<String, dynamic> entry) {
  final sub = workBySubcontractor(entry);
  final label = str(entry['executor_kind_display'], sub ? 'Субподрядчик' : 'Своими силами');
  final name = str(sub ? entry['contractor_name'] : entry['crew_name'], '');
  if (name.isEmpty) return label;
  return sub ? '$label: $name' : '$label · $name';
}

/// Сумма договора: по АВР — плановая оценка; ноль/пусто — «цена не указана».
String workAmount(Map<String, dynamic> entry) {
  final avr = entry['avr'];
  if (avr is Map) {
    final estimate = toNum(avr['estimate']) ?? 0;
    return estimate > 0 ? 'по АВР, около ${money(estimate)}' : 'по АВР';
  }
  final amount = toNum(entry['contract_amount']) ?? 0;
  return amount > 0 ? money(amount) : 'цена не указана';
}

/// Сроки работы: «01.12.2026 — 20.12.2026» или «не заданы».
String workTerm(Map<String, dynamic> entry) {
  final start = entry['contract_term_start'];
  final end = entry['contract_term_end'];
  if (start == null && end == null) return 'не указаны';
  return '${start == null ? '…' : date(start)} — ${end == null ? '…' : date(end)}';
}

/// Сводный объём: «Принято 40 из 120 м²» по позициям с объёмом.
String itemVolume(Map<String, dynamic> item) {
  final qty = item['quantity'];
  if (qty == null || '$qty'.isEmpty) return '';
  final unit = str(item['unit'], '');
  final accepted = number(item['accepted_quantity'] ?? 0, digits: 3);
  final pct = toNum(item['progress_percent']);
  return 'Принято $accepted из ${number(qty, digits: 3)}${unit.isEmpty ? '' : ' $unit'}'
      '${pct == null ? '' : ' · ${pct.toStringAsFixed(0)}%'}';
}

List<Map<String, dynamic>> mapList(dynamic raw) =>
    raw is List ? raw.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : const [];

/// Голоса приёмки: решение по-русски и тон.
String decisionLabel(dynamic decision) => switch ('$decision') {
      'approved' => 'Принял',
      'rejected' => 'Вернул на доработку',
      _ => 'Ждём решения',
    };

Tone decisionTone(dynamic decision) => switch ('$decision') {
      'approved' => Tone.good,
      'rejected' => Tone.danger,
      _ => Tone.warning,
    };

/// Число из поля ввода: «12,5» → «12.5»; пусто — null.
String? decimalText(String raw) {
  final text = raw.replaceAll(' ', '').replaceAll(',', '.').trim();
  if (text.isEmpty) return null;
  return double.tryParse(text) == null ? null : text;
}

/// Строка состава новой работы: название и — по желанию — объём, единица, цена.
typedef WorkItemDraft = ({String name, String quantity, String unit, String price});

/// Что мешает завести работу. В «простом режиме» сервер требует только название;
/// объём и цену проверяем, лишь когда их ввели.
String? workCreateProblem({
  required String object,
  required String title,
  List<WorkItemDraft> items = const [],
  DateTime? start,
  DateTime? end,
}) {
  if (object.isEmpty) return 'Выберите объект.';
  if (title.trim().isEmpty) return 'Напишите название работы.';
  for (final row in items) {
    final name = row.name.trim();
    final blank = name.isEmpty && row.quantity.trim().isEmpty && row.unit.trim().isEmpty && row.price.trim().isEmpty;
    if (blank) continue;
    if (name.isEmpty) return 'Напишите название у каждой строки состава.';
    if (row.quantity.trim().isNotEmpty && (toNum(decimalText(row.quantity)) ?? -1) < 0) {
      return 'Объём у строки «$name» — не число.';
    }
    if (row.price.trim().isNotEmpty && (toNum(decimalText(row.price)) ?? -1) < 0) {
      return 'Цена у строки «$name» — не число.';
    }
  }
  if (start != null && end != null && end.isBefore(start)) return 'Окончание раньше начала.';
  return null;
}

String? _isoDay(DateTime? d) => d == null
    ? null
    : '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Тело `POST work-entries/` для «простого режима»: название, кто делает
/// (`executor_kind`), остальное — если заполнили. Этап и смету не шлём вовсе.
Map<String, dynamic> workCreateBody({
  required String object,
  required String title,
  required bool subcontractor,
  String contractor = '',
  String description = '',
  DateTime? start,
  DateTime? end,
  List<WorkItemDraft> items = const [],
  DateTime? today,
}) {
  final from = _isoDay(start);
  final to = _isoDay(end);
  final now = _isoDay(today ?? DateTime.now())!;
  final named = items.where((row) => row.name.trim().isNotEmpty).toList();
  return {
    'residential_complex': object,
    'title': title.trim(),
    'executor_kind': subcontractor ? 'subcontractor' : 'company',
    // «Своими силами» — субподрядчика у работы нет (сервер снял бы его и сам).
    'contractor': subcontractor && contractor.isNotEmpty ? contractor : null,
    'category': 'note',
    'work_status': 'planned',
    'payment_mode': 'cash',
    'by_avr': false,
    'description': description.trim(),
    'contract_term_start': from,
    'contract_term_end': to,
    if (from != null && from.compareTo(now) <= 0) 'occurred_at': from,
    'items': [
      for (var i = 0; i < named.length; i++)
        {
          'name': named[i].name.trim(),
          'quantity': decimalText(named[i].quantity),
          'unit': named[i].unit.trim(),
          'unit_price': decimalText(named[i].price),
          // Сумма строки = объём × цена; чего-то нет — сумму не шлём,
          // сумму договора сервер тогда оставит пустой.
          if (_lineAmount(named[i]) != null) 'amount': _lineAmount(named[i]),
          'term_start': from,
          'term_end': to,
          'order': i,
        },
    ],
  };
}

String? _lineAmount(WorkItemDraft row) {
  final qty = toNum(decimalText(row.quantity));
  final price = toNum(decimalText(row.price));
  if (qty == null || price == null) return null;
  return ((qty * price * 100).round() / 100).toStringAsFixed(2);
}
