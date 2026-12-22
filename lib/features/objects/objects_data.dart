import '../../core/format.dart';
import '../../core/widgets.dart';

/// Готовность объекта — как в веб-списке объектов: `progress` (его считает сервер
/// той же формулой, что сводка «Графика работ»), обрезанная до 0..100 и округлённая.
int objectProgress(Map<String, dynamic> object) {
  final value = toNum(object['progress'] ?? object['construction_progress'] ?? object['completion_percent']);
  if (value == null) return 0;
  return value.clamp(0, 100).round();
}

/// Подсказка к проценту — та же, что в веб-версии.
String progressBasisHint(dynamic basis) => '$basis' == 'average'
    ? 'Среднее по этапам графика (смет у этапов нет)'
    : 'По этапам графика, взвешено по сметной стоимости';

bool objectActive(Map<String, dynamic> object) => object['is_active'] == true;

/// Состояние этапа графика — как `rowState` в веб-графике.
enum StageState { done, overdue, active, planned }

StageState stageState(Map<String, dynamic> row) {
  final progress = toNum(row['progress_percent']) ?? 0;
  if (row['accepted_at'] != null || row['status'] == 'completed' || progress >= 100) return StageState.done;
  if ((toNum(row['overdue_days']) ?? 0) > 0) return StageState.overdue;
  if (progress > 0 || row['status'] == 'in_progress') return StageState.active;
  return StageState.planned;
}

String stageStateLabel(StageState state) => switch (state) {
      StageState.done => 'Завершён',
      StageState.overdue => 'Просрочен',
      StageState.active => 'В работе',
      StageState.planned => 'Не начат',
    };

Tone stageStateTone(StageState state) => switch (state) {
      StageState.done => Tone.good,
      StageState.overdue => Tone.danger,
      StageState.active => Tone.info,
      StageState.planned => Tone.neutral,
    };

/// «11.07.2026 — 13.12.2026» или «не задан».
String period(dynamic start, dynamic end, {String empty = 'не задан'}) {
  if (start == null && end == null) return empty;
  return '${start == null ? '…' : date(start)} — ${end == null ? '…' : date(end)}';
}

/// Доля освоенного бюджета, 0..100+ (null — сметы нет).
double? usedPercent(Map<String, dynamic> cols) {
  final budget = toNum(cols['budget']) ?? 0;
  if (budget <= 0) return null;
  return (toNum(cols['done']) ?? 0) / budget * 100;
}

/// Тон статуса бюджета — как в веб-сметах (within/almost/over/saving/empty/out).
Tone budgetTone(dynamic status) => switch ('$status') {
      'within' => Tone.good,
      'almost' || 'out' => Tone.warning,
      'over' => Tone.danger,
      'saving' => Tone.info,
      _ => Tone.neutral,
    };
