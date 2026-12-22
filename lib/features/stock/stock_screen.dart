import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'pickers.dart';
import 'purchase_request_screen.dart';
import 'stock_logic.dart';
import 'stock_operation_screen.dart';
import 'stock_receive_screen.dart';

/// Вкладка «Склад» — раздел /building/stock веб-версии для телефона: склады объекта, остатки
/// с поиском и суммой, приёмка поставок и перемещений, лента движения, заявки на закуп.
/// Операции (выдать, переместить, списать) — родной формой; остальное — в полной версии.
class StockScreen extends StatefulWidget {
  const StockScreen({super.key});

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockBase {
  _StockBase(this.objects, this.rights);
  final List<Map<String, dynamic>> objects;
  final StockRights rights;
}

class _StockScreenState extends State<StockScreen> {
  Future<_StockBase> _loadBase() async {
    final api = AppScope.of(context).api;
    final results = await Future.wait([api.get('objects/'), api.get('warehouse/rights/')]);
    return _StockBase(asList(results[0]), StockRights(asMap(results[1])));
  }

  @override
  Widget build(BuildContext context) {
    return Loader<_StockBase>(
      load: _loadBase,
      builder: (context, base, reload) {
        if (!base.rights.canView) {
          return Scaffold(
            appBar: AppBar(title: const Text('Склад')),
            body: const ErrorView(message: '', forbidden: true),
          );
        }
        if (base.objects.isEmpty) {
          return Scaffold(
            appBar: AppBar(title: const Text('Склад')),
            body: RefreshList(
              onRefresh: reload,
              children: const [
                EmptyView(
                  icon: Icons.warehouse_outlined,
                  title: 'Нет объектов',
                  hint: 'Склады привязаны к объектам. Доступ к объекту выдаёт руководитель.',
                ),
              ],
            ),
          );
        }
        return _StockHome(base: base);
      },
    );
  }
}

enum _Tab { balances, incoming, moves, mine, purchase }

class _StockHome extends StatefulWidget {
  const _StockHome({required this.base});
  final _StockBase base;

  @override
  State<_StockHome> createState() => _StockHomeState();
}

class _StockHomeState extends State<_StockHome> {
  late Map<String, dynamic> _object = widget.base.objects.first;
  List<Map<String, dynamic>>? _warehouses;
  String _warehouse = '';
  _Tab _tab = _Tab.balances;
  int _version = 0;
  bool _started = false;

  StockRights get _rights => widget.base.rights;
  bool get _master => _rights.isMaster;
  String get _rc => '${_object['id']}';
  Api get _api => AppScope.of(context).api;

  List<_Tab> get _tabs => _master
      ? const [_Tab.mine, _Tab.balances, _Tab.purchase]
      : const [_Tab.balances, _Tab.incoming, _Tab.moves, _Tab.purchase];

  @override
  void initState() {
    super.initState();
    _tab = _tabs.first;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _loadWarehouses();
    }
  }

  Future<void> _loadWarehouses() async {
    try {
      final data = await _api.get('warehouse/warehouses/', query: {'residential_complex': _rc, 'status': 'all', 'page_size': 200});
      if (!mounted) return;
      setState(() => _warehouses = asList(data));
    } catch (error) {
      if (!mounted) return;
      setState(() => _warehouses = const []);
      toast(context, '$error', error: true);
    }
  }

  void _refresh() => setState(() => _version++);

  List<Map<String, dynamic>> get _activeWarehouses =>
      (_warehouses ?? const []).where((w) => w['is_active'] != false && w['status'] != 'closed').toList();

  /// Склады объекта, где я провожу операции.
  List<Map<String, dynamic>> get _operable =>
      _activeWarehouses.where((w) => _rights.canOperate('${w['id']}')).toList();

  String get _warehouseLabel {
    if (_warehouse.isEmpty) return 'Все склады';
    final w = (_warehouses ?? const []).where((w) => '${w['id']}' == _warehouse).firstOrNull;
    return str(w?['name'], 'Склад');
  }

  Future<void> _pickObject() async {
    final picked = await pickOption(context,
        title: 'Объект',
        selectedId: _rc,
        options: [
          for (final o in widget.base.objects) PickOption('${o['id']}', str(o['name']), hint: str(o['address'], '')),
        ]);
    if (picked == null || picked.id == _rc) return;
    setState(() {
      _object = widget.base.objects.firstWhere((o) => '${o['id']}' == picked.id);
      _warehouse = '';
      _warehouses = null;
      _version++;
    });
    _loadWarehouses();
  }

  Future<void> _pickWarehouse() async {
    final picked = await pickOption(context,
        title: 'Склад',
        selectedId: _warehouse,
        options: [
          const PickOption('', 'Все склады объекта'),
          for (final w in _warehouses ?? const <Map<String, dynamic>>[])
            PickOption('${w['id']}', str(w['name']),
                hint: [
                  if (str(w['kind_display'], '').isNotEmpty) str(w['kind_display']),
                  if (w['status'] == 'closed') 'Закрыт',
                  if (w['manager'] is Map) 'Завскладом: ${str(w['manager'])}',
                ].join(' · ')),
        ]);
    if (picked == null) return;
    setState(() {
      _warehouse = picked.id;
      _version++;
    });
  }

  String _tabLabel(_Tab t) => switch (t) {
        _Tab.balances => 'Остатки',
        _Tab.incoming => 'Приёмка',
        _Tab.moves => 'Движение',
        _Tab.mine => 'У меня',
        _Tab.purchase => 'Закуп',
      };

  bool get _canPurchase {
    final s = AppScope.of(context).session;
    return s.isOwnerLike ||
        s.flag('can_view_building_procurement') ||
        s.flag('can_view_building_work_process') ||
        s.flag('can_submit_building_procurement_request');
  }

  /* ---------- Действия ---------- */

  Future<void> _operation(String docType, {Map<String, dynamic>? row}) async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => StockOperationScreen(
        docType: docType,
        residentialComplex: _rc,
        warehouses: _operable,
        allWarehouses: _activeWarehouses,
        initialWarehouse: row != null ? '${row['warehouse']}' : _defaultWarehouse,
        initialRow: row,
      ),
    ));
    if (done == true) _refresh();
  }

  String? get _defaultWarehouse {
    final ids = _operable.map((w) => '${w['id']}').toList();
    if (_warehouse.isNotEmpty && ids.contains(_warehouse)) return _warehouse;
    return ids.where((id) => _rights.own.contains(id)).firstOrNull ?? ids.firstOrNull;
  }

  Future<void> _operationsSheet() async {
    final canAct = _operable.isNotEmpty;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!canAct)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
                child: Text(
                  _activeWarehouses.isEmpty
                      ? 'У объекта пока нет склада. Склад заводит владелец в «Склады ЖК» полной версии.'
                      : 'Операции по складам объекта проводят завскладом и сотрудники с доступом. Попросить доступ можно в полной версии.',
                  style: const TextStyle(color: Brand.muted),
                ),
              ),
            if (canAct) ...[
              _opTile(context, 'receive', Icons.move_to_inbox_outlined, 'Принять', 'Поставка из закупки или перемещение'),
              _opTile(context, 'issue', Icons.outbox_outlined, 'Выдать', 'Сотруднику или подрядчику под ответственность'),
              if (_rights.canTransfer)
                _opTile(context, 'transfer', Icons.swap_horiz, 'Переместить', 'На другой склад объекта'),
              if (_rights.canWriteOff)
                _opTile(context, 'write_off', Icons.remove_circle_outline, 'Списать', 'Порча, недостача, иное'),
            ],
            _opTile(context, 'web', Icons.open_in_new, 'Открыть в полной версии',
                'Возвраты, инвентаризация, заявки на выдачу, начальные остатки'),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'receive':
        setState(() => _tab = _Tab.incoming);
      case 'web':
        _openWeb();
      default:
        _operation(choice);
    }
  }

  Widget _opTile(BuildContext context, String key, IconData icon, String title, String hint) => ListTile(
        leading: Icon(icon, color: Brand.action),
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(hint),
        onTap: () => Navigator.pop(context, key),
      );

  void _openWeb() {
    final query = _warehouse.isEmpty ? '' : '?warehouse=$_warehouse';
    WebScreen.open(context, '/building/stock$query', 'Склады');
  }

  Future<void> _newPurchase() async {
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => PurchaseRequestScreen(objects: widget.base.objects, initialObject: _rc),
    ));
    if (done == true) _refresh();
  }

  Future<void> _openIncoming(Map<String, dynamic> row) async {
    final type = '${row['type'] ?? ''}';
    if (type != 'procurement' && type != 'transfer') {
      WebScreen.open(context, '/building/stock?tab=incoming', 'Ожидается приёмка');
      return;
    }
    final warehouse = '${row['warehouse'] ?? ''}';
    if (!_rights.canOperate(warehouse)) {
      toast(context, 'Принимает завскладом склада «${str(row['warehouse_name'])}» или сотрудник с доступом.', error: true);
      return;
    }
    final done = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => StockReceiveScreen(incoming: row, rights: _rights),
    ));
    if (done == true) _refresh();
  }

  void _rowActions(Map<String, dynamic> row) {
    final wh = '${row['warehouse']}';
    final can = _rights.canOperate(wh) && qtyNum(row['available']) > 0;
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(str(row['name']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              InfoRow('Склад', str(row['warehouse_name'])),
              InfoRow('Доступно', '${number(row['available'], digits: 3)} ${str(row['unit'], '')}'),
              if (qtyNum(row['reserved']) > 0) InfoRow('В резерве', '${number(row['reserved'], digits: 3)} ${str(row['unit'], '')}'),
              if (qtyNum(row['quarantine']) > 0) InfoRow('Карантин', '${number(row['quarantine'], digits: 3)} ${str(row['unit'], '')}'),
              if (qtyNum(row['at_holders']) > 0) InfoRow('У мастеров', '${number(row['at_holders'], digits: 3)} ${str(row['unit'], '')}'),
              InfoRow('Средняя цена', money(row['avg_price'])),
              InfoRow('Сумма', money(row['value'])),
              const SizedBox(height: 12),
              if (can) ...[
                FilledButton(
                  onPressed: () {
                    Navigator.pop(sheet);
                    _operation('issue', row: row);
                  },
                  child: const Text('Выдать'),
                ),
                const SizedBox(height: 8),
                Row(children: [
                  if (_rights.canTransfer)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(sheet);
                          _operation('transfer', row: row);
                        },
                        child: const Text('Переместить'),
                      ),
                    ),
                  if (_rights.canTransfer && _rights.canWriteOff) const SizedBox(width: 8),
                  if (_rights.canWriteOff)
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(sheet);
                          _operation('write_off', row: row);
                        },
                        child: const Text('Списать'),
                      ),
                    ),
                ]),
                const SizedBox(height: 8),
              ],
              OutlinedButton(
                onPressed: () {
                  Navigator.pop(sheet);
                  WebScreen.open(context, '/building/stock?item=${row['stock_item'] ?? row['id']}', 'Карточка материала');
                },
                child: const Text('Карточка материала в полной версии'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /* ---------- Экран ---------- */

  @override
  Widget build(BuildContext context) {
    final key = '$_rc|$_warehouse|$_version';
    return Scaffold(
      appBar: AppBar(
        title: const Text('Склад'),
        actions: [
          IconButton(tooltip: 'Открыть в полной версии', icon: const Icon(Icons.open_in_new), onPressed: _openWeb),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 0),
            child: Row(
              children: [
                Expanded(child: _selector(Icons.apartment_outlined, str(_object['name']), _pickObject)),
                if (_tab != _Tab.purchase && _tab != _Tab.mine) ...[
                  const SizedBox(width: 8),
                  Expanded(
                    child: _selector(Icons.warehouse_outlined, _warehouses == null ? 'Склады…' : _warehouseLabel,
                        _warehouses == null ? null : _pickWarehouse),
                  ),
                ],
              ],
            ),
          ),
          SizedBox(
            height: 48,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              children: [
                for (final t in _tabs) ...[
                  ChoiceChip(label: Text(_tabLabel(t)), selected: _tab == t, onSelected: (_) => setState(() => _tab = t)),
                  const SizedBox(width: 8),
                ],
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              _Tab.balances => _BalancesTab(
                  key: ValueKey('b$key'), rc: _rc, warehouse: _warehouse, master: _master, onRow: _rowActions),
              _Tab.incoming => _IncomingTab(key: ValueKey('i$key'), rc: _rc, warehouse: _warehouse, onOpen: _openIncoming),
              _Tab.moves => _MovesTab(key: ValueKey('m$key'), rc: _rc, warehouse: _warehouse),
              _Tab.mine => _MineTab(key: ValueKey('h$key')),
              _Tab.purchase => _PurchaseTab(key: ValueKey('p$key'), rc: _rc, fullProcurement: _fullProcurement),
            },
          ),
        ],
      ),
      bottomNavigationBar: _bottom(),
    );
  }

  bool get _fullProcurement {
    final s = AppScope.of(context).session;
    return s.isOwnerLike || s.flag('can_view_building_procurement');
  }

  Widget? _bottom() {
    Widget bar(Widget child) => SafeArea(minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: child);
    switch (_tab) {
      case _Tab.purchase:
        return _canPurchase
            ? bar(FilledButton.icon(
                onPressed: _newPurchase, icon: const Icon(Icons.add), label: const Text('Новая заявка на закуп')))
            : null;
      case _Tab.mine:
        return bar(FilledButton.icon(
          onPressed: () => WebScreen.open(context, '/building/stock?tab=holders', 'Склад: у меня'),
          icon: const Icon(Icons.assignment_outlined),
          label: const Text('Отчитаться о расходе'),
        ));
      case _Tab.balances:
        if (_master) return null;
        return bar(FilledButton.icon(
            onPressed: _operationsSheet, icon: const Icon(Icons.add), label: const Text('Операция')));
      case _Tab.incoming:
      case _Tab.moves:
        return null;
    }
  }

  Widget _selector(IconData icon, String label, VoidCallback? onTap) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        alignment: Alignment.centerLeft,
      ),
      child: Row(
        children: [
          Icon(icon, size: 18),
          const SizedBox(width: 8),
          Expanded(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis)),
          const Icon(Icons.expand_more, size: 18),
        ],
      ),
    );
  }
}

/* ===================== Остатки ===================== */

class _BalancesTab extends StatefulWidget {
  const _BalancesTab({super.key, required this.rc, required this.warehouse, required this.master, required this.onRow});
  final String rc;
  final String warehouse;
  final bool master;
  final void Function(Map<String, dynamic>) onRow;

  @override
  State<_BalancesTab> createState() => _BalancesTabState();
}

class _BalancesData {
  _BalancesData(this.summary, this.stock);
  final Map<String, dynamic> summary;
  final Map<String, dynamic> stock;
}

class _BalancesTabState extends State<_BalancesTab> {
  static const _pageSize = 200;
  String _search = '';
  String _applied = '';
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<_BalancesData> _load() async {
    final api = AppScope.of(context).api;
    final wh = widget.warehouse.isEmpty ? null : widget.warehouse;
    final results = await Future.wait([
      api.get('warehouse/summary/', query: {'residential_complex': widget.rc, 'warehouse': wh}),
      api.get('warehouse/stock/',
          query: {'residential_complex': widget.rc, 'warehouse': wh, 'search': _applied, 'page_size': _pageSize}),
    ]);
    return _BalancesData(asMap(results[0]), asMap(results[1]));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: TextField(
            controller: _controller,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              isDense: true,
              prefixIcon: const Icon(Icons.search),
              hintText: 'Материал, артикул, штрихкод',
              suffixIcon: _search.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(() {
                        _controller.clear();
                        _search = '';
                        _applied = '';
                      }),
                    ),
            ),
            onChanged: (v) => setState(() => _search = v),
            onSubmitted: (v) => setState(() => _applied = v.trim()),
          ),
        ),
        Expanded(
          child: Loader<_BalancesData>(
            key: ValueKey(_applied),
            load: _load,
            builder: (context, data, reload) => _list(data, reload),
          ),
        ),
      ],
    );
  }

  Widget _list(_BalancesData data, Future<void> Function() reload) {
    final places = asMap(data.summary['places']);
    final counters = asMap(data.summary['counters']);
    final rows = asList(data.stock);
    final count = toNum(data.stock['count'])?.round() ?? rows.length;
    final totals = asMap(data.stock['totals']);
    final multi = widget.warehouse.isEmpty;
    return RefreshList(
      onRefresh: reload,
      children: [
        if (_applied.isEmpty)
          TileGrid(children: [
            StatTile(
              label: 'На складах',
              value: moneyShort(asMap(places['stock'])['amount']),
              hint: 'по средней цене',
            ),
            StatTile(
              label: widget.master ? 'У меня и у мастеров' : 'У мастеров',
              value: moneyShort(asMap(places['holder'])['amount']),
              hint: 'выдано под ответственность',
            ),
            StatTile(
              label: 'Ожидается приёмка',
              value: '${counters['incoming'] ?? 0}',
              hint: 'поставок и перемещений',
              tone: (toNum(counters['incoming']) ?? 0) > 0 ? Tone.warning : Tone.neutral,
            ),
            StatTile(
              label: 'В пути',
              value: moneyShort(asMap(places['transit'])['amount']),
              hint: 'перемещения между складами',
            ),
          ]),
        SectionTitle(
          _applied.isEmpty ? 'Остатки' : 'Найдено: $count',
          trailing: Text('Итого ${money(totals['stock_value'] ?? totals['value'])}',
              style: const TextStyle(color: Brand.muted, fontSize: 13)),
        ),
        if (rows.isEmpty)
          EmptyView(
            icon: Icons.inventory_2_outlined,
            title: _applied.isEmpty ? 'На складе пусто' : 'Ничего не найдено',
            hint: _applied.isEmpty
                ? 'Материал появится после приёмки поставки из закупки.'
                : 'Проверьте написание или поищите по артикулу.',
          ),
        for (final r in rows) _stockCard(r, multi),
        if (count > rows.length)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text('Показаны первые ${rows.length} из $count — уточните поиск.',
                textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted)),
          ),
      ],
    );
  }

  Widget _stockCard(Map<String, dynamic> r, bool multi) {
    final unit = str(r['unit'], '');
    final available = qtyNum(r['available']);
    final onHand = qtyNum(r['on_hand']);
    final reserved = qtyNum(r['reserved']);
    final chips = <Widget>[
      if (r['below_min'] == true) const StatusChip('Ниже минимума', tone: Tone.warning),
      if (reserved > 0) StatusChip('В резерве ${number(reserved, digits: 3)} $unit', tone: Tone.info),
      if (qtyNum(r['quarantine']) > 0) StatusChip('Карантин ${number(r['quarantine'], digits: 3)} $unit', tone: Tone.danger),
      if (qtyNum(r['at_holders']) > 0) StatusChip('У мастеров ${number(r['at_holders'], digits: 3)} $unit', tone: Tone.gold),
    ];
    return RowCard(
      title: str(r['name']),
      subtitle: [
        if (multi) str(r['warehouse_name']),
        'ср. цена ${money(r['avg_price'])}',
      ].join(' · '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('${number(available, digits: 3)} $unit',
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: available <= 0 && onHand <= 0 ? Brand.muted : Brand.graphite)),
          const SizedBox(height: 2),
          Text(money(r['value']), style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
        ],
      ),
      bottom: chips.isEmpty ? null : Wrap(spacing: 6, runSpacing: 6, children: chips),
      onTap: () => widget.onRow(r),
    );
  }
}

/* ===================== Приёмка ===================== */

class _IncomingTab extends StatelessWidget {
  const _IncomingTab({super.key, required this.rc, required this.warehouse, required this.onOpen});
  final String rc;
  final String warehouse;
  final void Function(Map<String, dynamic>) onOpen;

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    return Loader<List<Map<String, dynamic>>>(
      load: () async => asList(await api.get('warehouse/incoming/',
          query: {'residential_complex': rc, 'warehouse': warehouse.isEmpty ? null : warehouse})),
      builder: (context, rows, reload) => RefreshList(
        onRefresh: reload,
        empty: const EmptyView(
          icon: Icons.local_shipping_outlined,
          title: 'Ничего не ждёт приёмки',
          hint: 'Здесь появятся поставки из закупок и перемещения с других складов.',
        ),
        children: [
          for (final r in rows)
            RowCard(
              title: str(r['title'], str(r['supplier'], str(r['number']))),
              subtitle: [
                switch ('${r['type']}') {
                  'procurement' => 'Поставка ${str(r['number'], '')}'.trim(),
                  'transfer' => 'Перемещение ${str(r['number'], '')}'.trim(),
                  'barter' => 'Бартер',
                  'holder_return' => 'Возврат от мастера',
                  _ => str(r['number']),
                },
                if (str(r['supplier'], '').isNotEmpty && '${r['type']}' == 'procurement') str(r['supplier']),
                'на склад «${str(r['warehouse_name'])}»',
                'позиций: ${r['positions'] ?? 0}',
              ].join(' · '),
              trailing: Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(money(r['expected_amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(date(r['created_at']), style: const TextStyle(fontSize: 12, color: Brand.muted)),
                ],
              ),
              bottom: r['partially_accepted'] == true
                  ? const Align(alignment: Alignment.centerLeft, child: StatusChip('Принята частично', tone: Tone.warning))
                  : null,
              onTap: () => onOpen(r),
            ),
        ],
      ),
    );
  }
}

/* ===================== Движение ===================== */

class _MovesTab extends StatefulWidget {
  const _MovesTab({super.key, required this.rc, required this.warehouse});
  final String rc;
  final String warehouse;

  @override
  State<_MovesTab> createState() => _MovesTabState();
}

class _MovesTabState extends State<_MovesTab> {
  static const _pageSize = 50;
  String _filter = '';
  final _rows = <Map<String, dynamic>>[];
  int _page = 0;
  int _count = 0;
  bool _loadingMore = false;

  Future<List<Map<String, dynamic>>> _load() async {
    final data = await _fetch(1);
    _rows
      ..clear()
      ..addAll(asList(data));
    _page = 1;
    _count = toNum(asMap(data)['count'])?.round() ?? _rows.length;
    return _rows;
  }

  Future<dynamic> _fetch(int page) => AppScope.of(context).api.get('warehouse/moves/', query: {
        'residential_complex': widget.rc,
        'warehouse': widget.warehouse.isEmpty ? null : widget.warehouse,
        'move_type': _filter,
        'page': page,
        'page_size': _pageSize,
      });

  Future<void> _more() async {
    setState(() => _loadingMore = true);
    try {
      final data = await _fetch(_page + 1);
      if (!mounted) return;
      setState(() {
        _rows.addAll(asList(data));
        _page += 1;
      });
    } catch (error) {
      if (mounted) toast(context, '$error', error: true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        SizedBox(
          height: 48,
          child: ListView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            children: [
              for (final e in moveFilters.entries) ...[
                FilterChip(
                  label: Text(e.value),
                  selected: _filter == e.key,
                  onSelected: (_) => setState(() => _filter = e.key),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
        ),
        Expanded(
          child: Loader<List<Map<String, dynamic>>>(
            key: ValueKey(_filter),
            load: _load,
            builder: (context, rows, reload) => RefreshList(
              onRefresh: reload,
              empty: const EmptyView(
                icon: Icons.swap_vert,
                title: 'Движений нет',
                hint: 'Приходы, выдачи, списания и перемещения появятся здесь.',
              ),
              children: [
                for (final m in rows) _moveCard(m),
                if (_count > rows.length)
                  OutlinedButton(
                    onPressed: _loadingMore ? null : _more,
                    child: Text(_loadingMore ? 'Загрузка…' : 'Показать ещё'),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _moveCard(Map<String, dynamic> m) {
    final delta = qtyNum(m['quantity_delta']);
    final unit = str(m['unit'], '');
    final type = '${m['move_type'] ?? ''}';
    final label = str(m['move_type_display'], moveTypeLabels[type] ?? type);
    final doc = asMap(m['document']);
    final whom = [str(m['holder_name'], ''), str(m['contractor_name'], ''), str(m['work_entry_title'], '')]
        .where((s) => s.isNotEmpty)
        .join(', ');
    final location = str(m['location_display'], '');
    final tone = delta > 0 ? Tone.good : (delta < 0 ? Tone.danger : Tone.neutral);
    return RowCard(
      title: str(m['name']),
      subtitle: [
        [str(m['warehouse_name'], ''), if (location.isNotEmpty && m['location'] != 'stock') location]
            .where((s) => s.isNotEmpty)
            .join(' · '),
        if (whom.isNotEmpty) whom,
        [dateTime(m['created_at']), if (str(m['created_by_name'], '').isNotEmpty) str(m['created_by_name'])].join(' · '),
      ].where((s) => s.isNotEmpty).join('\n'),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text('${delta > 0 ? '+' : ''}${number(delta, digits: 3)} $unit',
              style: TextStyle(fontWeight: FontWeight.w700, color: toneColor(tone))),
          const SizedBox(height: 2),
          Text(money(toNum(m['amount'])?.abs()), style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
        ],
      ),
      bottom: Wrap(spacing: 6, runSpacing: 6, children: [
        StatusChip(label, tone: tone),
        if (doc['number'] != null) StatusChip(str(doc['number']), tone: Tone.neutral),
        if (m['is_reversal'] == true) const StatusChip('Сторно', tone: Tone.warning),
      ]),
      onTap: doc['id'] == null
          ? null
          : () => WebScreen.open(context, '/building/stock?doc=${doc['id']}', str(doc['number'], 'Документ')),
    );
  }
}

/* ===================== У меня (мастер, прораб без права «Склад») ===================== */

class _MineTab extends StatelessWidget {
  const _MineTab({super.key});

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    return Loader<Map<String, dynamic>>(
      load: () async => asMap(await api.get('warehouse/holders/', query: {'mine': 1, 'page_size': 500})),
      builder: (context, data, reload) {
        final rows = asList(data);
        final total = rows.fold<double>(0, (s, h) => s + qtyNum(h['amount']));
        return RefreshList(
          onRefresh: reload,
          children: [
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text('Материал, выданный вам под ответственность и ещё не списанный на работу. '
                  'Расход закрывает отчёт — его подтверждает прораб.',
                  style: TextStyle(color: Brand.muted)),
            ),
            if (rows.isEmpty)
              const EmptyView(
                icon: Icons.inventory_2_outlined,
                title: 'У вас нет материала под ответственностью',
                hint: 'Когда склад выдаст вам материал, он появится здесь.',
              )
            else ...[
              TileGrid(children: [
                StatTile(label: 'На руках', value: moneyShort(total), hint: 'позиций: ${rows.length}'),
                StatTile(
                  label: 'Дольше всего',
                  value: '${rows.map((h) => toNum(h['days']) ?? 0).fold<num>(0, (a, b) => a > b ? a : b).round()} дн.',
                  hint: 'без отчёта о расходе',
                ),
              ]),
              for (final h in rows)
                RowCard(
                  title: str(h['name']),
                  subtitle: [
                    str(h['warehouse_name'], ''),
                    if (str(h['work_entry_title'], '').isNotEmpty) str(h['work_entry_title']),
                    if (h['since'] != null) 'с ${date(h['since'])}',
                  ].where((s) => s.isNotEmpty).join(' · '),
                  trailing: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('${number(h['quantity'], digits: 3)} ${str(h['unit'], '')}',
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(money(h['amount']), style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
                    ],
                  ),
                  bottom: (toNum(h['days']) ?? 0) > 30
                      ? const Align(alignment: Alignment.centerLeft, child: StatusChip('Дольше 30 дней', tone: Tone.warning))
                      : null,
                ),
            ],
          ],
        );
      },
    );
  }
}

/* ===================== Заявки на закуп ===================== */

Tone purchaseTone(String code) => switch (code) {
      'approved' || 'stocked' => Tone.good,
      'transit' => Tone.info,
      'rejected' || 'approval_rejected' => Tone.danger,
      'declined' || 'approval_pending' || 'bidding' => Tone.warning,
      'approval' || 'cash' || 'in_work' => Tone.gold,
      _ => Tone.neutral,
    };

class _PurchaseTab extends StatelessWidget {
  const _PurchaseTab({super.key, required this.rc, required this.fullProcurement});
  final String rc;
  final bool fullProcurement;

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    return Loader<List<Map<String, dynamic>>>(
      load: () async => asList(await api.get('procurement-requests/',
          query: {'residential_complex': rc, 'mine': 1, 'source': 'all', 'page_size': 100})),
      builder: (context, rows, reload) => RefreshList(
        onRefresh: reload,
        empty: const EmptyView(
          icon: Icons.shopping_cart_outlined,
          title: 'Заявок на закуп нет',
          hint: 'Нужен материал, которого нет на складе? Подайте заявку — она уйдёт в отдел закупок.',
        ),
        children: [
          for (final r in rows) _card(context, r),
        ],
      ),
    );
  }

  Widget _card(BuildContext context, Map<String, dynamic> r) {
    final plain = asMap(r['plain_status']);
    final items = asList(r['items']);
    final total = toNum(r['total_amount']) ?? 0;
    final lines = items
        .take(3)
        .map((i) => '${str(i['name'])} — ${number(i['quantity'], digits: 3)} ${str(i['unit'], '')}')
        .join('\n');
    final full = fullProcurement || r['can_open_full'] == true;
    return RowCard(
      title: str(r['title'], str(r['number'])),
      subtitle: [
        [str(r['number'], ''), date(r['document_date'] ?? r['created_at'])].where((s) => s.isNotEmpty).join(' от '),
        if (lines.isNotEmpty) lines,
        if (items.length > 3) 'и ещё ${items.length - 3}',
        if (str(r['assignee_display'], '').isNotEmpty) 'Занимается: ${str(r['assignee_display'])}',
      ].join('\n'),
      trailing: total > 0 ? Text(money(total), style: const TextStyle(fontWeight: FontWeight.w700)) : null,
      bottom: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          StatusChip(str(plain['label'], str(r['status_display'])), tone: purchaseTone('${plain['code'] ?? ''}')),
          if (str(plain['hint'], '').isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(str(plain['hint']), style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
          ],
        ],
      ),
      onTap: () => WebScreen.open(
          context, full ? '/building/procurement/${r['id']}' : '/building/work/requests/${r['id']}', str(r['number'], 'Заявка')),
    );
  }
}
