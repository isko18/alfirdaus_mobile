import 'package:alfirdaus/features/fleet/fleet_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  test('водитель без других прав получает свой экран, остальные — обычное меню', () {
    expect(isDriverOnly({'role': '', 'can_drive_equipment': true}), true);
    expect(isDriverOnly({'role': '', 'can_drive_equipment': true, 'can_accept_equipment': true}), false);
    expect(isDriverOnly({'role': '', 'can_drive_equipment': true, 'can_view_tenders': true}), false);
    expect(isDriverOnly({'role': 'owner', 'can_drive_equipment': true}), false);
    expect(isDriverOnly({'role': ''}), false);
  });

  test('спецтехника открыта водителю, приёмщику, владельцу и тем, кто видит тендеры', () {
    expect(canUseFleet({'role': 'owner'}), true);
    expect(canUseFleet({'role': '', 'can_accept_equipment': true}), true);
    expect(canUseFleet({'role': '', 'can_drive_equipment': true}), true);
    expect(canUseFleet({'role': '', 'can_view_tenders': true}), true);
    expect(canUseFleet({'role': ''}), false);
  });

  test('часы по времени работы, смена через полночь', () {
    expect(hoursBetween('08:00', '16:30'), 8.5);
    expect(hoursBetween('20:00', '02:00'), 6);
    expect(hoursBetween('', '16:30'), null);
    expect(hoursBetween('25:00', '16:30'), null);
  });

  test('итог работы и откуда топливо', () {
    final job = {
      'status': 'review',
      'hours': '8.0',
      'fuel_stock_liters': '30.00',
      'fuel_bought_liters': '40.00',
      'fuel_liters': '70.00',
      'fuel_cost': '4946.00',
    };
    expect(fuelParts(job), 'из запаса 30 л · заправка 40 л');
    expect(jobTotals(job).startsWith('8 ч · 70 л · '), true);
    expect(jobTotals({'status': 'active', 'hours': '0'}), '');
    expect(fuelParts({'fuel_stock_liters': '0.00', 'fuel_bought_liters': '0'}), '');
  });

  test('кто принял или вернул', () {
    expect(decisionText({'status': 'accepted', 'decided_by_name': 'Нурлан', 'decided_at': '2026-12-08T12:00:00+06:00'}).startsWith('Принял Нурлан, '), true);
    expect(decisionText({'status': 'returned', 'decided_by_name': 'Нурлан', 'decided_at': '2026-12-08T12:00:00+06:00'}).startsWith('Вернул Нурлан, '), true);
    expect(decisionText({'status': 'review', 'decided_by_name': ''}), '');
  });

  test('проверка отчёта перед отправкой', () {
    expect(validateReport(workDone: '', hours: '', stock: '', bought: '', price: '').keys, containsAll(['work_done', 'hours']));
    expect(validateReport(workDone: 'Котлован', hours: '25', stock: '', bought: '', price: '')['hours'], isNotNull);
    expect(validateReport(workDone: 'Котлован', hours: '8', stock: '', bought: '40', price: '')['fuel_price'], isNotNull);
    expect(validateReport(workDone: 'Котлован', hours: '8,5', stock: '30', bought: '40', price: '71'), isEmpty);
    expect(apiNumber('12,5'), '12.5');
    expect(apiNumber(''), '0');
  });
}
