import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'approvals_data.dart';
import 'decision_parts.dart';

/// Решение кассы по закупке (веб: `CashRegister/ProcurementsTab.tsx`).
///
/// Одобрение с кассы проводит расход сразу; с банковского счёта — сразу («Уже оплачено»,
/// `bank_mode=paid`) или через платёжку, которую спишет выписка (`bank_mode=order`).
/// Закупка с подготовленной платёжкой ждёт выписки: «Уже оплачено» проводит расход с её счёта.
/// Ручки: POST `cash/procurements/<id>/approve/` и `.../reject/`, счета — `money/accounts/`,
/// дата запрета — `money/meta/`.
class CashDecisionScreen extends StatefulWidget {
  const CashDecisionScreen({super.key, required this.procurement});
  final Map<String, dynamic> procurement;

  @override
  State<CashDecisionScreen> createState() => _CashDecisionScreenState();
}

class _CashDecisionScreenState extends State<CashDecisionScreen> {
  Map<String, dynamic> get p => widget.procurement;
  String get _id => str(p['id'] ?? p['uuid'], '');

  List<Map<String, dynamic>>? _accounts;
  DateTime? _lockDate;
  String? _accountsError;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_accounts == null && _accountsError == null) _loadAccounts();
  }

  Future<void> _loadAccounts() async {
    final api = AppScope.of(context).api;
    final complex = str(p['residential_complex'], '');
    try {
      final data = await api.get('money/accounts/', query: {'residential_complex': complex});
      DateTime? lock;
      try {
        lock = parseDate(asMap(await api.get('money/meta/'))['lock_date']);
      } catch (_) {
        // Нет прав на «Деньги» — без ограничения даты, как в вебе.
      }
      if (!mounted) return;
      setState(() {
        _accounts = moneyAccounts(data, complexId: complex);
        _lockDate = lock;
      });
    } on ApiException catch (error) {
      if (mounted) setState(() => _accountsError = error.message);
    }
  }

  static String _iso(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  Future<void> _approve() async {
    final order = bankOrderOf(p);
    final accounts = _accounts ?? const <Map<String, dynamic>>[];
    if (order == null && accounts.isEmpty) {
      toast(context, _accountsError ?? 'Нет открытых денежных счетов: заведите кассу или банковский счёт.', error: true);
      return;
    }
    String? accountId = order != null ? str(order['account'], '') : str(accounts.first['id'], '');
    String? bankMode; // null — по умолчанию для выбранного счёта
    String method = 'cash';
    final today = DateTime.now();
    DateTime day = DateTime(today.year, today.month, today.day);
    final firstDay = _lockDate == null ? DateTime(today.year - 3) : _lockDate!.add(const Duration(days: 1));
    final comment = TextEditingController();

    Map<String, dynamic>? accountOf(String? id) => accounts.where((a) => str(a['id'], '') == id).firstOrNull;
    String effectiveMode() {
      if (order != null) return 'paid';
      return bankMode ?? (accountOf(accountId)?['exports_payment_orders'] == true ? 'order' : 'paid');
    }

    String actionLabel() {
      final bank = order != null || isBankAccount(accountOf(accountId));
      if (!bank) return 'Одобрить и провести';
      return effectiveMode() == 'order' ? 'Подготовить платёжку' : 'Провести оплату';
    }

    final ok = await decisionSheet(
      context,
      title: order != null ? 'Провести оплату по платёжке' : 'Одобрить оплату',
      action: 'Подтвердить',
      validate: () {
        if (order == null && (accountId == null || accountId!.isEmpty)) return 'Выберите денежный счёт для расхода';
        if (_lockDate != null && !day.isAfter(_lockDate!)) {
          return 'Период закрыт по ${date(_lockDate)}: выберите дату позже';
        }
        return null;
      },
      fields: (setState) {
        final account = accountOf(accountId);
        final bank = order == null && isBankAccount(account);
        return [
          Text('К оплате ${money(toPayOf(p))}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 10),
          if (order != null)
            Text(
              'Платёжка № ${str(order['number'])} со счёта «${str(order['account_name'])}» ждёт выписки. Если банк уже '
              'списал деньги, проведите расход сейчас: платёжка закроется этим расходом, а выписка потом к нему привяжется.',
              style: const TextStyle(fontSize: 13.5, color: Brand.muted),
            )
          else
            DropdownButtonFormField<String>(
              initialValue: accountId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Денежный счёт', helperText: 'Расход ляжет туда, откуда деньги выдают'),
              items: [
                for (final a in accounts)
                  DropdownMenuItem(
                    value: str(a['id'], ''),
                    child: Text(
                      '${str(a['name'])} · ${isBankAccount(a) ? 'банк' : 'касса'} · ${money(a['balance'])}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) => setState(() {
                accountId = value;
                bankMode = null;
              }),
            ),
          if (bank) ...[
            const SizedBox(height: 14),
            const Text('Как платим с банковского счёта', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            _modeTile(
              selected: effectiveMode() == 'paid',
              title: 'Уже оплачено — провести расход сейчас',
              hint: 'Закупка одобряется сразу, остаток счёта уменьшается. Выписка потом привяжется к этому расходу.',
              onTap: () => setState(() => bankMode = 'paid'),
            ),
            const SizedBox(height: 8),
            _modeTile(
              selected: effectiveMode() == 'order',
              title: 'Подготовить платёжку в банк',
              hint: 'Создаётся платёжное поручение. Расход и одобрение — когда выписка покажет списание.',
              onTap: () => setState(() => bankMode = 'order'),
            ),
          ],
          if (order == null && !bank) ...[
            const SizedBox(height: 14),
            const Text('Форма оплаты', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'cash', label: Text('Наличные')),
                ButtonSegment(value: 'cashless', label: Text('Безналичные')),
              ],
              selected: {method},
              showSelectedIcon: false,
              onSelectionChanged: (value) => setState(() => method = value.first),
            ),
          ],
          const SizedBox(height: 14),
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined, size: 18),
            label: Text('Дата документа: ${date(day)}'),
            onPressed: () async {
              final picked = await showDatePicker(
                context: context,
                initialDate: day.isBefore(firstDay) ? firstDay : day,
                firstDate: firstDay.isAfter(today) ? today : firstDay,
                lastDate: today,
              );
              if (picked != null) setState(() => day = picked);
            },
          ),
          const SizedBox(height: 12),
          sheetField(comment, label: 'Комментарий', hint: 'необязательно', lines: 2),
          Text(actionLabel(), style: const TextStyle(fontSize: 12.5, color: Brand.muted), textAlign: TextAlign.center),
        ];
      },
    );
    if (!ok || !mounted) return;

    final account = accountOf(accountId);
    final bank = order != null || isBankAccount(account);
    final now = DateTime.now();
    final isToday = _iso(day) == _iso(now);
    final body = <String, dynamic>{
      'reason': comment.text.trim(),
      'cashbox': accountId,
      'paid_at': isToday ? now.toUtc().toIso8601String() : '${_iso(day)}T12:00:00',
      'payment_method': bank ? 'cashless' : method,
      if (bank) 'bank_mode': effectiveMode(),
    };
    final api = AppScope.of(context).api;
    Map<String, dynamic> result = const {};
    final done = await runAction(context, () async {
      result = asMap(await api.post('cash/procurements/$_id/approve/', body: body));
    });
    if (!done || !mounted) return;
    await _showOutcome(result);
  }

  Widget _modeTile({required bool selected, required String title, required String hint, required VoidCallback onTap}) {
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: selected ? Brand.greenSoft : Brand.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? Brand.action : Brand.line),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 20, color: selected ? Brand.action : Brand.muted),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14)),
                  const SizedBox(height: 2),
                  Text(hint, style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Итог — со слов сервера (`result`), а не «расход проведён» на всякий случай.
  Future<void> _showOutcome(Map<String, dynamic> data) async {
    final order = data['payment_order'] is Map ? Map<String, dynamic>.from(data['payment_order'] as Map) : null;
    final result = str(data['result'], '');
    if (result == 'order_prepared') {
      final openBank = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Платёжное поручение подготовлено'),
          content: Text(
            '${order?['number'] != null ? 'Платёжка № ${order!['number']}. ' : ''}Выгрузите её в банк на странице «Банк». '
            'Расход и одобрение закупки проведутся, когда банк спишет деньги и вы загрузите выписку. До этого закупка '
            'остаётся в очереди с пометкой «ждёт выписки».',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Открыть «Банк»')),
            FilledButton(onPressed: () => Navigator.pop(context, false), child: const Text('Готово')),
          ],
        ),
      );
      if (!mounted) return;
      if (openBank == true) await WebScreen.open(context, '/building/money/bank?tab=orders', 'Банк');
    } else if (result == 'paid') {
      final amount = str(data['cashflow_amount'], '').isNotEmpty ? money(data['cashflow_amount']) : money(toPayOf(p));
      final where = str(data['account_name'], '').isNotEmpty ? ' со счёта «${data['account_name']}»' : '';
      toast(context,
          'Закупка одобрена: расход $amount проведён$where${order?['number'] != null ? ', платёжка № ${order!['number']} закрыта' : ''}.');
    } else {
      toast(context, 'Закупка одобрена. Денежной части нет — расход в кассе не проводится.');
    }
    if (mounted) Navigator.of(context).pop(true);
  }

  Future<void> _reject() async {
    final order = bankOrderOf(p);
    final text = await askText(
      context,
      title: order != null ? 'Отклонить закупку — платёжка № ${str(order['number'])} будет отменена' : 'Отклонить закупку',
      hint: 'Причина отклонения — не короче $minCashReason символов',
      action: 'Отклонить',
      required: true,
    );
    if (text == null || text.isEmpty || !mounted) return;
    if (text.length < minCashReason) {
      toast(context, 'Причина — не короче $minCashReason символов', error: true);
      return;
    }
    final api = AppScope.of(context).api;
    final ok = await runAction(context, () => api.post('cash/procurements/$_id/reject/', body: {'reason': text}),
        success: 'Закупка отклонена');
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final order = bankOrderOf(p);
    final advance = advanceOf(p);
    final itemsAmount = toNum(p['total_amount']) ?? 0;
    final toPay = toPayOf(p);
    final items = asList(p['items']);
    return Scaffold(
      appBar: AppBar(
        title: Text(str(p['number'], 'Закупка')),
        actions: [
          IconButton(
            tooltip: 'Открыть в полной версии',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => WebScreen.open(context, '/building/procurement/$_id', 'Закупка'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(str(p['title'], 'Без названия'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          Text(
            [
              str(p['residential_complex_name'], ''),
              if (str(p['stage_name'], '').isNotEmpty)
                '${p['stage_name']}${str(p['stage_block_name'], '').isEmpty ? '' : ' · ${p['stage_block_name']}'}',
              if (p['submitted_to_cash_at'] != null || p['created_at'] != null)
                'в кассе с ${dateTime(p['submitted_to_cash_at'] ?? p['created_at'])}',
            ].where((s) => s.isNotEmpty).join(' · '),
            style: const TextStyle(color: Brand.muted, fontSize: 13.5),
          ),
          const SizedBox(height: 12),
          TileGrid(children: [
            StatTile(
              label: 'К оплате',
              value: money(toPay),
              tone: Tone.gold,
              hint: advance > 0 ? '${money(advance)} закроет аванс по договору' : 'по выбранному предложению',
            ),
            StatTile(
              label: 'По позициям',
              value: money(itemsAmount),
              hint: (itemsAmount - toPay).abs() > 0.005 ? 'план до торга' : 'совпадает с оплатой',
            ),
          ]),
          if (order != null)
            NoteBox(
              'Ждёт выписки: платёжка № ${str(order['number'])} со счёта «${str(order['account_name'])}» на '
              '${money(order['amount'])}. Если банк уже списал деньги — «Уже оплачено».',
              color: Brand.infoSoft,
              icon: Icons.account_balance_outlined,
            ),
          if (str(p['amount_hint'], '').isNotEmpty) NoteBox(str(p['amount_hint'])),
          const SizedBox(height: 6),
          DetailCard(children: [
            InfoRow('Поставщик', str(p['supplier_name'])),
            InfoRow('Оплата', paymentModeLabel(p['payment_mode'])),
            if (str(p['cost_bearer_summary'], 'company') != 'company')
              InfoRow('За чей счёт', str(p['cost_bearer_summary_display'])),
            InfoRow('Автор', str(p['initiator_display'])),
            if (str(p['comment'], '').isNotEmpty) InfoRow('Комментарий', str(p['comment'])),
          ]),
          if (items.isNotEmpty) ...[
            SectionTitle('Позиции', trailing: Text('${items.length}', style: const TextStyle(color: Brand.muted))),
            DetailCard(children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: Brand.line),
                LineRow(
                  name: str(items[i]['name']),
                  detail: '${number(items[i]['quantity'], digits: 3)} ${str(items[i]['unit'], '')}'.trim(),
                  amount: money(items[i]['line_total']),
                ),
              ],
            ]),
          ],
          if (_accountsError != null) NoteBox('Счета не загрузились: $_accountsError', color: Brand.dangerSoft),
        ],
      ),
      bottomNavigationBar: DecisionBar(
        primary: order != null ? 'Уже оплачено' : 'Одобрить оплату',
        onPrimary: _accounts == null && order == null && _accountsError == null ? null : _approve,
        side: [SideAction('Отклонить', _reject, danger: true)],
      ),
    );
  }
}
