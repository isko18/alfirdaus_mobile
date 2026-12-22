import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'decision_parts.dart';

/// Закупка глазами согласующего (веб: `Cabinet/ApprovalModal.tsx`): позиции, предложения
/// поставщиков, история и решение внизу — одобрить, вернуть на исправление или отказать.
/// Ручки: GET `procurements/<id>/approval/`, POST `procurements/<id>/funding-decision/`.
class ProcurementDecisionScreen extends StatefulWidget {
  const ProcurementDecisionScreen({super.key, required this.procurementId});
  final String procurementId;

  @override
  State<ProcurementDecisionScreen> createState() => _ProcurementDecisionScreenState();
}

class _ProcurementDecisionScreenState extends State<ProcurementDecisionScreen> {
  final _loader = GlobalKey<LoaderState<Map<String, dynamic>>>();
  Map<String, dynamic>? _data;

  Future<Map<String, dynamic>> _load() async {
    final data = asMap(await AppScope.of(context).api.get('procurements/${widget.procurementId}/approval/'));
    if (mounted) setState(() => _data = data);
    return data;
  }

  Future<void> _decide(Map<String, dynamic> body, String success) async {
    final api = AppScope.of(context).api;
    final ok = await runAction(context, () => api.post('procurements/${widget.procurementId}/funding-decision/', body: body),
        success: success);
    if (ok && mounted) Navigator.of(context).pop(true);
  }

  Future<void> _approve(Map<String, dynamic> data) async {
    final ownerReview = data['owner_review'] == true;
    final agreed = toNum(data['agreed_amount'] ?? data['total_amount']);
    final amount = TextEditingController(text: agreed == null ? '' : number(agreed).replaceAll(RegExp(r'\s'), ''));
    final comment = TextEditingController();
    final ok = await decisionSheet(
      context,
      title: ownerReview ? 'Одобрить закупку' : 'Одобрить и передать в кассу',
      action: ownerReview ? 'Одобрить — можно в кассу' : 'Одобрить и передать в кассу',
      validate: () {
        if (ownerReview) return null;
        final n = toNum(amount.text);
        if (amount.text.trim().isNotEmpty && (n == null || n < 0)) return 'Сумма — числом, например 125000';
        return null;
      },
      fields: (_) => [
        if (!ownerReview)
          sheetField(amount, label: 'Сколько финансирую, сом', hint: 'по согласованной цене', number: true),
        sheetField(comment, label: 'Комментарий', hint: 'необязательно', lines: 2),
        if (ownerReview)
          const Text('Закупка на вашем рассмотрении: после одобрения снабженец отправит её в кассу.',
              style: TextStyle(fontSize: 13, color: Brand.muted)),
      ],
    );
    if (!ok || !mounted) return;
    final sum = toNum(amount.text);
    await _decide({
      'approved': true,
      if (!ownerReview && sum != null) 'amount': sum == sum.roundToDouble() ? '${sum.round()}' : sum.toStringAsFixed(2),
      'comment': comment.text.trim(),
    }, ownerReview ? 'Одобрено — можно отправлять в кассу' : 'Одобрено, заявка ушла в кассу');
  }

  Future<void> _rework() async {
    final text = await askText(context,
        title: 'Вернуть на исправление',
        hint: 'Что нужно исправить — снабженец увидит',
        action: 'Вернуть снабженцу',
        required: true);
    if (text == null || text.isEmpty || !mounted) return;
    await _decide({'decision': 'rework', 'comment': text}, 'Закупка возвращена на исправление');
  }

  Future<void> _reject() async {
    final text = await askText(context,
        title: 'Отказать в финансировании', hint: 'Почему нет — автор увидит причину', action: 'Отказать', required: true);
    if (text == null || text.isEmpty || !mounted) return;
    await _decide({'approved': false, 'reason': text}, 'Отказано в финансировании');
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    final ownerReview = data?['owner_review'] == true;
    return Scaffold(
      appBar: AppBar(
        title: Text(data == null ? 'Закупка' : str(data['number'], 'Закупка')),
        actions: [
          IconButton(
            tooltip: 'Открыть в полной версии',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => WebScreen.open(context, '/building/procurement/${widget.procurementId}', 'Закупка'),
          ),
        ],
      ),
      body: Loader<Map<String, dynamic>>(
        key: _loader,
        load: _load,
        builder: (context, data, reload) => RefreshList(onRefresh: reload, children: _details(data)),
      ),
      bottomNavigationBar: data == null
          ? null
          : DecisionBar(
              primary: ownerReview ? 'Одобрить — можно в кассу' : 'Одобрить и передать в кассу',
              onPrimary: () => _approve(data),
              side: [
                SideAction('Вернуть', _rework),
                SideAction('Отказать', _reject, danger: true),
              ],
            ),
    );
  }

  List<Widget> _details(Map<String, dynamic> data) {
    final items = asList(data['items']);
    final offers = asList(data['offers']);
    final history = asList(data['history']);
    final accepted = offers.where((o) => o['status'] == 'accepted').firstOrNull;
    final split = data['cost_split'] is Map ? Map<String, dynamic>.from(data['cost_split'] as Map) : null;
    final subtitle = [
      str(data['residential_complex_name'], ''),
      if (str(data['initiator_display'], '').isNotEmpty) 'от ${data['initiator_display']}',
      if (data['approval_requested_at'] != null) dateTime(data['approval_requested_at']),
    ].where((s) => s.isNotEmpty).join(' · ');

    return [
      Text(str(data['title'], 'Заявка на закупку'), style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
      if (subtitle.isNotEmpty) ...[
        const SizedBox(height: 4),
        Text(subtitle, style: const TextStyle(color: Brand.muted, fontSize: 13.5)),
      ],
      const SizedBox(height: 12),
      TileGrid(children: [
        StatTile(label: 'По позициям', value: money(data['total_amount'])),
        StatTile(
          label: 'Согласованная цена',
          value: money(data['agreed_amount'] ?? data['total_amount']),
          tone: Tone.gold,
          hint: str(accepted?['supplier_display'] ?? data['supplier_name'], 'поставщик не выбран'),
        ),
      ]),
      if (str(data['approval_comment'], '').isNotEmpty) NoteBox('Просили одобрить: ${data['approval_comment']}'),
      if (data['can_edit'] == true)
        NoteBox('Позиции можно поправить в полной версии: ↗ вверху справа.', color: Brand.infoSoft, icon: Icons.edit_outlined),
      SectionTitle('Позиции', trailing: Text('${items.length}', style: const TextStyle(color: Brand.muted))),
      if (items.isEmpty)
        const Text('Позиции не заведены', style: TextStyle(color: Brand.muted))
      else
        DetailCard(children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0) const Divider(height: 1, color: Brand.line),
            LineRow(
              name: str(items[i]['name']),
              detail: [
                '${number(items[i]['quantity'], digits: 3)} ${str(items[i]['unit'], '')}'.trim(),
                (toNum(items[i]['price']) ?? 0) > 0 ? 'по ${money(items[i]['price'])}' : 'цена не определена',
                if (str(items[i]['cost_bearer'], '') == 'contractor')
                  'за счёт подрядчика${str(items[i]['bearer_contractor_name'], '').isEmpty ? '' : ' · ${items[i]['bearer_contractor_name']}'}',
              ].join(' · '),
              amount: money(items[i]['line_total']),
            ),
          ],
        ]),
      if (split != null)
        NoteBox(
          'Сторона расходов: ${str(split['summary_display'])} · компания ${money(split['company_plan'])} · '
          'подрядчик ${money(split['contractor_plan'])}'
          '${(toNum(split['contractor_withhold']) ?? 0) > 0 ? ' · к удержанию ${money(split['contractor_withhold'])}' : ''}',
          color: Brand.infoSoft,
        ),
      SectionTitle('Предложения поставщиков', trailing: Text('${offers.length}', style: const TextStyle(color: Brand.muted))),
      if (offers.isEmpty)
        const Text('Торга по заявке не было', style: TextStyle(color: Brand.muted))
      else
        ...offers.map(_offer),
      const SectionTitle('История'),
      if (history.isEmpty)
        const Text('Событий пока нет', style: TextStyle(color: Brand.muted))
      else
        DetailCard(children: [
          for (final row in history.take(12))
            LineRow(
              name: _historyLabel(row),
              detail: [dateTime(row['created_at']), str(row['actor_display'], '')].where((s) => s.isNotEmpty).join(' · '),
            ),
        ]),
    ];
  }

  Widget _offer(Map<String, dynamic> offer) {
    final lines = asList(offer['items']);
    final chosen = offer['status'] == 'accepted';
    return RowCard(
      title: str(offer['supplier_display']),
      subtitle: [
        if ((toNum(offer['delivery_days']) ?? 0) > 0) 'доставка ${number(offer['delivery_days'])} дн.',
        str(offer['comment'], ''),
      ].where((s) => s.isNotEmpty).join(' · '),
      trailing: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(money(offer['amount']), style: const TextStyle(fontWeight: FontWeight.w700)),
          if (chosen) ...[const SizedBox(height: 4), const StatusChip('выбрано', tone: Tone.good)],
        ],
      ),
      bottom: lines.isEmpty
          ? null
          : Column(
              children: [
                for (final line in lines)
                  () {
                    final gap = (toNum(line['item_price']) ?? 0) - (toNum(line['price']) ?? 0);
                    return LineRow(
                      name: str(line['item_name']),
                      detail: '${money(line['price'])} · ${gap.abs() < 0.005 ? 'по заявке' : gap > 0 ? 'дешевле на ${money(gap)}' : 'дороже на ${money(-gap)}'}',
                      amount: money(line['line_total']),
                      amountColor: gap > 0.005 ? Brand.action : (gap < -0.005 ? Brand.danger : null),
                    );
                  }(),
              ],
            ),
    );
  }
}

/// Событие истории закупки по-русски — тот же список, что `historyLabels.ts` веба.
const _historyLabels = {
  'procurement_created': 'Закупка создана',
  'procurement_item_created': 'Позиция добавлена',
  'procurement_item_updated': 'Позиция изменена',
  'procurement_item_deleted': 'Позиция удалена',
  'procurement_offers_opened': 'Открыт сбор предложений',
  'procurement_offer_created': 'Предложена цена',
  'procurement_offer_accepted': 'Предложение выбрано',
  'procurement_offer_rejected': 'Предложение отклонено',
  'procurement_offer_signed': 'Предложение подписано',
  'procurement_decider_assigned': 'Назначен решающий',
  'procurement_assigned': 'Заявка поручена',
  'procurement_assignment_updated': 'Поручение сдвинулось',
  'procurement_funding_requested': 'Отправлено на одобрение',
  'procurement_funding_approved': 'Финансирование одобрено',
  'procurement_funding_rejected': 'В финансировании отказано',
  'procurement_owner_approved': 'Одобрено владельцем',
  'procurement_returned_for_rework': 'Возвращено на исправление',
  'procurement_updated': 'Закупка изменена',
  'procurement_submitted_to_cash': 'Отправлено в кассу',
  'cash_approved': 'Кассой одобрено',
  'cash_rejected': 'Кассой отклонено',
  'procurement_money_received': 'Деньги получены',
  'materials_requested_to_procurement': 'Заявка на материалы',
  'cost_bearer_changed': 'За чей счёт — не как в договоре',
  'contractor_price_overridden': 'Своя цена для подрядчика',
  'transfer_created': 'Создана передача на склад',
  'transfer_accepted': 'Передача принята складом',
  'transfer_rejected': 'Передача отклонена складом',
  'stock_incoming': 'Поступление на склад',
  'procurement_transferred': 'Закупка передана на склад',
  'procurement_partially_transferred': 'Закупка частично передана',
};

String _historyLabel(Map<String, dynamic> row) {
  final action = str(row['action'], '');
  return _historyLabels[action] ?? (action.isEmpty ? 'Событие' : action);
}
