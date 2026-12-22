import 'package:alfirdaus/features/notifications/notification_link.dart';
import 'package:alfirdaus/features/stock/purchase_logic.dart';
import 'package:alfirdaus/features/stock/stock_logic.dart';
import 'package:alfirdaus/features/tasks/task_logic.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Склад: права', () {
    test('владелец проводит по всем складам', () {
      final r = StockRights({'can_view_stock': true, 'is_owner': true, 'operable_warehouses': null});
      expect(r.canOperate('a'), isTrue);
      expect(r.isMaster, isFalse);
      expect(r.canTransfer, isTrue);
    });
    test('прораб без права «Склад» — режим мастера, операций нет', () {
      final r = StockRights({'can_view_stock': false, 'can_view': true, 'operable_warehouses': <String>[]});
      expect(r.isMaster, isTrue);
      expect(r.canView, isTrue);
      expect(r.canOperate('a'), isFalse);
      expect(r.canWriteOff, isFalse);
    });
    test('кладовщик — только свои склады', () {
      final r = StockRights({'can_view_stock': true, 'operable_warehouses': ['a']});
      expect(r.canOperate('a'), isTrue);
      expect(r.canOperate('b'), isFalse);
    });
  });

  group('Склад: проверка операции', () {
    String? check({String type = 'issue', String? qty = '5', double available = 10, String? target, String? recipient = 'u',
            String? reason, String comment = '', String? responsible}) =>
        validateOperation(
          docType: type,
          warehouse: 'w',
          stockItem: 's',
          quantity: qty,
          available: available,
          targetWarehouse: target,
          recipient: recipient,
          reason: reason,
          comment: comment,
          responsible: responsible,
        );

    test('количество и остаток', () {
      expect(check(), isNull);
      expect(check(qty: null), contains('больше нуля'));
      expect(check(qty: '11'), contains('Доступно 10'));
    });
    test('выдача без получателя', () => expect(check(recipient: null), contains('кому')));
    test('перемещение на тот же склад', () {
      expect(check(type: 'transfer', target: 'w'), contains('совпадает'));
      expect(check(type: 'transfer', target: 'x'), isNull);
    });
    test('списание по причинам', () {
      expect(check(type: 'write_off', reason: 'spoilage'), contains('Порча'));
      expect(check(type: 'write_off', reason: 'shortage'), contains('ответственного'));
      expect(check(type: 'write_off', reason: 'shortage', responsible: 'p'), isNull);
      expect(check(type: 'write_off', reason: 'other', comment: 'проба'), isNull);
    });
  });

  test('тело выдачи: создать и провести, количество с запятой', () {
    final body = operationBody(
        docType: 'issue', warehouse: 'w', stockItem: 's', quantity: '0,5', clientKey: 'k', recipient: 'u');
    expect(body['post'], isTrue);
    expect(body['issue_mode'], 'hold');
    expect(body['recipient_user'], 'u');
    expect(body['recipient_contractor'], isNull);
    expect((body['lines'] as List).first, {'stock_item': 's', 'quantity': '0.5'});
  });

  test('приёмка: ноль по строке поставки не отправляем', () {
    final doc = {
      'warehouse': 'w',
      'transfer_request': 't',
      'receipt_source': 'procurement',
      'lines': [
        {'id': '1', 'transfer_item': 'a', 'quantity': '12.000', 'quarantine_quantity': '0.000'},
        {'id': '2', 'transfer_item': 'b', 'quantity': '20.000', 'quarantine_quantity': '0.000'},
      ],
    };
    final body = receiptBody(doc, {'1': '10', '2': '0'});
    final lines = body['lines'] as List;
    expect(lines.length, 1);
    expect(lines.first['quantity'], '10');
    expect(lines.first['transfer_item'], 'a');
  });

  test('client_key — uuid v4', () {
    expect(RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$').hasMatch(newClientKey()), isTrue);
  });

  group('Заявка на закуп', () {
    test('проверка формы', () {
      expect(purchaseProblem(null, const [PurchaseLine('Цемент', 'мешок', '5')]), contains('объект'));
      expect(purchaseProblem('rc', const [PurchaseLine('', '', '')]), contains('хотя бы одну'));
      expect(purchaseProblem('rc', const [PurchaseLine('Цемент', '', '5')]), contains('единица'));
      expect(purchaseProblem('rc', const [PurchaseLine('Цемент', 'мешок', '0')]), contains('больше нуля'));
      expect(purchaseProblem('rc', const [PurchaseLine('Цемент', 'мешок', '5')]), isNull);
    });
    test('срок — в комментарии, название — из позиций', () {
      final body = purchaseBody(
          residentialComplex: 'rc',
          lines: const [PurchaseLine('Песок', 'м³', '6,5'), PurchaseLine('', '', '')],
          comment: 'Под стяжку',
          due: DateTime(2026, 12, 14));
      expect(body['comment'], 'Нужно к 14.12.2026. Под стяжку');
      expect(body['title'], 'Материалы: Песок');
      expect((body['items'] as List).single, {'name': 'Песок', 'unit': 'м³', 'quantity': '6.5'});
    });
  });

  group('Задачи', () {
    test('мои — ответственный, соисполнитель или автор', () {
      expect(isMyTask({'responsible': 'me'}, 'me'), isTrue);
      expect(isMyTask({'created_by': 'me'}, 'me'), isTrue);
      expect(isMyTask({'assignees': [{'id': 'me', 'display': 'Я'}]}, 'me'), isTrue);
      expect(isMyTask({'responsible': 'x', 'created_by': 'y', 'assignees': []}, 'me'), isFalse);
    });
    test('галочка — только открытая, не на проверке, с правом', () {
      expect(canCompleteTask({'status': 'open', 'phase': 'new', 'permissions': {'work': true}}), isTrue);
      expect(canCompleteTask({'status': 'open', 'phase': 'review', 'permissions': {'work': true}}), isFalse);
      expect(canCompleteTask({'status': 'done'}), isFalse);
      expect(canCompleteTask({'status': 'open', 'permissions': {'work': false}}), isFalse);
    });
    test('открытые вперёд, по сроку', () {
      final sorted = sortTasks([
        {'id': 'done', 'status': 'done', 'due_at': '2026-12-01T00:00:00Z'},
        {'id': 'late', 'status': 'open', 'due_at': '2026-12-09T00:00:00Z'},
        {'id': 'none', 'status': 'open'},
        {'id': 'early', 'status': 'open', 'due_at': '2026-12-02T00:00:00Z'},
      ]);
      expect(sorted.map((t) => t['id']), ['early', 'late', 'none', 'done']);
    });
  });

  group('Ссылка уведомления', () {
    test('склад, задача, закупка', () {
      expect(notificationLink({'target_type': 'warehouse_document', 'target_id': 'd'}), '/building/stock?doc=d');
      expect(notificationLink({'target_type': 'task', 'target_id': 't'}), '/building/notification/t');
      expect(notificationLink({'target_type': 'procurement', 'target_id': 'p'}, fullProcurement: false),
          '/building/work/requests/p');
      expect(notificationLink({'target_type': 'procurement', 'target_id': 'p'}), '/building/procurement/p');
    });
    test('без записи или неизвестный вид — некуда', () {
      expect(notificationLink({'target_type': 'task', 'target_id': null}), isNull);
      expect(notificationLink({'target_type': 'tender_monitor', 'target_id': 'x'}), isNull);
    });
  });
}
