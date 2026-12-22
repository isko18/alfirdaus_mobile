import 'package:alfirdaus/core/api.dart';
import 'package:alfirdaus/core/format.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  test('текст ошибки из ответа DRF', () {
    expect(Api.errorText({'detail': 'Нет прав'}, 403), 'Нет прав');
    expect(Api.errorText({'amount': ['Обязательное поле.']}, 400), 'Обязательное поле.');
    expect(Api.errorText('<html>', 502), 'Ошибка на сервере. Попробуйте позже.');
  });

  test('списки: массив и постраничный ответ', () {
    expect(asList([{'id': 1}]).length, 1);
    expect(asList({'results': [{'id': 1}, {'id': 2}]}).length, 2);
    expect(asList(null), isEmpty);
  });

  test('деньги и даты', () {
    expect(money('1234567.00'), '1 234 567 сом');
    expect(moneyShort(12500000), '12,5 млн сом');
    expect(date('2026-12-07'), '07.12.2026');
  });
}
