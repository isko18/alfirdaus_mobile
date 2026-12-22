import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// Кнопка второго ряда панели решения.
class SideAction {
  const SideAction(this.label, this.onPressed, {this.danger = false});
  final String label;
  final VoidCallback? onPressed;
  final bool danger;
}

/// Панель решения внизу экрана: главная кнопка во всю ширину, под ней — второстепенные.
/// Решение — после того, как всё прочитано, а не до (как окно согласующего в вебе).
class DecisionBar extends StatelessWidget {
  const DecisionBar({super.key, required this.primary, required this.onPrimary, this.side = const [], this.note});

  final String primary;
  final VoidCallback? onPrimary;
  final List<SideAction> side;
  final String? note;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Container(
        decoration: const BoxDecoration(color: Brand.bg, border: Border(top: BorderSide(color: Brand.line))),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (note != null) ...[
              Text(note!, style: const TextStyle(fontSize: 12.5, color: Brand.muted), textAlign: TextAlign.center),
              const SizedBox(height: 8),
            ],
            FilledButton(onPressed: onPrimary, child: Text(primary)),
            if (side.isNotEmpty) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  for (var i = 0; i < side.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: side[i].onPressed,
                        style: side[i].danger
                            ? OutlinedButton.styleFrom(
                                foregroundColor: Brand.danger,
                                side: const BorderSide(color: Brand.dangerSoft, width: 1.5),
                              )
                            : null,
                        child: Text(side[i].label, maxLines: 1, overflow: TextOverflow.ellipsis),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Карточка-блок подробностей с заголовком.
class DetailCard extends StatelessWidget {
  const DetailCard({super.key, required this.children, this.padding = const EdgeInsets.fromLTRB(14, 8, 14, 8)});
  final List<Widget> children;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: padding,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      );
}

/// Строка позиции: наименование слева, количество и сумма справа.
class LineRow extends StatelessWidget {
  const LineRow({super.key, required this.name, this.detail, this.amount, this.amountColor});
  final String name;
  final String? detail;
  final String? amount;
  final Color? amountColor;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(name, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                if (detail != null && detail!.isNotEmpty) ...[
                  const SizedBox(height: 2),
                  Text(detail!, style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
                ],
              ],
            ),
          ),
          if (amount != null) ...[
            const SizedBox(width: 10),
            Text(amount!,
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: amountColor ?? Brand.graphite)),
          ],
        ],
      ),
    );
  }
}

/// Пояснение в цветной плашке (что значит решение, почему так).
class NoteBox extends StatelessWidget {
  const NoteBox(this.text, {super.key, this.color = Brand.goldSoft, this.icon = Icons.info_outline});
  final String text;
  final Color color;
  final IconData icon;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(top: 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(12)),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, size: 18, color: Brand.graphite),
            const SizedBox(width: 8),
            Expanded(child: Text(text, style: const TextStyle(fontSize: 13.5, color: Brand.graphite))),
          ],
        ),
      );
}

/// Нижний лист с полями решения: подпись, поля и кнопка. Возвращает true, если нажали кнопку.
Future<bool> decisionSheet(
  BuildContext context, {
  required String title,
  required List<Widget> Function(StateSetter setState) fields,
  required String action,
  bool danger = false,
  String? Function()? validate,
}) async {
  final result = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (context) => StatefulBuilder(
      builder: (context, setState) {
        String? problem;
        return StatefulBuilder(builder: (context, setInner) {
          return Padding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(context).viewInsets.bottom + 16),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  ...fields(setState),
                  if (problem != null) ...[
                    const SizedBox(height: 8),
                    Text(problem!, style: const TextStyle(color: Brand.danger, fontSize: 13.5)),
                  ],
                  const SizedBox(height: 14),
                  FilledButton(
                    style: danger ? FilledButton.styleFrom(backgroundColor: Brand.danger) : null,
                    onPressed: () {
                      final text = validate?.call();
                      if (text != null) {
                        setInner(() => problem = text);
                        return;
                      }
                      Navigator.pop(context, true);
                    },
                    child: Text(action),
                  ),
                ],
              ),
            ),
          );
        });
      },
    ),
  );
  return result == true;
}

/// Поле ввода для листа решения.
Widget sheetField(TextEditingController controller,
        {required String label, String? hint, bool number = false, int lines = 1, bool autofocus = false}) =>
    Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        autofocus: autofocus,
        minLines: lines,
        maxLines: lines == 1 ? 1 : lines + 3,
        keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : TextInputType.text,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
    );
