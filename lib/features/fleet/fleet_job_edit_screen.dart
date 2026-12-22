import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../stock/pickers.dart';
import 'fleet_fuel_logic.dart';
import 'fleet_logic.dart';
import 'fleet_parts.dart';

/// Правка работы руководителем: задание, объект, дата, кто работает и топливо; у сданной работы —
/// ещё выполненная работа, время, моточасы и примечание. Статус работы не меняется.
/// Возвращает работу в том виде, как её сохранил сервер.
class FleetJobEditScreen extends StatefulWidget {
  const FleetJobEditScreen({super.key, required this.job, required this.objects, required this.drivers});
  final Map<String, dynamic> job;
  final List<PickOption> objects;
  final List<Map<String, dynamic>> drivers;

  @override
  State<FleetJobEditScreen> createState() => _FleetJobEditScreenState();
}

class _FleetJobEditScreenState extends State<FleetJobEditScreen> {
  static const _other = PickOption(driverByNameId, 'Нет в списке', hint: 'Вписать имя вручную');

  late final Map<String, dynamic> job = widget.job;
  late final bool _reported = isReported(job);
  late final _task = TextEditingController(text: str(job['task'], ''));
  late final _work = TextEditingController(text: str(job['work_done'], ''));
  late final _hours = TextEditingController(text: fieldNumber(job['hours']));
  late final _stock = TextEditingController(text: fieldNumber(job['fuel_stock_liters']));
  late final _bought = TextEditingController(text: fieldNumber(job['fuel_bought_liters']));
  late final _price = TextEditingController(text: fieldNumber(job['fuel_price']));
  late final _note = TextEditingController(text: str(job['note'], ''));
  // Человек без учётной записи записан просто именем.
  late final _name = TextEditingController(text: job['driver'] == null ? str(job['driver_name'], '') : '');
  late DateTime _day = pastDay(job['date'], DateTime.now());
  late TimeOfDay _from = _time(job['started_at']) ?? const TimeOfDay(hour: 8, minute: 0);
  late TimeOfDay _to = _time(job['finished_at']) ?? _from;
  late PickOption? _object = widget.objects.where((o) => o.id == '${job['object'] ?? ''}').firstOrNull;
  late final List<PickOption> _people = [
    for (final d in widget.drivers) PickOption('${d['id']}', str(d['name']), hint: d['driver'] == true ? 'водитель' : null),
  ];
  // Сотрудника могли уже убрать из списка — оставляем его по имени из работы.
  late final PickOption? _current = job['driver'] == null || _people.any((p) => p.id == '${job['driver']}')
      ? null
      : PickOption('${job['driver']}', str(job['driver_name']));
  late PickOption _driver =
      job['driver'] == null ? _other : (_people.where((p) => p.id == '${job['driver']}').firstOrNull ?? _current!);
  Map<String, String> _errors = const {};
  String? _error;
  bool _busy = false;

  static TimeOfDay? _time(dynamic iso) {
    final d = parseDate(iso);
    return d == null ? null : TimeOfDay.fromDateTime(d);
  }

  static String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  bool get _byName => _driver.id == _other.id;

  @override
  void dispose() {
    for (final c in [_task, _work, _hours, _stock, _bought, _price, _note, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDay() async {
    final day = await pickPastDay(context, _day);
    if (day != null) setState(() => _day = day);
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(context: context, initialTime: start ? _from : _to);
    if (picked != null) setState(() => start ? _from = picked : _to = picked);
  }

  Future<void> _pickObject() async {
    final picked = await pickOption(context,
        title: 'Объект',
        options: [const PickOption('', 'Без объекта'), ...widget.objects],
        selectedId: _object?.id ?? '',
        emptyText: 'Объектов пока нет');
    if (picked != null) setState(() => _object = picked.id.isEmpty ? null : picked);
  }

  Future<void> _pickDriver() async {
    final picked = await pickOption(context,
        title: 'Кто работает', options: [_other, ?_current, ..._people], selectedId: _driver.id);
    if (picked != null) setState(() => _driver = picked);
  }

  Future<void> _save() async {
    final errors = validateJobEdit(
      reported: _reported,
      task: _task.text,
      workDone: _work.text,
      hours: _hours.text,
      stock: _stock.text,
      bought: _bought.text,
      price: _price.text,
      byName: _byName,
      driverName: _name.text,
    );
    setState(() {
      _errors = errors;
      _error = errors.isEmpty ? null : 'Проверьте поля, отмеченные красным.';
    });
    if (errors.isNotEmpty) return;
    final api = AppScope.of(context).api;
    setState(() => _busy = true);
    try {
      final saved = asMap(await api.put(
        '$fleetBase/jobs/${job['id']}/',
        body: jobEditBody(
          job,
          task: _task.text,
          day: _day,
          object: _object?.id ?? '',
          stock: _stock.text,
          bought: _bought.text,
          price: _price.text,
          driver: _byName ? '' : _driver.id,
          driverName: _byName ? _name.text : '',
          workDone: _work.text,
          hours: _hours.text,
          from: _hhmm(_from),
          to: _hhmm(_to),
          note: _note.text,
        ),
      ));
      if (mounted) Navigator.pop(context, saved);
    } catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final byClock = hoursBetween(_hhmm(_from), _hhmm(_to));
    final bought = toNum(_bought.text) ?? 0;
    final price = toNum(_price.text) ?? 0;
    return Scaffold(
      appBar: AppBar(title: const Text('Изменить работу')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(str(job['equipment_name']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(
            job['status'] == 'accepted'
                ? 'Работа принята — путевой лист изменится вместе с ней.'
                : '${str(job['status_label'], 'Работа')} — статус не изменится.',
            style: const TextStyle(color: Brand.muted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _task,
            maxLength: 300,
            minLines: 1,
            maxLines: 3,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: 'Задание *', counterText: '', errorText: _errors['task']),
          ),
          const SizedBox(height: 12),
          if (_reported) ...[
            TextField(
              controller: _work,
              minLines: 2,
              maxLines: 4,
              maxLength: 500,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(labelText: 'Выполненная работа *', counterText: '', errorText: _errors['work_done']),
            ),
            const SizedBox(height: 12),
          ],
          PickField(label: 'Дата работы', value: date(_day.toIso8601String()), onTap: _pickDay),
          PickField(label: 'Объект', value: _object?.label, placeholder: 'Без объекта', onTap: _pickObject),
          PickField(label: 'Кто работает', value: _driver.label, onTap: _pickDriver),
          if (_byName)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _name,
                maxLength: 255,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'Имя и фамилия *', counterText: '', errorText: _errors['driver_name']),
              ),
            ),
          if (_reported) ...[
            Row(children: [
              Expanded(child: PickField(label: 'Начало', value: _hhmm(_from), onTap: () => _pickTime(true))),
              const SizedBox(width: 10),
              Expanded(child: PickField(label: 'Окончание', value: _hhmm(_to), onTap: () => _pickTime(false))),
            ]),
            NumField(
              controller: _hours,
              label: 'Моточасы *',
              error: _errors['hours'],
              helper: byClock != null && byClock > 0
                  ? 'По времени работы — ${number(byClock, digits: 1)} ч. Впишите по счётчику.'
                  : 'По счётчику моточасов.',
            ),
          ],
          const SectionTitle('Топливо'),
          NumField(controller: _stock, label: 'Из запаса компании, л', error: _errors['fuel_stock_liters']),
          NumField(
              controller: _bought,
              label: 'Заправлено на АЗС, л',
              error: _errors['fuel_bought_liters'],
              onChanged: (_) => setState(() {})),
          NumField(
              controller: _price,
              label: 'Цена за литр на АЗС, сом',
              error: _errors['fuel_price'],
              enabled: bought > 0,
              onChanged: (_) => setState(() {})),
          if (bought > 0 && price > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text('Заправка: ${number(bought)} л × ${number(price)} = ${money(bought * price)}',
                  style: const TextStyle(color: Brand.muted)),
            ),
          if (_reported)
            TextField(
              controller: _note,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(labelText: 'Примечание', counterText: ''),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: Brand.danger, fontSize: 13.5, fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
          ],
          FilledButton(
            onPressed: _busy ? null : _save,
            child: _busy
                ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Brand.action))
                : const Text('Сохранить'),
          ),
        ]),
      ),
    );
  }
}
