import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/widgets.dart';
import 'work_data.dart';

/// Объёмы и замечания по работе — разбор ответов сервера и сборка запросов.
/// Без виджетов: то же самое проверяют тесты.

/// Ответ `GET work-entries/<id>/volumes/`: отчёты за дни, права и список правил.
class VolumesData {
  VolumesData(dynamic data)
      : rows = mapList(data is Map ? data['results'] : data),
        canAdd = data is Map && data['can_add'] == true,
        canAddRemark = data is Map && data['can_add_remark'] == true,
        rules = mapList(data is Map ? data['rules'] : null)
            .where((rule) => str(rule['key'], '').isNotEmpty)
            .toList();

  final List<Map<String, dynamic>> rows;

  /// Объём добавляет тот, кто работу делает; в закрытую работу — никто.
  final bool canAdd;

  /// Замечание к объёму пишет принимающая сторона.
  final bool canAddRemark;

  /// Правила для галочек формы: `{key, label}` в порядке сервера. Подписи у себя не держим.
  final List<Map<String, dynamic>> rules;
}

/// Ответ `GET work-entries/<id>/remarks/`: замечания к работе и к её объёмам.
class RemarksData {
  RemarksData(dynamic data)
      : rows = mapList(data is Map ? data['results'] : data),
        canAdd = data is Map && data['can_add'] == true,
        _openCount = data is Map ? toNum(data['open_count'])?.toInt() : null;

  final List<Map<String, dynamic>> rows;
  final bool canAdd;
  final int? _openCount;

  /// Сколько не устранено: число сервера, а без него — считаем сами.
  int get openCount => _openCount ?? rows.where(remarkOpen).length;
}

bool remarkOpen(Map<String, dynamic> remark) => '${remark['status']}' != 'fixed';

String remarkStatusLabel(Map<String, dynamic> remark) =>
    str(remark['status_display'], remarkOpen(remark) ? 'Открыто' : 'Устранено');

Tone remarkTone(Map<String, dynamic> remark) => remarkOpen(remark) ? Tone.danger : Tone.good;

/// Кнопку «Отметить исправленным» показываем принимающему и только у открытого замечания.
bool remarkCanFix(Map<String, dynamic> remark) => remark['can_fix'] == true && remarkOpen(remark);

/// К чему замечание: к объёму («07.12.2026 · Кладка») или к работе целиком.
String remarkTarget(Map<String, dynamic> remark) {
  final label = str(remark['volume_label'], '');
  if (label.isNotEmpty) return 'К объёму: $label';
  return remark['volume'] == null ? 'К работе' : 'К объёму';
}

/// Кто и когда написал, кто и когда закрыл — строкой под текстом замечания.
String remarkMeta(Map<String, dynamic> remark) {
  final author = str(remark['author_name'], '');
  final parts = <String>[
    [if (author.isNotEmpty) author, if (remark['created_at'] != null) dateTime(remark['created_at'])].join(' · '),
  ];
  if (!remarkOpen(remark) && remark['fixed_at'] != null) {
    final by = str(remark['fixed_by_name'], '');
    parts.add('Устранено ${date(remark['fixed_at'])}${by.isEmpty ? '' : ' — подтвердил $by'}');
  }
  return parts.where((s) => s.isNotEmpty).join('\n');
}

/// Тело `POST work-entries/<id>/remarks/`: текст и — для замечания к объёму — его id.
Map<String, dynamic> remarkBody(String text, {String? volumeId}) => {
      'text': text.trim(),
      if (volumeId != null && volumeId.isNotEmpty) 'volume': volumeId,
    };

/// Тело `PATCH work-remarks/<id>/`: устранено или снова открыто.
Map<String, dynamic> remarkStatusBody({required bool fixed}) => {'status': fixed ? 'fixed' : 'open'};

// ---------- Объёмы ----------

/// «12,5 м³» — количество с единицей; количества нет — пусто.
String volumeAmount(Map<String, dynamic> volume) {
  final qty = volume['quantity'];
  if (qty == null || '$qty'.trim().isEmpty) return '';
  final unit = str(volume['unit'], '');
  return '${number(qty, digits: 3)}${unit.isEmpty ? '' : ' $unit'}';
}

/// Правила объёма: `{key, label, checked}` в порядке сервера.
List<Map<String, dynamic>> volumeRules(Map<String, dynamic> volume) => mapList(volume['rules']);

/// Адреса фото объёма (сервер отдаёт полные, но относительные тоже поймём).
List<String> volumePhotos(Map<String, dynamic> volume) => [
      for (final photo in mapList(volume['photos']))
        if (str(photo['url'], '').isNotEmpty) mediaUrl(photo['url']),
    ];

/// Кто записал объём: имя, для субподрядчика — с пометкой, и время записи.
String volumeAuthor(Map<String, dynamic> volume) {
  final name = str(volume['author_name'], '');
  final who = '${volume['author_kind']}' == 'contractor'
      ? (name.isEmpty ? 'Субподрядчик' : 'Субподрядчик: $name')
      : name;
  return [if (who.isNotEmpty) who, if (volume['created_at'] != null) dateTime(volume['created_at'])].join(' · ');
}

/// Полный адрес файла: сервер может отдать и путь от корня.
String mediaUrl(dynamic url) {
  final text = '${url ?? ''}';
  if (text.startsWith('http')) return text;
  return '$kBaseUrl${text.startsWith('/') ? '' : '/'}$text';
}

/// Токен шлём только своему серверу: фото может лежать и на стороннем хранилище.
bool sameHostAsApi(String url) => Uri.tryParse(url)?.host == Uri.parse(kBaseUrl).host;

/// Дата `YYYY-MM-DD` для API.
String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Что мешает сохранить объём — те же проверки, что на сервере: дата не из будущего,
/// наименование обязательно, количество — неотрицательное число.
String? volumeProblem({required DateTime day, required String name, String quantity = '', DateTime? today}) {
  final now = today ?? DateTime.now();
  if (DateTime(day.year, day.month, day.day).isAfter(DateTime(now.year, now.month, now.day))) {
    return 'Дата не может быть в будущем.';
  }
  if (name.trim().isEmpty) return 'Укажите наименование.';
  if (name.trim().length > 255) return 'Наименование — не длиннее 255 символов.';
  if (quantity.trim().isNotEmpty) {
    final value = toNum(decimalText(quantity));
    if (value == null) return 'Количество — число.';
    if (value < 0) return 'Количество не может быть отрицательным.';
  }
  return null;
}

/// Поля multipart для `POST work-entries/<id>/volumes/`. Правила — отдельными полями
/// `rule_<key>` = true|false по списку сервера: вложенного объекта в multipart нет.
/// Пустые количество, единицу и комментарий не шлём. Фото идут файлами `photos`.
Map<String, String> volumeFields({
  required DateTime day,
  required String name,
  String quantity = '',
  String unit = '',
  String note = '',
  List<Map<String, dynamic>> rules = const [],
  Set<String> checked = const {},
}) {
  final qty = decimalText(quantity);
  return {
    'date': isoDate(day),
    'name': name.trim(),
    'quantity': ?qty,
    if (unit.trim().isNotEmpty) 'unit': unit.trim(),
    if (note.trim().isNotEmpty) 'note': note.trim(),
    for (final rule in rules)
      if (str(rule['key'], '').isNotEmpty) 'rule_${rule['key']}': checked.contains('${rule['key']}') ? 'true' : 'false',
  };
}
