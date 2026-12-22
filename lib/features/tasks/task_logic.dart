/// Разбор задач «Задач и планов» без Flutter — его проверяют тесты.
library;

/// Быстрый фильтр экрана → параметры ручки `/api/building/tasks/`.
/// «Все» — все открытые (`scope=active`): `quick=mine` сервера не видит напоминаний,
/// которые я завёл себе, поэтому «мои» отбирает [isMyTask].
enum TaskFilter { today, overdue, all }

Map<String, String> taskQuery(TaskFilter filter) => switch (filter) {
      TaskFilter.today => const {'quick': 'today'},
      TaskFilter.overdue => const {'quick': 'overdue'},
      TaskFilter.all => const {'scope': 'active'},
    };

/// Подпись состояния — те же, что в веб-версии (taskMeta.STATE_CONFIG).
const taskStateLabels = <String, String>{
  'new': 'Новая',
  'in_progress': 'В работе',
  'review': 'На проверке',
  'done': 'Выполнена',
  'cancelled': 'Отменена',
};

const taskPriorityLabels = <String, String>{
  'low': 'Низкий',
  'normal': 'Обычный',
  'high': 'Высокий',
  'urgent': 'Срочный',
};

String _id(dynamic value) {
  if (value == null) return '';
  if (value is Map) return '${value['id'] ?? ''}';
  return '$value';
}

/// Касается ли запись меня: ответственный, соисполнитель/получатель или автор.
/// Владелец видит все задачи компании — на телефоне показываем только свои.
bool isMyTask(Map<String, dynamic> task, String me) {
  if (me.isEmpty) return true;
  if (_id(task['responsible']) == me) return true;
  if (_id(task['created_by']) == me) return true;
  final assignees = task['assignees'];
  if (assignees is List) {
    for (final a in assignees) {
      if (a is Map && ('${a['id'] ?? ''}' == me || '${a['user'] ?? ''}' == me || '${a['user_id'] ?? ''}' == me)) {
        return true;
      }
      if (a is! Map && '$a' == me) return true;
    }
  }
  return false;
}

/// Можно ли поставить галочку «Выполнено» — как в вебе: открыта, не на проверке, есть право работать.
bool canCompleteTask(Map<String, dynamic> task) {
  if (task['status'] != 'open') return false;
  if (task['phase'] == 'review') return false;
  final perms = task['permissions'];
  if (perms is Map && perms.containsKey('work')) return perms['work'] == true;
  return true;
}

/// Открытые — вперёд, внутри — по сроку (без срока — в конце).
List<Map<String, dynamic>> sortTasks(List<Map<String, dynamic>> rows) {
  int rank(Map<String, dynamic> t) => t['status'] == 'open' ? 0 : 1;
  DateTime? due(Map<String, dynamic> t) => DateTime.tryParse('${t['due_at'] ?? ''}');
  final list = [...rows];
  list.sort((a, b) {
    final r = rank(a).compareTo(rank(b));
    if (r != 0) return r;
    final da = due(a);
    final db = due(b);
    if (da == null && db == null) return 0;
    if (da == null) return 1;
    if (db == null) return -1;
    return da.compareTo(db);
  });
  return list;
}
