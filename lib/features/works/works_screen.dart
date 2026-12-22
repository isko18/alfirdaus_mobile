import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'work_actions.dart';
import 'work_create_screen.dart';
import 'work_data.dart';
import 'work_detail_screen.dart';

/// Вкладка «Работы»: сверху — «Ждут моей приёмки» (как веб «Мои приёмки»), ниже —
/// список работ с отбором по объекту и статусу (как веб «Строительные работы»).
class WorksScreen extends StatefulWidget {
  const WorksScreen({super.key});

  @override
  State<WorksScreen> createState() => _WorksScreenState();
}

class _WorksScreenState extends State<WorksScreen> {
  List<Map<String, dynamic>> _objects = const [];
  List<Map<String, dynamic>> _approvals = const [];
  List<Map<String, dynamic>>? _works;
  Object? _error;
  bool _loading = true;
  bool _started = false;

  String _object = '';
  String _status = '';

  Api get _api => AppScope.of(context).api;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _loadAll();
    }
  }

  Future<void> _loadAll() async {
    setState(() => _loading = true);
    // Объекты и приёмки — подсказки: их ошибка не роняет список работ.
    final objects = _api.get('objects/').then(asList).catchError((_) => <Map<String, dynamic>>[]);
    final approvals = _api.get('my-approvals/').then(asList).catchError((_) => <Map<String, dynamic>>[]);
    final works = _fetchWorks();
    final results = await Future.wait<Object?>([objects, approvals, works.then<Object?>((v) => v, onError: (Object e) => e)]);
    if (!mounted) return;
    setState(() {
      _objects = results[0] as List<Map<String, dynamic>>;
      _approvals = results[1] as List<Map<String, dynamic>>;
      final worksResult = results[2];
      if (worksResult is List<Map<String, dynamic>>) {
        _works = worksResult;
        _error = null;
      } else {
        _error = worksResult;
      }
      _loading = false;
    });
  }

  Future<List<Map<String, dynamic>>> _fetchWorks() async {
    final data = await _api.get('work-entries/', query: {
      'residential_complex': _object,
      'work_status': _status,
    });
    return asList(data);
  }

  Future<void> _reloadWorks() async {
    setState(() => _loading = true);
    try {
      final works = await _fetchWorks();
      if (!mounted) return;
      setState(() {
        _works = works;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  void _setFilter({String? object, String? status}) {
    setState(() {
      if (object != null) _object = object;
      if (status != null) _status = status;
    });
    _reloadWorks();
  }

  Future<void> _openWork(String id) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => WorkDetailScreen(workId: id)));
    if (mounted) _loadAll();
  }

  bool get _canCreate {
    final session = AppScope.of(context).session;
    return session.isOwnerLike || session.flag('can_view_building_work_process');
  }

  Future<void> _create() async {
    final created = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => WorkCreateScreen(objects: _objects, objectId: _object)),
    );
    if (!mounted) return;
    await _loadAll();
    if (created != null && mounted) _openWork(created);
  }

  @override
  Widget build(BuildContext context) {
    final forbidden = _error is ApiException && (_error as ApiException).isForbidden;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Работы'),
        bottom: _loading && _works != null
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2, color: Brand.action),
              )
            : null,
      ),
      bottomNavigationBar: _canCreate && !forbidden
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: FilledButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: const Text('Новая работа'),
                ),
              ),
            )
          : null,
      body: _body(forbidden),
    );
  }

  Widget _body(bool forbidden) {
    if (_loading && _works == null && _error == null) return const LoadingView();
    if (_error != null && _works == null && _approvals.isEmpty) {
      return ErrorView(message: '$_error', onRetry: _loadAll, forbidden: forbidden);
    }
    final works = _works ?? const <Map<String, dynamic>>[];
    return RefreshList(
      onRefresh: _loadAll,
      children: [
        if (_approvals.isNotEmpty) ..._approvalsBlock(),
        if (_error != null && _works == null)
          ErrorView(message: '$_error', onRetry: _loadAll, forbidden: forbidden)
        else ...[
          _filters(),
          if (works.isEmpty)
            EmptyView(
              icon: Icons.construction_outlined,
              title: _object.isEmpty && _status.isEmpty ? 'Работ пока нет' : 'Под отбор ничего не попало',
              hint: _object.isEmpty && _status.isEmpty
                  ? (_canCreate ? 'Заведите работу кнопкой «Новая работа» внизу.' : 'Здесь появятся работы, которые вам поручат.')
                  : 'Снимите отбор по объекту или статусу.',
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(2, 4, 2, 8),
              child: Text('Работ: ${works.length}', style: const TextStyle(color: Brand.muted, fontSize: 13)),
            ),
            for (final work in works) _workCard(work),
          ],
        ],
      ],
    );
  }

  List<Widget> _approvalsBlock() => [
        SectionTitle('Ждут моей приёмки',
            trailing: StatusChip('${_approvals.length}', tone: Tone.warning)),
        for (final approval in _approvals) _approvalCard(approval),
      ];

  Widget _approvalCard(Map<String, dynamic> approval) {
    final workId = '${approval['work_entry']}';
    final title = str(approval['work_entry_title'], '') .isNotEmpty
        ? str(approval['work_entry_title'])
        : str(approval['contractor_name'], 'Работа без названия');
    final amount = toNum(approval['contract_amount']) ?? 0;
    final details = [
      str(approval['residential_complex_name'], ''),
      if (str(approval['work_entry_title'], '').isNotEmpty) str(approval['contractor_name'], ''),
      if (amount > 0) money(amount),
    ].where((s) => s.isNotEmpty).join(' · ');
    final requestedBy = str(approval['requested_by_name'], '');
    return RowCard(
      title: title,
      subtitle: [
        if (details.isNotEmpty) details,
        'Запрошено ${dateTime(approval['requested_at'])}${requestedBy.isEmpty ? '' : ', $requestedBy'}',
      ].join('\n'),
      onTap: () => _openWork(workId),
      bottom: Row(
        children: [
          Expanded(
            child: OutlinedButton(
              onPressed: () async {
                if (await returnWork(context, _api, workId)) _loadAll();
              },
              child: const Text('Вернуть'),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: FilledButton(
              onPressed: () async {
                if (await acceptWork(context, _api, workId)) _loadAll();
              },
              child: const Text('Принять'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filters() {
    final objectName = _objects
        .firstWhere((o) => '${o['id']}' == _object, orElse: () => const {})['name'];
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_objects.length > 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _chip('Все объекты', _object.isEmpty, () => _setFilter(object: '')),
                  for (final o in _objects) _chip(str(o['name']), _object == '${o['id']}', () => _setFilter(object: '${o['id']}')),
                ],
              ),
            )
          else if (objectName != null)
            Text(str(objectName), style: const TextStyle(color: Brand.muted)),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (key, label) in workStatusFilters) _chip(label, _status == key, () => _setFilter(status: key)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(String label, bool selected, VoidCallback onTap) => Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          selectedColor: Brand.greenSoft,
          labelStyle: TextStyle(
            color: selected ? Brand.action : Brand.graphite,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
          onSelected: (_) => onTap(),
        ),
      );

  Widget _workCard(Map<String, dynamic> work) {
    final overdue = toNum(work['overdue_days']) ?? 0;
    // Этапы и сметы компания не ведёт: в подписи — только объект.
    final where = _object.isEmpty ? str(work['residential_complex_name'], '') : '';
    final photos = (work['photos'] as List?)?.length ?? 0;
    return RowCard(
      title: str(work['title'], 'Работа без названия'),
      subtitle: [
        if (where.isNotEmpty) where,
        workDoer(work),
      ].join('\n'),
      trailing: StatusChip(workStatusLabel(work['work_status']), tone: workStatusTone(work['work_status'])),
      onTap: () => _openWork('${work['id']}'),
      bottom: Row(
        children: [
          Expanded(
            child: Text(workAmount(work),
                style: const TextStyle(fontWeight: FontWeight.w600), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          if (photos > 0) ...[
            const Icon(Icons.photo_outlined, size: 16, color: Brand.muted),
            const SizedBox(width: 3),
            Text('$photos', style: const TextStyle(color: Brand.muted, fontSize: 13)),
            const SizedBox(width: 10),
          ],
          if (overdue > 0 && !workClosed(work))
            StatusChip('просрочка ${overdue.toInt()} дн.', tone: Tone.danger)
          // В списке срок показываем, только когда он есть: «не заданы» без подписи непонятно.
          else if (work['contract_term_start'] != null || work['contract_term_end'] != null)
            Text(workTerm(work), style: const TextStyle(color: Brand.muted, fontSize: 12.5)),
        ],
      ),
    );
  }
}

/// Открыть раздел «Строительные работы» веб-версии с выбранным объектом.
Future<void> openWorksWeb(BuildContext context, {String objectId = ''}) => WebScreen.open(
      context,
      objectId.isEmpty ? '/building/work' : '/building/work?residential_complex=$objectId',
      'Строительные работы',
    );
