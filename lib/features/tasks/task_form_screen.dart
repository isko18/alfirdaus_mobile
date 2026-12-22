import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../stock/pickers.dart';
import 'task_logic.dart';

/// Новая задача или напоминание — простая форма веб-карточки /building/notification/new:
/// название, описание, срок; у задачи — ответственный (по умолчанию я) и приоритет,
/// у напоминания — получатели. Остальное (отдел, проверяющий, план, повтор) — в полной версии.
class TaskFormScreen extends StatefulWidget {
  const TaskFormScreen({super.key, required this.kind});
  final String kind;

  @override
  State<TaskFormScreen> createState() => _TaskFormScreenState();
}

class _TaskFormScreenState extends State<TaskFormScreen> {
  final _title = TextEditingController();
  final _description = TextEditingController();
  late String _kind = widget.kind;
  String _priority = 'normal';
  DateTime? _due;
  PickOption? _responsible;
  final _recipients = <PickOption>[];
  List<PickOption>? _people;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_people == null) _loadPeople();
  }

  /// Ставить задачи другим может руководитель (владелец, администратор или с правом
  /// «Задачи и планы: поручения другим») — так проверяет сервер. Остальные — только себе.
  bool get _canAssign {
    final s = AppScope.of(context).session;
    return s.isOwnerLike || s.flag('can_view_building_notification');
  }

  Future<void> _loadPeople() async {
    final scope = AppScope.of(context);
    _people = const [];
    final me = '${scope.session.profile['id'] ?? ''}';
    if (me.isNotEmpty) _responsible = PickOption(me, scope.session.displayName);
    try {
      final data = await scope.api.get('planning/people/');
      final rows = asList(data)
          .map((p) => PickOption('${p['id']}', str(p['name'], str(p['email'])), hint: str(p['email'], '')))
          .toList();
      if (!mounted) return;
      setState(() {
        _people = rows;
        if (_responsible?.id == me) _responsible = rows.where((p) => p.id == me).firstOrNull ?? _responsible;
      });
    } catch (error) {
      if (mounted) toast(context, '$error', error: true);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    super.dispose();
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _due ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
    );
    if (day == null || !mounted) return;
    final time = await showTimePicker(
      context: context,
      initialTime: _due == null ? const TimeOfDay(hour: 18, minute: 0) : TimeOfDay.fromDateTime(_due!),
    );
    if (!mounted) return;
    final t = time ?? const TimeOfDay(hour: 18, minute: 0);
    setState(() => _due = DateTime(day.year, day.month, day.day, t.hour, t.minute));
  }

  Future<void> _pickResponsible() async {
    final picked = await pickOption(context,
        title: 'Ответственный', options: _people ?? const [], selectedId: _responsible?.id, emptyText: 'Список сотрудников пуст');
    if (picked != null) setState(() => _responsible = picked);
  }

  Future<void> _addRecipient() async {
    final left = (_people ?? const <PickOption>[]).where((p) => !_recipients.any((r) => r.id == p.id)).toList();
    final picked = await pickOption(context, title: 'Получатель', options: left, emptyText: 'Больше выбрать некого');
    if (picked != null) setState(() => _recipients.add(picked));
  }

  Future<void> _save() async {
    final isTask = _kind == 'task';
    if (_title.text.trim().isEmpty) {
      setState(() => _error = isTask ? 'Укажите название: задачу без названия не найти' : 'Укажите название напоминания');
      return;
    }
    if (isTask && _responsible == null) {
      setState(() => _error = 'Укажите ответственного сотрудника');
      return;
    }
    setState(() => _error = null);
    final body = <String, dynamic>{
      'kind': _kind,
      'title': _title.text.trim(),
      'description': _description.text.trim(),
      'due_at': _due?.toUtc().toIso8601String(),
      'assignee_ids': isTask ? <String>[] : _recipients.map((r) => r.id).toList(),
      'recurrence': 'none',
      if (isTask) ...{
        'priority': _priority,
        'responsible': _responsible!.id,
        'expected_result': '',
      },
    };
    final api = AppScope.of(context).api;
    final ok = await runAction(context, () => api.post('tasks/', body: body),
        success: isTask ? 'Задача создана' : 'Напоминание создано');
    if (ok && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final isTask = _kind == 'task';
    return Scaffold(
      appBar: AppBar(title: Text(isTask ? 'Новая задача' : 'Новое напоминание')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'task', label: Text('Задача')),
              ButtonSegment(value: 'reminder', label: Text('Напоминание')),
            ],
            selected: {_kind},
            onSelectionChanged: (s) => setState(() => _kind = s.first),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Название *'),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _description,
            minLines: 2,
            maxLines: 5,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(labelText: isTask ? 'Описание задания' : 'Описание'),
          ),
          const SizedBox(height: 12),
          PickField(
            label: 'Срок',
            value: _due == null ? null : dateTime(_due!.toIso8601String()),
            placeholder: 'Без срока',
            onTap: _pickDue,
          ),
          if (isTask) ...[
            PickField(
              label: 'Ответственный *',
              value: _responsible?.label,
              placeholder: _people == null || _people!.isEmpty ? 'Загрузка…' : 'Не выбран',
              onTap: _canAssign ? _pickResponsible : null,
            ),
            if (!_canAssign)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text('Задачу можно поставить себе. Поручать другим может руководитель.',
                    style: TextStyle(fontSize: 12.5, color: Brand.muted)),
              ),
            DropdownButtonFormField<String>(
              initialValue: _priority,
              decoration: const InputDecoration(labelText: 'Приоритет'),
              items: [
                for (final e in taskPriorityLabels.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
              ],
              onChanged: (v) => setState(() => _priority = v ?? 'normal'),
            ),
          ] else ...[
            const SectionTitle('Получатели'),
            if (_recipients.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 8),
                child: Text('Без получателей напоминание придёт только вам.'),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final r in _recipients)
                  InputChip(label: Text(r.label), onDeleted: () => setState(() => _recipients.remove(r))),
                ActionChip(avatar: const Icon(Icons.add, size: 18), label: const Text('Добавить'), onPressed: _addRecipient),
              ],
            ),
          ],
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(onPressed: _save, child: Text(isTask ? 'Создать задачу' : 'Создать напоминание')),
      ),
    );
  }
}
