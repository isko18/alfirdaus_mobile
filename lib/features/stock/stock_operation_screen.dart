import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'pickers.dart';
import 'stock_logic.dart';

/// Выдача, перемещение и списание одной позиции — родная форма вместо DocumentEditor веба.
/// Документ создаётся и проводится одним запросом (`post: true`, `client_key`), правила — те же.
class StockOperationScreen extends StatefulWidget {
  const StockOperationScreen({
    super.key,
    required this.docType,
    required this.residentialComplex,
    required this.warehouses,
    required this.allWarehouses,
    this.initialWarehouse,
    this.initialRow,
  });

  /// issue | transfer | write_off
  final String docType;
  final String residentialComplex;

  /// Склады объекта, где я провожу операции.
  final List<Map<String, dynamic>> warehouses;

  /// Все действующие склады объекта — куда перемещать.
  final List<Map<String, dynamic>> allWarehouses;
  final String? initialWarehouse;
  final Map<String, dynamic>? initialRow;

  @override
  State<StockOperationScreen> createState() => _StockOperationScreenState();
}

class _StockOperationScreenState extends State<StockOperationScreen> {
  final _qty = TextEditingController();
  final _comment = TextEditingController();
  String? _warehouse;
  Map<String, dynamic>? _row;
  String? _target;
  String _recipientKind = 'user';
  PickOption? _recipient;
  String _reason = 'spoilage';
  PickOption? _responsible;
  String? _error;
  // Ключ живёт, пока документ не проведён: повтор после обрыва сети не создаст второй.
  String _clientKey = newClientKey();

  List<PickOption>? _employees;
  List<PickOption>? _contractors;

  String get _title => switch (widget.docType) {
        'issue' => 'Выдать материал',
        'transfer' => 'Переместить',
        _ => 'Списать',
      };

  String get _action => switch (widget.docType) {
        'issue' => 'Выдать',
        'transfer' => 'Переместить',
        _ => 'Списать',
      };

  @override
  void initState() {
    super.initState();
    final ids = widget.warehouses.map((w) => '${w['id']}').toList();
    _warehouse = ids.contains(widget.initialWarehouse) ? widget.initialWarehouse : ids.firstOrNull;
    if (widget.initialRow != null && '${widget.initialRow!['warehouse']}' == _warehouse) _row = widget.initialRow;
  }

  @override
  void dispose() {
    _qty.dispose();
    _comment.dispose();
    super.dispose();
  }

  String _whName(String? id) =>
      str(widget.allWarehouses.where((w) => '${w['id']}' == id).firstOrNull?['name'], '');

  Future<void> _pickWarehouse() async {
    final picked = await pickOption(context,
        title: 'Склад',
        selectedId: _warehouse,
        options: [for (final w in widget.warehouses) PickOption('${w['id']}', str(w['name']))]);
    if (picked == null || picked.id == _warehouse) return;
    setState(() {
      _warehouse = picked.id;
      _row = null;
      if (_target == picked.id) _target = null;
    });
  }

  Future<void> _pickMaterial() async {
    if (_warehouse == null) return;
    final api = AppScope.of(context).api;
    List<Map<String, dynamic>> rows;
    try {
      rows = asList(await api.get('warehouse/stock/',
          query: {'residential_complex': widget.residentialComplex, 'warehouse': _warehouse, 'page_size': 500}));
    } catch (error) {
      if (mounted) toast(context, '$error', error: true);
      return;
    }
    if (!mounted) return;
    final available = rows.where((r) => qtyNum(r['available']) > 0).toList();
    final picked = await pickOption(context,
        title: 'Материал',
        selectedId: _row == null ? null : '${_row!['stock_item']}',
        emptyText: 'На этом складе нет свободного остатка.',
        options: [
          for (final r in available)
            PickOption('${r['stock_item']}', str(r['name']),
                hint: 'Доступно ${number(r['available'], digits: 3)} ${str(r['unit'], '')}', data: r),
        ]);
    if (picked != null) setState(() => _row = picked.data);
  }

  Future<List<PickOption>> _loadEmployees() async {
    if (_employees != null) return _employees!;
    final data = await AppScope.of(context).api.get('local/employees/');
    _employees = asList(data).where((e) => e['is_active'] != false).map((e) {
      final name = '${e['last_name'] ?? ''} ${e['first_name'] ?? ''}'.trim();
      return PickOption('${e['id']}', name.isEmpty ? str(e['email']) : name,
          hint: str(e['construction_role_display'], str(e['role_display'], '')));
    }).toList();
    return _employees!;
  }

  Future<List<PickOption>> _loadContractors() async {
    if (_contractors != null) return _contractors!;
    final data = asMap(await AppScope.of(context)
        .api
        .get('warehouse/directory/', query: {'residential_complex': widget.residentialComplex}));
    _contractors = asList({'results': data['contractors']}).map((c) => PickOption('${c['id']}', str(c['name']))).toList();
    return _contractors!;
  }

  Future<void> _pickPerson({required bool responsible}) async {
    List<PickOption> options;
    try {
      options = responsible || _recipientKind == 'user' ? await _loadEmployees() : await _loadContractors();
    } catch (error) {
      if (mounted) toast(context, '$error', error: true);
      return;
    }
    if (!mounted) return;
    final picked = await pickOption(context,
        title: responsible ? 'Ответственный' : (_recipientKind == 'user' ? 'Сотрудник' : 'Подрядчик'),
        options: options,
        selectedId: responsible ? _responsible?.id : _recipient?.id,
        emptyText: _recipientKind == 'contractor' && !responsible
            ? 'Подрядчиков нет. Их заводят в «Субподрядчиках» полной версии.'
            : 'Список сотрудников пуст');
    if (picked == null) return;
    setState(() => responsible ? _responsible = picked : _recipient = picked);
  }

  Future<void> _pickTarget() async {
    final picked = await pickOption(context,
        title: 'Куда переместить',
        selectedId: _target,
        emptyText: 'Других складов у объекта нет.',
        options: [
          for (final w in widget.allWarehouses.where((w) => '${w['id']}' != _warehouse))
            PickOption('${w['id']}', str(w['name']), hint: str(w['kind_display'], '')),
        ]);
    if (picked != null) setState(() => _target = picked.id);
  }

  Future<void> _submit() async {
    final available = qtyNum(_row?['available']);
    final problem = validateOperation(
      docType: widget.docType,
      warehouse: _warehouse,
      stockItem: _row == null ? null : '${_row!['stock_item']}',
      quantity: cleanQty(_qty.text),
      available: available,
      targetWarehouse: _target,
      recipient: _recipient?.id,
      reason: _reason,
      comment: _comment.text,
      responsible: _responsible?.id,
    );
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() => _error = null);
    final body = operationBody(
      docType: widget.docType,
      warehouse: _warehouse!,
      stockItem: '${_row!['stock_item']}',
      quantity: cleanQty(_qty.text)!,
      clientKey: _clientKey,
      targetWarehouse: _target,
      recipientKind: _recipientKind,
      recipient: _recipient?.id,
      reason: _reason,
      responsible: _responsible?.id,
      comment: _comment.text,
    );
    Map<String, dynamic> doc = const {};
    final api = AppScope.of(context).api;
    final ok = await runAction(context, () async {
      doc = asMap(await api.post('warehouse/documents/', body: body));
    });
    if (!ok || !mounted) return;
    _clientKey = newClientKey();
    final number = str(doc['number'], '');
    final status = '${doc['status'] ?? ''}';
    final String message;
    if (doc['approval_status'] == 'pending' || doc['needs_confirm'] == true) {
      message = 'Документ $number отправлен на подтверждение прорабу';
    } else if (status == 'in_transit') {
      message = 'Отправлено: $number. Склад-получатель примет перемещение.';
    } else if (status == 'posted') {
      message = 'Проведено: $number';
    } else {
      message = 'Сохранено: $number — ${str(doc['status_display'], 'черновик')}';
    }
    toast(context, message);
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final unit = str(_row?['unit'], '');
    final available = _row == null ? null : qtyNum(_row!['available']);
    return Scaffold(
      appBar: AppBar(title: Text(_title)),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          PickField(
            label: widget.docType == 'transfer' ? 'Откуда' : 'Склад',
            value: _whName(_warehouse),
            placeholder: 'Нет склада с доступом',
            onTap: widget.warehouses.length > 1 ? _pickWarehouse : null,
          ),
          PickField(
            label: 'Материал',
            value: _row == null ? null : str(_row!['name']),
            placeholder: 'Выбрать материал',
            onTap: _warehouse == null ? null : _pickMaterial,
          ),
          TextField(
            controller: _qty,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: 'Количество',
              suffixText: unit.isEmpty ? null : unit,
              helperText: available == null ? null : 'Доступно ${number(available, digits: 3)} $unit',
            ),
          ),
          const SizedBox(height: 12),
          if (widget.docType == 'issue') ...[
            SegmentedButton<String>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 'user', label: Text('Сотруднику')),
                ButtonSegment(value: 'contractor', label: Text('Подрядчику')),
              ],
              selected: {_recipientKind},
              onSelectionChanged: (s) => setState(() {
                _recipientKind = s.first;
                _recipient = null;
              }),
            ),
            const SizedBox(height: 12),
            PickField(
              label: 'Кому',
              value: _recipient?.label,
              placeholder: _recipientKind == 'user' ? 'Выбрать сотрудника' : 'Выбрать подрядчика',
              onTap: () => _pickPerson(responsible: false),
            ),
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: Text('Материал числится за получателем, пока он не отчитается о расходе.',
                  style: TextStyle(fontSize: 12.5, color: Brand.muted)),
            ),
          ],
          if (widget.docType == 'transfer')
            PickField(
              label: 'Куда',
              value: _target == null ? null : _whName(_target),
              placeholder: 'Выбрать склад-получатель',
              onTap: _pickTarget,
            ),
          if (widget.docType == 'write_off') ...[
            const Text('Причина', style: TextStyle(fontSize: 13, color: Brand.muted)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              children: [
                for (final e in writeOffReasons.entries)
                  ChoiceChip(
                    label: Text(e.value),
                    selected: _reason == e.key,
                    onSelected: (_) => setState(() => _reason = e.key),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_reason == 'shortage')
              PickField(
                label: 'Ответственный',
                value: _responsible?.label,
                placeholder: 'Кто отвечает за недостачу',
                onTap: () => _pickPerson(responsible: true),
              ),
          ],
          TextField(
            controller: _comment,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: InputDecoration(
              labelText: widget.docType == 'write_off'
                  ? (_reason == 'shortage' ? 'Комментарий' : 'Комментарий *')
                  : 'Комментарий',
              hintText: widget.docType == 'write_off' && _reason == 'spoilage' ? 'Что случилось с материалом' : null,
            ),
          ),
          if (widget.docType == 'write_off')
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text('Фото порчи можно приложить в полной версии. Списание не прорабом уходит ему на подтверждение.',
                  style: TextStyle(fontSize: 12.5, color: Brand.muted)),
            ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: const TextStyle(color: Brand.danger, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(onPressed: widget.warehouses.isEmpty ? null : _submit, child: Text(_action)),
      ),
    );
  }
}
