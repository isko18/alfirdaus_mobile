import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'task_form_screen.dart';
import 'task_logic.dart';

/// «Мои задачи» — задачи и напоминания из раздела «Задачи и планы» (/building/notification):
/// фильтр «Сегодня / Просрочены / Все», галочка «Выполнено», новая задача себе или сотруднику.
class TasksScreen extends StatefulWidget {
  const TasksScreen({super.key});

  @override
  State<TasksScreen> createState() => _TasksScreenState();
}

class _TasksScreenState extends State<TasksScreen> {
  String _kind = 'task';
  TaskFilter _filter = TaskFilter.today;
  int _version = 0;

  Future<List<Map<String, dynamic>>> _load() async {
    final scope = AppScope.of(context);
    final me = '${scope.session.profile['id'] ?? ''}';
    final data = await scope.api.get('tasks/', query: {
      'kind': _kind,
      ...taskQuery(_filter),
      'page_size': 300,
    });
    final rows = asList(data).where((t) => isMyTask(t, me)).toList();
    return sortTasks(rows);
  }

  void _reload() => setState(() => _version++);

  Future<void> _complete(Map<String, dynamic> task) async {
    final api = AppScope.of(context).api;
    String? result;
    final expected = str(task['expected_result'], '');
    if (expected.isNotEmpty && _kind == 'task') {
      result = await askText(context,
          title: 'Результат', hint: 'Что сделано. Ожидается: $expected', action: 'Отметить выполненной', required: true);
      if (result == null || !mounted) return;
    }
    final hasReviewer = task['reviewer'] != null && '${task['reviewer']}'.isNotEmpty;
    final ok = await runAction(
      context,
      () => api.post('tasks/${task['id']}/complete/', body: result == null ? {} : {'result': result}),
      success: hasReviewer ? 'Отправлено на проверку' : 'Отмечено выполненной',
    );
    if (ok) _reload();
  }

  Future<void> _create() async {
    final created = await Navigator.of(context)
        .push<bool>(MaterialPageRoute(builder: (_) => TaskFormScreen(kind: _kind)));
    if (created == true) _reload();
  }

  @override
  Widget build(BuildContext context) {
    final isTask = _kind == 'task';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои задачи'),
        actions: [
          IconButton(
            tooltip: 'Открыть в полной версии',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => WebScreen.open(
                context, '/building/notification?tab=${isTask ? 'tasks' : 'reminders'}', 'Задачи и планы'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 'task', label: Text('Задачи')),
                  ButtonSegment(value: 'reminder', label: Text('Напоминания')),
                ],
                selected: {_kind},
                onSelectionChanged: (s) => setState(() {
                  _kind = s.first;
                  _version++;
                }),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: Row(
              children: [
                for (final f in TaskFilter.values) ...[
                  ChoiceChip(
                    label: Text(switch (f) {
                      TaskFilter.today => 'Сегодня',
                      TaskFilter.overdue => 'Просрочены',
                      TaskFilter.all => 'Все',
                    }),
                    selected: _filter == f,
                    onSelected: (_) => setState(() {
                      _filter = f;
                      _version++;
                    }),
                  ),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Expanded(
            child: Loader<List<Map<String, dynamic>>>(
              key: ValueKey('$_kind-${_filter.name}-$_version'),
              load: _load,
              builder: (context, rows, reload) => RefreshList(
                onRefresh: reload,
                empty: EmptyView(
                  icon: Icons.checklist,
                  title: switch (_filter) {
                    TaskFilter.today => isTask ? 'На сегодня задач нет' : 'На сегодня напоминаний нет',
                    TaskFilter.overdue => 'Просроченных нет',
                    TaskFilter.all => isTask ? 'Открытых задач нет' : 'Открытых напоминаний нет',
                  },
                  hint: isTask
                      ? 'Поставьте задачу себе или сотруднику — кнопка внизу.'
                      : 'Создайте напоминание — кнопка внизу.',
                ),
                children: [for (final t in rows) _TaskCard(task: t, onComplete: () => _complete(t))],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton.icon(
          onPressed: _create,
          icon: const Icon(Icons.add),
          label: Text(isTask ? 'Новая задача' : 'Новое напоминание'),
        ),
      ),
    );
  }
}

class _TaskCard extends StatelessWidget {
  const _TaskCard({required this.task, required this.onComplete});
  final Map<String, dynamic> task;
  final VoidCallback onComplete;

  @override
  Widget build(BuildContext context) {
    final state = '${task['state'] ?? task['status'] ?? ''}';
    final overdue = task['is_overdue'] == true;
    final done = task['status'] == 'done';
    final canDone = canCompleteTask(task);
    final due = task['due_at'];
    final who = str(task['responsible_display'], '');
    final priority = '${task['priority'] ?? ''}';
    final parts = <String>[
      due == null ? 'Без срока' : 'Срок: ${dateTime(due)}',
      if (who.isNotEmpty) who,
    ];
    final chip = overdue
        ? const StatusChip('Просрочена', tone: Tone.danger)
        : StatusChip(str(task['state_display'], taskStateLabels[state] ?? state),
            tone: switch (state) {
              'done' => Tone.good,
              'cancelled' => Tone.danger,
              'review' => Tone.info,
              'in_progress' => Tone.warning,
              _ => Tone.neutral,
            });
    return RowCard(
      leading: SizedBox(
        width: 28,
        height: 28,
        child: Checkbox(
          value: done,
          activeColor: Brand.action,
          onChanged: canDone ? (_) => onComplete() : null,
        ),
      ),
      title: str(task['title']),
      subtitle: parts.join(' · '),
      trailing: chip,
      bottom: (priority == 'high' || priority == 'urgent')
          ? Align(
              alignment: Alignment.centerLeft,
              child: StatusChip('Приоритет: ${taskPriorityLabels[priority]}',
                  tone: priority == 'urgent' ? Tone.danger : Tone.warning),
            )
          : null,
      onTap: () => WebScreen.open(context, '/building/notification/${task['id']}', str(task['title'], 'Задача')),
    );
  }
}
