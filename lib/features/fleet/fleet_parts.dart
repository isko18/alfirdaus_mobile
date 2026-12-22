import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// Общие части форм спецтехники: шторка с кнопкой внизу, числовое поле, выбор даты.

/// Шторка-форма: на весь экран не лезет под статус-бар и поднимается над клавиатурой.
Future<T?> showFormSheet<T>(BuildContext context, WidgetBuilder builder) => showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: builder,
    );

/// Содержимое шторки: заголовок и поля прокручиваются, главная кнопка всегда внизу —
/// её видно и с открытой клавиатурой на маленьком телефоне. Ошибка сервера — над кнопкой.
class SheetForm extends StatelessWidget {
  const SheetForm({
    super.key,
    required this.title,
    this.subtitle,
    required this.children,
    required this.action,
    required this.onAction,
    this.busy = false,
    this.error,
  });
  final String title;
  final String? subtitle;
  final List<Widget> children;
  final String action;
  final VoidCallback onAction;
  final bool busy;
  final String? error;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  if (subtitle != null && subtitle!.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(subtitle!, style: const TextStyle(color: Brand.muted, fontSize: 13)),
                  ],
                  const SizedBox(height: 14),
                  ...children,
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (error != null) ...[
                  Text(error!, style: const TextStyle(color: Brand.danger, fontSize: 13.5, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  onPressed: busy ? null : onAction,
                  child: busy
                      ? const SizedBox(
                          width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.4, color: Brand.action))
                      : Text(action),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Числовое поле формы (литры, цена, сумма) с отступом снизу, как у [PickField].
class NumField extends StatelessWidget {
  const NumField({
    super.key,
    required this.controller,
    required this.label,
    this.error,
    this.helper,
    this.onChanged,
    this.enabled = true,
    this.signed = false,
  });
  final TextEditingController controller;
  final String label;
  final String? error;
  final String? helper;
  final ValueChanged<String>? onChanged;
  final bool enabled;

  /// Со знаком: на клавиатуре есть минус (корректировка запаса).
  final bool signed;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        enabled: enabled,
        keyboardType: TextInputType.numberWithOptions(decimal: true, signed: signed),
        onChanged: onChanged,
        decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 3, errorText: error, errorMaxLines: 2),
      ),
    );
  }
}

/// Выбор дня не позже сегодняшнего (или [last]); по умолчанию — за последний год.
Future<DateTime?> pickPastDay(BuildContext context, DateTime initial, {DateTime? first, DateTime? last}) {
  final now = DateTime.now();
  final to = last == null || last.isAfter(now) ? now : last;
  var from = first ?? DateTime(now.year - 1, now.month, now.day);
  if (from.isAfter(to)) from = to;
  final start = initial.isAfter(to) ? to : (initial.isBefore(from) ? from : initial);
  return showDatePicker(context: context, initialDate: start, firstDate: from, lastDate: to);
}
