import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// Пункт выбора: id, подпись и пояснение (остаток, единица, объект…).
class PickOption {
  const PickOption(this.id, this.label, {this.hint, this.data});
  final String id;
  final String label;
  final String? hint;
  final Map<String, dynamic>? data;
}

/// Выбор из списка в нижней шторке: поиск сверху, если пунктов больше семи.
Future<PickOption?> pickOption(
  BuildContext context, {
  required String title,
  required List<PickOption> options,
  String? selectedId,
  String emptyText = 'Выбрать не из чего',
}) {
  return showModalBottomSheet<PickOption>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => _PickSheet(title: title, options: options, selectedId: selectedId, emptyText: emptyText),
  );
}

class _PickSheet extends StatefulWidget {
  const _PickSheet({required this.title, required this.options, this.selectedId, required this.emptyText});
  final String title;
  final List<PickOption> options;
  final String? selectedId;
  final String emptyText;

  @override
  State<_PickSheet> createState() => _PickSheetState();
}

class _PickSheetState extends State<_PickSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final q = _query.trim().toLowerCase();
    final rows = widget.options
        .where((o) => q.isEmpty || o.label.toLowerCase().contains(q) || (o.hint ?? '').toLowerCase().contains(q))
        .toList();
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.75,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(widget.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
              if (widget.options.length > 7)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: TextField(
                    autofocus: false,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Поиск'),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                ),
              Expanded(
                child: rows.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(widget.options.isEmpty ? widget.emptyText : 'Ничего не найдено',
                              textAlign: TextAlign.center, style: const TextStyle(color: Brand.muted)),
                        ),
                      )
                    : ListView.separated(
                        itemCount: rows.length,
                        separatorBuilder: (_, _) => const Divider(height: 1),
                        itemBuilder: (context, i) {
                          final o = rows[i];
                          final selected = o.id == widget.selectedId;
                          return ListTile(
                            title: Text(o.label, style: TextStyle(fontWeight: selected ? FontWeight.w700 : FontWeight.w500)),
                            subtitle: o.hint == null || o.hint!.isEmpty ? null : Text(o.hint!),
                            trailing: selected ? const Icon(Icons.check, color: Brand.action) : null,
                            onTap: () => Navigator.pop(context, o),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Поле формы, которое открывает выбор: подпись сверху, значение или подсказка, стрелка.
class PickField extends StatelessWidget {
  const PickField({super.key, required this.label, this.value, this.placeholder = 'Выбрать', this.onTap, this.error});
  final String label;
  final String? value;
  final String placeholder;
  final VoidCallback? onTap;
  final String? error;

  @override
  Widget build(BuildContext context) {
    final empty = value == null || value!.isEmpty;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            errorText: error,
            suffixIcon: onTap == null ? null : const Icon(Icons.expand_more),
          ),
          isEmpty: false,
          child: Text(
            empty ? placeholder : value!,
            style: TextStyle(fontSize: 15, color: empty ? Brand.muted : Brand.graphite),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}

/// Дата `YYYY-MM-DD` для API из DateTime.
String isoDay(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

/// Количество из поля: «12,5» → «12.5»; пусто или не число — null.
String? cleanQty(String text) {
  final t = text.replaceAll(' ', '').replaceAll(',', '.').trim();
  if (t.isEmpty) return null;
  final n = double.tryParse(t);
  if (n == null) return null;
  return t;
}
