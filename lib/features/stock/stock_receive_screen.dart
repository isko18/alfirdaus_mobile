import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'pickers.dart';
import 'stock_logic.dart';

/// Приёмка с телефона — как мобильный режим кладовщика веб-версии (MobileReceive):
/// поставка из закупки — черновик приёмки (его создаёт сервер), фактическое количество
/// по строкам, «Принять»; перемещение — «принято фактически» по строкам.
class StockReceiveScreen extends StatefulWidget {
  const StockReceiveScreen({super.key, required this.incoming, required this.rights});
  final Map<String, dynamic> incoming;
  final StockRights rights;

  @override
  State<StockReceiveScreen> createState() => _StockReceiveScreenState();
}

class _Opened {
  _Opened(this.doc, this.isTransfer);
  final Map<String, dynamic> doc;
  final bool isTransfer;
}

class _StockReceiveScreenState extends State<StockReceiveScreen> {
  final _controllers = <String, TextEditingController>{};
  String? _error;
  _Opened? _opened;
  Object? _loadError;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _reload();
    }
  }

  Future<void> _reload() async {
    if (_loadError != null || _opened != null) {
      setState(() {
        _loadError = null;
        _opened = null;
      });
    }
    try {
      final opened = await _open();
      if (mounted) setState(() => _opened = opened);
    } catch (error) {
      if (mounted) setState(() => _loadError = error);
    }
  }

  bool get _isTransfer => widget.incoming['type'] == 'transfer';

  Future<_Opened> _open() async {
    final api = AppScope.of(context).api;
    final r = widget.incoming;
    if (_isTransfer) {
      final doc = asMap(await api.get('warehouse/documents/${r['document'] ?? r['id']}/'));
      return _prepare(_Opened(doc, true));
    }
    // Уже начатый черновик приёмки открываем, а не создаём второй (как в полной версии).
    final delivery = asMap(await api.get('warehouse/transfers/${r['id']}/'));
    final draft = asList({'results': delivery['documents']}).where((d) => d['status'] == 'draft').firstOrNull;
    final doc = draft != null
        ? asMap(await api.get('warehouse/documents/${draft['id']}/'))
        : asMap(await api.post('warehouse/transfers/${r['id']}/receipt-draft/',
            body: r['warehouse'] == null ? {} : {'warehouse': r['warehouse']}));
    return _prepare(_Opened(doc, false));
  }

  _Opened _prepare(_Opened opened) {
    for (final c in _controllers.values) {
      c.dispose();
    }
    _controllers.clear();
    for (final l in asList({'results': opened.doc['lines']})) {
      _controllers['${l['id']}'] = TextEditingController(text: qtyText(qtyNum(l['quantity'])));
    }
    return opened;
  }

  @override
  void dispose() {
    for (final c in _controllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, String> _quantities() =>
      {for (final e in _controllers.entries) e.key: cleanQty(e.value.text) ?? '0'};

  String? _check(_Opened opened) {
    final lines = asList({'results': opened.doc['lines']});
    final q = _quantities();
    if (lines.isEmpty) return 'В документе нет позиций.';
    if (!lines.any((l) => qtyNum(q['${l['id']}']) > 0)) {
      return opened.isTransfer
          ? 'Укажите, сколько принято.'
          : 'Укажите, что принято хотя бы по одной позиции. Если довоза не будет — закройте остаток в полной версии.';
    }
    for (final l in lines) {
      final value = _controllers['${l['id']}']!.text.trim();
      if (value.isNotEmpty && cleanQty(value) == null) return '«${str(l['name'])}»: количество указано неверно.';
      final n = qtyNum(q['${l['id']}']);
      if (n < 0) return '«${str(l['name'])}»: количество не может быть меньше нуля.';
      if (opened.isTransfer && n > qtyNum(l['quantity']) + 1e-9) {
        return '«${str(l['name'])}»: принять больше отправленного нельзя.';
      }
    }
    if (!opened.isTransfer && !widget.rights.canOverReceipt) {
      final expected = expectedByTransferItem(opened.doc);
      for (final l in lines) {
        final e = expected['${l['transfer_item']}'];
        if (e != null && qtyNum(q['${l['id']}']) > e + 1e-9) {
          return '«${str(l['name'])}»: ожидается ${qtyText(e)} ${str(l['unit'], '')}. Приёмка сверх заказанного — только с правом.';
        }
      }
    }
    return null;
  }

  Future<void> _submit(_Opened opened) async {
    final problem = _check(opened);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() => _error = null);
    final api = AppScope.of(context).api;
    final id = '${opened.doc['id']}';
    final q = _quantities();
    Map<String, dynamic> result = const {};
    final ok = await runAction(context, () async {
      if (opened.isTransfer) {
        result = asMap(await api.post('warehouse/documents/$id/receive/', body: {
          'lines': [
            for (final l in asList({'results': opened.doc['lines']}))
              {'id': '${l['id']}', 'received_quantity': qtyText(qtyNum(q['${l['id']}']))},
          ],
        }));
      } else {
        await api.patch('warehouse/documents/$id/', body: receiptBody(opened.doc, q));
        result = asMap(await api.post('warehouse/documents/$id/post/', body: {'confirm': false}));
      }
    });
    if (!ok || !mounted) return;
    final warnings = asList({'results': result['warnings']});
    final note = warnings.isNotEmpty ? ' ${str(warnings.first['message'], '')}' : '';
    final discrepancy = result['has_discrepancy'] == true ? ' Расхождение записано — его разберут в полной версии.' : '';
    toast(context, 'Принято: ${str(result['number'], '')}.$discrepancy$note'.trim());
    Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.incoming;
    return Scaffold(
      appBar: AppBar(title: Text(_isTransfer ? 'Приёмка перемещения' : 'Приёмка поставки')),
      body: Builder(
        builder: (context) {
          final opened = _opened;
          if (_loadError != null) {
            return ErrorView(
              message: '$_loadError',
              onRetry: _reload,
              forbidden: _loadError is ApiException && (_loadError as ApiException).isForbidden,
            );
          }
          if (opened == null) return const LoadingView();
          final doc = opened.doc;
          final lines = asList({'results': doc['lines']});
          final expected = expectedByTransferItem(doc);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(str(r['title'], str(doc['number'])),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
                      const SizedBox(height: 6),
                      if (!opened.isTransfer && str(r['supplier'], '').isNotEmpty) InfoRow('Поставщик', str(r['supplier'])),
                      if (opened.isTransfer) InfoRow('Откуда', str(r['from_warehouse_name'], str(doc['warehouse_name']))),
                      InfoRow('Склад', str(r['warehouse_name'], str(doc['target_warehouse_name'], str(doc['warehouse_name'])))),
                      InfoRow('Документ', str(doc['number'])),
                      InfoRow('Ожидается на сумму', money(r['expected_amount'])),
                    ],
                  ),
                ),
              ),
              SectionTitle(opened.isTransfer ? 'Сколько принято' : 'Сколько привезли'),
              for (final l in lines) _line(l, opened.isTransfer, expected),
              if (!opened.isTransfer)
                const Padding(
                  padding: EdgeInsets.only(top: 2),
                  child: Text('Ноль — позицию не привезли: она останется в ожидании. Карантин, накладная и фото — в полной версии.',
                      style: TextStyle(fontSize: 12.5, color: Brand.muted)),
                ),
              if (_error != null) ...[
                const SizedBox(height: 14),
                Text(_error!, style: const TextStyle(color: Brand.danger, fontWeight: FontWeight.w600)),
              ],
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () => WebScreen.open(context, '/building/stock?doc=${doc['id']}', str(doc['number'], 'Приёмка')),
                icon: const Icon(Icons.open_in_new),
                label: const Text('Открыть в полной версии'),
              ),
            ],
          );
        },
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(
          onPressed: _opened == null ? null : () => _submit(_opened!),
          child: Text(_isTransfer ? 'Принять перемещение' : 'Принять поставку'),
        ),
      ),
    );
  }

  Widget _line(Map<String, dynamic> l, bool isTransfer, Map<String, double> expected) {
    final unit = str(l['unit'], '');
    final c = _controllers['${l['id']}']!;
    final hint = isTransfer
        ? 'Отправлено ${number(l['quantity'], digits: 3)} $unit'
        : expected['${l['transfer_item']}'] != null
            ? 'Ожидается ${number(expected['${l['transfer_item']}'], digits: 3)} $unit'
            : '';
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(str(l['name']), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  if (hint.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(hint, style: const TextStyle(fontSize: 13, color: Brand.muted)),
                  ],
                  if (!isTransfer && qtyNum(l['price']) > 0) ...[
                    const SizedBox(height: 2),
                    Text('Цена ${money(l['price'])}', style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: 120,
              child: TextField(
                controller: c,
                textAlign: TextAlign.right,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(suffixText: unit, isDense: true),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
