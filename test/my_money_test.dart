import 'package:alfirdaus/core/api.dart';
import 'package:alfirdaus/core/format.dart';
import 'package:alfirdaus/core/widgets.dart';
import 'package:alfirdaus/features/money/my_money_logic.dart';
import 'package:alfirdaus/features/notifications/notification_link.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// «Мои деньги»: слова про счёт и зарплату, статусы и тела запросов.

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  group('Счёт', () {
    test('плюс — «На счёте», минус — «Компания должна вам»', () {
      final plus = walletFigure({'balance': '4100.00', 'received': '5000.00', 'spent': '900.00', 'returned': '0.00', 'company_owes': '0.00'});
      expect(plus.label, 'На счёте');
      expect(plus.value, money(4100));
      expect(plus.tone, Tone.neutral);

      final minus = walletFigure({'balance': '-900.00', 'received': '0.00', 'spent': '900.00', 'returned': '0.00', 'company_owes': '900.00'});
      expect(minus.label, 'Компания должна вам');
      // Долг — без минуса: кто кому должен, сказано словами.
      expect(minus.value, money(900));
      expect(minus.value, isNot(contains('-')));
      expect(minus.tone, Tone.warning);

      expect(walletFigure({'balance': '0.00'}).label, 'На счёте');
      expect(walletFigure({}).value, money(0));
    });

    test('одной строкой', () {
      expect(walletText({'balance': '4100.00'}), 'На счёте ${money(4100)}');
      expect(walletText({'balance': '-900.00', 'company_owes': '900.00'}), 'Компания должна вам ${money(900)}');
      // Поля `company_owes` нет — долг берём из баланса.
      expect(walletText({'balance': '-250.50'}), 'Компания должна вам ${money(250.5)}');
    });

    test('из чего сложился', () {
      expect(walletBreakdown({'received': '5000', 'spent': '900', 'returned': '0'}),
          'получено ${money(5000)} · потрачено ${money(900)}');
      expect(walletBreakdown({'received': '5000', 'spent': '900', 'returned': '100'}), endsWith('возвращено ${money(100)}'));
    });

    test('строка выписки со знаком', () {
      expect(ledgerAmount({'amount_in': '5000.00', 'amount_out': null}), '+${money(5000)}');
      expect(ledgerAmount({'amount_in': null, 'amount_out': '1200.00'}), '−${money(1200)}');
      expect(ledgerIncome({'amount_in': '5000.00'}), isTrue);
      expect(ledgerIncome({'amount_in': null, 'amount_out': '1'}), isFalse);
    });
  });

  group('Зарплата', () {
    test('к выплате, переплата и «только выплаты», когда табеля нет', () {
      final due = salaryFigure({'available': true, 'month': '2026-12', 'earned': '30000.00', 'paid': '10000.00', 'balance': '20000.00'});
      expect(due.label, 'Зарплата к выплате за декабрь 2026');
      expect(due.value, money(20000));

      final over = salaryFigure({'available': true, 'month': '2026-11', 'earned': '10000.00', 'paid': '12000.00', 'balance': '-2000.00'});
      expect(over.label, 'Переплата по зарплате за ноябрь 2026');
      expect(over.value, money(2000));
      expect(over.tone, Tone.warning);

      final unknown = salaryFigure({'available': false, 'month': '2026-12', 'earned': null, 'paid': '5000.00', 'balance': null});
      expect(unknown.label, 'Выплачено зарплаты за декабрь 2026');
      expect(unknown.value, money(5000));
    });

    test('месяцы', () {
      expect(monthLabel('2026-12'), 'Декабрь 2026');
      expect(monthLabel('чепуха'), 'чепуха');
      expect(shiftMonth('2026-12', 1), '2027-01');
      expect(shiftMonth('2026-01', -1), '2025-12');
      expect(monthOf(DateTime(2026, 3, 9)), '2026-03');
    });
  });

  group('Заявки и расходы', () {
    test('статусы', () {
      expect(requestTone('pending'), Tone.warning);
      expect(requestTone('paid'), Tone.good);
      expect(requestTone('rejected'), Tone.danger);
      expect(requestTone('cancelled'), Tone.neutral);
      expect(requestStatusLabel({'status': 'pending', 'status_display': 'Ждёт решения'}), 'Ждёт решения');
      expect(requestStatusLabel({'status': 'paid'}), 'Выдана');
      expect(expenseTone('pending'), Tone.warning);
      expect(expenseTone('approved'), Tone.good);
      expect(expenseTone('rejected'), Tone.danger);
      expect(expenseStatusLabel({'status': 'rejected'}), 'Отклонён');
    });

    test('отменить можно только то, что разрешил сервер', () {
      expect(requestCanCancel({'can': {'cancel': true}}), isTrue);
      expect(requestCanCancel({'can': {'cancel': false}}), isFalse);
      expect(requestCanCancel({}), isFalse);
    });

    test('сумма из поля ввода', () {
      expect(amountText('1 200,5'), '1200.50');
      expect(amountText('300'), '300.00');
      expect(amountText('0'), isNull);
      expect(amountText('-5'), isNull);
      expect(amountText(''), isNull);
      expect(amountText('abc'), isNull);
    });

    test('расход: проверки', () {
      final today = DateTime(2026, 12, 17, 10);
      expect(expenseProblem(title: 'Перчатки', amount: '300', day: today, today: today), isNull);
      expect(expenseProblem(title: ' ', amount: '300', day: today, today: today), 'Напишите, на что потрачено.');
      expect(expenseProblem(title: 'Перчатки', amount: '', day: today, today: today), 'Укажите сумму.');
      expect(expenseProblem(title: 'Перчатки', amount: '0', day: today, today: today), 'Сумма должна быть больше нуля.');
      expect(expenseProblem(title: 'Перчатки', amount: '300', day: DateTime(2026, 12, 18), today: today),
          'Дата не может быть в будущем.');
    });

    test('расход: тело запроса — связи только выбранные', () {
      expect(
        expenseFields(title: ' Перчатки ', amount: '300', day: DateTime(2026, 12, 17)),
        {'title': 'Перчатки', 'amount': '300.00', 'date': '2026-12-17'},
      );
      expect(
        expenseFields(
          title: 'Цемент',
          amount: '12 500,50',
          day: DateTime(2026, 12, 5),
          object: 'o1',
          work: 'w1',
          procurement: 'p1',
          comment: ' чек у прораба ',
        ),
        {
          'title': 'Цемент',
          'amount': '12500.50',
          'date': '2026-12-05',
          'residential_complex': 'o1',
          'work_entry': 'w1',
          'procurement': 'p1',
          'comment': 'чек у прораба',
        },
      );
    });

    test('списки формы — по выбранному объекту', () {
      const works = [
        {'id': 'w1', 'title': 'Кладка', 'residential_complex': 'o1'},
        {'id': 'w2', 'title': 'Стяжка', 'residential_complex': 'o2'},
      ];
      expect(ofObject(works, '').length, 2);
      expect(ofObject(works, 'o2').single['id'], 'w2');
      expect(ofObject(works, 'o9'), isEmpty);
    });

    test('заявка на аванс', () {
      expect(advanceProblem(amount: ''), 'Укажите сумму.');
      expect(advanceProblem(amount: '0'), 'Сумма должна быть больше нуля.');
      expect(advanceProblem(amount: '5000'), isNull);
      expect(
        advanceBody(kind: 'salary_advance', amount: '5 000', reason: ' до зарплаты '),
        {'kind': 'salary_advance', 'amount': '5000.00', 'comment': 'до зарплаты'},
      );
      expect(advanceBody(kind: 'expense_money', amount: '1500,5')['amount'], '1500.50');
      expect(advanceKinds.map((k) => k.$1), ['salary_advance', 'expense_money']);
    });
  });

  group('Зарплата: авансы', () {
    const full = {
      'available': true, 'month': '2026-12', 'earned': '30000.00', 'paid': '10000.00', 'balance': '20000.00',
      'advances': '6000.00', 'self_advances': '1000.00', 'paid_salary': '4000.00', 'to_pay': '20000.00',
    };

    test('новый сервер: начислено, авансы, выплачено, к получению', () {
      final lines = salaryLines(full, current: '2026-12');
      expect(lines.map((l) => l.label), ['Начислено за месяц', 'Авансы', 'Выплачено', 'К получению в этом месяце']);
      expect(lines.map((l) => l.value), [money(30000), money(6000), money(4000), money(20000)]);
      expect(lines[1].hint, 'в т.ч. взято самостоятельно: ${money(1000)}');
      expect(lines[0].hint, isEmpty);
      // Сам аванс не брал — пояснения нет; прошлый месяц — без «в этом месяце».
      final past = salaryLines({...full, 'self_advances': '0.00', 'month': '2026-11'}, current: '2026-12');
      expect(past[1].hint, isEmpty);
      expect(past.last.label, 'К получению за месяц');
    });

    test('переплата и месяц без табеля', () {
      final over = salaryLines({...full, 'to_pay': '-2000.00'}, current: '2026-12').last;
      expect(over.label, 'Переплата');
      expect(over.value, money(2000));
      final unknown = salaryLines(
        {'available': false, 'month': '2026-12', 'earned': null, 'to_pay': null, 'balance': null, 'paid': '5000.00',
          'advances': '5000.00', 'self_advances': '0.00', 'paid_salary': '0.00'},
        current: '2026-12',
      );
      expect(unknown.map((l) => l.label), ['Авансы', 'Выплачено']);
    });

    test('старый сервер: прежние строки', () {
      final old = salaryLines({'available': true, 'month': '2026-12', 'earned': '30000.00', 'paid': '10000.00', 'balance': '20000.00'});
      expect(old.map((l) => l.label), ['Начислено', 'Выплачено', 'К выплате']);
      expect(old.map((l) => l.value), [money(30000), money(10000), money(20000)]);
      expect(salaryLines({'available': false, 'month': '2026-12', 'paid': '5000.00'}).single.label, 'Выплачено');
    });

    test('плитка берёт «к получению» нового сервера', () {
      expect(salaryFigure({...full, 'balance': '1.00', 'to_pay': '20000.00'}).value, money(20000));
      expect(salaryToPay({'balance': '7.00'}), 7);
      expect(salaryToPay({'to_pay': null, 'balance': null}), isNull);
    });
  });

  group('Аванс из своего счёта', () {
    test('когда можно взять', () {
      expect(selfAdvanceAvailable({'self_advance': {'enabled': true, 'available': '4100.50'}}), 4100.5);
      expect(canSelfAdvance({'self_advance': {'enabled': true, 'available': '4100.00'}}), isTrue);
      expect(canSelfAdvance({'self_advance': {'enabled': false, 'available': '4100.00'}}), isFalse);
      expect(canSelfAdvance({'self_advance': {'enabled': true, 'available': '0.00'}}), isFalse);
      expect(canSelfAdvance({'self_advance': {'enabled': true, 'available': '-5.00'}}), isFalse);
      // Старый сервер про аванс из счёта не знает.
      expect(canSelfAdvance({}), isFalse);
    });

    test('сумма: больше нуля и не больше счёта', () {
      expect(selfAdvanceProblem(amount: '', available: 4100), 'Укажите сумму.');
      expect(selfAdvanceProblem(amount: '0', available: 4100), 'Сумма должна быть больше нуля.');
      expect(selfAdvanceProblem(amount: '4100,01', available: 4100), 'На счёте только ${money(4100)} — больше взять нельзя.');
      expect(selfAdvanceProblem(amount: '4 100', available: 4100), isNull);
      expect(selfAdvanceProblem(amount: '4100,50', available: 4100.5), isNull);
    });

    test('«Всё», тело запроса и подписи', () {
      expect(selfAdvanceAll(4100), '4100');
      expect(selfAdvanceAll(4100.5), '4100,50');
      expect(amountText(selfAdvanceAll(4100.5)), '4100.50');
      expect(selfAdvanceBody(amount: '3 000', comment: ' до зарплаты '), {'amount': '3000.00', 'comment': 'до зарплаты'});
      expect(selfAdvanceBody(amount: '3000'), {'amount': '3000.00'});
      expect(selfAdvanceHint(4100), 'На вашем счёте ${money(4100)}. Аванс спишется со счёта и зачтётся в зарплату.');
      expect(payoutTitle({'kind': 'self_advance', 'kind_display': 'Аванс'}), 'Аванс из своего счёта');
      expect(payoutTitle({'kind': 'salary', 'kind_display': 'Зарплата', 'is_self_advance': false}), 'Зарплата');
      expect(payoutTitle({}), 'Выплата');
      expect(ledgerTitle({'type': 'self_advance', 'title': 'Выплата'}), 'Аванс из своего счёта');
      expect(ledgerTitle({'type': 'payout', 'title': 'Получено на расходы'}), 'Получено на расходы');
    });
  });

  group('Статья расхода', () {
    const items = [
      {'id': 'i1', 'name': 'Административные расходы', 'parent': null},
      {'id': 'i2', 'name': 'Административные расходы — ГСМ и транспорт', 'parent': 'i1'},
    ];

    test('список из справочника', () {
      expect(expenseItems({'expense_items': items}).map((i) => i['id']), ['i1', 'i2']);
      expect(expenseItems({}), isEmpty);
    });

    test('когда поле показываем и когда оно обязательно', () {
      expect(expenseItemShown(required: false, items: const []), isFalse);
      expect(expenseItemShown(required: false, items: items), isTrue);
      expect(expenseItemShown(required: true, items: const []), isTrue);
      expect(expenseItemProblem(required: true, item: '', procurement: ''), 'Выберите статью расхода');
      expect(expenseItemProblem(required: true, item: 'i2', procurement: ''), isNull);
      // По закупке сервер сам ставит «Материалы».
      expect(expenseItemProblem(required: true, item: '', procurement: 'p1'), isNull);
      expect(expenseItemProblem(required: false, item: '', procurement: ''), isNull);
    });

    test('в запросе и в строке списка', () {
      expect(expenseFields(title: 'Бензин', amount: '1500', day: DateTime(2026, 12, 17), item: 'i2')['cash_flow_item'], 'i2');
      expect(expenseFields(title: 'Бензин', amount: '1500', day: DateTime(2026, 12, 17)).containsKey('cash_flow_item'), isFalse);
      expect(expenseItemName({'cash_flow_item': {'id': 'i2', 'name': 'ГСМ и транспорт'}}), 'ГСМ и транспорт');
      expect(expenseItemName({'cash_flow_item': null}), isEmpty);
      expect(expenseItemName({}), isEmpty);
    });

    test('ошибка сервера по полю', () {
      final error = ApiException('x', status: 400, data: {'cash_flow_item': ['Укажите статью ДДС — на что ушли деньги.']});
      expect(error.field('cash_flow_item'), 'Укажите статью ДДС — на что ушли деньги.');
      expect(error.field('amount'), isNull);
      expect(ApiException('x').field('amount'), isNull);
    });
  });

  test('уведомления о деньгах: заявка — в карточку сотрудника, решение — в «Мои деньги»', () {
    expect(notificationLink({'target_type': 'employee_money', 'target_id': 'u1'}), '/building/employees/u1?tab=requests');
    expect(opensMyMoney({'target_type': 'my_money', 'target_id': 'u1'}), isTrue);
    expect(opensMyMoney({'target_type': 'work_entry', 'target_id': 'w1'}), isFalse);
  });
}
