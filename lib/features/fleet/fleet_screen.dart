import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../stock/pickers.dart';
import '../web/web_screen.dart';
import 'fleet_fuel_logic.dart';
import 'fleet_fuel_screen.dart';
import 'fleet_job_screen.dart';
import 'fleet_logic.dart';
import 'fleet_parts.dart';
import 'fleet_report_screen.dart';
import 'fleet_staff_screen.dart';

/// Спецтехника: водитель видит свободную технику, берёт её в работу и сдаёт отчёт;
/// ответственный принимает работу. История — кто брал, что сделал, кто принял. Топливо — запас
/// и выданные на него деньги. Сводка за период — моточасы, топливо, выходы и начисления.
class FleetScreen extends StatefulWidget {
  const FleetScreen({super.key});

  @override
  State<FleetScreen> createState() => _FleetScreenState();
}

enum _Tab { park, review, history, fuel, summary }

class _FleetScreenState extends State<FleetScreen> {
  _Tab _tab = _Tab.park;
  String _show = 'all';
  int _version = 0;

  void _reload() => setState(() => _version++);

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Спецтехника'),
        actions: [
          IconButton(
            tooltip: 'Открыть в полной версии',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => WebScreen.open(context, '/building/tender/fleet', 'Спецтехника'),
          ),
        ],
      ),
      body: Loader<Map<String, dynamic>>(
        key: ValueKey(_version),
        load: () async => asMap(await api.get('$fleetBase/')),
        builder: (context, home, reload) {
          final access = asMap(home['access']);
          final review = asList(home['review']);
          final seeAll = access['can_see_all'] == true;
          // Снабженцу без техники парк и история не нужны — сразу топливо.
          if (isSupplierOnly(access)) return FleetFuel(home: home);
          final tabs = <_Tab, String>{
            _Tab.park: 'Техника',
            if (access['can_accept'] == true) _Tab.review: review.isEmpty ? 'Приёмка' : 'Приёмка · ${review.length}',
            _Tab.history: seeAll ? 'История' : 'Мои работы',
            if (access['can_fuel'] == true) _Tab.fuel: 'Топливо',
            if (seeAll) _Tab.summary: 'Сводка',
          };
          final tab = tabs.containsKey(_tab) ? _tab : _Tab.park;
          final objects = asList(home['objects']).map((o) => PickOption('${o['id']}', str(o['name']))).toList();

          Future<void> openJob(Map<String, dynamic> job) async {
            final changed = await Navigator.push<bool>(
                context, MaterialPageRoute(builder: (_) => FleetJobScreen(job: job, objects: objects, drivers: asList(home['drivers']))));
            if (changed == true) _reload();
          }

          return Column(
            children: [
              SizedBox(
                height: 48,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
                  children: [
                    for (final entry in tabs.entries) ...[
                      ChoiceChip(
                        label: Text(entry.value),
                        selected: tab == entry.key,
                        onSelected: (_) => setState(() => _tab = entry.key),
                      ),
                      const SizedBox(width: 8),
                    ],
                  ],
                ),
              ),
              Expanded(
                child: switch (tab) {
                  _Tab.park => _Park(
                      home: home,
                      objects: objects,
                      show: _show,
                      onShow: (value) => setState(() => _show = value),
                      onRefresh: reload,
                      onChanged: _reload,
                      openJob: openJob,
                    ),
                  _Tab.review => RefreshList(
                      onRefresh: reload,
                      empty: const EmptyView(
                          icon: Icons.fact_check_outlined, title: 'Все работы приняты', hint: 'Когда водитель сдаст отчёт, он появится здесь.'),
                      children: [for (final job in review) _JobCard(job: job, onTap: () => openJob(job))],
                    ),
                  _Tab.history => _History(seeAll: seeAll, openJob: openJob),
                  _Tab.fuel => FleetFuel(home: home),
                  _Tab.summary => const _Summary(),
                },
              ),
            ],
          );
        },
      ),
    );
  }
}

/// Плашка «у вас в работе» или «отчёт вернули» — первое, что видит водитель.
class _MineCard extends StatelessWidget {
  const _MineCard({required this.job, required this.onReport, required this.onOpen});
  final Map<String, dynamic> job;
  final VoidCallback onReport;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final returned = job['status'] == 'returned';
    final color = returned ? Brand.danger : Brand.action;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Container(
            decoration: BoxDecoration(border: Border(left: BorderSide(color: color, width: 4))),
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(returned ? 'Отчёт вернули на доработку' : 'У вас в работе',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: color)),
              const SizedBox(height: 4),
              Text(str(job['equipment_name']), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(height: 3),
              Text(
                returned
                    ? [str(job['decided_by_name'], ''), str(job['decision_comment'], '')].where((s) => s.isNotEmpty).join(': ')
                    : ['взяли ${dayShort(job['started_at'])} в ${clock(job['started_at'])}', str(job['object_name'], ''), str(job['task'], '')]
                        .where((s) => s.isNotEmpty)
                        .join(' · '),
                style: const TextStyle(color: Brand.muted, fontSize: 13),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: onReport, child: Text(returned ? 'Исправить отчёт' : 'Сдать отчёт')),
            ]),
          ),
        ),
      ),
    );
  }
}

class _Park extends StatelessWidget {
  const _Park({
    required this.home,
    required this.objects,
    required this.show,
    required this.onShow,
    required this.onRefresh,
    required this.onChanged,
    required this.openJob,
  });
  final Map<String, dynamic> home;
  final List<PickOption> objects;
  final String show;
  final ValueChanged<String> onShow;
  final Future<void> Function() onRefresh;
  final VoidCallback onChanged;
  final Future<void> Function(Map<String, dynamic> job) openJob;

  bool _match(Map<String, dynamic> unit, String filter) => switch (filter) {
        'all' => true,
        'own' || 'rent' => unit['ownership'] == filter,
        _ => asMap(unit['state'])['code'] == filter,
      };

  Future<void> _take(BuildContext context, Map<String, dynamic> unit) async {
    final taken = await showFormSheet<String>(
      context,
      (_) => _TakeSheet(
        unit: unit,
        objects: objects,
        manage: asMap(home['access'])['can_manage'] == true,
        drivers: asList(home['drivers']),
      ),
    );
    if (taken == null) return;
    if (context.mounted) toast(context, taken);
    onChanged();
  }

  Future<void> _report(BuildContext context, Map<String, dynamic> job) async {
    final done = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => FleetReportScreen(job: job, objects: objects)));
    if (done == true) onChanged();
  }

  /// Руководитель открывает чужую работу прямо из списка техники.
  Future<void> _openBusy(BuildContext context, Map<String, dynamic> unit) async {
    final api = AppScope.of(context).api;
    try {
      final job = asMap(await api.get('$fleetBase/jobs/${unit['job']}/'));
      await openJob(job);
    } catch (error) {
      if (context.mounted) toast(context, '$error', error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final access = asMap(home['access']);
    final park = asList(home['park']);
    final mine = asList(home['mine']);
    final holding = mine.any((job) => job['status'] == 'active');
    final canDrive = access['can_drive'] == true;
    final canTake = canDrive && (access['can_manage'] == true || !holding);
    final rows = park.where((unit) => _match(unit, show)).toList();
    const filters = {'all': 'Вся', 'free': 'Свободна', 'busy': 'В работе', 'repair': 'В ремонте', 'own': 'Собственная', 'rent': 'В аренде'};

    return RefreshList(
      onRefresh: onRefresh,
      children: [
        for (final job in mine) _MineCard(job: job, onReport: () => _report(context, job), onOpen: () => openJob(job)),
        SizedBox(
          height: 40,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              for (final entry in filters.entries) ...[
                FilterChip(
                  label: Text('${entry.value} · ${park.where((u) => _match(u, entry.key)).length}'),
                  selected: show == entry.key,
                  showCheckmark: false,
                  onSelected: (_) => onShow(entry.key),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        const SizedBox(height: 10),
        if (rows.isEmpty)
          EmptyView(
            icon: Icons.agriculture_outlined,
            title: park.isEmpty ? 'Техники пока нет' : 'Такой техники сейчас нет',
            hint: park.isEmpty ? 'Технику добавляет руководитель в полной версии — «Техника PRO».' : null,
          ),
        for (final unit in rows)
          Builder(builder: (context) {
            final state = asMap(unit['state']);
            final free = unit['free'] == true;
            final busy = state['code'] == 'busy';
            final last = asMap(unit['last']);
            final line = unitLine(unit);
            return RowCard(
              title: str(unit['name']),
              subtitle: line.isEmpty ? null : line,
              onTap: busy && access['can_see_all'] == true && unit['job'] != null ? () => _openBusy(context, unit) : null,
              bottom: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Wrap(spacing: 6, runSpacing: 6, children: [
                  StatusChip(str(state['label']), tone: fleetTone(state['tone'])),
                  StatusChip(ownershipLabel(unit['ownership']), tone: unit['ownership'] == 'rent' ? Tone.gold : Tone.neutral),
                ]),
                if (busy && str(unit['task'], '').isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('с ${clock(unit['since'])} · ${unit['task']}', style: const TextStyle(fontSize: 13, color: Brand.muted)),
                ] else if (last.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text('Последняя работа: ${str(last['work_done'])} — ${date(last['date'])}, ${str(last['driver_name'])}',
                      style: const TextStyle(fontSize: 13, color: Brand.muted)),
                ],
                // Пока за водителем числится техника, новую взять нельзя — кнопки не показываем:
                // плашка «У вас в работе» сверху уже говорит, что делать.
                if (free && canTake) ...[
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      style: FilledButton.styleFrom(backgroundColor: Brand.greenSoft, foregroundColor: Brand.action),
                      onPressed: () => _take(context, unit),
                      child: const Text('Взять в работу'),
                    ),
                  ),
                ],
              ]),
            );
          }),
      ],
    );
  }
}

/// Взять технику: что будете делать, на каком объекте и когда; сразу можно записать заправку.
/// Руководитель записывает работу и за другого человека. Возвращает текст «готово».
class _TakeSheet extends StatefulWidget {
  const _TakeSheet({required this.unit, required this.objects, required this.manage, required this.drivers});
  final Map<String, dynamic> unit;
  final List<PickOption> objects;
  final bool manage;
  final List<Map<String, dynamic>> drivers;

  @override
  State<_TakeSheet> createState() => _TakeSheetState();
}

class _TakeSheetState extends State<_TakeSheet> {
  static const _self = PickOption('', 'Я сам');
  static const _other = PickOption('-', 'Нет в списке', hint: 'Вписать имя вручную');

  final _task = TextEditingController();
  final _stock = TextEditingController();
  final _bought = TextEditingController();
  final _price = TextEditingController();
  final _name = TextEditingController();
  late PickOption? _object = widget.objects.where((o) => o.id == '${widget.unit['object'] ?? ''}').firstOrNull;
  DateTime _day = DateTime.now();
  PickOption _driver = _self;
  Map<String, String> _errors = const {};
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_task, _stock, _bought, _price, _name]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickObject() async {
    final picked = await pickOption(context,
        title: 'Объект', options: [const PickOption('', 'Без объекта'), ...widget.objects], selectedId: _object?.id ?? '');
    if (picked != null) setState(() => _object = picked.id.isEmpty ? null : picked);
  }

  Future<void> _pickDay() async {
    final day = await pickPastDay(context, _day);
    if (day != null) setState(() => _day = day);
  }

  Future<void> _pickDriver() async {
    final picked = await pickOption(context,
        title: 'Кто работает',
        options: [
          _self,
          _other,
          for (final d in widget.drivers) PickOption('${d['id']}', str(d['name']), hint: d['driver'] == true ? 'водитель' : null),
        ],
        selectedId: _driver.id);
    if (picked != null) setState(() => _driver = picked);
  }

  Future<void> _save() async {
    final byName = _driver.id == _other.id;
    final errors = validateTake(
        task: _task.text, stock: _stock.text, bought: _bought.text, price: _price.text, byName: byName, driverName: _name.text);
    setState(() {
      _errors = errors;
      _error = null;
    });
    if (errors.isNotEmpty) return;
    final api = AppScope.of(context).api;
    final who = byName ? _name.text.trim() : (_driver.id.isEmpty ? '' : _driver.label);
    setState(() => _busy = true);
    try {
      await api.post(
        '$fleetBase/equipment/${widget.unit['id']}/take/',
        body: takeBody(
          task: _task.text,
          day: _day,
          object: _object?.id ?? '',
          stock: _stock.text,
          bought: _bought.text,
          price: _price.text,
          driver: byName ? '' : _driver.id,
          driverName: byName ? _name.text : '',
        ),
      );
      if (mounted) {
        Navigator.pop(context, who.isEmpty ? 'Техника за вами. После работы сдайте отчёт.' : 'Техника записана: $who.');
      }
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
    final refuel = (toNum(_bought.text) ?? 0) > 0;
    return SheetForm(
      title: str(widget.unit['name']),
      subtitle: [unitLine(widget.unit), ownershipLabel(widget.unit['ownership']).toLowerCase()].where((s) => s.isNotEmpty).join(' · '),
      action: 'Взять в работу',
      onAction: _save,
      busy: _busy,
      error: _error,
      children: [
        TextField(
          controller: _task,
          autofocus: true,
          maxLength: 300,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
              labelText: 'Какую работу будете делать *',
              hintText: 'Разработка котлована, вывоз грунта',
              counterText: '',
              errorText: _errors['task']),
        ),
        const SizedBox(height: 12),
        PickField(label: 'Объект', value: _object?.label, placeholder: 'Без объекта', onTap: _pickObject),
        PickField(label: 'Дата работы', value: date(_day.toIso8601String()), onTap: _pickDay),
        if (widget.manage) ...[
          PickField(label: 'Кто работает', value: _driver.label, onTap: _pickDriver),
          if (_driver.id == _other.id)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _name,
                maxLength: 255,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: 'Имя и фамилия *', counterText: '', errorText: _errors['driver_name']),
              ),
            ),
        ],
        const Padding(
          padding: EdgeInsets.fromLTRB(2, 4, 2, 10),
          child: Text('Заправка', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: NumField(controller: _stock, label: 'Из запаса, л', error: _errors['fuel_stock_liters']),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: NumField(
                controller: _bought,
                label: 'На заправке, л',
                error: _errors['fuel_bought_liters'],
                onChanged: (_) => setState(() {})),
          ),
        ]),
        if (refuel) NumField(controller: _price, label: 'Цена за литр, сом *', error: _errors['fuel_price']),
        const Text('Если не заправлялись — оставьте пустым. Поправить можно в отчёте.',
            style: TextStyle(fontSize: 12.5, color: Brand.muted)),
      ],
    );
  }
}

class _JobCard extends StatelessWidget {
  const _JobCard({required this.job, required this.onTap});
  final Map<String, dynamic> job;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final reported = isReported(job);
    final totals = jobTotals(job);
    final decision = decisionText(job);
    final work = reported && str(job['work_done'], '').isNotEmpty ? str(job['work_done']) : str(job['task']);
    return RowCard(
      title: str(job['equipment_name']),
      subtitle: [date(job['date']), timeRange(job), str(job['driver_name'], '')].where((s) => s.isNotEmpty).join(' · '),
      trailing: StatusChip(str(job['status_label']), tone: fleetTone(job['tone'])),
      onTap: onTap,
      bottom: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(work, style: const TextStyle(fontSize: 14.5)),
        const SizedBox(height: 4),
        Text(
          [str(job['object_name'], 'без объекта'), if (totals.isNotEmpty) totals].join(' · '),
          style: const TextStyle(fontSize: 13, color: Brand.muted),
        ),
        if (decision.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(decision, style: const TextStyle(fontSize: 13, color: Brand.muted)),
        ],
      ]),
    );
  }
}

/// История работ: водитель видит свои, приёмщик и руководитель — все.
class _History extends StatefulWidget {
  const _History({required this.seeAll, required this.openJob});
  final bool seeAll;
  final Future<void> Function(Map<String, dynamic> job) openJob;

  @override
  State<_History> createState() => _HistoryState();
}

class _HistoryState extends State<_History> {
  String _status = '';
  Future<Map<String, dynamic>>? _month;

  /// Табель водителя за этот месяц; не загрузился — карточку просто не показываем.
  Future<Map<String, dynamic>> _loadMonth(Api api) async {
    try {
      return asMap(await api.get('$fleetBase/staff/'));
    } catch (_) {
      return const {};
    }
  }

  static const _filters = {'': 'Все', 'open': 'Без отчёта', 'review': 'На приёмке', 'accepted': 'Принятые', 'returned': 'Возвращённые'};

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    if (!widget.seeAll) _month ??= _loadMonth(api);
    return Column(children: [
      SizedBox(
        height: 44,
        child: ListView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
          children: [
            for (final entry in _filters.entries) ...[
              FilterChip(
                label: Text(entry.value),
                selected: _status == entry.key,
                showCheckmark: false,
                onSelected: (_) => setState(() => _status = entry.key),
              ),
              const SizedBox(width: 8),
            ],
          ],
        ),
      ),
      Expanded(
        child: Loader<List<Map<String, dynamic>>>(
          key: ValueKey(_status),
          load: () async => asList(await api.get('$fleetBase/jobs/', query: {'status': _status, 'limit': 100})),
          builder: (context, rows, reload) => RefreshList(
            onRefresh: () {
              if (_month != null) setState(() => _month = _loadMonth(api));
              return reload();
            },
            children: [
              if (_month != null)
                FutureBuilder<Map<String, dynamic>>(
                  future: _month,
                  builder: (context, snap) => snap.hasData ? StaffMonthCard(staff: snap.data!) : const SizedBox.shrink(),
                ),
              if (rows.isEmpty)
                EmptyView(
                  icon: Icons.history,
                  title: _status.isEmpty ? 'Работ пока не было' : 'Таких работ нет',
                  hint: _status.isEmpty ? 'Здесь появится каждая работа: кто взял технику, что сделал и кто принял.' : null,
                ),
              for (final job in rows) _JobCard(job: job, onTap: () => widget.openJob(job)),
            ],
          ),
        ),
      ),
    ]);
  }
}

/// Сводка за период: кто сколько отработал, по технике, по объектам, топливо и запас.
class _Summary extends StatefulWidget {
  const _Summary();

  @override
  State<_Summary> createState() => _SummaryState();
}

class _SummaryState extends State<_Summary> {
  String _period = 'month';

  Map<String, String> _range() {
    final now = DateTime.now();
    final DateTime from;
    DateTime to = now;
    switch (_period) {
      case 'prev':
        from = DateTime(now.year, now.month - 1, 1);
        to = DateTime(now.year, now.month, 0);
      case 'year':
        from = DateTime(now.year, 1, 1);
      default:
        from = DateTime(now.year, now.month, 1);
    }
    return {'date_from': isoDay(from), 'date_to': isoDay(to)};
  }

  List<Widget> _table(String title, List<Map<String, dynamic>> rows, {bool equipment = false}) => [
        SectionTitle(title),
        if (rows.isEmpty) const Padding(padding: EdgeInsets.only(bottom: 8), child: Text('За период отчётов нет', style: TextStyle(color: Brand.muted))),
        for (final row in rows)
          RowCard(
            title: str(row['name']),
            subtitle: [
              if (equipment) ownershipLabel(row['ownership']).toLowerCase(),
              if (row['days'] != null) daysLabel(row['days']),
              '${row['jobs']} отч.',
              '${number(row['fuel_liters'])} л',
              if (equipment && row['liters_per_hour'] != null) '${number(row['liters_per_hour'], digits: 1)} л/ч',
              som(row['fuel_cost']),
            ].join(' · '),
            trailing: Text('${number(row['hours'], digits: 1)} ч', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
      ];

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
        child: SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'month', label: Text('Этот месяц')),
              ButtonSegment(value: 'prev', label: Text('Прошлый')),
              ButtonSegment(value: 'year', label: Text('Год')),
            ],
            selected: {_period},
            onSelectionChanged: (s) => setState(() => _period = s.first),
          ),
        ),
      ),
      Expanded(
        child: Loader<Map<String, dynamic>>(
          key: ValueKey(_period),
          load: () async => asMap(await api.get('$fleetBase/summary/', query: _range())),
          builder: (context, data, reload) {
            final total = asMap(data['total']);
            final stock = asMap(data['stock']);
            final park = asMap(data['park']);
            final pending = total['pending'] ?? 0;
            return RefreshList(
              onRefresh: reload,
              children: [
                TileGrid(children: [
                  StatTile(
                      label: 'Моточасы',
                      value: number(total['hours'], digits: 1),
                      hint: '${total['jobs']} отчётов${pending != 0 ? ', ждут приёмки $pending' : ''}'),
                  StatTile(
                      label: 'Топливо, л',
                      value: number(total['fuel_liters']),
                      hint: 'из запаса ${number(total['fuel_stock_liters'])} · заправка ${number(total['fuel_bought_liters'])}'),
                  StatTile(label: 'Сумма топлива', value: som(total['fuel_cost'])),
                  StatTile(
                      label: 'Остаток запаса, л',
                      value: number(stock['balance_liters']),
                      tone: stock['negative'] == true ? Tone.danger : Tone.neutral,
                      hint: (toNum(stock['price']) ?? 0) > 0 ? 'средняя цена ${number(stock['price'])} сом/л' : 'покупок пока не было'),
                  StatTile(label: 'Парк', value: '${park['total'] ?? 0}', hint: 'собственная ${park['own'] ?? 0} · в аренде ${park['rent'] ?? 0}'),
                  StatTile(
                      label: 'Расход, л на моточас',
                      value: total['liters_per_hour'] == null ? '—' : number(total['liters_per_hour'], digits: 1),
                      hint: 'в работе сейчас: ${park['busy'] ?? 0}'),
                ]),
                if (data['staff'] is Map) StaffBlock(staff: asMap(data['staff']), onChanged: reload),
                ..._table('Кто сколько отработал', asList(data['drivers'])),
                ..._table('По технике', asList(data['equipment']), equipment: true),
                ..._table('По объектам', asList(data['objects'])),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: () => WebScreen.open(context, '/building/tender/fleet?tab=fuel', 'Топливо'),
                  icon: const Icon(Icons.local_gas_station_outlined),
                  label: const Text('Корректировка запаса топлива'),
                ),
              ],
            );
          },
        ),
      ),
    ]);
  }
}
