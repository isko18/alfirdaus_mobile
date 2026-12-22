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

/// Открыть «Выходы» человека за период табеля [staff] (ответ `/staff/` или `summary.staff`).
Future<void> openStaff(BuildContext context, Map<String, dynamic> staff, Map<String, dynamic> row) => Navigator.push<void>(
      context,
      MaterialPageRoute(
        builder: (_) => FleetStaffScreen(
          userId: '${row['id']}',
          name: str(row['name']),
          dateFrom: '${staff['date_from'] ?? ''}',
          dateTo: '${staff['date_to'] ?? ''}',
        ),
      ),
    );

/// Блок сводки «Кто сколько работал и заработал»: выходы, моточасы и начислено по людям.
class StaffBlock extends StatefulWidget {
  const StaffBlock({super.key, required this.staff, required this.onChanged});
  final Map<String, dynamic> staff;
  final VoidCallback onChanged;

  @override
  State<StaffBlock> createState() => _StaffBlockState();
}

class _StaffBlockState extends State<StaffBlock> {
  bool _all = false;

  Future<void> _open(Map<String, dynamic> row) async {
    await openStaff(context, widget.staff, row);
    // Выходы и оплату могли поменять — пересчитываем сводку.
    if (mounted && (widget.staff['can_mark'] == true || widget.staff['can_pay'] == true)) widget.onChanged();
  }

  @override
  Widget build(BuildContext context) {
    final staff = widget.staff;
    final all = asList(staff['rows']);
    final shown = visibleStaff(all);
    final hidden = all.length - shown.length;
    final canEdit = staff['can_mark'] == true || staff['can_pay'] == true;
    final rows = _all ? all : shown;
    final total = asMap(staff['total']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Кто сколько работал и заработал'),
      if (rows.isEmpty)
        const Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('За период выходов нет', style: TextStyle(color: Brand.muted)),
        ),
      for (final row in rows)
        RowCard(
          title: str(row['name']),
          subtitle: [str(row['role'], ''), staffLine(row)].where((s) => s.isNotEmpty).join(' · '),
          trailing: showsEarned(row) ? Text(som(row['earned']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)) : null,
          onTap: () => _open(row),
        ),
      if (shown.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(2, 0, 2, 4),
          child: Text(
            ['Всего: ${daysLabel(total['days'])}', if (total['earned'] != null) 'начислено ${som(total['earned'])}'].join(' · '),
            style: const TextStyle(fontSize: 13, color: Brand.muted),
          ),
        ),
      // Первый выход человеку без оплаты отмечают отсюда: иначе его нет в списке.
      if (canEdit && hidden > 0)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            style: TextButton.styleFrom(foregroundColor: Brand.action, visualDensity: VisualDensity.compact),
            onPressed: () => setState(() => _all = !_all),
            child: Text(_all ? 'Скрыть тех, у кого нет выходов' : 'Показать всех сотрудников · ещё $hidden'),
          ),
        ),
    ]);
  }
}

/// Карточка водителя над «Моими работами»: выходы, моточасы и начислено за этот месяц.
class StaffMonthCard extends StatelessWidget {
  const StaffMonthCard({super.key, required this.staff});
  final Map<String, dynamic> staff;

  @override
  Widget build(BuildContext context) {
    final row = asList(staff['rows']).firstOrNull;
    if (row == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => openStaff(context, staff, row),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('В этом месяце', style: TextStyle(fontSize: 12.5, color: Brand.muted)),
                  const SizedBox(height: 3),
                  Text(monthLine(row), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
                ]),
              ),
              const Icon(Icons.chevron_right, color: Brand.muted),
            ]),
          ),
        ),
      ),
    );
  }
}

/// «Выходы» одного человека за период: каждый день, откуда он взялся, и расчёт начисленного.
/// Кому можно — отмечает выход и снимает ручную отметку; владелец задаёт оплату труда.
class FleetStaffScreen extends StatefulWidget {
  const FleetStaffScreen({super.key, required this.userId, required this.name, required this.dateFrom, required this.dateTo});
  final String userId;
  final String name;
  final String dateFrom;
  final String dateTo;

  @override
  State<FleetStaffScreen> createState() => _FleetStaffScreenState();
}

class _FleetStaffScreenState extends State<FleetStaffScreen> {
  final _loader = GlobalKey<LoaderState<Map<String, dynamic>>>();
  bool _canMark = false;

  String get _path => '$fleetBase/staff/${widget.userId}';

  Future<Map<String, dynamic>> _load() async {
    final api = AppScope.of(context).api;
    final data = asMap(await api.get('$fleetBase/staff/', query: {'date_from': widget.dateFrom, 'date_to': widget.dateTo}));
    if (mounted && _canMark != (data['can_mark'] == true)) setState(() => _canMark = data['can_mark'] == true);
    return data;
  }

  Future<void> _mark() async {
    final api = AppScope.of(context).api;
    final day = await pickPastDay(context, DateTime.now(), first: parseDate(widget.dateFrom), last: parseDate(widget.dateTo));
    if (day == null || !mounted) return;
    final ok = await runAction(context, () => api.post('$_path/days/', body: {'date': isoDay(day), 'on': true}),
        success: 'Выход отмечен: ${date(day.toIso8601String())}');
    if (ok) _loader.currentState?.reload();
  }

  Future<void> _unmark(Map<String, dynamic> mark) async {
    final api = AppScope.of(context).api;
    final ok = await confirm(context, title: 'Снять выход?', text: 'Отметка за ${date(mark['date'])} будет убрана.', action: 'Снять', danger: true);
    if (!ok || !mounted) return;
    final done = await runAction(context, () => api.post('$_path/days/', body: {'date': '${mark['date']}', 'on': false}), success: 'Выход снят');
    if (done) _loader.currentState?.reload();
  }

  Future<void> _pay(Map<String, dynamic> row) async {
    final done = await showFormSheet<String>(context, (_) => _PaySheet(path: '$_path/pay/', row: row));
    if (done == null || !mounted) return;
    toast(context, done);
    _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Выходы')),
      body: Loader<Map<String, dynamic>>(
        key: _loader,
        load: _load,
        builder: (context, data, reload) {
          final row = asList(data['rows']).where((r) => '${r['id']}' == widget.userId).firstOrNull ?? const <String, dynamic>{};
          final marks = asList(row['marks']).reversed.toList();
          final canMark = data['can_mark'] == true;
          final canPay = data['can_pay'] == true;
          final hasMoney = row['earned'] != null;
          final hasPay = row['has_pay'] == true;
          return RefreshList(
            onRefresh: reload,
            children: [
              Text(str(row['name'], widget.name), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 2),
              Text(
                [str(row['role'], ''), '${date(data['date_from'])} – ${date(data['date_to'])}'].where((s) => s.isNotEmpty).join(' · '),
                style: const TextStyle(color: Brand.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              TileGrid(children: [
                StatTile(label: 'Выходов', value: '${(toNum(row['days']) ?? 0).round()}'),
                StatTile(label: 'Моточасы', value: number(row['hours'] ?? 0, digits: 1)),
              ]),
              if (hasMoney || canPay)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      if (hasMoney && hasPay) ...[
                        if ((toNum(row['salary']) ?? 0) > 0)
                          InfoRow('Оклад за период', '${som(row['salary_part'])} (в месяц ${som(row['salary'])})'),
                        if ((toNum(row['shift_rate']) ?? 0) > 0) InfoRow('За выходы', shiftFormula(row)),
                        InfoRow('Итого начислено', som(row['earned'])),
                      ] else
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 6),
                          child: Text('Оплата труда не задана.', style: TextStyle(color: Brand.muted)),
                        ),
                      if (canPay) ...[
                        const SizedBox(height: 4),
                        OutlinedButton.icon(
                          onPressed: () => _pay(row),
                          icon: const Icon(Icons.payments_outlined),
                          label: const Text('Оплата труда'),
                        ),
                        const SizedBox(height: 6),
                      ],
                    ]),
                  ),
                ),
              const SectionTitle('Дни'),
              if (marks.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text('За период выходов нет.', style: TextStyle(color: Brand.muted)),
                ),
              for (final mark in marks)
                Builder(builder: (context) {
                  final manual = mark['source'] != 'fleet';
                  final hours = toNum(mark['hours']) ?? 0;
                  return RowCard(
                    title: markDay(mark['date']),
                    subtitle: [markSource(mark['source']), str(mark['units'], ''), str(mark['note'], '')].where((s) => s.isNotEmpty).join(' · '),
                    trailing: manual && canMark
                        ? IconButton(
                            tooltip: 'Снять выход',
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 40, minHeight: 40),
                            icon: const Icon(Icons.delete_outline, color: Brand.muted),
                            onPressed: () => _unmark(mark),
                          )
                        : hours > 0
                            ? Text('${number(hours, digits: 1)} ч', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700))
                            : null,
                  );
                }),
            ],
          );
        },
      ),
      bottomNavigationBar: !_canMark
          ? null
          : SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(onPressed: _mark, child: const Text('Отметить выход')),
            ),
    );
  }
}

/// Оплата труда: оклад в месяц и ставка за выход. Можно задать оба.
class _PaySheet extends StatefulWidget {
  const _PaySheet({required this.path, required this.row});
  final String path;
  final Map<String, dynamic> row;

  @override
  State<_PaySheet> createState() => _PaySheetState();
}

class _PaySheetState extends State<_PaySheet> {
  late final _salary = TextEditingController(text: fieldNumber(widget.row['salary']));
  late final _rate = TextEditingController(text: fieldNumber(widget.row['shift_rate']));
  Map<String, String> _errors = const {};
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _salary.dispose();
    _rate.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final errors = validatePay(salary: _salary.text, shiftRate: _rate.text);
    setState(() {
      _errors = errors;
      _error = null;
    });
    if (errors.isNotEmpty) return;
    final api = AppScope.of(context).api;
    setState(() => _busy = true);
    try {
      await api.put(widget.path, body: payBody(salary: _salary.text, shiftRate: _rate.text));
      if (mounted) Navigator.pop(context, payCleared(salary: _salary.text, shiftRate: _rate.text) ? 'Оплата труда убрана' : 'Оплата труда сохранена');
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
    return SheetForm(
      title: 'Оплата труда',
      subtitle: str(widget.row['name'], ''),
      action: 'Сохранить',
      onAction: _save,
      busy: _busy,
      error: _error,
      children: [
        NumField(controller: _salary, label: 'Оклад в месяц, сом', error: _errors['salary']),
        NumField(
          controller: _rate,
          label: 'За выход, сом',
          error: _errors['shift_rate'],
          helper: 'Начислено = оклад за дни периода + выходы × ставка. Чтобы убрать оплату, очистите оба поля.',
        ),
      ],
    );
  }
}
