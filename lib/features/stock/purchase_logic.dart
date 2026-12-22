/// Заявка на закуп: проверка и тело запроса — как ProcurementRequestModal веба. Проверяется тестами.
library;

class PurchaseLine {
  const PurchaseLine(this.name, this.unit, this.quantity);
  final String name;
  final String unit;
  final String quantity;

  bool get filled => name.trim().isNotEmpty || unit.trim().isNotEmpty || quantity.trim().isNotEmpty;
}

double? _qty(String text) => double.tryParse(text.replaceAll(' ', '').replaceAll(',', '.').trim());

/// Что не так с формой — одной фразой; null — можно отправлять.
String? purchaseProblem(String? residentialComplex, List<PurchaseLine> lines) {
  if (residentialComplex == null || residentialComplex.isEmpty) return 'Выберите объект, для которого нужна закупка';
  final filled = lines.where((l) => l.filled).toList();
  if (filled.isEmpty) return 'Добавьте хотя бы одну позицию: материал, единицу и количество';
  for (final l in filled) {
    if (l.name.trim().isEmpty) return 'Укажите материал в каждой позиции';
    final q = _qty(l.quantity);
    if (q == null || q <= 0) return 'Укажите количество больше нуля: «${l.name.trim()}»';
    if (l.unit.trim().isEmpty) return 'У каждой позиции нужна единица: шт, мешок, м³, кг…';
  }
  return null;
}

String _day(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}.${d.month.toString().padLeft(2, '0')}.${d.year}';

/// Тело `POST /api/building/material-requests/`. Отдельного поля «срок» у заявки нет —
/// срок пишем первой строкой комментария, его видит снабженец.
Map<String, dynamic> purchaseBody({
  required String residentialComplex,
  required List<PurchaseLine> lines,
  String comment = '',
  DateTime? due,
}) {
  final filled = lines.where((l) => l.filled).toList();
  final title = 'Материалы: ${filled.map((l) => l.name.trim()).join(', ')}';
  final text = [
    if (due != null) 'Нужно к ${_day(due)}',
    if (comment.trim().isNotEmpty) comment.trim(),
  ].join('. ');
  return {
    'kind': 'materials',
    'residential_complex': residentialComplex,
    'title': title.length > 255 ? title.substring(0, 255) : title,
    'comment': text,
    'items': [
      for (final l in filled)
        {
          'name': l.name.trim(),
          'unit': l.unit.trim(),
          'quantity': l.quantity.replaceAll(' ', '').replaceAll(',', '.').trim(),
        },
    ],
  };
}
