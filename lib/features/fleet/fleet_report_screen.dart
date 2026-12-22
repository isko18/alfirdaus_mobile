import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/drafts.dart';
import '../../core/format.dart';
import '../../core/photo_strip.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../stock/pickers.dart';
import 'fleet_fuel_logic.dart';
import 'fleet_logic.dart';

/// Отчёт водителя о работе — те же графы, что в ежедневном отчёте: работа, время,
/// моточасы, топливо из запаса и с заправки, фото счётчика, чека и работы.
///
/// Форма длинная, а камера на слабом телефоне может закрыть приложение: всё введённое
/// и выбранные фото лежат в черновике ([Drafts]) и возвращаются при следующем открытии.
class FleetReportScreen extends StatefulWidget {
  const FleetReportScreen({super.key, required this.job, required this.objects, this.pick = pickPhotos});
  final Map<String, dynamic> job;
  final List<PickOption> objects;

  /// Откуда брать фото — подменяется в тестах.
  final PhotoPicker pick;

  @override
  State<FleetReportScreen> createState() => _FleetReportScreenState();
}

class _FleetReportScreenState extends State<FleetReportScreen> {
  late final Map<String, dynamic> job = widget.job;
  late final bool _again = job['status'] == 'returned';
  late final _work = TextEditingController(text: str(job['work_done'], ''));
  late final _hours = TextEditingController(text: _num(job['hours']));
  late final _stock = TextEditingController(text: _num(job['fuel_stock_liters']));
  late final _bought = TextEditingController(text: _num(job['fuel_bought_liters']));
  late final _price = TextEditingController(text: _num(job['fuel_price']));
  late final _note = TextEditingController(text: str(job['note'], ''));
  // Дата и топливо записаны ещё при взятии техники — водитель их только уточняет.
  late DateTime _day = pastDay(job['date'], DateTime.now());
  late TimeOfDay _from = _time(job['started_at']) ?? const TimeOfDay(hour: 8, minute: 0);
  late TimeOfDay _to = _time(job['finished_at']) ?? TimeOfDay.now();
  late PickOption? _object = widget.objects.where((o) => o.id == '${job['object'] ?? ''}').firstOrNull;
  List<File> _photos = const [];
  Map<String, String> _errors = const {};

  /// Фото, уже сданные с прошлым отчётом (его вернули): новые добавятся к ним.
  late final int _already = jobPhotos(job).length;
  late final String _draftKey = 'fleet-report-${job['id']}';
  late final List<TextEditingController> _fields = [_work, _hours, _stock, _bought, _price, _note];
  Timer? _draftTimer;
  bool _draftDirty = false;
  bool _picking = false;
  bool _busy = false;
  bool _sent = false;

  /// Ответа не было — тот же отчёт можно отправить ещё раз, сервер не задвоит.
  bool _retry = false;
  String? _error;

  static String _num(dynamic value) => fieldNumber(value);
  static TimeOfDay? _time(dynamic iso) {
    final d = parseDate(iso);
    return d == null ? null : TimeOfDay.fromDateTime(d);
  }

  static String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void initState() {
    super.initState();
    _restoreDraft();
  }

  @override
  void dispose() {
    _draftTimer?.cancel();
    // Ушли с формы, не дождавшись записи черновика, — дописываем сразу.
    if (_draftDirty && !_sent) Drafts.write(_draftKey, _draft());
    for (final c in _fields) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _draft() => {
        'status': '${job['status']}',
        'work': _work.text,
        'hours': _hours.text,
        'stock': _stock.text,
        'bought': _bought.text,
        'price': _price.text,
        'note': _note.text,
        'day': isoDay(_day),
        'from': _hhmm(_from),
        'to': _hhmm(_to),
        'object': _object?.id ?? '',
        'photos': [for (final photo in _photos) photo.path],
        'picking': _picking,
      };

  /// Что-то поменяли — черновик запишется через полсекунды тишины.
  void _touch() {
    if (_sent) return;
    _draftDirty = true;
    _draftTimer?.cancel();
    _draftTimer = Timer(const Duration(milliseconds: 500), _saveDraft);
  }

  Future<void> _saveDraft() {
    _draftTimer?.cancel();
    _draftDirty = false;
    return Drafts.write(_draftKey, _draft());
  }

  static TimeOfDay? _clock(dynamic text) {
    final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch('${text ?? ''}');
    return m == null ? null : TimeOfDay(hour: int.parse(m.group(1)!), minute: int.parse(m.group(2)!));
  }

  /// Вернуть недописанный отчёт. Черновик другого состояния работы (отчёт уже сдавали
  /// и его вернули) не подходит — там свежие данные с сервера.
  Future<void> _restoreDraft() async {
    final draft = await Drafts.read(_draftKey);
    if (!mounted) return;
    if (draft != null && draft['status'] == '${job['status']}') {
      final day = DateTime.tryParse('${draft['day'] ?? ''}');
      final objectId = '${draft['object'] ?? ''}';
      setState(() {
        _work.text = '${draft['work'] ?? ''}';
        _hours.text = '${draft['hours'] ?? ''}';
        _stock.text = '${draft['stock'] ?? ''}';
        _bought.text = '${draft['bought'] ?? ''}';
        _price.text = '${draft['price'] ?? ''}';
        _note.text = '${draft['note'] ?? ''}';
        if (day != null) _day = day;
        _from = _clock(draft['from']) ?? _from;
        _to = _clock(draft['to']) ?? _to;
        _object = widget.objects.where((o) => o.id == objectId).firstOrNull;
        // Файл мог исчезнуть вместе с кэшем — такое фото не показываем.
        _photos = [
          for (final path in (draft['photos'] as List? ?? const []))
            if (File('$path').existsSync()) File('$path'),
        ];
      });
      var text = 'Вернули то, что вы уже заполнили';
      if (draft['picking'] == true) {
        // Приложение закрылось, пока была открыта камера: снимок ещё можно забрать.
        final lost = await recoverLostPhotos();
        if (!mounted) return;
        if (lost.isNotEmpty) {
          setState(() => _photos = appendPhotos(_photos, lost, room: kMaxPhotos - _already - _photos.length).photos);
          text = 'Вернули то, что вы уже заполнили, и снимок с камеры';
        }
        _saveDraft();
      }
      toast(context, text);
    }
    for (final c in _fields) {
      c.addListener(_touch);
    }
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(now.year - 1), lastDate: now);
    if (day == null) return;
    setState(() => _day = day);
    _touch();
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(context: context, initialTime: start ? _from : _to);
    if (picked == null) return;
    setState(() => start ? _from = picked : _to = picked);
    _touch();
  }

  Future<void> _pickObject() async {
    final picked = await pickOption(context,
        title: 'Объект',
        options: [const PickOption('', 'Без объекта'), ...widget.objects],
        selectedId: _object?.id ?? '',
        emptyText: 'Объектов пока нет');
    if (picked == null) return;
    setState(() => _object = picked.id.isEmpty ? null : picked);
    _touch();
  }

  /// Перед камерой черновик пишем сразу и с пометкой: если приложение закроют,
  /// при следующем открытии формы заберём потерянный снимок.
  Future<List<File>> _pickPhotos(BuildContext context) async {
    _picking = true;
    await _saveDraft();
    if (!context.mounted) return const [];
    try {
      return await widget.pick(context);
    } finally {
      _picking = false;
      if (mounted) _touch();
    }
  }

  Future<void> _save() async {
    final errors = validateReport(
        workDone: _work.text, hours: _hours.text, stock: _stock.text, bought: _bought.text, price: _price.text);
    setState(() => _errors = errors);
    if (errors.isNotEmpty) return;
    final bought = toNum(_bought.text) ?? 0;
    final fields = <String, String>{
      'date': isoDay(_day),
      'object': _object?.id ?? '',
      'work_done': _work.text.trim(),
      'started_at': _hhmm(_from),
      'finished_at': _hhmm(_to),
      'hours': apiNumber(_hours.text),
      'fuel_stock_liters': apiNumber(_stock.text),
      'fuel_bought_liters': apiNumber(_bought.text),
      'fuel_price': bought > 0 ? apiNumber(_price.text) : '0',
      'note': _note.text.trim(),
    };
    final api = AppScope.of(context).api;
    final path = '$fleetBase/jobs/${job['id']}/report/';
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_photos.isEmpty) {
        await api.post(path, body: fields);
      } else {
        await api.multipart(path, fields: fields, files: {'photos': _photos});
      }
      _sent = true;
      _draftTimer?.cancel();
      await Drafts.remove(_draftKey);
      if (!mounted) return;
      toast(context, 'Отчёт сдан, ждёт приёмки');
      Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      final offline = error is ApiException && error.offline;
      setState(() {
        _busy = false;
        _retry = offline;
        _error = offline
            ? 'Отчёт не ушёл: плохая связь. Всё, что вы ввели, и фото на месте — отправьте ещё раз.'
            : '$error';
      });
    }
  }

  Widget _number(TextEditingController controller, String label, String key, {String? helper, bool enabled = true}) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2, errorText: _errors[key]),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final byClock = hoursBetween(_hhmm(_from), _hhmm(_to));
    final bought = toNum(_bought.text) ?? 0;
    final price = toNum(_price.text) ?? 0;
    final stock = toNum(_stock.text) ?? 0;
    final comment = str(job['decision_comment'], '');
    return PopScope(
      // Пока отчёт уходит, «назад» не срабатывает: иначе не узнать, дошёл ли он.
      canPop: !_busy,
      child: Scaffold(
        appBar: AppBar(title: Text(_again ? 'Исправить отчёт' : 'Отчёт о работе')),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            if (_again && comment.isNotEmpty)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Brand.dangerSoft, borderRadius: BorderRadius.circular(12)),
                child: Text('Отчёт вернули: $comment', style: const TextStyle(color: Brand.danger, fontWeight: FontWeight.w600)),
              ),
            Text(str(job['equipment_name']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text('Задание: ${str(job['task'])}', style: const TextStyle(color: Brand.muted, fontSize: 13)),
            const SizedBox(height: 14),
            TextField(
              controller: _work,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                  labelText: 'Выполненная работа *',
                  hintText: 'Разработал котлован под фундамент, 120 м³',
                  counterText: '',
                  errorText: _errors['work_done']),
            ),
            const SizedBox(height: 12),
            PickField(label: 'Дата работы', value: date(_day.toIso8601String()), onTap: _pickDay),
            PickField(label: 'Объект', value: _object?.label, placeholder: 'Без объекта', onTap: _pickObject),
            Row(children: [
              Expanded(child: PickField(label: 'Начало', value: _hhmm(_from), onTap: () => _pickTime(true))),
              const SizedBox(width: 10),
              Expanded(child: PickField(label: 'Окончание', value: _hhmm(_to), onTap: () => _pickTime(false))),
            ]),
            _number(_hours, 'Моточасы *', 'hours',
                helper: byClock != null && byClock > 0
                    ? 'По времени работы — ${number(byClock, digits: 1)} ч. Впишите по счётчику.'
                    : 'По счётчику моточасов.'),
            const SectionTitle('Топливо'),
            _number(_stock, 'Из запаса компании, л', 'fuel_stock_liters', helper: 'Залили из своей ёмкости.'),
            _number(_bought, 'Заправлено на АЗС, л', 'fuel_bought_liters'),
            _number(_price, 'Цена за литр на АЗС, сом', 'fuel_price', enabled: bought > 0),
            if (bought > 0 && price > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(
                  'Заправка: ${number(bought)} л × ${number(price)} = ${money(bought * price)}'
                  '${stock > 0 ? '. Топливо из запаса посчитается по средней цене покупки.' : ''}',
                  style: const TextStyle(color: Brand.muted),
                ),
              ),
            TextField(
              controller: _note,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Примечание', counterText: ''),
            ),
            const SectionTitle('Фото счётчика, чека, работы'),
            PhotoStrip(
              photos: _photos,
              already: _already,
              enabled: !_busy,
              pick: _pickPhotos,
              onChanged: (photos) {
                setState(() => _photos = photos);
                _touch();
              },
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          // Ошибка — над кнопкой: внизу длинной формы её бы не увидели.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                Text(_error!, style: const TextStyle(color: Brand.danger, fontSize: 13.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: _busy ? null : _save,
                child: _busy
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const SizedBox(
                              width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2.4, color: Brand.action)),
                          const SizedBox(width: 10),
                          Flexible(child: Text(_photos.isEmpty ? 'Отправляем…' : 'Отправляем фото…')),
                        ],
                      )
                    : Text(_retry ? 'Отправить ещё раз' : 'Сдать отчёт'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
