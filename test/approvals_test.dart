import 'package:alfirdaus/core/widgets.dart';
import 'package:alfirdaus/features/approvals/approvals_data.dart';
import 'package:flutter_test/flutter_test.dart';

/// Разборщики очередей «Согласований» — на ответах стенда (формы полей как у сервера).
void main() {
  test('закупки на одобрении: согласованная цена важнее суммы позиций', () {
    final rows = parseProcurementApprovals({
      'count': 1,
      'results': [
        {
          'id': 'p1',
          'number': 'НК-000003',
          'title': 'Бетон М300',
          'residential_complex_name': 'Школа №5',
          'supplier_name': 'ОсОО «Бетон-Сервис»',
          'initiator_display': 'Сыймык Рыскулов',
          'agreed_amount': '135000.00',
          'total_amount': '138800.00',
          'approval_requested_at': '2026-12-08T21:09:57+06:00',
          'owner_review': false,
        }
      ],
    });
    expect(rows, hasLength(1));
    expect(rows.first.title, 'НК-000003 · Бетон М300');
    expect(rows.first.amount, 135000);
    expect(rows.first.subtitle, startsWith('Школа №5 · ОсОО «Бетон-Сервис»'));
    expect(procurementAmount({'agreed_amount': null, 'total_amount': '700'}), 700);
  });

  test('касса: к оплате — по предложению минус аванс; платёжка — «ждёт выписки»', () {
    final rows = parseCashProcurements([
      {
        'id': 'c1',
        'title': 'Пиломатериал',
        'total_amount': '84000.00',
        'payable_amount': '82000.00',
        'payment_breakdown': {'cash': '82000.00', 'advance': '2000.00'},
        'bank_payment_order': null,
      },
      {
        'id': 'c2',
        'title': 'Опалубка',
        'total_amount': '54000.00',
        'payable_amount': '52000.00',
        'bank_payment_order': {'number': 'ПП-0001/2026', 'account': 'acc', 'account_name': 'Расчётный счёт'},
      },
    ]);
    expect(rows[0].amount, 80000);
    expect(rows[0].badge, 'Ждёт оплаты');
    expect(rows[1].amount, 52000);
    expect(rows[1].badge, 'Ждёт выписки');
    expect(rows[1].badgeTone, Tone.info);
    expect(rows[1].subtitle, contains('платёжка № ПП-0001/2026'));
  });

  test('заявки мастеров: в очередь — только те, что можно решить', () {
    final rows = parseRequestApprovals({
      'count': 1,
      'results': [
        {'id': 'r1', 'kind_display': 'Материалы', 'number': 'НК-000010', 'title': 'Песок', 'amount': '7200.00', 'is_mine': true, 'can_decide': true},
        {'id': 'r2', 'kind_display': 'Услуги', 'number': 'ЗУ-1', 'title': 'Кран', 'is_mine': false, 'can_decide': false},
      ],
    });
    expect(rows.map((r) => r.id), ['r1']);
    expect(rows.first.title, 'Материалы · НК-000010 · Песок');
    expect(rows.first.amount, 7200);
  });

  test('приёмка работ: id — работа, а не голос', () {
    final rows = parseWorkApprovals({
      'results': [
        {'id': 'vote', 'work_entry': 'we1', 'work_entry_title': 'Перекрытие 1 этажа', 'stage_name': 'Каркас', 'contract_amount': '5200000.00'}
      ],
    });
    expect(rows.first.id, 'we1');
    expect(rows.first.amount, 5200000);
  });

  test('переплаты: без права решать очередь пуста', () {
    final data = {
      'results': [
        {'id': 'o1', 'status': 'pending', 'target_label': 'Аванс', 'contractor': {'name': 'ИП Асанов'}},
        {'id': 'o2', 'status': 'confirmed', 'contractor': {'name': 'ИП Асанов'}},
      ],
    };
    expect(parseOverpay({...data, 'can_decide': false}), isEmpty);
    expect(parseOverpay({...data, 'can_decide': true}).map((e) => e.id), ['o1']);
  });

  test('услуги: только заявки с быстрыми действиями', () {
    final rows = parseServiceRequests({
      'results': [
        {'id': 's1', 'number': 'ЗУ-000002', 'title': 'Вывоз мусора', 'allowed_actions': ['accept', 'reject', 'clarify', 'cancel', 'edit']},
        {'id': 's2', 'number': 'ЗУ-000003', 'title': 'Кран', 'allowed_actions': ['edit']},
      ],
    });
    expect(rows.map((r) => r.id), ['s1']);
    expect(serviceActions(rows.first.raw), ['accept', 'clarify', 'reject']);
  });

  test('денежные счета: без бартера и закрытых, счёт объекта — первым', () {
    final list = moneyAccounts({
      'accounts': [
        {'id': 'a', 'kind': 'bank', 'is_active': true, 'is_barter': false, 'residential_complex': null},
        {'id': 'b', 'kind': 'cash', 'is_active': true, 'is_barter': true},
        {'id': 'c', 'kind': 'cash', 'is_active': false, 'is_barter': false},
        {'id': 'd', 'kind': 'cash', 'is_active': true, 'is_barter': false, 'residential_complex': 'rc'},
      ],
    }, complexId: 'rc');
    expect(list.map((a) => a['id']), ['d', 'a']);
    expect(isBankAccount(list.last), isTrue);
  });
}
