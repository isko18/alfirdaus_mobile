import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../stock/pickers.dart';
import 'work_actions.dart';
import 'work_data.dart';
import 'works_screen.dart';

/// Новая работа с телефона. Обязательно только название: компания работает без смет
/// и этапов, поэтому их здесь нет. Кто делает — своими силами или субподрядчик;
/// сроки, состав, описание и фото — по желанию. Договор, АВР и удержания — в полной форме.
/// Возвращает id созданной работы.
class WorkCreateScreen extends StatefulWidget {
  const WorkCreateScreen({super.key, required this.objects, this.objectId = ''});
  final List<Map<String, dynamic>> objects;
  final String objectId;

  @override
  State<WorkCreateScreen> createState() => _WorkCreateScreenState();
}

class _ItemRow {
  final name = TextEditingController();
  final quantity = TextEditingController();
  final unit = TextEditingController();
  final price = TextEditingController();

  WorkItemDraft get draft => (name: name.text, quantity: quantity.text, unit: unit.text, price: price.text);

  void dispose() {
    name.dispose();
    quantity.dispose();
    unit.dispose();
    price.dispose();
  }
}

class _WorkCreateScreenState extends State<WorkCreateScreen> {
  late String _object;
  String _executor = 'company';
  PickOption? _contractor;
  // Работа своими силами: кто из сотрудников отвечает и какая бригада делает.
  PickOption? _assignee;
  PickOption? _crew;
  DateTime? _start;
  DateTime? _end;
  final _title = TextEditingController();
  final _description = TextEditingController();
  final List<_ItemRow> _items = [];
  final List<File> _photos = [];

  List<PickOption> _contractors = const [];
  List<PickOption> _employees = const [];
  List<PickOption> _crews = const [];
  bool _saving = false;
  String? _error;
  bool _started = false;

  Api get _api => AppScope.of(context).api;
  bool get _bySub => _executor == 'subcontractor';

  @override
  void initState() {
    super.initState();
    _object = widget.objectId.isNotEmpty
        ? widget.objectId
        : (widget.objects.length == 1 ? '${widget.objects.first['id']}' : '');
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Субподрядчики — общий выбор контрагентов веба (роль «подрядчик»).
    _api
        .get('counterparties/picker/', query: {'roles': 'contractor', 'limit': 200})
        .then((data) {
          final rows = <PickOption>[];
          for (final option in asList(data)) {
            final role = mapList(option['roles']).firstWhere((r) => r['role'] == 'contractor', orElse: () => const {});
            if (role['id'] != null && option['is_archived'] != true) {
              rows.add(PickOption('${role['id']}', str(option['name'])));
            }
          }
          if (mounted) setState(() => _contractors = rows);
        })
        .catchError((_) {});
    // Сотрудники и бригады — для «Ответственного». Список сотрудников видит
    // не каждый: без него поле просто останется пустым.
    _api
        .get('local/employees/', query: {'page_size': 500})
        .then((data) {
          final rows = [
            for (final person in mapList(data is Map ? data['results'] : data))
              PickOption('${person['id']}', _personName(person)),
          ]..sort((a, b) => a.label.compareTo(b.label));
          if (mounted) setState(() => _employees = rows);
        })
        .catchError((_) {});
    _api
        .get('crews/', query: {'is_active': true, 'page_size': 200})
        .then((data) {
          final rows = [
            for (final crew in mapList(data is Map ? data['results'] : data))
              PickOption(
                '${crew['id']}',
                str(crew['foreman_display']).isEmpty ? str(crew['name']) : '${str(crew['name'])} · ${str(crew['foreman_display'])}',
              ),
          ];
          if (mounted) setState(() => _crews = rows);
        })
        .catchError((_) {});
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    for (final row in _items) {
      row.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDate(bool start) async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: (start ? _start : _end) ?? _start ?? now,
      firstDate: DateTime(now.year - 3),
      lastDate: DateTime(now.year + 5),
    );
    if (picked == null) return;
    setState(() => start ? _start = picked : _end = picked);
  }

  Future<void> _pickContractor() async {
    final picked = await pickOption(
      context,
      title: 'Субподрядчик',
      options: _contractors,
      selectedId: _contractor?.id,
      emptyText: 'Субподрядчиков пока нет. Работу можно завести и без него — выберете позже.',
    );
    if (picked != null && mounted) setState(() => _contractor = picked);
  }

  /// «Фамилия Имя», а у кого их нет — почта.
  static String _personName(Map<String, dynamic> person) {
    final name = [str(person['last_name']), str(person['first_name'])].where((part) => part.isNotEmpty).join(' ');
    return name.isEmpty ? str(person['email']) : name;
  }

  Future<void> _pickAssignee() async {
    final picked = await pickOption(
      context,
      title: 'Ответственный',
      options: _employees,
      selectedId: _assignee?.id,
      emptyText: 'Список сотрудников недоступен. Ответственного назначит руководитель.',
    );
    if (picked != null && mounted) setState(() => _assignee = picked);
  }

  Future<void> _pickCrew() async {
    final picked = await pickOption(
      context,
      title: 'Бригада',
      options: _crews,
      selectedId: _crew?.id,
      emptyText: 'Бригад пока нет. Их заводят в разделе «Сотрудники».',
    );
    if (picked != null && mounted) setState(() => _crew = picked);
  }

  Future<void> _save() async {
    final drafts = [for (final row in _items) row.draft];
    final problem = workCreateProblem(object: _object, title: _title.text, items: drafts, start: _start, end: _end);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _error = null;
      _saving = true;
    });
    final payload = workCreateBody(
      object: _object,
      title: _title.text,
      subcontractor: _bySub,
      contractor: _contractor?.id ?? '',
      description: _description.text,
      start: _start,
      end: _end,
      items: drafts,
    );
    try {
      final created = asMap(await _api.post('work-entries/', body: payload));
      final id = '${created['id']}';
      // Ответственный и бригада — отдельной ручкой «Поручить», как в вебе.
      if (!_bySub && (_assignee != null || _crew != null)) {
        try {
          await _api.put('work-entries/$id/assignee/', body: {'assignee_id': _assignee?.id, 'crew_id': _crew?.id});
        } catch (error) {
          if (mounted) toast(context, 'Работа заведена, но ответственный не назначен: $error', error: true);
        }
      }
      if (_photos.isNotEmpty) {
        try {
          await uploadPhotos(_api, id, _photos);
        } catch (error) {
          if (mounted) toast(context, 'Работа заведена, но фото не загрузились: $error', error: true);
        }
      }
      if (!mounted) return;
      toast(context, 'Работа заведена');
      Navigator.of(context).pop(id);
    } catch (error) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = '$error';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Новая работа')),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          // Ошибка — над кнопкой, как в шторках: внизу длинной формы её бы не увидели.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                Text(_error!, style: const TextStyle(color: Brand.danger, fontSize: 13.5, fontWeight: FontWeight.w600)),
                const SizedBox(height: 8),
              ],
              FilledButton(
                onPressed: _saving ? null : _save,
                child: _saving
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                    : const Text('Завести работу'),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          _label('Объект'),
          DropdownButtonFormField<String>(
            initialValue: _object.isEmpty ? null : _object,
            isExpanded: true,
            hint: const Text('Выберите объект'),
            items: [
              for (final o in widget.objects)
                DropdownMenuItem(value: '${o['id']}', child: Text(str(o['name']), overflow: TextOverflow.ellipsis)),
            ],
            onChanged: (value) => setState(() => _object = value ?? ''),
          ),
          if (widget.objects.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 6),
              child: Text('Вам не открыт ни один объект. Доступ выдаёт руководитель.',
                  style: TextStyle(color: Brand.danger, fontSize: 13)),
            ),
          _label('Название работы'),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 255,
            decoration: const InputDecoration(hintText: 'Например: Кладка стен 2 этажа', counterText: ''),
          ),
          _label('Кто делает'),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'company', label: Text('Своими силами')),
                ButtonSegment(value: 'subcontractor', label: Text('Субподрядчик')),
              ],
              selected: {_executor},
              onSelectionChanged: (value) => setState(() => _executor = value.first),
            ),
          ),
          if (_bySub) ...[
            const SizedBox(height: 12),
            PickField(
              label: 'Субподрядчик',
              value: _contractor?.label,
              placeholder: 'Необязательно — можно выбрать позже',
              onTap: _pickContractor,
            ),
          ] else ...[
            const SizedBox(height: 12),
            PickField(
              label: 'Ответственный',
              value: _assignee?.label,
              placeholder: 'Не назначен',
              onTap: _pickAssignee,
            ),
            const SizedBox(height: 12),
            PickField(
              label: 'Бригада',
              value: _crew?.label,
              placeholder: 'Без бригады',
              onTap: _pickCrew,
            ),
          ],
          _label('Сроки', optional: true),
          Row(
            children: [
              Expanded(child: _dateButton('Начало', _start, () => _pickDate(true))),
              const SizedBox(width: 10),
              Expanded(child: _dateButton('Окончание', _end, () => _pickDate(false))),
            ],
          ),
          _label('Состав работы', optional: true),
          for (var i = 0; i < _items.length; i++) _itemEditor(i),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => setState(() => _items.add(_ItemRow())),
              icon: const Icon(Icons.add),
              label: Text(_items.isEmpty ? 'Добавить строку' : 'Ещё строка'),
            ),
          ),
          _label('Описание', optional: true),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 5,
            decoration: const InputDecoration(hintText: 'Где, что учесть'),
          ),
          _label('Фото', optional: true),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final photo in _photos)
                Stack(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.file(photo, width: 84, height: 84, fit: BoxFit.cover),
                    ),
                    Positioned(
                      right: 0,
                      top: 0,
                      child: InkWell(
                        onTap: () => setState(() => _photos.remove(photo)),
                        child: Container(
                          decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                          padding: const EdgeInsets.all(3),
                          child: const Icon(Icons.close, size: 16, color: Colors.white),
                        ),
                      ),
                    ),
                  ],
                ),
              OutlinedButton.icon(
                onPressed: () async {
                  final picked = await pickPhotos(context);
                  if (picked.isNotEmpty && mounted) setState(() => _photos.addAll(picked));
                },
                icon: const Icon(Icons.add_a_photo_outlined),
                label: const Text('Добавить фото'),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Договор, оплата по АВР и удержание — в полной форме.',
            style: TextStyle(color: Brand.muted, fontSize: 13),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: () => openWorksWeb(context, objectId: _object),
            icon: const Icon(Icons.open_in_new),
            label: const Text('Полная форма в веб-версии'),
          ),
        ],
      ),
    );
  }

  /// Подпись поля; у необязательных — серая пометка, чтобы было видно: можно пропустить.
  Widget _label(String text, {bool optional = false}) => Padding(
        padding: const EdgeInsets.fromLTRB(2, 16, 2, 6),
        child: Text.rich(TextSpan(
          text: text,
          style: const TextStyle(fontWeight: FontWeight.w700),
          children: [
            if (optional)
              const TextSpan(
                text: '  необязательно',
                style: TextStyle(fontWeight: FontWeight.w400, fontSize: 12.5, color: Brand.muted),
              ),
          ],
        )),
      );

  Widget _dateButton(String label, DateTime? value, VoidCallback onTap) => OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(alignment: Alignment.centerLeft, padding: const EdgeInsets.symmetric(horizontal: 14)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: const TextStyle(fontSize: 12, color: Brand.muted, fontWeight: FontWeight.w500)),
            Text(value == null ? 'не задано' : date(value.toIso8601String())),
          ],
        ),
      );

  Widget _itemEditor(int index) {
    final row = _items[index];
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: row.name,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: const InputDecoration(hintText: 'Что входит в работу'),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Убрать строку',
                    onPressed: () => setState(() => _items.removeAt(index).dispose()),
                    icon: const Icon(Icons.close, color: Brand.muted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: row.quantity,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(hintText: 'Объём'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 2,
                    child: TextField(controller: row.unit, decoration: const InputDecoration(hintText: 'Ед.: м²')),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: TextField(
                      controller: row.price,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(hintText: 'Цена за ед.'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
