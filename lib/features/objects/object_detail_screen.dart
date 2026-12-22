import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import '../works/work_create_screen.dart';
import '../works/work_data.dart';
import '../works/work_detail_screen.dart';
import 'objects_data.dart';
import 'objects_screen.dart' show progressColor;

/// Карточка объекта: готовность, этапы графика (план/факт, %, просрочка), сметы кратко
/// (бюджет/освоено) и работы по объекту. Подробно — «График/Сметы в полной версии».
class ObjectDetailScreen extends StatefulWidget {
  const ObjectDetailScreen({super.key, required this.object});
  final Map<String, dynamic> object;

  @override
  State<ObjectDetailScreen> createState() => _ObjectDetailScreenState();
}

/// Часть данных карточки: значение или ошибка (403 у одного блока не прячет остальные).
class _Part<T> {
  _Part(this.value, this.error);
  final T? value;
  final Object? error;

  static Future<_Part<T>> of<T>(Future<T> future) =>
      future.then((v) => _Part<T>(v, null), onError: (Object e) => _Part<T>(null, e));
}

class _ObjectData {
  _ObjectData(this.schedule, this.budget, this.works);
  final _Part<Map<String, dynamic>> schedule;
  final _Part<Map<String, dynamic>> budget;
  final _Part<List<Map<String, dynamic>>> works;
}

class _ObjectDetailScreenState extends State<ObjectDetailScreen> {
  final _loader = GlobalKey<LoaderState<_ObjectData>>();

  Map<String, dynamic> get _object => widget.object;
  String get _id => '${_object['id']}';
  Api get _api => AppScope.of(context).api;

  Future<_ObjectData> _load() async {
    final rc = {'residential_complex': _id};
    final results = await Future.wait<Object>([
      _Part.of(_api.get('schedule/', query: rc).then(asMap)),
      _Part.of(_api.get('estimate-budget/complex/$_id/').then(asMap)),
      _Part.of(_api.get('work-entries/', query: rc).then(asList)),
    ]);
    return _ObjectData(
      results[0] as _Part<Map<String, dynamic>>,
      results[1] as _Part<Map<String, dynamic>>,
      results[2] as _Part<List<Map<String, dynamic>>>,
    );
  }

  bool get _canCreate {
    final session = AppScope.of(context).session;
    return session.isOwnerLike || session.flag('can_view_building_work_process');
  }

  Future<void> _newWork() async {
    final created = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => WorkCreateScreen(objects: [_object], objectId: _id)),
    );
    if (!mounted) return;
    _loader.currentState?.reload();
    if (created != null) _openWork(created);
  }

  Future<void> _openWork(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WorkDetailScreen(workId: id)));
    if (mounted) _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(str(_object['name'], 'Объект'))),
      bottomNavigationBar: _canCreate
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _newWork,
                  icon: const Icon(Icons.add),
                  label: const Text('Новая работа на объекте'),
                ),
              ),
            )
          : null,
      body: Loader<_ObjectData>(
        key: _loader,
        load: _load,
        builder: (context, data, reload) => RefreshList(onRefresh: reload, children: _content(data)),
      ),
    );
  }

  List<Widget> _content(_ObjectData data) {
    final schedule = data.schedule.value;
    final summary = asMap(schedule?['summary']);
    final rows = asList(schedule?['rows']);
    final budget = data.budget.value;
    final budgetByStage = {for (final s in asList(budget?['stages'])) '${s['id']}': s};
    // Готовность — из сводки графика (та же цифра, что в списке объектов).
    final progress = toNum(summary['progress_percent']) != null
        ? (toNum(summary['progress_percent'])!.clamp(0, 100)).round()
        : objectProgress(_object);
    final basis = summary['progress_basis'] ?? _object['progress_basis'];
    final active = objectActive(_object);
    final address = str(_object['address'], '');
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(address.isEmpty ? 'Адрес не указан' : address,
                        style: const TextStyle(color: Brand.muted)),
                  ),
                  StatusChip(active ? 'Активный' : 'На паузе', tone: active ? Tone.good : Tone.warning),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text('$progress%', style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w800)),
                  const SizedBox(width: 8),
                  const Padding(
                    padding: EdgeInsets.only(bottom: 6),
                    child: Text('готовность', style: TextStyle(color: Brand.muted)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              ProgressBar(value: progress.toDouble(), color: progressColor(progress)),
              const SizedBox(height: 6),
              Text(progressBasisHint(basis), style: const TextStyle(fontSize: 12, color: Brand.muted)),
              if (summary.isNotEmpty) ...[
                const SizedBox(height: 10),
                InfoRow('Срок по графику', period(summary['planned_start'], summary['planned_end'])),
                InfoRow(
                  'Этапы',
                  '${summary['stages_total'] ?? 0}, закрыто ${summary['stages_done'] ?? 0}'
                      '${(toNum(summary['stages_overdue']) ?? 0) > 0 ? ', просрочено ${summary['stages_overdue']}' : ''}',
                ),
              ],
            ],
          ),
        ),
      ),
      ..._budgetSection(data.budget),
      ..._stagesSection(data.schedule, rows, budgetByStage),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () => WebScreen.open(context, '/building/schedule?residential_complex=$_id', 'График работ'),
              child: const Text('График в полной версии', textAlign: TextAlign.center),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: OutlinedButton(
              onPressed: () => WebScreen.open(context, '/building/work-stages?residential_complex=$_id', 'Сметы'),
              child: const Text('Сметы в полной версии', textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
      ..._worksSection(data.works),
    ];
  }

  Widget _blockError(Object? error, String what) {
    final forbidden = error is ApiException && error.isForbidden;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Text(forbidden ? '$what: раздел вам не открыт.' : '$what: $error',
            style: const TextStyle(color: Brand.muted)),
      ),
    );
  }

  List<Widget> _budgetSection(_Part<Map<String, dynamic>> part) {
    if (part.error != null) return [const SectionTitle('Сметы'), _blockError(part.error, 'Сметы')];
    final totals = asMap(part.value?['totals']);
    if (totals.isEmpty || (toNum(totals['budget']) ?? 0) <= 0) {
      return [
        const SectionTitle('Сметы'),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Text('Сметы по этапам ещё не заведены. Их составляют в полной версии.',
                style: TextStyle(color: Brand.muted)),
          ),
        ),
      ];
    }
    final used = usedPercent(totals);
    return [
      SectionTitle('Сметы',
          trailing: str(totals['status_label'], '').isEmpty
              ? null
              : StatusChip(str(totals['status_label']), tone: budgetTone(totals['status']))),
      TileGrid(children: [
        StatTile(label: 'Бюджет по смете', value: moneyShort(totals['budget'])),
        StatTile(
          label: 'Освоено (выполнено)',
          value: moneyShort(totals['done']),
          tone: Tone.good,
          hint: used == null ? null : '${used.round()}% бюджета',
        ),
        StatTile(label: 'Законтрактовано', value: moneyShort(totals['contracted'])),
        StatTile(
          label: 'Свободно',
          value: moneyShort(totals['free']),
          tone: (toNum(totals['free']) ?? 0) < 0 ? Tone.danger : Tone.neutral,
        ),
      ]),
    ];
  }

  List<Widget> _stagesSection(
      _Part<Map<String, dynamic>> part, List<Map<String, dynamic>> rows, Map<String, Map<String, dynamic>> budgets) {
    if (part.error != null) return [const SectionTitle('Этапы графика'), _blockError(part.error, 'График')];
    if (rows.isEmpty) {
      return [
        const SectionTitle('Этапы графика'),
        const Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Text('Этапов в графике пока нет. Их заводят в полной версии.', style: TextStyle(color: Brand.muted)),
          ),
        ),
      ];
    }
    return [
      const SectionTitle('Этапы графика'),
      for (final row in rows) _stageCard(row, budgets['${row['stage_id']}']),
    ];
  }

  Widget _stageCard(Map<String, dynamic> row, Map<String, dynamic>? budget) {
    final state = stageState(row);
    final progress = (toNum(row['progress_percent']) ?? 0).clamp(0, 100).toDouble();
    final overdue = toNum(row['overdue_days']) ?? 0;
    final late = toNum(row['finished_late_days']) ?? 0;
    final worksTotal = toNum(row['works_total']) ?? 0;
    final responsible = str(row['responsible_name'], '');
    final lines = <String>[
      'План: ${period(row['planned_start'], row['planned_end'])}',
      if (row['actual_start'] != null || row['actual_end'] != null)
        'Факт: ${period(row['actual_start'], row['actual_end'], empty: '—')}',
      if (worksTotal > 0) 'Работ: ${row['works_done'] ?? 0} из ${worksTotal.toInt()} закрыто',
      if (responsible.isNotEmpty) 'Ведёт: $responsible',
      if (budget != null && (toNum(budget['budget']) ?? 0) > 0)
        'Смета ${moneyShort(budget['budget'])} · выполнено ${moneyShort(budget['done'])}',
    ];
    return RowCard(
      title: str(row['name']),
      subtitle: lines.join('\n'),
      trailing: StatusChip(stageStateLabel(state), tone: stageStateTone(state)),
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: ProgressBar(
                  value: progress,
                  color: state == StageState.overdue ? Brand.danger : progressColor(progress.round()),
                ),
              ),
              const SizedBox(width: 10),
              Text(percent(progress.round()), style: const TextStyle(fontWeight: FontWeight.w700)),
            ],
          ),
          if (overdue > 0 && state != StageState.done) ...[
            const SizedBox(height: 6),
            Text('Просрочка ${overdue.toInt()} дн.', style: const TextStyle(color: Brand.danger, fontWeight: FontWeight.w600)),
          ] else if (late > 0) ...[
            const SizedBox(height: 6),
            Text('Закрыт позже плана на ${late.toInt()} дн.', style: const TextStyle(color: Brand.warning)),
          ],
        ],
      ),
    );
  }

  List<Widget> _worksSection(_Part<List<Map<String, dynamic>>> part) {
    if (part.error != null) return [const SectionTitle('Работы по объекту'), _blockError(part.error, 'Работы')];
    final works = [...?part.value];
    // Сначала идущие, закрытые — в конце.
    works.sort((a, b) => (workClosed(a) ? 1 : 0).compareTo(workClosed(b) ? 1 : 0));
    return [
      SectionTitle('Работы по объекту', trailing: works.isEmpty ? null : Text('${works.length}', style: const TextStyle(color: Brand.muted))),
      if (works.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Text('По объекту пока нет работ, которые вам видны.', style: TextStyle(color: Brand.muted)),
          ),
        )
      else
        for (final work in works)
          RowCard(
            title: str(work['title'], 'Работа без названия'),
            subtitle: [str(work['stage_name'], ''), workDoer(work), workAmount(work)].where((s) => s.isNotEmpty).join(' · '),
            trailing: StatusChip(workStatusLabel(work['work_status']), tone: workStatusTone(work['work_status'])),
            onTap: () => _openWork('${work['id']}'),
          ),
    ];
  }
}
