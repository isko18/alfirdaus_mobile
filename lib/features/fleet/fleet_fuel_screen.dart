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

/// Топливо: остаток запаса, выданные на топливо деньги и журнал покупок и выдач.
/// Снабженец вносит покупки на выданные ему деньги; руководитель выдаёт деньги и видит всё.
class FleetFuel extends StatefulWidget {
  const FleetFuel({super.key, required this.home});
  final Map<String, dynamic> home;

  @override
  State<FleetFuel> createState() => _FleetFuelState();
}

class _FleetFuelState extends State<FleetFuel> {
  Map<String, dynamic> get _access => asMap(widget.home['access']);
  bool get _manage => _access['can_manage'] == true;

  Future<void> _purchase(List<Map<String, dynamic>> advances, Future<void> Function() reload) async {
    final usable = usableAdvances(advances, manager: _manage);
    if (!_manage && usable.isEmpty) {
      toast(context, 'Вам пока не выдали денег на топливо. Попросите руководителя.', error: true);
      return;
    }
    final done = await showFormSheet<bool>(context, (_) => _PurchaseSheet(advances: usable, manager: _manage));
    if (done != true || !mounted) return;
    toast(context, 'Покупка внесена');
    reload();
  }

  List<PickOption> get _people => asList(widget.home['drivers'])
      .map((p) => PickOption('${p['id']}', str(p['name']), hint: p['driver'] == true ? 'водитель' : null))
      .toList();

  Future<void> _give(Future<void> Function() reload) async {
    final done = await showFormSheet<bool>(context, (_) => _AdvanceSheet(people: _people));
    if (done != true || !mounted) return;
    toast(context, 'Деньги выданы');
    reload();
  }

  Future<void> _editAdvance(Map<String, dynamic> advance, Future<void> Function() reload) async {
    final done = await showFormSheet<bool>(context, (_) => _AdvanceSheet(people: _people, advance: advance));
    if (done != true || !mounted) return;
    toast(context, 'Выдача изменена');
    reload();
  }

  /// Правка записи журнала: покупка — та же форма, что при внесении; корректировка — своя.
  Future<void> _editRow(Map<String, dynamic> row, List<Map<String, dynamic>> advances, Future<void> Function() reload) async {
    final done = await showFormSheet<bool>(
      context,
      (_) => row['kind'] == 'correction'
          ? _CorrectionSheet(row: row)
          : _PurchaseSheet(advances: purchaseAdvances(advances, manager: _manage, row: row), manager: _manage, row: row),
    );
    if (done != true || !mounted) return;
    toast(context, 'Запись изменена');
    reload();
  }

  Future<void> _toggle(Map<String, dynamic> advance, Future<void> Function() reload) async {
    final api = AppScope.of(context).api;
    final close = advance['closed'] != true;
    if (close) {
      final ok = await confirm(context,
          title: 'Закрыть выдачу?', text: 'Новые покупки на эти деньги вносить будет нельзя.', action: 'Закрыть');
      if (!ok || !mounted) return;
    }
    final done = await runAction(
      context,
      () => api.put('$fleetBase/advances/${advance['id']}/', body: advanceBody(advance, closed: close)),
      success: close ? 'Выдача закрыта' : 'Выдача снова открыта',
    );
    if (done) reload();
  }

  Future<void> _deleteAdvance(Map<String, dynamic> advance, Future<void> Function() reload) async {
    final api = AppScope.of(context).api;
    final ok = await confirm(context,
        title: 'Удалить выдачу?',
        text: advanceDeleteText(advance),
        action: 'Удалить',
        danger: true);
    if (!ok || !mounted) return;
    final done = await runAction(context, () => api.delete('$fleetBase/advances/${advance['id']}/'), success: 'Выдача удалена');
    if (done) reload();
  }

  Future<void> _deleteRow(Map<String, dynamic> row, Future<void> Function() reload) async {
    final api = AppScope.of(context).api;
    final ok = await confirm(context,
        title: 'Удалить запись?',
        text: '${str(row['kind_label'])} ${signedLiters(row['liters'])} от ${date(row['date'])}. Остаток запаса пересчитается.',
        action: 'Удалить',
        danger: true);
    if (!ok || !mounted) return;
    final done = await runAction(context, () => api.delete('$fleetBase/fuel/${row['id']}/'), success: 'Запись удалена');
    if (done) reload();
  }

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    final canSupply = _access['can_supply'] == true;
    return Loader<Map<String, dynamic>>(
      load: () async => asMap(await api.get('$fleetBase/fuel/')),
      builder: (context, data, reload) {
        final advances = asList(data['advances']);
        final rows = asList(data['results']);
        return Column(children: [
          Expanded(
            child: RefreshList(
              onRefresh: reload,
              children: [
                _StockCard(stock: asMap(data['stock'])),
                SectionTitle(
                  'Деньги на топливо',
                  trailing: _manage
                      ? TextButton(
                          style: TextButton.styleFrom(foregroundColor: Brand.action, visualDensity: VisualDensity.compact),
                          onPressed: () => _give(reload),
                          child: const Text('Выдать деньги'),
                        )
                      : null,
                ),
                if (advances.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(_manage || _access['can_see_all'] == true ? 'Денег на топливо пока не выдавали.' : 'Вам пока не выдавали денег на топливо.',
                        style: const TextStyle(color: Brand.muted)),
                  ),
                for (final advance in advances)
                  _AdvanceCard(
                    advance: advance,
                    manage: _manage && advance['can_edit'] == true,
                    onToggle: () => _toggle(advance, reload),
                    onEdit: () => _editAdvance(advance, reload),
                    onDelete: () => _deleteAdvance(advance, reload),
                  ),
                const SectionTitle('Журнал топлива'),
                if (rows.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 8),
                    child: Text('Покупок и выдач топлива пока не было.', style: TextStyle(color: Brand.muted)),
                  ),
                for (final row in rows)
                  Builder(builder: (context) {
                    final editable = row['can_edit'] == true && row['source'] == 'operation';
                    return _LedgerRow(
                      row: row,
                      onEdit: editable ? () => _editRow(row, advances, reload) : null,
                      onDelete: editable ? () => _deleteRow(row, reload) : null,
                    );
                  }),
              ],
            ),
          ),
          if (canSupply)
            SafeArea(
              top: false,
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: () => _purchase(advances, reload), child: const Text('Внести покупку')),
              ),
            ),
        ]);
      },
    );
  }
}

class _StockCard extends StatelessWidget {
  const _StockCard({required this.stock});
  final Map<String, dynamic> stock;

  @override
  Widget build(BuildContext context) {
    final negative = stock['negative'] == true;
    final price = toNum(stock['price']) ?? 0;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Остаток запаса топлива', style: TextStyle(fontSize: 12.5, color: Brand.muted)),
          const SizedBox(height: 6),
          Text('${number(stock['balance_liters'])} л',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700, color: negative ? Brand.danger : Brand.graphite)),
          const SizedBox(height: 4),
          Text(
            [
              'пришло ${number(stock['income_liters'])} л',
              'выдано ${number(stock['used_liters'])} л',
              if (price > 0) 'средняя цена ${number(price)} сом/л',
            ].join(' · '),
            style: const TextStyle(fontSize: 12.5, color: Brand.muted),
          ),
          if (negative)
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: Brand.dangerSoft, borderRadius: BorderRadius.circular(12)),
              child: const Text('Запас в минусе: выдано больше, чем внесено. Внесите покупку.',
                  style: TextStyle(color: Brand.danger, fontWeight: FontWeight.w600)),
            ),
        ]),
      ),
    );
  }
}

/// Выдача денег: кому и когда, выдано / потрачено / остаток, литры по плану и куплено.
class _AdvanceCard extends StatelessWidget {
  const _AdvanceCard({
    required this.advance,
    required this.manage,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });
  final Map<String, dynamic> advance;
  final bool manage;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  Widget _action(String label, VoidCallback onPressed, {Color color = Brand.action}) => TextButton(
        style: TextButton.styleFrom(
            foregroundColor: color, visualDensity: VisualDensity.compact, tapTargetSize: MaterialTapTargetSize.shrinkWrap),
        onPressed: onPressed,
        child: Text(label),
      );

  Widget _cell(String label, dynamic value, {Color color = Brand.graphite}) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(label, style: const TextStyle(fontSize: 12, color: Brand.muted), maxLines: 1, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(number(toNum(value)?.round()), style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: color)),
          ),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final closed = advance['closed'] == true;
    final left = toNum(advance['left']) ?? 0;
    final purchases = (toNum(advance['purchases']) ?? 0).round();
    final note = str(advance['note'], '');
    return RowCard(
      title: str(advance['recipient_name']),
      subtitle: ['выдано ${date(advance['date'])}', str(advance['author'], '')].where((s) => s.isNotEmpty).join(' · '),
      trailing: StatusChip(closed ? 'Закрыта' : 'Открыта', tone: closed ? Tone.neutral : Tone.good),
      bottom: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          _cell('Выдано, сом', advance['amount']),
          const SizedBox(width: 8),
          _cell('Потрачено', advance['spent']),
          const SizedBox(width: 8),
          _cell('Остаток', advance['left'], color: left < 0 ? Brand.danger : (closed ? Brand.graphite : Brand.action)),
        ]),
        const SizedBox(height: 8),
        Text([advanceLiters(advance), if (purchases > 0) purchasesLabel(purchases)].join(' · '),
            style: const TextStyle(fontSize: 13, color: Brand.muted)),
        if (note.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(note, style: const TextStyle(fontSize: 13, color: Brand.muted)),
        ],
        if (manage) ...[
          const SizedBox(height: 4),
          // Удалить — слева и красным, подальше от обычных действий.
          SizedBox(
            width: double.infinity,
            child: Wrap(alignment: WrapAlignment.end, children: [
              _action('Удалить', onDelete, color: Brand.danger),
              _action('Изменить', onEdit),
              _action(closed ? 'Открыть' : 'Закрыть', onToggle),
            ]),
          ),
        ],
      ]),
    );
  }
}

/// Строка журнала: покупка, корректировка или выдача водителю.
class _LedgerRow extends StatelessWidget {
  const _LedgerRow({required this.row, this.onEdit, this.onDelete});
  final Map<String, dynamic> row;
  final VoidCallback? onEdit;
  final VoidCallback? onDelete;

  Widget _icon(String tooltip, IconData icon, VoidCallback onPressed) => IconButton(
        tooltip: tooltip,
        visualDensity: VisualDensity.compact,
        padding: EdgeInsets.zero,
        constraints: const BoxConstraints(minWidth: 36, minHeight: 40),
        icon: Icon(icon, color: Brand.muted),
        onPressed: onPressed,
      );

  @override
  Widget build(BuildContext context) {
    final liters = toNum(row['liters']) ?? 0;
    final amount = toNum(row['amount']) ?? 0;
    final job = row['source'] == 'job';
    return RowCard(
      title: str(row['kind_label']),
      subtitle: [
        date(row['date']),
        str(row['note'], ''),
        // У выдачи водителю имя уже стоит в примечании.
        if (!job) str(row['author'], ''),
      ].where((s) => s.isNotEmpty).join(' · '),
      onTap: onEdit,
      trailing: Row(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Text(signedLiters(liters),
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: liters < 0 ? Brand.graphite : Brand.action)),
          if (amount > 0) ...[
            const SizedBox(height: 3),
            Text(som(amount), style: const TextStyle(fontSize: 13, color: Brand.muted)),
          ],
        ]),
        if (onEdit != null || onDelete != null) const SizedBox(width: 4),
        if (onEdit != null) _icon('Изменить', Icons.edit_outlined, onEdit!),
        if (onDelete != null) _icon('Удалить', Icons.delete_outline, onDelete!),
      ]),
    );
  }
}

/// Покупка топлива: дата, литры, цена, сумма, на какие выданные деньги.
/// С [row] — правка уже внесённой покупки: поля заполнены, к остатку выдачи возвращается её сумма.
class _PurchaseSheet extends StatefulWidget {
  const _PurchaseSheet({required this.advances, required this.manager, this.row});
  final List<Map<String, dynamic>> advances;
  final bool manager;
  final Map<String, dynamic>? row;

  @override
  State<_PurchaseSheet> createState() => _PurchaseSheetState();
}

class _PurchaseSheetState extends State<_PurchaseSheet> {
  Map<String, dynamic>? get _row => widget.row;
  late final _liters = TextEditingController(text: fieldNumber(_row?['liters']));
  late final _price = TextEditingController(text: fieldNumber(_row?['price']));
  late final _note = TextEditingController(text: str(_row?['note'], ''));
  late DateTime _day = pastDay(_row?['date'], DateTime.now());
  // «Осталось» — уже с суммой самой покупки, если правим её.
  late final List<PickOption> _options = [
    for (final a in widget.advances)
      PickOption('${a['id']}', advanceLabel(a, manager: widget.manager),
          hint: 'осталось ${som(advanceRoom(a, row: _row))}', data: {...a, 'left': advanceRoom(a, row: _row)}),
  ];
  late PickOption? _advance = _row != null
      ? _options.where((o) => o.id == '${_row!['advance'] ?? ''}').firstOrNull
      : (_options.length == 1 ? _options.first : null);
  Map<String, String> _errors = const {};
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_liters, _price, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickDay() async {
    final day = await pickPastDay(context, _day);
    if (day != null) setState(() => _day = day);
  }

  Future<void> _pickAdvance() async {
    final picked = await pickOption(context,
        title: 'На какие деньги',
        options: [if (widget.manager) const PickOption('', 'Без выдачи', hint: 'Покупка не на выданные деньги'), ..._options],
        selectedId: _advance?.id ?? '',
        emptyText: 'Открытых выдач нет');
    if (picked != null) setState(() => _advance = picked.id.isEmpty ? null : picked);
  }

  Future<void> _save() async {
    final errors = validatePurchase(
        liters: _liters.text, price: _price.text, manager: widget.manager, advance: _advance?.id ?? '', left: _advance?.data?['left']);
    setState(() {
      _errors = errors;
      _error = null;
    });
    if (errors.isNotEmpty) return;
    final api = AppScope.of(context).api;
    setState(() => _busy = true);
    try {
      final body = purchaseBody(
          day: _day, liters: _liters.text, price: _price.text, note: _note.text, advance: _advance?.id ?? '', edit: _row != null);
      if (_row == null) {
        await api.post('$fleetBase/fuel/', body: body);
      } else {
        await api.put('$fleetBase/fuel/${_row!['id']}/', body: body);
      }
      if (mounted) Navigator.pop(context, true);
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
    final sum = purchaseSum(_liters.text, _price.text);
    final left = toNum(_advance?.data?['left']);
    return SheetForm(
      title: _row == null ? 'Покупка топлива' : 'Изменить покупку',
      subtitle: _row == null ? 'Топливо придёт в запас компании.' : 'Остаток запаса пересчитается.',
      action: _row == null ? 'Внести покупку' : 'Сохранить',
      onAction: _save,
      busy: _busy,
      error: _error,
      children: [
        PickField(
          label: widget.manager ? 'На какие деньги' : 'На какие деньги *',
          value: _advance == null ? null : '${_advance!.label} · ${_advance!.hint}',
          placeholder: widget.manager ? 'Без выдачи' : 'Выбрать',
          onTap: _pickAdvance,
          error: _errors['advance'],
        ),
        PickField(label: 'Дата покупки', value: date(_day.toIso8601String()), onTap: _pickDay),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: NumField(controller: _liters, label: 'Литры *', error: _errors['liters'], onChanged: (_) => setState(() {})),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: NumField(controller: _price, label: 'Цена, сом *', error: _errors['price'], onChanged: (_) => setState(() {})),
          ),
        ]),
        if (sum > 0)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              'Сумма: ${money(sum)}${left == null ? '' : '. Останется по выдаче: ${money(left - sum)}'}',
              style: TextStyle(color: left != null && sum > left + 0.005 ? Brand.danger : Brand.muted),
            ),
          ),
        TextField(
          controller: _note,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Примечание', hintText: 'АЗС, номер чека', counterText: ''),
        ),
      ],
    );
  }
}

/// Корректировка запаса: литры со знаком и причина. Цены и выдачи у неё нет.
class _CorrectionSheet extends StatefulWidget {
  const _CorrectionSheet({required this.row});
  final Map<String, dynamic> row;

  @override
  State<_CorrectionSheet> createState() => _CorrectionSheetState();
}

class _CorrectionSheetState extends State<_CorrectionSheet> {
  late final _liters = TextEditingController(text: signedField(widget.row['liters']));
  late final _note = TextEditingController(text: str(widget.row['note'], ''));
  late DateTime _day = pastDay(widget.row['date'], DateTime.now());
  Map<String, String> _errors = const {};
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    _liters.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final day = await pickPastDay(context, _day);
    if (day != null) setState(() => _day = day);
  }

  Future<void> _save() async {
    final errors = validateCorrection(liters: _liters.text, note: _note.text);
    setState(() {
      _errors = errors;
      _error = null;
    });
    if (errors.isNotEmpty) return;
    final api = AppScope.of(context).api;
    setState(() => _busy = true);
    try {
      await api.put('$fleetBase/fuel/${widget.row['id']}/',
          body: correctionBody(day: _day, liters: _liters.text, note: _note.text));
      if (mounted) Navigator.pop(context, true);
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
      title: 'Изменить корректировку',
      subtitle: 'Остаток запаса пересчитается.',
      action: 'Сохранить',
      onAction: _save,
      busy: _busy,
      error: _error,
      children: [
        PickField(label: 'Дата', value: date(_day.toIso8601String()), onTap: _pickDay),
        NumField(
          controller: _liters,
          label: 'Литры *',
          signed: true,
          error: _errors['liters'],
          helper: 'С минусом — недостача, без знака — излишек.',
        ),
        TextField(
          controller: _note,
          maxLength: 300,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: 'Причина *', counterText: '', errorText: _errors['note']),
        ),
      ],
    );
  }
}

/// Выдать деньги на топливо: кому, сколько и на сколько литров. С [advance] — правка выдачи.
class _AdvanceSheet extends StatefulWidget {
  const _AdvanceSheet({required this.people, this.advance});
  final List<PickOption> people;
  final Map<String, dynamic>? advance;

  @override
  State<_AdvanceSheet> createState() => _AdvanceSheetState();
}

class _AdvanceSheetState extends State<_AdvanceSheet> {
  Map<String, dynamic>? get _was => widget.advance;
  late final _amount = TextEditingController(text: fieldNumber(_was?['amount']));
  late final _liters = TextEditingController(text: fieldNumber(_was?['liters_plan']));
  late final _note = TextEditingController(text: str(_was?['note'], ''));
  late DateTime _day = pastDay(_was?['date'], DateTime.now());
  // Получателя могло уже не быть в списке сотрудников — показываем его по имени из выдачи.
  late PickOption? _person = _was == null
      ? null
      : widget.people.where((p) => p.id == '${_was!['recipient'] ?? ''}').firstOrNull ??
          PickOption('${_was!['recipient'] ?? ''}', str(_was!['recipient_name']));
  Map<String, String> _errors = const {};
  String? _error;
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_amount, _liters, _note]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _pickPerson() async {
    final picked = await pickOption(context,
        title: 'Кому выдаёте', options: widget.people, selectedId: _person?.id, emptyText: 'Сотрудников пока нет');
    if (picked != null) setState(() => _person = picked);
  }

  Future<void> _pickDay() async {
    final day = await pickPastDay(context, _day);
    if (day != null) setState(() => _day = day);
  }

  Future<void> _save() async {
    final errors = validateAdvance(
        recipient: _was == null ? (_person?.id ?? '') : '-', amount: _amount.text, litersPlan: _liters.text, spent: _was?['spent']);
    setState(() {
      _errors = errors;
      _error = null;
    });
    if (errors.isNotEmpty) return;
    final api = AppScope.of(context).api;
    setState(() => _busy = true);
    try {
      if (_was == null) {
        await api.post('$fleetBase/advances/', body: {
          'date': isoDay(_day),
          'recipient': _person!.id,
          'amount': apiNumber(_amount.text),
          'liters_plan': apiNumber(_liters.text),
          'note': _note.text.trim(),
        });
      } else {
        await api.put(
          '$fleetBase/advances/${_was!['id']}/',
          body: advanceEditBody(_was!,
              day: _day, recipient: _person?.id ?? '', amount: _amount.text, litersPlan: _liters.text, note: _note.text),
        );
      }
      if (mounted) Navigator.pop(context, true);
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
      title: _was == null ? 'Выдать деньги на топливо' : 'Изменить выдачу',
      subtitle: _was == null
          ? 'Сотрудник внесёт покупки на эту сумму.'
          : ((toNum(_was!['spent']) ?? 0) > 0 ? 'По ней уже потрачено ${som(_was!['spent'])}.' : null),
      action: _was == null ? 'Выдать деньги' : 'Сохранить',
      onAction: _save,
      busy: _busy,
      error: _error,
      children: [
        PickField(label: 'Кому *', value: _person?.label, onTap: _pickPerson, error: _errors['recipient']),
        NumField(controller: _amount, label: 'Сумма, сом *', error: _errors['amount']),
        NumField(controller: _liters, label: 'На сколько литров', error: _errors['liters_plan']),
        PickField(label: 'Дата выдачи', value: date(_day.toIso8601String()), onTap: _pickDay),
        TextField(
          controller: _note,
          maxLength: 300,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Примечание', counterText: ''),
        ),
      ],
    );
  }
}
