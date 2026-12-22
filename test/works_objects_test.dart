import 'package:alfirdaus/features/objects/objects_data.dart';
import 'package:alfirdaus/features/works/work_data.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  test('готовность объекта — как в вебе: progress, 0..100, округление', () {
    expect(objectProgress({'progress': 50.0}), 50);
    expect(objectProgress({'progress': 57.6}), 58);
    expect(objectProgress({'progress': 140}), 100);
    expect(objectProgress({'progress': null}), 0);
    expect(objectProgress({}), 0);
  });

  test('состояние этапа — как rowState графика', () {
    expect(stageState({'status': 'completed', 'progress_percent': '10'}), StageState.done);
    expect(stageState({'status': 'in_progress', 'progress_percent': 100}), StageState.done);
    expect(stageState({'status': 'in_progress', 'progress_percent': 20, 'overdue_days': 3}), StageState.overdue);
    expect(stageState({'status': 'not_started', 'progress_percent': 5}), StageState.active);
    expect(stageState({'status': 'not_started', 'progress_percent': 0}), StageState.planned);
  });

  test('сумма работы: по АВР, без цены, с ценой', () {
    expect(workAmount({'contract_amount': null}), 'цена не указана');
    expect(workAmount({'contract_amount': '0.00'}), 'цена не указана');
    expect(workAmount({'contract_amount': '54000.00'}), contains('54'));
    expect(workAmount({'avr': {'estimate': '54000.00'}}), startsWith('по АВР'));
  });

  test('кто делает и статусы', () {
    // Подпись сервера — главная; имя субподрядчика и бригада — рядом с ней.
    expect(workDoer({'executor_kind': 'company', 'executor_kind_display': 'Своими силами'}), 'Своими силами');
    expect(
      workDoer({'executor_kind': 'subcontractor', 'executor_kind_display': 'Субподрядчик', 'contractor_name': 'ОсОО Курулуш'}),
      'Субподрядчик: ОсОО Курулуш',
    );
    expect(workDoer({'executor_kind': 'subcontractor', 'executor_kind_display': 'Субподрядчик'}), 'Субподрядчик');
    // Старые записи без отметки: субподрядчик указан — делает он, иначе своими силами.
    expect(workDoer({'contractor': 'c1', 'contractor_name': 'ОсОО Курулуш'}), 'Субподрядчик: ОсОО Курулуш');
    expect(workDoer({'contractor': 'c1'}), 'Субподрядчик');
    expect(workDoer({'crew_name': 'Бригада 1'}), 'Своими силами · Бригада 1');
    expect(workDoer({}), 'Своими силами');
    expect(workStatusLabel('pending_approval'), 'На проверке');
    expect(workClosed({'work_status': 'completed'}), isTrue);
    expect(workClosed({'work_status': 'rework'}), isFalse);
  });

  test('новая работа: обязательно только название', () {
    expect(workCreateProblem(object: '', title: 'Кладка'), 'Выберите объект.');
    expect(workCreateProblem(object: 'o1', title: '  '), 'Напишите название работы.');
    expect(workCreateProblem(object: 'o1', title: 'Кладка'), isNull);
    // Строка состава — с одним названием; объём и цена проверяются, только если их ввели.
    expect(workCreateProblem(object: 'o1', title: 'Кладка', items: [(name: 'Стены', quantity: '', unit: '', price: '')]), isNull);
    expect(workCreateProblem(object: 'o1', title: 'Кладка', items: [(name: '', quantity: '', unit: '', price: '')]), isNull);
    expect(workCreateProblem(object: 'o1', title: 'Кладка', items: [(name: '', quantity: '5', unit: '', price: '')]),
        contains('название'));
    expect(workCreateProblem(object: 'o1', title: 'Кладка', items: [(name: 'Стены', quantity: 'много', unit: '', price: '')]),
        contains('Объём'));
    expect(
      workCreateProblem(object: 'o1', title: 'Кладка', start: DateTime(2026, 12, 20), end: DateTime(2026, 12, 1)),
      'Окончание раньше начала.',
    );
  });

  test('тело новой работы: кто делает, без этапа и сметы', () {
    final own = workCreateBody(object: 'o1', title: ' Кладка ', subcontractor: false, contractor: 'c1');
    expect(own['residential_complex'], 'o1');
    expect(own['title'], 'Кладка');
    expect(own['executor_kind'], 'company');
    // «Своими силами» — субподрядчика нет, даже если его успели выбрать.
    expect(own['contractor'], isNull);
    expect(own['items'], isEmpty);
    expect(own.containsKey('stage'), isFalse);
    expect(own.containsKey('estimate_item'), isFalse);
    expect(own.containsKey('occurred_at'), isFalse);

    final sub = workCreateBody(
      object: 'o1',
      title: 'Стяжка',
      subcontractor: true,
      contractor: 'c1',
      start: DateTime(2026, 12, 1),
      end: DateTime(2026, 12, 20),
      today: DateTime(2026, 12, 17),
      items: [
        (name: 'Стяжка пола', quantity: '10', unit: 'м²', price: '500'),
        (name: 'Грунтовка', quantity: '', unit: '', price: ''),
        (name: ' ', quantity: '', unit: '', price: ''),
      ],
    );
    expect(sub['executor_kind'], 'subcontractor');
    expect(sub['contractor'], 'c1');
    expect(sub['contract_term_start'], '2026-12-01');
    expect(sub['contract_term_end'], '2026-12-20');
    expect(sub['occurred_at'], '2026-12-01');
    final items = sub['items'] as List;
    expect(items.length, 2);
    expect(items[0], containsPair('amount', '5000.00'));
    expect(items[0].containsKey('estimate_item'), isFalse);
    expect(items[1], allOf(containsPair('name', 'Грунтовка'), containsPair('quantity', null), containsPair('unit', '')));
    expect((items[1] as Map).containsKey('amount'), isFalse);
    // Субподрядчика ещё не выбрали — отметка всё равно уходит.
    expect(workCreateBody(object: 'o1', title: 'Стяжка', subcontractor: true)['contractor'], isNull);
  });

  test('число из поля ввода', () {
    expect(decimalText('12,5'), '12.5');
    expect(decimalText(' 1 200 '), '1200');
    expect(decimalText(''), isNull);
    expect(decimalText('abc'), isNull);
  });

  test('объём позиции', () {
    expect(itemVolume({'quantity': null}), '');
    expect(itemVolume({'quantity': '120.000', 'accepted_quantity': '118.500', 'unit': 'м²', 'progress_percent': '98.75'}),
        allOf(contains('Принято'), contains('м²'), contains('99%')));
  });
}
