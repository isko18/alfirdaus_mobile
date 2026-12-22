import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/widgets.dart';

/// Очереди «Согласований» — то же, что веб собирает на странице «Мои приёмки»
/// (`pages/building/Approvals`) и во вкладке кассы «Закупки на согласовании».
enum Queue {
  procurement('Закупки', 'Закупки на моём одобрении'),
  cash('Касса', 'Закупки ждут оплаты'),
  requests('Заявки', 'Заявки мастеров на согласовании'),
  documents('Акты и авансы', 'Акты и авансы ждут решения'),
  works('Приёмка работ', 'Работы ждут приёмки'),
  overpay('Переплаты', 'Выплаты подрядчикам сверх выполненного'),
  services('Услуги', 'Входящие заявки на услуги');

  const Queue(this.label, this.title);
  final String label;
  final String title;
}

/// Строка общего списка: что ждёт решения, сколько, откуда.
class ApprovalEntry {
  const ApprovalEntry({
    required this.queue,
    required this.id,
    required this.title,
    this.subtitle = '',
    this.amount,
    this.badge,
    this.badgeTone = Tone.warning,
    this.raw = const {},
  });

  final Queue queue;
  final String id;
  final String title;
  final String subtitle;
  final double? amount;
  final String? badge;
  final Tone badgeTone;
  final Map<String, dynamic> raw;
}

String _join(Iterable<String?> parts) =>
    parts.where((p) => p != null && p.trim().isNotEmpty).map((p) => p!.trim()).join(' · ');

String _s(dynamic value) => value == null ? '' : '$value'.trim();

double? _positive(dynamic value) {
  final n = toNum(value);
  return n == null || n <= 0 ? null : n;
}

/* ---------- Закупки на моём одобрении: procurements/approvals/my/ ---------- */

/// Сумма решения: согласованная цена важнее суммы позиций (как `approvalAmount` веба).
double? procurementAmount(Map<String, dynamic> row) => toNum(row['agreed_amount'] ?? row['total_amount']);

List<ApprovalEntry> parseProcurementApprovals(dynamic data) => [
      for (final row in asList(data))
        ApprovalEntry(
          queue: Queue.procurement,
          id: _s(row['id']),
          title: _join([_s(row['number']), _s(row['title']).isEmpty ? 'Закупка' : _s(row['title'])]),
          subtitle: _join([
            _s(row['residential_complex_name']).isEmpty ? 'Без объекта' : _s(row['residential_complex_name']),
            _s(row['supplier_name']),
            _s(row['initiator_display']),
            row['approval_requested_at'] == null ? null : date(row['approval_requested_at']),
          ]),
          amount: procurementAmount(row),
          badge: row['owner_review'] == true ? 'На рассмотрении' : 'Ждёт одобрения',
          badgeTone: Tone.warning,
          raw: row,
        ),
    ];

/* ---------- Касса: cash/procurements/pending/ ---------- */

/// Платёжка в банк по закупке, ждущая выписки (`bank_payment_order`).
Map<String, dynamic>? bankOrderOf(Map<String, dynamic> row) {
  final order = row['bank_payment_order'];
  return order is Map ? Map<String, dynamic>.from(order) : null;
}

/// Часть закупки, закрытая авансом по договору.
double advanceOf(Map<String, dynamic> row) {
  final breakdown = row['payment_breakdown'];
  if (breakdown is! Map) return 0;
  final n = toNum(breakdown['advance']) ?? 0;
  return n > 0 ? n : 0;
}

/// К оплате кассой: по выбранному предложению минус аванс (как `toPayOf` веба).
double toPayOf(Map<String, dynamic> row) {
  final payable = toNum(row['payable_amount'] ?? row['total_amount']) ?? 0;
  final rest = payable - advanceOf(row);
  return rest > 0 ? rest : 0;
}

const paymentModeLabels = {'cash': 'Наличные', 'debt': 'В долг', 'barter': 'Бартер', 'mixed': 'Смешанная'};

String paymentModeLabel(dynamic mode) {
  final key = _s(mode);
  if (key.isEmpty) return '—';
  return paymentModeLabels[key] ?? key;
}

List<ApprovalEntry> parseCashProcurements(dynamic data) => [
      for (final row in asList(data))
        () {
          final order = bankOrderOf(row);
          return ApprovalEntry(
            queue: Queue.cash,
            id: _s(row['id'] ?? row['uuid']),
            title: _s(row['title']).isEmpty ? 'Без названия' : _s(row['title']),
            subtitle: _join([
              _s(row['number']),
              _s(row['residential_complex_name']),
              _s(row['supplier_name']),
              order != null ? 'платёжка № ${_s(order['number'])}' : null,
            ]),
            amount: toPayOf(row),
            badge: order != null ? 'Ждёт выписки' : 'Ждёт оплаты',
            badgeTone: order != null ? Tone.info : Tone.warning,
            raw: row,
          );
        }(),
    ];

/* ---------- Заявки мастеров: request-approvals/mine/ ---------- */

List<ApprovalEntry> parseRequestApprovals(dynamic data) => [
      for (final row in asList(data))
        if (row['can_decide'] == true)
          ApprovalEntry(
            queue: Queue.requests,
            id: _s(row['id']),
            title: _join([_s(row['kind_display']), _s(row['number']), _s(row['title'])]),
            subtitle: _join([
              _s(row['residential_complex_name']),
              _s(row['work_title']).isEmpty ? null : 'работа: ${_s(row['work_title'])}',
              _s(row['author_display']).isEmpty ? null : 'автор ${_s(row['author_display'])}',
              row['created_at'] == null ? null : date(row['created_at']),
            ]),
            amount: _positive(row['amount']),
            badge: row['is_mine'] == true
                ? (_s(row['step_text']).isEmpty ? 'Ваша очередь' : _s(row['step_text']))
                : (_s(row['waits_for']).isEmpty ? 'У сотрудника' : 'Ждёт: ${_s(row['waits_for'])}'),
            badgeTone: row['is_mine'] == true ? Tone.warning : Tone.info,
            raw: row,
          ),
    ];

/* ---------- Акты и авансы: work-documents/my-approvals/ ---------- */

bool isAct(Map<String, dynamic> row) => _s(row['doc_type']) == 'act';

List<ApprovalEntry> parseWorkDocuments(dynamic data) => [
      for (final row in asList(data))
        ApprovalEntry(
          queue: Queue.documents,
          id: _s(row['id']),
          title: _join([isAct(row) ? 'Акт' : 'Аванс', _s(row['number'])]),
          subtitle: _join([
            _s(row['work_title']),
            _s(row['complex']),
            _s(row['contractor']),
            row['doc_date'] == null ? null : 'от ${date(row['doc_date'])}',
          ]),
          amount: toNum(isAct(row) ? row['works_total'] : row['amount']),
          badge: isAct(row) ? 'Выполненные работы' : 'Заявка на аванс',
          badgeTone: isAct(row) ? Tone.gold : Tone.info,
          raw: row,
        ),
    ];

/* ---------- Приёмка работ: my-approvals/ ---------- */

List<ApprovalEntry> parseWorkApprovals(dynamic data) => [
      for (final row in asList(data))
        ApprovalEntry(
          queue: Queue.works,
          id: _s(row['work_entry']),
          title: _s(row['work_entry_title']).isNotEmpty
              ? _s(row['work_entry_title'])
              : (_s(row['contractor_name']).isNotEmpty ? _s(row['contractor_name']) : 'Работа'),
          subtitle: _join([
            _s(row['residential_complex_name']),
            _s(row['stage_name']),
            _s(row['work_entry_title']).isNotEmpty ? _s(row['contractor_name']) : null,
            _s(row['requested_by_name']).isEmpty ? null : 'просит ${_s(row['requested_by_name'])}',
          ]),
          amount: _positive(row['contract_amount']),
          badge: 'Приёмка',
          badgeTone: Tone.warning,
          raw: row,
        ),
    ];

/* ---------- Переплаты подрядчикам: overpay-confirmations/ ---------- */

List<ApprovalEntry> parseOverpay(dynamic data) {
  final map = asMap(data);
  if (map['can_decide'] != true) return const [];
  return [
    for (final row in asList(data))
      if (_s(row['status']) == 'pending')
        () {
          final contractor = row['contractor'] is Map ? Map<String, dynamic>.from(row['contractor'] as Map) : const {};
          return ApprovalEntry(
            queue: Queue.overpay,
            id: _s(row['id']),
            title: _s(row['target_label']).isNotEmpty ? _s(row['target_label']) : str(contractor['name']),
            subtitle: _join([str(contractor['name'], ''), _s(row['requested_by']).isEmpty ? null : 'просит ${_s(row['requested_by'])}']),
            badge: _s(row['status_display']).isEmpty ? 'Ждёт решения' : _s(row['status_display']),
            badgeTone: Tone.danger,
            raw: row,
          );
        }(),
  ];
}

/* ---------- Заявки на услуги: service-requests/?box=inbox ---------- */

/// Быстрые действия входящей заявки — те же, что в панели веба.
const serviceQuickActions = ['accept', 'start_selection', 'clarify', 'reject'];

List<String> serviceActions(Map<String, dynamic> row) {
  final allowed = row['allowed_actions'];
  if (allowed is! List) return const [];
  return [for (final key in serviceQuickActions) if (allowed.contains(key)) key];
}

List<ApprovalEntry> parseServiceRequests(dynamic data) => [
      for (final row in asList(data))
        if (serviceActions(row).isNotEmpty)
          ApprovalEntry(
            queue: Queue.services,
            id: _s(row['id']),
            title: _join([_s(row['number']), _s(row['title'])]),
            subtitle: _join([
              _s(row['residential_complex_name']),
              _s(row['block_name']),
              toNum(row['quantity']) != null && toNum(row['quantity'])! > 0
                  ? '${number(row['quantity'])} ${_s(row['unit'])}'.trim()
                  : null,
              _s(row['created_by_display']).isEmpty ? null : 'автор ${_s(row['created_by_display'])}',
            ]),
            badge: _s(row['status_display']).isNotEmpty ? _s(row['status_display']) : 'Новая',
            badgeTone: Tone.info,
            raw: row,
          ),
    ];

/* ---------- Деньги ---------- */

/// Денежные счета для решения кассы: касса или банк, без бартера и закрытых;
/// счета объекта закупки — первыми (как `useMoneyAccounts` веба).
List<Map<String, dynamic>> moneyAccounts(dynamic data, {String? complexId}) {
  final raw = data is Map ? data['accounts'] : data;
  final list = asList(raw is List ? raw : const [])
      .where((a) => a['is_barter'] != true && a['is_active'] != false)
      .toList();
  int own(Map<String, dynamic> a) =>
      complexId != null && complexId.isNotEmpty && _s(a['residential_complex']) == complexId ? 0 : 1;
  list.sort((a, b) => own(a) - own(b));
  return list;
}

bool isBankAccount(Map<String, dynamic>? account) => account != null && _s(account['kind']) == 'bank';

/// Минимальная причина отказа кассы — как на сервере (money_decide.MIN_REASON).
const minCashReason = 5;
