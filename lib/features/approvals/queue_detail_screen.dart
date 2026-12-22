import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'approvals_data.dart';
import 'decision_parts.dart';

/// Подробности и решение по «простым» очередям: заявки мастеров, акты и авансы,
/// приёмка работ, переплаты подрядчикам, входящие заявки на услуги.
/// Ручки и тексты — как в панелях веб-страницы «Мои приёмки».
class QueueDetailScreen extends StatelessWidget {
  const QueueDetailScreen({super.key, required this.entry});
  final ApprovalEntry entry;

  Map<String, dynamic> get r => entry.raw;

  /// Куда ведёт «Открыть в полной версии».
  (String, String) get _web => switch (entry.queue) {
        Queue.requests => (
            str(r['source'], '') == 'service_request'
                ? '/building/work/services/${str(r['target_id'], '')}'
                : '/building/work/requests/${str(r['target_id'], '')}',
            'Заявка'
          ),
        Queue.documents => ('/building/work-documents/${entry.id}', isAct(r) ? 'Акт' : 'Заявка на аванс'),
        Queue.works => ('/building/my-approvals', 'Мои приёмки'),
        Queue.overpay => ('/building/my-approvals', 'Мои приёмки'),
        Queue.services => ('/building/work/services/${entry.id}', 'Заявка на услугу'),
        _ => ('/building/my-approvals', 'Мои приёмки'),
      };

  Future<void> _post(BuildContext context, String path, Map<String, dynamic> body, String success) async {
    final api = AppScope.of(context).api;
    final ok = await runAction(context, () => api.post(path, body: body), success: success);
    if (ok && context.mounted) Navigator.of(context).pop(true);
  }

  Future<String?> _reason(BuildContext context, String title, String hint, String action, {int min = 1}) async {
    final text = await askText(context, title: title, hint: hint, action: action, required: true);
    if (text == null || text.isEmpty) return null;
    if (text.length < min && context.mounted) {
      toast(context, 'Напишите подробнее — не короче $min символов', error: true);
      return null;
    }
    return text;
  }

  @override
  Widget build(BuildContext context) {
    final (webPath, webTitle) = _web;
    return Scaffold(
      appBar: AppBar(
        title: Text(entry.queue.label),
        actions: [
          IconButton(
            tooltip: 'Открыть в полной версии',
            icon: const Icon(Icons.open_in_new),
            onPressed: () => WebScreen.open(context, webPath, webTitle),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(entry.title, style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
          if (entry.subtitle.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(entry.subtitle, style: const TextStyle(color: Brand.muted, fontSize: 13.5)),
          ],
          if (entry.badge != null) ...[
            const SizedBox(height: 8),
            Row(children: [Flexible(child: StatusChip(entry.badge!, tone: entry.badgeTone))]),
          ],
          const SizedBox(height: 6),
          ..._details(context),
        ],
      ),
      bottomNavigationBar: _bar(context),
    );
  }

  List<Widget> _details(BuildContext context) {
    switch (entry.queue) {
      case Queue.requests:
        final items = asList(r['items']);
        final steps = asList(r['steps']);
        return [
          if (entry.amount != null) ...[
            const SizedBox(height: 6),
            TileGrid(children: [
              StatTile(label: 'Сумма заявки', value: money(entry.amount), tone: Tone.gold),
              StatTile(label: 'Позиций', value: '${items.length}', hint: str(r['kind_display'], '')),
            ]),
          ],
          if (str(r['comment'], '').isNotEmpty) NoteBox('«${r['comment']}»'),
          if (items.isNotEmpty) ...[
            const SectionTitle('Позиции'),
            DetailCard(children: [
              for (var i = 0; i < items.length; i++) ...[
                if (i > 0) const Divider(height: 1, color: Brand.line),
                LineRow(
                  name: str(items[i]['name']),
                  detail: [
                    '${number(items[i]['quantity'], digits: 3)} ${str(items[i]['unit'], '')}'.trim(),
                    if ((toNum(items[i]['price']) ?? 0) > 0) 'по ${money(items[i]['price'])}',
                  ].join(' · '),
                  amount: (toNum(items[i]['line_total']) ?? 0) > 0 ? money(items[i]['line_total']) : null,
                ),
              ],
            ]),
          ],
          if (steps.isNotEmpty) ...[
            const SectionTitle('Маршрут согласования'),
            DetailCard(children: [
              for (final s in steps)
                LineRow(
                  name: str(s['title']),
                  detail: [str(s['who'], ''), str(s['note'], '')].where((t) => t.isNotEmpty).join(' · '),
                  amount: _stepState(str(s['state'], '')),
                  amountColor: str(s['state'], '') == 'current' ? Brand.warning : Brand.muted,
                ),
            ]),
          ],
          if (r['is_mine'] != true)
            const NoteBox('Заявка на ступени сотрудника — как владелец вы можете решить за него.', color: Brand.infoSoft),
        ];
      case Queue.documents:
        final act = isAct(r);
        return [
          const SizedBox(height: 6),
          TileGrid(children: [
            StatTile(label: act ? 'Стоимость работ' : 'Сумма аванса', value: money(entry.amount), tone: Tone.gold),
            if (act) StatTile(label: 'К оплате', value: money(r['payable'])),
          ]),
          DetailCard(children: [
            InfoRow('Работа', str(r['work_title'])),
            InfoRow('Объект', [str(r['complex'], ''), if (str(r['block'], '').isNotEmpty) 'блок ${r['block']}'].join(' · ')),
            InfoRow('Подрядчик', str(r['contractor'])),
            InfoRow('Дата', date(r['doc_date'])),
            InfoRow('Версия', str(r['version'])),
            InfoRow('Автор', str(r['author'])),
          ]),
          const NoteBox('Проверьте печатную форму и вложения перед решением: ↗ вверху справа открывает документ целиком.'),
        ];
      case Queue.works:
        return [
          if (entry.amount != null) ...[
            const SizedBox(height: 6),
            TileGrid(children: [
              StatTile(label: 'Сумма договора', value: money(entry.amount), tone: Tone.gold),
              StatTile(label: 'Запрошено', value: dayShort(r['requested_at']), hint: str(r['requested_by_name'], '')),
            ]),
          ],
          DetailCard(children: [
            InfoRow('Объект', str(r['residential_complex_name'])),
            InfoRow('Этап', str(r['stage_name'])),
            if (str(r['contractor_name'], '').isNotEmpty) InfoRow('Подрядчик', str(r['contractor_name'])),
            InfoRow('Запросил', '${str(r['requested_by_name'])}, ${dateTime(r['requested_at'])}'),
          ]),
          const NoteBox('Работа завершится, когда её примут все назначенные. Отказ вернёт её в работу. '
              'Принятые объёмы по позициям — в полной версии.'),
        ];
      case Queue.overpay:
        final pos = r['position'] is Map ? Map<String, dynamic>.from(r['position'] as Map) : const <String, dynamic>{};
        return [
          const SizedBox(height: 6),
          TileGrid(children: [
            StatTile(label: 'Принято', value: money(pos['accepted'])),
            StatTile(label: 'Выплачено', value: money(pos['paid']), tone: Tone.danger),
            StatTile(label: 'Материалы', value: money(pos['materials'])),
            StatTile(label: 'Разница', value: money(pos['rest']), tone: Tone.warning),
          ]),
          if (str(r['comment'], '').isNotEmpty) NoteBox('«${r['comment']}» — ${str(r['requested_by'])}'),
          const NoteBox('Подрядчик уже получил больше, чем выполнил. Без подтверждения владельца аванс или выдачу '
              'материала провести нельзя.', color: Brand.dangerSoft),
        ];
      case Queue.services:
        return [
          DetailCard(children: [
            InfoRow('Объект', [str(r['residential_complex_name'], ''), str(r['block_name'], '')].where((t) => t.isNotEmpty).join(' · ')),
            if (toNum(r['quantity']) != null) InfoRow('Объём', '${number(r['quantity'], digits: 3)} ${str(r['unit'], '')}'.trim()),
            if (r['desired_start'] != null || r['desired_end'] != null)
              InfoRow('Сроки', '${date(r['desired_start'])} → ${date(r['desired_end'])}'),
            InfoRow('Приоритет', str(r['priority_display'])),
            InfoRow('Автор', str(r['created_by_display'])),
          ]),
          if (str(r['description'], '').isNotEmpty) NoteBox(str(r['description'])),
          const NoteBox('Подобрать исполнителя и создать работу — в карточке заявки: ↗ вверху справа.', color: Brand.infoSoft),
        ];
      default:
        return const [];
    }
  }

  static String _stepState(String state) => switch (state) {
        'approved' => 'согласовано',
        'rejected' => 'отклонено',
        'skipped' => 'пропущено',
        'current' => 'ждёт решения',
        _ => 'дальше',
      };

  Widget? _bar(BuildContext context) {
    switch (entry.queue) {
      case Queue.requests:
        if (r['can_decide'] != true) return null;
        return DecisionBar(
          primary: 'Согласовать',
          onPrimary: () async {
            if (!await confirm(context, title: 'Согласовать заявку?', text: entry.title, action: 'Согласовать')) return;
            if (context.mounted) await _post(context, 'request-approvals/${entry.id}/approve/', {}, 'Заявка согласована');
          },
          side: [
            SideAction('Отклонить', () async {
              final reason = await _reason(context, 'Отклонить заявку', 'Почему отклоняете — автор увидит причину', 'Отклонить', min: 3);
              if (reason != null && context.mounted) {
                await _post(context, 'request-approvals/${entry.id}/reject/', {'reason': reason}, 'Заявка отклонена');
              }
            }, danger: true),
          ],
        );
      case Queue.documents:
        final path = 'work-documents/${entry.id}/decisions/';
        return DecisionBar(
          primary: 'Согласовать',
          onPrimary: () async {
            if (!await confirm(context, title: 'Согласовать ${entry.title}?', action: 'Согласовать')) return;
            if (context.mounted) await _post(context, path, {'decision': 'approved', 'comment': ''}, 'Документ согласован');
          },
          side: [
            SideAction('Вернуть', () async {
              final text = await _reason(context, 'Вернуть на доработку', 'Что исправить — автор увидит', 'Вернуть автору');
              if (text != null && context.mounted) {
                await _post(context, path, {'decision': 'returned', 'comment': text}, 'Документ возвращён на доработку');
              }
            }),
            SideAction('Отклонить', () async {
              final text = await _reason(context, 'Отклонить ${entry.title}',
                  'Причина. Документ получит статус «Отклонён»: автору останется составить новый', 'Отклонить');
              if (text != null && context.mounted) {
                await _post(context, path, {'decision': 'rejected', 'comment': text}, 'Документ отклонён');
              }
            }, danger: true),
          ],
        );
      case Queue.works:
        final path = 'work-entries/${entry.id}/approve/';
        return DecisionBar(
          primary: 'Принять работу',
          onPrimary: () async {
            if (!await confirm(context, title: 'Принять работу?', text: entry.title, action: 'Принять')) return;
            if (context.mounted) await _post(context, path, {'approved': true, 'comment': ''}, 'Работа принята');
          },
          side: [
            SideAction('Вернуть в работу', () async {
              final text = await _reason(context, 'Вернуть в работу', 'Что нужно переделать — увидит тот, кто запросил приёмку', 'Вернуть');
              if (text != null && context.mounted) {
                await _post(context, path, {'approved': false, 'comment': text}, 'Работа возвращена');
              }
            }, danger: true),
          ],
        );
      case Queue.overpay:
        Future<void> decide(bool approve) async {
          final controller = TextEditingController();
          final ok = await decisionSheet(
            context,
            title: approve ? 'Подтвердить выплату сверх выполненного' : 'Отказать в выплате',
            action: approve ? 'Подтвердить' : 'Отказать',
            danger: !approve,
            fields: (_) => [sheetField(controller, label: 'Комментарий к решению', hint: 'необязательно', lines: 2)],
          );
          if (ok && context.mounted) {
            await _post(context, 'overpay-confirmations/${entry.id}/${approve ? 'confirm' : 'reject'}/',
                {'comment': controller.text.trim()}, approve ? 'Выплата подтверждена' : 'Отказано');
          }
        }
        return DecisionBar(
          primary: 'Подтвердить',
          onPrimary: () => decide(true),
          side: [SideAction('Отказать', () => decide(false), danger: true)],
        );
      case Queue.services:
        final actions = serviceActions(r);
        Future<void> act(String key, String success, {String? ask, String? hint}) async {
          String reason = '';
          if (ask != null) {
            final text = await _reason(context, ask, hint ?? '', ask);
            if (text == null) return;
            reason = text;
          }
          if (context.mounted) {
            await _post(context, 'service-requests/${entry.id}/${key.replaceAll('_', '-')}/', {'reason': reason}, success);
          }
        }
        final primaryKey = actions.contains('accept') ? 'accept' : (actions.contains('start_selection') ? 'start_selection' : null);
        return DecisionBar(
          primary: primaryKey == 'start_selection' ? 'Начать подбор' : 'Принять заявку',
          onPrimary: primaryKey == null
              ? null
              : () => act(primaryKey, primaryKey == 'accept' ? 'Заявка принята' : 'Подбор начат'),
          side: [
            if (actions.contains('clarify'))
              SideAction('Уточнить', () => act('clarify', 'Заявка возвращена на уточнение',
                  ask: 'Вернуть на уточнение', hint: 'Каких данных не хватает')),
            if (actions.contains('reject'))
              SideAction('Отклонить', () => act('reject', 'Заявка отклонена',
                  ask: 'Отклонить', hint: 'Причина отклонения — автор её увидит'), danger: true),
          ],
        );
      default:
        return null;
    }
  }
}
