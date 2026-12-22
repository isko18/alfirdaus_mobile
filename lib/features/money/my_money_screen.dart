import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../fleet/fleet_parts.dart';
import '../works/work_volumes.dart';
import 'my_money_forms.dart';
import 'my_money_logic.dart';

/// «Мои деньги» — карточка сотрудника о самом себе, как в веб-версии: счёт (деньги,
/// выданные на расходы), зарплата за месяц и заявки. Отсюда же записывают расход и
/// просят аванс. Чужие карточки и взаиморасчёты — в веб-разделе «Сотрудники».
class MyMoneyScreen extends StatefulWidget {
  const MyMoneyScreen({super.key, this.tab = 'account'});

  /// С какой вкладки открыть: из уведомления о решении по заявке — сразу «Заявки на аванс».
  final String tab;

  @override
  State<MyMoneyScreen> createState() => _MyMoneyScreenState();
}

class _MyMoneyScreenState extends State<MyMoneyScreen> {
  final _loader = GlobalKey<LoaderState<Map<String, dynamic>>>();
  Map<String, dynamic>? _card;
  late String _tab = moneyTabs.any((t) => t.$1 == widget.tab) ? widget.tab : 'account';

  /// Месяц зарплаты «ГГГГ-ММ»; пусто — текущий (его выбирает сервер).
  String _month = '';
  bool _busy = false;

  Api get _api => AppScope.of(context).api;

  Future<Map<String, dynamic>> _load() async {
    // Первая загрузка идёт из initState загрузчика — там перерисовывать ещё нельзя,
    // да и незачем: полоску показываем только поверх уже открытой карточки.
    _busy = true;
    if (_card != null && mounted) setState(() {});
    try {
      final card = asMap(await _api.get('employee-money/me/', query: {'month': _month}));
      // Нижние кнопки зависят от прав из ответа: перерисовываем экран, когда он пришёл.
      if (mounted) setState(() => _card = card);
      return card;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reload() async => _loader.currentState?.reload();

  bool _can(String key) => asMap(_card?['can'])[key] == true;

  Future<void> _addExpense() async {
    final done = await showFormSheet<bool>(context, (_) => const ExpenseSheet());
    if (done != true || !mounted) return;
    toast(context, 'Расход записан');
    setState(() => _tab = 'expenses');
    _reload();
  }

  Future<void> _requestAdvance() async {
    final done = await showFormSheet<bool>(context, (_) => const AdvanceSheet());
    if (done != true || !mounted) return;
    toast(context, 'Заявка отправлена');
    setState(() => _tab = 'requests');
    _reload();
  }

  Future<void> _selfAdvance() async {
    final available = selfAdvanceAvailable(_card ?? const {});
    final done = await showFormSheet<bool>(context, (_) => SelfAdvanceSheet(available: available));
    if (done != true || !mounted) return;
    toast(context, 'Аванс взят');
    setState(() => _tab = 'payouts');
    _reload();
  }

  Future<void> _cancel(Map<String, dynamic> row) async {
    final ok = await confirm(context,
        title: 'Отменить заявку?',
        text: '${str(row['kind_display'], 'Заявка')} на ${money(row['amount'])}.',
        action: 'Отменить заявку',
        danger: true);
    if (!ok || !mounted) return;
    final done = await runAction(context, () => _api.post('employee-money/requests/${row['id']}/cancel/'),
        success: 'Заявка отменена');
    if (done) _reload();
  }

  void _setMonth(String month) {
    setState(() => _month = month);
    _reload();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Мои деньги'),
        bottom: _busy && _card != null
            ? const PreferredSize(
                preferredSize: Size.fromHeight(2),
                child: LinearProgressIndicator(minHeight: 2, color: Brand.action),
              )
            : null,
      ),
      bottomNavigationBar: _actionsBar(),
      body: Loader<Map<String, dynamic>>(
        key: _loader,
        load: _load,
        builder: (context, card, reload) => RefreshList(onRefresh: reload, children: _content(card)),
      ),
    );
  }

  Widget? _actionsBar() {
    final expense = _can('add_expense');
    final advance = _can('request_advance');
    // Взять аванс самому можно, только когда это разрешено и на счёте есть деньги.
    final self = canSelfAdvance(_card ?? const {});
    if (!expense && !advance && !self) return null;
    // Длинные подписи рядом: на узком экране текст ужимается, а не переносится.
    Widget fit(String text) => FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1));
    const tight = EdgeInsets.symmetric(horizontal: 10);
    Widget outlined(String text, VoidCallback onPressed) => Expanded(
          child: OutlinedButton(
            style: OutlinedButton.styleFrom(padding: tight),
            onPressed: onPressed,
            child: fit(text),
          ),
        );
    final buttons = [
      if (self) outlined('Взять аванс', _selfAdvance),
      if (advance) outlined('Заявка на аванс', _requestAdvance),
      if (expense)
        Expanded(
          child: FilledButton(
            style: FilledButton.styleFrom(padding: tight),
            onPressed: _addExpense,
            child: fit('Добавить расход'),
          ),
        ),
    ];
    Widget row(List<Widget> items) => Row(
          children: [
            for (final (i, item) in items.indexed) ...[if (i > 0) const SizedBox(width: 10), item],
          ],
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        // Три кнопки в один ряд на телефоне не читаются: авансы — рядом, расход — под ними.
        child: buttons.length < 3
            ? row(buttons)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [row(buttons.sublist(0, 2)), const SizedBox(height: 8), row(buttons.sublist(2))],
              ),
      ),
    );
  }

  // ---------- Содержимое ----------

  List<Widget> _content(Map<String, dynamic> card) {
    final wallet = asMap(card['wallet']);
    final salary = asMap(card['salary']);
    final account = walletFigure(wallet);
    final pay = salaryFigure(salary);
    final pending = toNum(card['pending_requests'])?.toInt() ?? 0;
    return [
      StatTile(
        label: account.label,
        value: account.value,
        tone: account.tone,
        hint: walletBreakdown(wallet),
        onTap: () => setState(() => _tab = 'account'),
      ),
      const SizedBox(height: 10),
      TileGrid(children: [
        StatTile(label: pay.label, value: pay.value, tone: pay.tone, onTap: () => setState(() => _tab = 'salary')),
        StatTile(
          label: 'Заявки ждут решения',
          value: '$pending',
          tone: pending > 0 ? Tone.warning : Tone.neutral,
          onTap: () => setState(() => _tab = 'requests'),
        ),
      ]),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (key, label) in moneyTabs)
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(label),
                  selected: _tab == key,
                  showCheckmark: false,
                  selectedColor: Brand.greenSoft,
                  labelStyle: TextStyle(
                    color: _tab == key ? Brand.action : Brand.graphite,
                    fontWeight: _tab == key ? FontWeight.w700 : FontWeight.w500,
                  ),
                  onSelected: (_) => setState(() => _tab = key),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 10),
      ...switch (_tab) {
        'payouts' => _payouts(asList(card['payouts'])),
        'requests' => _requests(asList(card['requests'])),
        'salary' => _salary(salary),
        'expenses' => _expenses(asList(card['expenses'])),
        _ => _account(asMap(card['ledger'])),
      },
    ];
  }

  List<Widget> _account(Map<String, dynamic> ledger) {
    // Сервер отдаёт выписку по порядку, с остатком после строки; на телефоне свежее — сверху.
    final rows = asList(ledger['rows']).reversed.toList();
    if (rows.isEmpty) {
      return const [
        EmptyView(
          icon: Icons.account_balance_wallet_outlined,
          title: 'Движений по счёту нет',
          hint: 'Здесь появятся деньги, которые вам выдали на расходы, и то, что вы из них потратили.',
        ),
      ];
    }
    return [
      for (final row in rows)
        RowCard(
          title: ledgerTitle(row),
          subtitle: [
            [date(row['date']), str(row['note'], '')].where((s) => s.isNotEmpty).join(' · '),
            'остаток ${money(row['balance'])}',
          ].join('\n'),
          trailing: Text(
            ledgerAmount(row),
            style: TextStyle(fontWeight: FontWeight.w700, color: ledgerIncome(row) ? Brand.action : Brand.graphite),
          ),
        ),
    ];
  }

  List<Widget> _payouts(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) {
      return const [
        EmptyView(
          icon: Icons.payments_outlined,
          title: 'Выплат не было',
          hint: 'Здесь будут деньги на расходы, авансы и зарплата, которые вам выдали.',
        ),
      ];
    }
    return [
      for (final row in rows)
        RowCard(
          title: payoutTitle(row),
          subtitle: [
            [date(row['date']), str(row['cashbox_name'], '')].where((s) => s.isNotEmpty).join(' · '),
            if (str(row['comment'], '').isNotEmpty) str(row['comment']),
            if (str(row['created_by_name'], '').isNotEmpty) 'провёл: ${row['created_by_name']}',
          ].join('\n'),
          trailing: Text(money(row['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
        ),
    ];
  }

  List<Widget> _requests(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) {
      return [
        EmptyView(
          icon: Icons.request_quote_outlined,
          title: 'Заявок нет',
          hint: _can('request_advance')
              ? 'Нужен аванс или деньги на расходы — оставьте заявку кнопкой «Заявка на аванс» внизу.'
              : 'Заявки на аванс и на деньги для расходов появятся здесь.',
        ),
      ];
    }
    return [
      for (final row in rows)
        RowCard(
          title: str(row['kind_display'], 'Заявка'),
          subtitle: [
            'от ${date(row['created_at'])}',
            if (str(row['comment'], '').isNotEmpty) str(row['comment']),
            if ('${row['status']}' != 'pending' && str(row['decided_by_name'], '').isNotEmpty)
              'решил: ${row['decided_by_name']}',
            if (str(row['decision_note'], '').isNotEmpty) '«${row['decision_note']}»',
          ].join('\n'),
          trailing: Text(money(row['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
          bottom: Row(
            children: [
              StatusChip(requestStatusLabel(row), tone: requestTone(row['status'])),
              const Spacer(),
              if (requestCanCancel(row))
                TextButton(
                  style: TextButton.styleFrom(foregroundColor: Brand.danger, visualDensity: VisualDensity.compact),
                  onPressed: () => _cancel(row),
                  child: const Text('Отменить'),
                ),
            ],
          ),
        ),
    ];
  }

  List<Widget> _salary(Map<String, dynamic> salary) {
    final month = str(salary['month'], _month.isEmpty ? monthOf(DateTime.now()) : _month);
    final current = monthOf(DateTime.now());
    final available = salary['available'] == true;
    final marks = asList(salary['marks']);
    final days = toNum(salary['days'])?.toInt() ?? 0;
    return [
      Row(
        children: [
          IconButton(
            tooltip: 'Предыдущий месяц',
            onPressed: () => _setMonth(shiftMonth(month, -1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Text(monthLabel(month),
                textAlign: TextAlign.center, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
          IconButton(
            tooltip: 'Следующий месяц',
            // Зарплату за будущий месяц смотреть незачем.
            onPressed: month.compareTo(current) >= 0 ? null : () => _setMonth(shiftMonth(month, 1)),
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
      const SizedBox(height: 6),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            children: [
              for (final line in salaryLines(salary, current: current))
                line.hint.isEmpty ? InfoRow(line.label, line.value) : _HintRow(line),
              if (available && (toNum(salary['salary']) ?? 0) > 0) InfoRow('Оклад', money(salary['salary'])),
              if (available && (toNum(salary['shift_rate']) ?? 0) > 0)
                InfoRow('Ставка за выход', money(salary['shift_rate'])),
              if (available) InfoRow('Выходов', '$days'),
            ],
          ),
        ),
      ),
      if (!available)
        const Padding(
          padding: EdgeInsets.fromLTRB(2, 10, 2, 0),
          child: Text('Начисление по табелю здесь не ведётся — видны только выплаты за месяц.',
              style: TextStyle(color: Brand.muted)),
        )
      else if (marks.isEmpty)
        const EmptyView(
          icon: Icons.event_available_outlined,
          title: 'Выходов за месяц нет',
          hint: 'Выход отмечает руководитель в табеле; у водителя он считается сам по сданному отчёту.',
        )
      else ...[
        SectionTitle('Выходы: $days'),
        Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(
              children: [
                for (final mark in marks)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          width: 92,
                          child: Text(date(mark['date']), style: const TextStyle(fontSize: 13, color: Brand.muted)),
                        ),
                        Expanded(
                          child: Text(
                            [
                              str(mark['units'], ''),
                              str(mark['note'], ''),
                              if ((toNum(mark['hours']) ?? 0) > 0) '${number(mark['hours'], digits: 1)} ч',
                            ].where((s) => s.isNotEmpty).join(' · ').ifEmpty('Выход'),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    ];
  }

  List<Widget> _expenses(List<Map<String, dynamic>> rows) {
    if (rows.isEmpty) {
      return [
        EmptyView(
          icon: Icons.receipt_long_outlined,
          title: 'Расходов нет',
          hint: _can('add_expense')
              ? 'Потратили свои или выданные деньги по работе — запишите расход кнопкой «Добавить расход» внизу.'
              : 'Расходы, записанные на вас, появятся здесь.',
        ),
      ];
    }
    return [
      for (final row in rows) _expenseCard(row),
    ];
  }

  Widget _expenseCard(Map<String, dynamic> row) {
    final place = expensePlace(row);
    final item = expenseItemName(row);
    final photos = expensePhotos(row);
    final rejected = '${row['status']}' == 'rejected';
    return RowCard(
      title: str(row['title']),
      subtitle: [
        [date(row['date']), str(row['kind_display'], '')].where((s) => s.isNotEmpty).join(' · '),
        if (item.isNotEmpty) item,
        if (place.isNotEmpty) place,
        if (str(row['comment'], '').isNotEmpty) str(row['comment']),
        if (rejected && str(row['decision_note'], '').isNotEmpty) 'Причина: ${row['decision_note']}',
      ].join('\n'),
      trailing: Text(
        money(row['amount']),
        style: TextStyle(
          fontWeight: FontWeight.w700,
          // Отклонённый расход в счёт не идёт — сумму гасим и зачёркиваем.
          color: rejected ? Brand.muted : Brand.graphite,
          decoration: rejected ? TextDecoration.lineThrough : null,
        ),
      ),
      bottom: Row(
        children: [
          StatusChip(expenseStatusLabel(row), tone: expenseTone(row['status'])),
          const Spacer(),
          if (photos.isNotEmpty)
            TextButton.icon(
              style: TextButton.styleFrom(foregroundColor: Brand.action, visualDensity: VisualDensity.compact),
              onPressed: () => openPhotos(context, photos, title: str(row['title'], 'Чек')),
              icon: const Icon(Icons.receipt_long_outlined, size: 18),
              label: Text(photos.length == 1 ? 'Чек' : 'Чек · ${photos.length} фото'),
            ),
        ],
      ),
    );
  }
}

/// Строка как [InfoRow], но с пояснением мелким шрифтом под значением.
class _HintRow extends StatelessWidget {
  const _HintRow(this.line);
  final SalaryLine line;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 130, child: Text(line.label, style: const TextStyle(color: Brand.muted, fontSize: 13.5))),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(line.value, style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w500)),
                const SizedBox(height: 2),
                Text(line.hint, style: const TextStyle(fontSize: 13, color: Brand.muted)),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
