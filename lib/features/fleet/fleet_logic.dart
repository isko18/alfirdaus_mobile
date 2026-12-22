import '../../core/format.dart';
import '../../core/photo_strip.dart';
import '../../core/widgets.dart';
import '../works/work_field_logic.dart' show mediaUrl;

/// Правила и форматы раздела «Спецтехника» — без виджетов, чтобы проверять тестами.

const fleetBase = '/api/tender/fleet';

Tone fleetTone(dynamic tone) => switch ('$tone') {
      'success' => Tone.good,
      'warning' => Tone.warning,
      'danger' => Tone.danger,
      'info' => Tone.info,
      _ => Tone.neutral,
    };

/// Водитель или снабженец топлива без других прав: его рабочий экран — спецтехника,
/// остальное ему не открыто.
bool isDriverOnly(Map<String, dynamic> profile) {
  final role = '${profile['role'] ?? ''}';
  if (role == 'owner' || role == 'admin' || profile['is_superuser'] == true) return false;
  return (profile['can_drive_equipment'] == true || profile['can_supply_fuel'] == true) &&
      profile['can_view_tenders'] != true &&
      profile['can_accept_equipment'] != true;
}

/// Есть ли человеку что делать в спецтехнике.
bool canUseFleet(Map<String, dynamic> profile) {
  final role = '${profile['role'] ?? ''}';
  if (role == 'owner' || role == 'admin' || profile['is_superuser'] == true) return true;
  return profile['can_drive_equipment'] == true ||
      profile['can_supply_fuel'] == true ||
      profile['can_accept_equipment'] == true ||
      profile['can_view_tenders'] == true;
}

/// «08:15» из времени сервера (показываем по часам телефона).
String clock(dynamic iso) {
  final d = parseDate(iso);
  if (d == null) return '';
  return '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';
}

/// «08:15 – 17:40»; без окончания — «с 08:15».
String timeRange(Map<String, dynamic> job) {
  final from = clock(job['started_at']);
  final to = clock(job['finished_at']);
  if (from.isNotEmpty && to.isNotEmpty) return '$from – $to';
  return from.isEmpty ? '' : 'с $from';
}

/// Часы между «ЧЧ:ММ» и «ЧЧ:ММ»; окончание раньше начала — смена через полночь.
double? hoursBetween(String from, String to) {
  int? parse(String text) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch(text.trim());
    if (m == null) return null;
    final h = int.parse(m.group(1)!);
    final min = int.parse(m.group(2)!);
    return h < 24 && min < 60 ? h * 60 + min : null;
  }

  final a = parse(from);
  final b = parse(to);
  if (a == null || b == null) return null;
  final minutes = b >= a ? b - a : b + 24 * 60 - a;
  return (minutes / 6).round() / 10;
}

/// Сумма без копеек: в списках и сводке копейки только шумят.
String som(dynamic value) {
  final n = toNum(value);
  return n == null ? '—' : money(n.round());
}

bool _has(dynamic value) => (toNum(value) ?? 0) != 0;

/// Отчёт сдан: есть что показать по часам и топливу.
bool isReported(Map<String, dynamic> job) => job['status'] != 'active' && job['status'] != 'cancelled';

/// Фото работы: `{id, name, url}` с полным адресом. Сервер без списка `photos`
/// знает одно фото — признак `has_photo` и адрес `…/photo/`.
List<Map<String, dynamic>> jobPhotos(Map<String, dynamic> job) {
  final base = '$fleetBase/jobs/${job['id']}';
  final raw = job['photos'];
  if (raw is! List) {
    return [
      if (job['has_photo'] == true) {'id': 'main', 'name': '', 'url': mediaUrl('$base/photo/')},
    ];
  }
  return [
    for (final row in raw.whereType<Map>())
      if ('${row['id'] ?? ''}'.isNotEmpty || '${row['url'] ?? ''}'.isNotEmpty)
        {
          'id': '${row['id'] ?? ''}',
          'name': '${row['name'] ?? ''}',
          'url': mediaUrl('${row['url'] ?? ''}'.isNotEmpty
              ? row['url']
              : (row['id'] == 'main' ? '$base/photo/' : '$base/photos/${row['id']}/')),
        },
  ];
}

/// Водитель дополняет и убирает фото, пока работа ждёт приёмки или отчёт вернули.
bool canChangeJobPhotos(Map<String, dynamic> job) {
  if (job['can_add_photos'] is bool) return job['can_add_photos'] == true;
  return job['mine'] == true && (job['status'] == 'review' || job['status'] == 'returned');
}

/// Сколько ещё фото можно приложить к работе.
int jobPhotoRoom(Map<String, dynamic> job) => kMaxPhotos - jobPhotos(job).length;

/// «из запаса 30 л · заправка 40 л».
String fuelParts(Map<String, dynamic> job) => [
      if (_has(job['fuel_stock_liters'])) 'из запаса ${number(job['fuel_stock_liters'])} л',
      if (_has(job['fuel_bought_liters'])) 'заправка ${number(job['fuel_bought_liters'])} л',
    ].join(' · ');

/// «8 ч · 95 л · 6 699 сом» — итог работы одной строкой.
String jobTotals(Map<String, dynamic> job) {
  if (!isReported(job)) return '';
  return [
    '${number(job['hours'], digits: 1)} ч',
    if (_has(job['fuel_liters'])) '${number(job['fuel_liters'])} л',
    if (_has(job['fuel_cost'])) som(job['fuel_cost']),
  ].join(' · ');
}

/// Кто принял работу или вернул отчёт.
String decisionText(Map<String, dynamic> job) {
  final who = str(job['decided_by_name'], '');
  if (who.isEmpty) return '';
  if (job['status'] == 'accepted') return 'Принял $who, ${date(job['decided_at'])}';
  if (job['status'] == 'returned') return 'Вернул $who, ${date(job['decided_at'])}';
  return '';
}

/// Строка под названием техники: вид, номер, объект.
String unitLine(Map<String, dynamic> unit) =>
    [str(unit['category'], ''), str(unit['reg_number'], ''), str(unit['object_name'], '')].where((s) => s.isNotEmpty).join(' · ');

String ownershipLabel(dynamic ownership) => ownership == 'rent' ? 'В аренде' : 'Собственная';

/// Число из поля для API: «12,5» → «12.5»; пусто — «0».
String apiNumber(String text) {
  final t = text.replaceAll(RegExp(r'\s'), '').replaceAll(',', '.');
  return t.isEmpty ? '0' : t;
}

/// Проверка отчёта перед отправкой: поле → текст ошибки (как на сервере).
Map<String, String> validateReport({
  required String workDone,
  required String hours,
  required String stock,
  required String bought,
  required String price,
}) {
  final errors = <String, String>{};
  if (workDone.trim().isEmpty) errors['work_done'] = 'Напишите, какую работу выполнили';
  final h = toNum(hours);
  if (hours.trim().isEmpty) {
    errors['hours'] = 'Укажите моточасы за работу';
  } else if (h == null || h <= 0) {
    errors['hours'] = 'Введите число больше нуля';
  } else if (h > 24) {
    errors['hours'] = 'За одну работу не больше 24 моточасов';
  }
  for (final entry in {'fuel_stock_liters': stock, 'fuel_bought_liters': bought, 'fuel_price': price}.entries) {
    if (entry.value.trim().isNotEmpty && (toNum(entry.value) == null || toNum(entry.value)! < 0)) {
      errors[entry.key] = 'Введите число';
    }
  }
  if ((toNum(bought) ?? 0) > 0 && (toNum(price) ?? 0) <= 0 && !errors.containsKey('fuel_price')) {
    errors['fuel_price'] = 'Укажите цену за литр заправки';
  }
  return errors;
}
