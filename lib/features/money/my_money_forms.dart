import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/photo_strip.dart';
import '../../core/theme.dart';
import '../fleet/fleet_parts.dart';
import '../stock/pickers.dart';
import 'my_money_logic.dart';

/// Формы «Моих денег» в шторках: записать расход, попросить аванс и взять аванс самому.
/// Все возвращают true, когда запись ушла на сервер.

/// «Добавить расход»: на что, по какой статье, сколько, когда; чек, объект, работа и
/// закупка — по желанию.
class ExpenseSheet extends StatefulWidget {
  const ExpenseSheet({super.key});

  @override
  State<ExpenseSheet> createState() => _ExpenseSheetState();
}

class _ExpenseSheetState extends State<ExpenseSheet> {
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _comment = TextEditingController();
  DateTime _day = DateTime.now();
  PickOption? _object;
  PickOption? _work;
  PickOption? _procurement;
  PickOption? _item;
  List<File> _photos = const [];

  List<Map<String, dynamic>> _objects = const [];
  List<Map<String, dynamic>> _works = const [];
  List<Map<String, dynamic>> _procurements = const [];
  List<Map<String, dynamic>> _items = const [];

  /// Сервер не примет прочий расход без статьи (`meta.expense_item_required`).
  bool _itemRequired = false;
  bool _started = false;
  bool _busy = false;
  String? _error;
  String? _itemError;

  Api get _api => AppScope.of(context).api;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    // Списки для выбора — подсказка: расход можно записать и без объекта с работой.
    _api.get('employee-money/meta/').then((data) {
      final meta = asMap(data);
      if (!mounted) return;
      setState(() {
        _objects = asList(meta['complexes']);
        _works = asList(meta['works']);
        _procurements = asList(meta['procurements']);
        _items = expenseItems(meta);
        _itemRequired = meta['expense_item_required'] == true;
      });
    }).catchError((_) {});
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    _comment.dispose();
    super.dispose();
  }

  /// Выбор с первым пунктом «не указан»: связь с объектом, работой и закупкой необязательна.
  Future<void> _pick({
    required String title,
    required String none,
    required List<Map<String, dynamic>> rows,
    required String nameKey,
    required PickOption? current,
    required ValueChanged<PickOption?> onPicked,
  }) async {
    final picked = await pickOption(
      context,
      title: title,
      selectedId: current?.id ?? '',
      options: [
        PickOption('', none),
        for (final row in rows) PickOption('${row['id']}', str(row[nameKey]), data: row),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() => onPicked(picked.id.isEmpty ? null : picked));
  }

  bool get _itemNeeded => expenseItemNeeded(required: _itemRequired, procurement: _procurement?.id ?? '');

  /// Статья расхода. Пункт «не указана» есть, только когда без статьи можно.
  Future<void> _pickItem() async {
    final picked = await pickOption(
      context,
      title: 'Статья расхода',
      selectedId: _item?.id ?? '',
      emptyText: 'Статей расхода пока нет — попросите бухгалтера их завести.',
      options: [
        if (!_itemNeeded && _items.isNotEmpty) PickOption('', _procurement == null ? 'Без статьи' : 'Материалы (по закупке)'),
        for (final row in _items) PickOption('${row['id']}', str(row['name']), data: row),
      ],
    );
    if (picked == null || !mounted) return;
    setState(() {
      _item = picked.id.isEmpty ? null : picked;
      _itemError = null;
    });
  }

  Future<void> _pickDay() async {
    final picked = await pickPastDay(context, _day);
    if (picked != null && mounted) setState(() => _day = picked);
  }

  Future<void> _save() async {
    final problem = expenseProblem(title: _title.text, amount: _amount.text, day: _day);
    final itemProblem =
        expenseItemProblem(required: _itemRequired, item: _item?.id ?? '', procurement: _procurement?.id ?? '');
    if (problem != null || itemProblem != null) {
      setState(() {
        _error = problem;
        _itemError = itemProblem;
      });
      return;
    }
    setState(() {
      _error = null;
      _itemError = null;
      _busy = true;
    });
    final fields = expenseFields(
      title: _title.text,
      amount: _amount.text,
      day: _day,
      object: _object?.id ?? '',
      work: _work?.id ?? '',
      procurement: _procurement?.id ?? '',
      item: _item?.id ?? '',
      comment: _comment.text,
    );
    try {
      if (_photos.isEmpty) {
        await _api.post('employee-money/expenses/', body: fields);
      } else {
        await _api.multipart('employee-money/expenses/', fields: fields, files: {'photos': _photos});
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        // Ошибку про статью показываем под её полем, остальное — над кнопкой.
        final itemError = error is ApiException ? error.field('cash_flow_item') : null;
        setState(() {
          _busy = false;
          _itemError = itemError;
          _error = itemError == null ? '$error' : null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final objectId = _object?.id ?? '';
    return SheetForm(
      title: 'Добавить расход',
      subtitle: 'Потратили свои или выданные деньги по работе — расход уменьшит ваш счёт.',
      action: 'Записать расход',
      onAction: _save,
      busy: _busy,
      error: _error,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _title,
            textCapitalization: TextCapitalization.sentences,
            maxLength: 255,
            decoration: const InputDecoration(
              labelText: 'На что потрачено *',
              hintText: 'Перчатки, бензин, доставка',
              counterText: '',
            ),
          ),
        ),
        if (expenseItemShown(required: _itemRequired, items: _items))
          PickField(
            label: _itemNeeded ? 'Статья расхода *' : 'Статья расхода',
            value: _item?.label,
            placeholder: _procurement != null ? 'Материалы (по закупке)' : 'Выбрать',
            error: _itemError,
            onTap: _pickItem,
          ),
        NumField(controller: _amount, label: 'Сумма, сом *'),
        PickField(label: 'Дата', value: date(_day.toIso8601String()), onTap: _pickDay),
        PickField(
          label: 'Объект',
          value: _object?.label,
          placeholder: 'Не указан',
          onTap: () => _pick(
            title: 'Объект',
            none: 'Не указан',
            rows: _objects,
            nameKey: 'name',
            current: _object,
            onPicked: (value) {
              _object = value;
              // Работа и закупка другого объекта к новому не подходят.
              if (value != null && '${_work?.data?['residential_complex']}' != value.id) _work = null;
              if (value != null && '${_procurement?.data?['residential_complex']}' != value.id) _procurement = null;
            },
          ),
        ),
        PickField(
          label: 'Работа',
          value: _work?.label,
          placeholder: 'Не указана',
          onTap: () => _pick(
            title: 'Работа',
            none: 'Не указана',
            rows: ofObject(_works, objectId),
            nameKey: 'title',
            current: _work,
            onPicked: (value) => _work = value,
          ),
        ),
        PickField(
          label: 'Закупка',
          value: _procurement?.label,
          placeholder: 'Не закупка — прочий расход',
          onTap: () => _pick(
            title: 'Закупка',
            none: 'Не закупка — прочий расход',
            rows: ofObject(_procurements, objectId),
            nameKey: 'title',
            current: _procurement,
            onPicked: (value) {
              _procurement = value;
              // По закупке статья не нужна — прежняя ошибка под полем уже не к месту.
              if (value != null) _itemError = null;
            },
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: PhotoStrip(
            photos: _photos,
            enabled: !_busy,
            addLabel: 'Приложить фото чека',
            onChanged: (photos) => setState(() => _photos = photos),
          ),
        ),
        TextField(
          controller: _comment,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Комментарий', hintText: 'Необязательно'),
        ),
      ],
    );
  }
}

/// «Заявка на аванс»: аванс по зарплате или деньги на расходы, сумма и зачем.
class AdvanceSheet extends StatefulWidget {
  const AdvanceSheet({super.key});

  @override
  State<AdvanceSheet> createState() => _AdvanceSheetState();
}

class _AdvanceSheetState extends State<AdvanceSheet> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();
  String _kind = advanceKinds.first.$1;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final problem = advanceProblem(amount: _amount.text);
    if (problem != null) {
      setState(() => _error = problem);
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
    });
    try {
      await AppScope.of(context).api.post(
            'employee-money/requests/',
            body: advanceBody(kind: _kind, amount: _amount.text, reason: _reason.text),
          );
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
    final hint = advanceKinds.firstWhere((k) => k.$1 == _kind).$3;
    return SheetForm(
      title: 'Заявка на аванс',
      subtitle: 'Заявку увидит руководитель. Решение придёт в уведомления.',
      action: 'Отправить заявку',
      onAction: _save,
      busy: _busy,
      error: _error,
      children: [
        const Text('Что нужно', style: TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final (code, label, _) in advanceKinds)
              ChoiceChip(
                label: Text(label),
                selected: _kind == code,
                showCheckmark: false,
                selectedColor: Brand.greenSoft,
                labelStyle: TextStyle(
                  color: _kind == code ? Brand.action : Brand.graphite,
                  fontWeight: _kind == code ? FontWeight.w700 : FontWeight.w500,
                ),
                onSelected: (_) => setState(() => _kind = code),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(hint, style: const TextStyle(color: Brand.muted, fontSize: 13)),
        const SizedBox(height: 14),
        NumField(controller: _amount, label: 'Сумма, сом *'),
        TextField(
          controller: _reason,
          minLines: 2,
          maxLines: 4,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Зачем', hintText: 'Коротко: на что нужны деньги'),
        ),
      ],
    );
  }
}

/// «Взять аванс»: сотрудник сам берёт аванс по зарплате из денег на своём счёте —
/// без заявки. Руководители видят такой аванс в выплатах.
class SelfAdvanceSheet extends StatefulWidget {
  const SelfAdvanceSheet({super.key, required this.available});

  /// Сколько сейчас на счёте — больше взять нельзя.
  final double available;

  @override
  State<SelfAdvanceSheet> createState() => _SelfAdvanceSheetState();
}

class _SelfAdvanceSheetState extends State<SelfAdvanceSheet> {
  final _amount = TextEditingController();
  final _comment = TextEditingController();
  bool _busy = false;
  String? _error;
  String? _amountError;

  @override
  void dispose() {
    _amount.dispose();
    _comment.dispose();
    super.dispose();
  }

  void _all() {
    final text = selfAdvanceAll(widget.available);
    setState(() {
      _amount.value = TextEditingValue(text: text, selection: TextSelection.collapsed(offset: text.length));
      _amountError = null;
    });
  }

  Future<void> _save() async {
    final problem = selfAdvanceProblem(amount: _amount.text, available: widget.available);
    if (problem != null) {
      setState(() {
        _amountError = problem;
        _error = null;
      });
      return;
    }
    setState(() {
      _amountError = null;
      _error = null;
      _busy = true;
    });
    try {
      await AppScope.of(context).api.post(
            'employee-money/me/self-advance/',
            body: selfAdvanceBody(amount: _amount.text, comment: _comment.text),
          );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        final amountError = error is ApiException ? error.field('amount') : null;
        setState(() {
          _busy = false;
          _amountError = amountError;
          _error = amountError == null ? '$error' : null;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SheetForm(
      title: 'Взять аванс',
      subtitle: selfAdvanceHint(widget.available),
      action: 'Взять аванс',
      onAction: _save,
      busy: _busy,
      error: _error,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            controller: _amount,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) {
              if (_amountError != null) setState(() => _amountError = null);
            },
            decoration: InputDecoration(
              labelText: 'Сумма, сом *',
              errorText: _amountError,
              errorMaxLines: 2,
              suffixIcon: TextButton(
                style: TextButton.styleFrom(foregroundColor: Brand.action),
                onPressed: _busy ? null : _all,
                child: const Text('Всё'),
              ),
            ),
          ),
        ),
        TextField(
          controller: _comment,
          minLines: 1,
          maxLines: 3,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(labelText: 'Комментарий', hintText: 'Необязательно'),
        ),
      ],
    );
  }
}
