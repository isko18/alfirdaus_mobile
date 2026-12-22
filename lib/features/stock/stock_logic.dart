/// Правила раздела «Склад» без Flutter — те же, что в веб-версии
/// (pages/building/Stock/lib/stockLogic.ts и operations.ts). Их проверяют тесты.
library;

import 'dart:math';

/// Права склада из `GET /api/building/warehouse/rights/`.
class StockRights {
  StockRights(this.raw);
  final Map<String, dynamic> raw;

  bool _flag(String key) => raw[key] == true;

  bool get isOwner => _flag('is_owner');
  bool get canViewStock => _flag('can_view_stock');

  /// Раздел вообще открыт (право «Склад», «Процесс работ» или должность мастера/прораба).
  bool get canView => raw['can_view'] != false;

  /// Мастер / прораб без права «Склад»: видит «у меня», остатки и свои заявки.
  bool get isMaster => !canViewStock;

  /// null — все склады компании (владелец).
  List<String>? get operable {
    final v = raw['operable_warehouses'];
    if (v == null) return null;
    if (v is List) return v.map((e) => '$e').toList();
    return const [];
  }

  List<String> get own {
    final v = raw['own_warehouses'];
    return v is List ? v.map((e) => '$e').toList() : const [];
  }

  bool canOperate(String? warehouseId) {
    if (!canViewStock || warehouseId == null || warehouseId.isEmpty) return false;
    final list = operable;
    return list == null || list.contains(warehouseId);
  }

  bool _right(String flag) => isOwner || _flag(flag);

  /// «Принять» и «Выдать» — с доступом к складу; остальное — по галочкам (владелец — всё).
  bool get canTransfer => _right('can_warehouse_transfer');
  bool get canWriteOff => _right('can_warehouse_write_off');
  bool get canOverReceipt => _flag('can_warehouse_over_receipt');
}

/// Причины списания, которые выбирают вручную. «На работу» и «Отход» создаёт только отчёт мастера.
const writeOffReasons = <String, String>{
  'spoilage': 'Порча',
  'shortage': 'Недостача',
  'other': 'Иная',
};

/// Подписи статусов документа.
const docStatusLabels = <String, String>{
  'draft': 'Черновик',
  'in_transit': 'В пути',
  'posted': 'Проведён',
  'cancelled': 'Отменён',
};

/// Число из строки сервера («100.000») или поля («12,5»).
double qtyNum(dynamic value) {
  if (value == null) return 0;
  if (value is num) return value.toDouble();
  return double.tryParse('$value'.replaceAll(' ', '').replaceAll(',', '.')) ?? 0;
}

/// Количество для API: без хвостовых нулей, до трёх знаков.
String qtyText(double n) {
  final r = (n * 1000).round() / 1000;
  if (r == r.roundToDouble()) return r.round().toString();
  return r.toString();
}

/// Ошибка формы операции (выдача, перемещение, списание) — как validateForPost веба. Пусто — можно проводить.
String? validateOperation({
  required String docType,
  required String? warehouse,
  required String? stockItem,
  required String? quantity,
  required double available,
  String? targetWarehouse,
  String? recipient,
  String? reason,
  String comment = '',
  String? responsible,
}) {
  if (warehouse == null || warehouse.isEmpty) return 'Выберите склад.';
  if (stockItem == null || stockItem.isEmpty) return 'Выберите материал.';
  final q = qtyNum(quantity);
  if (quantity == null || q <= 0) return 'Количество должно быть больше нуля.';
  if (q > available + 1e-9) return 'Доступно ${qtyText(available)} — больше нельзя.';
  switch (docType) {
    case 'transfer':
      if (targetWarehouse == null || targetWarehouse.isEmpty) return 'Выберите склад-получатель.';
      if (targetWarehouse == warehouse) return 'Склад-получатель совпадает с отправителем.';
    case 'issue':
      if (recipient == null || recipient.isEmpty) return 'Выберите, кому выдаёте.';
    case 'write_off':
      if (reason == null || reason.isEmpty) return 'Выберите причину списания.';
      if (reason == 'spoilage' && comment.trim().isEmpty) return 'Порча: напишите комментарий.';
      if (reason == 'shortage' && (responsible == null || responsible.isEmpty)) {
        return 'Недостача: укажите ответственного.';
      }
      if (reason == 'other' && comment.trim().isEmpty) return 'Иная причина: напишите пояснение.';
  }
  return null;
}

/// Тело `POST /warehouse/documents/` для операции из телефона: создать и провести одним запросом
/// (client_key — повтор после обрыва сети не создаст второй документ).
Map<String, dynamic> operationBody({
  required String docType,
  required String warehouse,
  required String stockItem,
  required String quantity,
  required String clientKey,
  String? targetWarehouse,
  String recipientKind = 'user',
  String? recipient,
  String? reason,
  String? responsible,
  String comment = '',
}) {
  final body = <String, dynamic>{
    'doc_type': docType,
    'warehouse': warehouse,
    'comment': comment.trim(),
    'lines': [
      {'stock_item': stockItem, 'quantity': qtyText(qtyNum(quantity))},
    ],
    'client_key': clientKey,
    'post': true,
  };
  switch (docType) {
    case 'transfer':
      body['target_warehouse'] = targetWarehouse;
    case 'issue':
      body['issue_mode'] = 'hold';
      body['recipient_kind'] = recipientKind;
      body['recipient_user'] = recipientKind == 'user' ? recipient : null;
      body['recipient_contractor'] = recipientKind == 'contractor' ? recipient : null;
    case 'write_off':
      body['write_off_reason'] = reason;
      body['source_location'] = 'stock';
      body['responsible'] = responsible;
  }
  return body;
}

/// Строки черновика приёмки поставки → тело PATCH (как formToInput веба для receipt).
/// Строка с нулём — «не привезли»: при проведении её не отправляем.
Map<String, dynamic> receiptBody(Map<String, dynamic> doc, Map<String, String> quantities) {
  final lines = <Map<String, dynamic>>[];
  final raw = doc['lines'];
  if (raw is List) {
    for (final l in raw.whereType<Map>()) {
      final id = '${l['id']}';
      final q = quantities[id] ?? '${l['quantity'] ?? '0'}';
      final skipped = l['transfer_item'] != null && qtyNum(q) <= 0 && qtyNum(l['quarantine_quantity']) <= 0;
      if (skipped) continue;
      lines.add({
        'stock_item': l['stock_item'],
        'holding': null,
        'source_line': null,
        'transfer_item': l['transfer_item'],
        'request_item': l['request_item'],
        if (l['stock_item'] == null && l['transfer_item'] == null) ...{'name': l['name'], 'unit': l['unit']},
        'quantity': qtyText(qtyNum(q)),
        'quarantine_quantity': qtyText(qtyNum(l['quarantine_quantity'])),
        'price': null,
        'comment': '${l['comment'] ?? ''}',
      });
    }
  }
  return {
    'doc_type': 'receipt',
    'warehouse': doc['warehouse'],
    'comment': '${doc['comment'] ?? ''}',
    'receipt_source': doc['receipt_source'] ?? 'procurement',
    'transfer_request': doc['transfer_request'],
    'invoice_number': '${doc['invoice_number'] ?? ''}',
    'invoice_date': doc['invoice_date'],
    'lines': lines,
  };
}

/// Сколько ожидается по строке приёмки (из transfer_lines документа).
Map<String, double> expectedByTransferItem(Map<String, dynamic> doc) {
  final out = <String, double>{};
  final raw = doc['transfer_lines'];
  if (raw is List) {
    for (final t in raw.whereType<Map>()) {
      out['${t['id']}'] = qtyNum(t['expected']);
    }
  }
  return out;
}

final _rand = Random.secure();

/// uuid v4 — ключ документа для повтора без дубля.
String newClientKey() {
  final b = List<int>.generate(16, (_) => _rand.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  String hex(int from, int to) => b.sublist(from, to).map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${hex(0, 4)}-${hex(4, 6)}-${hex(6, 8)}-${hex(8, 10)}-${hex(10, 16)}';
}

/// Подпись вида движения в ленте (move_type_display с сервера; на случай пустой — своя).
const moveTypeLabels = <String, String>{
  'incoming': 'Приход',
  'opening': 'Начальный остаток',
  'inventory_surplus': 'Излишек',
  'transfer_out': 'Перемещение: отправлено',
  'transfer_in': 'Перемещение: получено',
  'issue': 'Выдача',
  'holder_transfer': 'Передача',
  'consume': 'Списание на работу',
  'write_off': 'Списание',
  'holder_return': 'Возврат',
  'return_to_supplier': 'Возврат поставщику',
  'return_to_warehouse': 'Возврат на склад',
};

/// Фильтр ленты движения → `move_type` (как MOVE_FILTERS веба).
const moveFilters = <String, String>{
  '': 'Все',
  'incoming,opening,inventory_surplus': 'Приход',
  'issue,holder_transfer,consume,write_off': 'Расход',
  'transfer_out,transfer_in,transfer_discrepancy': 'Перемещение',
};
