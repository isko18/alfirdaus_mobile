import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'pickers.dart';
import 'purchase_logic.dart';

/// Заявка на закуп — та же простая форма, что «Заявка на закуп» в «Моём кабинете» веба
/// (POST /api/building/material-requests/): объект, позиции (материал, количество, единица),
/// срок и комментарий. Цену указывать не нужно — её найдёт снабженец.
class PurchaseRequestScreen extends StatefulWidget {
  const PurchaseRequestScreen({super.key, required this.objects, this.initialObject});
  final List<Map<String, dynamic>> objects;
  final String? initialObject;

  @override
  State<PurchaseRequestScreen> createState() => _PurchaseRequestScreenState();
}

class _Line {
  final name = TextEditingController();
  final unit = TextEditingController();
  final qty = TextEditingController();

  void dispose() {
    name.dispose();
    unit.dispose();
    qty.dispose();
  }

  PurchaseLine get value => PurchaseLine(name.text, unit.text, qty.text);
}

class _PurchaseRequestScreenState extends State<PurchaseRequestScreen> {
  late String? _object = widget.initialObject ?? (widget.objects.length == 1 ? '${widget.objects.first['id']}' : null);
  final _lines = <_Line>[_Line()];
  final _comment = TextEditingController();
  DateTime? _due;
  String? _error;

  @override
  void dispose() {
    for (final l in _lines) {
      l.dispose();
    }
    _comment.dispose();
    super.dispose();
  }

  Future<void> _pickObject() async {
    final picked = await pickOption(context, title: 'Объект', selectedId: _object, options: [
      for (final o in widget.objects) PickOption('${o['id']}', str(o['name']), hint: str(o['address'], '')),
    ]);
    if (picked != null) setState(() => _object = picked.id);
  }

  Future<void> _pickDue() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _due ?? now.add(const Duration(days: 3)),
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 2),
    );
    if (day != null) setState(() => _due = day);
  }

  Future<void> _submit() async {
    final lines = _lines.map((l) => l.value).toList();
    final problem = purchaseProblem(_object, lines);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() => _error = null);
    final body = purchaseBody(
      residentialComplex: _object!,
      lines: lines,
      comment: _comment.text,
      due: _due,
    );
    Map<String, dynamic> created = const {};
    final api = AppScope.of(context).api;
    final ok = await runAction(context, () async {
      created = asMap(await api.post('material-requests/', body: body));
    });
    if (!ok || !mounted) return;
    final number = str(created['number'], '');
    toast(context, number.isEmpty ? 'Заявка ушла в отдел закупок' : 'Заявка № $number ушла в отдел закупок');
    Navigator.pop(context, true);
  }

  String get _objectName =>
      str(widget.objects.where((o) => '${o['id']}' == _object).firstOrNull?['name'], '');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Заявка на закуп')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          const Text('Опишите, что нужно, — заявка уйдёт в отдел закупок. Цену можно не указывать: её найдёт снабженец.',
              style: TextStyle(color: Brand.muted)),
          const SizedBox(height: 14),
          PickField(label: 'Объект *', value: _objectName, placeholder: 'Выбрать объект', onTap: _pickObject),
          for (var i = 0; i < _lines.length; i++) _lineCard(i),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => setState(() => _lines.add(_Line())),
              icon: const Icon(Icons.add),
              label: const Text('Добавить позицию'),
            ),
          ),
          const SizedBox(height: 14),
          PickField(
            label: 'Нужно к',
            value: _due == null ? null : date(_due!.toIso8601String()),
            placeholder: 'Без срока',
            onTap: _pickDue,
          ),
          TextField(
            controller: _comment,
            minLines: 2,
            maxLines: 4,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(labelText: 'Комментарий', hintText: 'Для чего, марка, куда привезти'),
          ),
          if (_error != null) ...[
            const SizedBox(height: 14),
            Text(_error!, style: const TextStyle(color: Brand.danger, fontWeight: FontWeight.w600)),
          ],
        ],
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: FilledButton(onPressed: _submit, child: const Text('Отправить заявку')),
      ),
    );
  }

  Widget _lineCard(int i) {
    final l = _lines[i];
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 6, 14),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text('Позиция ${i + 1}',
                      style: const TextStyle(fontWeight: FontWeight.w600, color: Brand.muted)),
                ),
                if (_lines.length > 1)
                  IconButton(
                    tooltip: 'Убрать позицию',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => setState(() => _lines.removeAt(i).dispose()),
                  ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Column(
                children: [
                  TextField(
                    controller: l.name,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: const InputDecoration(labelText: 'Материал *', hintText: 'Цемент М400'),
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: l.qty,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: const InputDecoration(labelText: 'Количество *'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: TextField(
                          controller: l.unit,
                          decoration: const InputDecoration(labelText: 'Единица *', hintText: 'мешок, м³, т'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
