import 'package:intl/intl.dart';

final _money = NumberFormat.decimalPattern('ru');

double? toNum(dynamic value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse('$value'.replaceAll(' ', '').replaceAll(',', '.'));
}

/// 1 234 567 сом (без копеек, если их нет).
String money(dynamic value, {String suffix = ' сом'}) {
  final n = toNum(value);
  if (n == null) return '—';
  final whole = n == n.roundToDouble();
  final text = whole ? _money.format(n.round()) : NumberFormat('#,##0.00', 'ru').format(n);
  return '$text$suffix';
}

/// 12,5 млн сом / 850 тыс. сом — для плиток.
String moneyShort(dynamic value) {
  final n = toNum(value);
  if (n == null) return '—';
  final abs = n.abs();
  if (abs >= 1e9) return '${NumberFormat('0.#', 'ru').format(n / 1e9)} млрд сом';
  if (abs >= 1e6) return '${NumberFormat('0.#', 'ru').format(n / 1e6)} млн сом';
  if (abs >= 1e4) return '${NumberFormat('0', 'ru').format(n / 1e3)} тыс. сом';
  return money(n);
}

String number(dynamic value, {int digits = 2}) {
  final n = toNum(value);
  if (n == null) return '—';
  if (n == n.roundToDouble()) return _money.format(n.round());
  return NumberFormat('#,##0.${'#' * digits}', 'ru').format(n);
}

String percent(dynamic value) {
  final n = toNum(value);
  if (n == null) return '—';
  return '${NumberFormat('0.#', 'ru').format(n)}%';
}

DateTime? parseDate(dynamic value) {
  if (value == null || '$value'.isEmpty) return null;
  return DateTime.tryParse('$value')?.toLocal();
}

/// 07.12.2026
String date(dynamic value) {
  final d = parseDate(value);
  return d == null ? '—' : DateFormat('dd.MM.yyyy').format(d);
}

/// 07.12.2026, 14:05
String dateTime(dynamic value) {
  final d = parseDate(value);
  return d == null ? '—' : DateFormat('dd.MM.yyyy, HH:mm').format(d);
}

/// 7 дек.
String dayShort(dynamic value) {
  final d = parseDate(value);
  return d == null ? '—' : DateFormat('d MMM', 'ru').format(d);
}

String str(dynamic value, [String fallback = '—']) {
  if (value == null) return fallback;
  if (value is Map) return str(value['name'] ?? value['title'] ?? value['label'], fallback);
  final text = '$value'.trim();
  return text.isEmpty ? fallback : text;
}
