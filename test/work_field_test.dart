import 'package:alfirdaus/core/widgets.dart';
import 'package:alfirdaus/features/works/work_field_logic.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';

/// Объёмы и замечания по работе: разбор ответов сервера и то, что уходит в запросах.

const _rules = [
  {'key': 'safety', 'label': 'Техника безопасности соблюдена'},
  {'key': 'technology', 'label': 'Работа выполнена по проекту и технологии'},
  {'key': 'cleanup', 'label': 'Рабочее место убрано, материал сложен'},
];

const _remark = {
  'id': 'r1', 'text': 'Шов неровный', 'status': 'open', 'status_display': 'Открыто',
  'volume': 'v1', 'volume_label': '07.12.2026 · Кладка перегородок', 'volume_date': '2026-12-07',
  'author_name': 'Прорабов Тимур', 'created_at': '2026-12-08T09:30:00+06:00',
  'fixed_at': null, 'fixed_by_name': '', 'can_edit': true, 'can_fix': true,
};

const _volume = {
  'id': 'v1', 'work_entry': 'w1', 'date': '2026-12-07', 'name': 'Кладка перегородок',
  'quantity': '12.5', 'unit': 'м³', 'note': 'Второй этаж, оси А–В',
  'rules': [
    {'key': 'safety', 'label': 'Техника безопасности соблюдена', 'checked': true},
    {'key': 'technology', 'label': 'Работа выполнена по проекту и технологии', 'checked': true},
    {'key': 'cleanup', 'label': 'Рабочее место убрано, материал сложен', 'checked': false},
  ],
  'photos': [
    {'id': 'p1', 'url': 'https://example.org/media/volumes/1.jpg'},
    {'id': 'p2', 'url': '/media/volumes/2.jpg'},
    {'id': 'p3', 'url': null},
  ],
  'author_name': 'Асанов Бакыт', 'author_kind': 'employee', 'created_at': '2026-12-07T18:05:00+06:00',
  'remarks': [_remark], 'can_edit': true, 'can_delete': true,
};

void main() {
  setUpAll(() => initializeDateFormatting('ru'));

  group('Объёмы: ответ сервера', () {
    test('список, права и правила', () {
      final data = VolumesData({
        'results': [_volume], 'count': 1, 'can_add': true, 'can_add_remark': false, 'rules': _rules,
      });
      expect(data.rows.single['name'], 'Кладка перегородок');
      expect(data.canAdd, isTrue);
      expect(data.canAddRemark, isFalse);
      expect(data.rules.map((r) => r['key']), ['safety', 'technology', 'cleanup']);
    });

    test('пустой и неожиданный ответ не роняют экран', () {
      for (final raw in [null, <String, dynamic>{}, 'ошибка', <dynamic>[]]) {
        final data = VolumesData(raw);
        expect(data.rows, isEmpty);
        expect(data.canAdd, isFalse);
        expect(data.canAddRemark, isFalse);
        expect(data.rules, isEmpty);
      }
      // Правило без ключа галочкой не станет: слать было бы нечего.
      expect(VolumesData({'rules': [{'label': 'Без ключа'}, {'key': 'safety', 'label': 'ТБ'}]}).rules.length, 1);
    });

    test('карточка объёма: количество, правила, фото, автор', () {
      expect(volumeAmount(_volume), '12,5 м³');
      expect(volumeAmount({'quantity': '3', 'unit': ''}), '3');
      expect(volumeAmount({'quantity': null, 'unit': 'м³'}), '');
      expect(volumeRules(_volume).where((r) => r['checked'] == true).length, 2);
      // Полный адрес берём как есть, путь от корня дополняем, пустое пропускаем.
      final photos = volumePhotos(_volume);
      expect(photos.length, 2);
      expect(photos.first, 'https://example.org/media/volumes/1.jpg');
      expect(photos.last, allOf(startsWith('http'), endsWith('/media/volumes/2.jpg')));
      expect(volumeAuthor(_volume), startsWith('Асанов Бакыт · 07.12.2026'));
      expect(volumeAuthor({'author_name': 'ОсОО Курулуш', 'author_kind': 'contractor'}), 'Субподрядчик: ОсОО Курулуш');
    });

    test('токен — только своему серверу', () {
      expect(sameHostAsApi(mediaUrl('/media/volumes/2.jpg')), isTrue);
      expect(sameHostAsApi('https://example.org/media/volumes/1.jpg'), isFalse);
    });
  });

  group('Объёмы: новый отчёт', () {
    final today = DateTime(2026, 12, 17, 15);

    test('проверки как на сервере', () {
      expect(volumeProblem(day: today, name: 'Кладка', today: today), isNull);
      expect(volumeProblem(day: DateTime(2026, 12, 16), name: 'Кладка', quantity: '12,5', today: today), isNull);
      expect(volumeProblem(day: DateTime(2026, 12, 18), name: 'Кладка', today: today), 'Дата не может быть в будущем.');
      expect(volumeProblem(day: today, name: '   ', today: today), 'Укажите наименование.');
      expect(volumeProblem(day: today, name: 'Кладка', quantity: 'много', today: today), 'Количество — число.');
      expect(volumeProblem(day: today, name: 'Кладка', quantity: '-1', today: today), contains('отрицательным'));
      expect(volumeProblem(day: today, name: 'к' * 256, today: today), contains('255'));
    });

    test('поля запроса: правила — тремя флагами по списку сервера', () {
      final fields = volumeFields(
        day: DateTime(2026, 12, 7),
        name: ' Кладка перегородок ',
        quantity: '12,5',
        unit: ' м³ ',
        note: ' Второй этаж ',
        rules: _rules,
        checked: {'safety', 'cleanup'},
      );
      expect(fields, {
        'date': '2026-12-07',
        'name': 'Кладка перегородок',
        'quantity': '12.5',
        'unit': 'м³',
        'note': 'Второй этаж',
        'rule_safety': 'true',
        'rule_technology': 'false',
        'rule_cleanup': 'true',
      });
    });

    test('необязательное пустым не шлём, неотмеченные правила — false', () {
      final fields = volumeFields(day: DateTime(2026, 1, 5), name: 'Стяжка', rules: _rules);
      expect(fields, {
        'date': '2026-01-05',
        'name': 'Стяжка',
        'rule_safety': 'false',
        'rule_technology': 'false',
        'rule_cleanup': 'false',
      });
      // Сервер правил не прислал — флагов нет вовсе, свои ключи не выдумываем.
      expect(volumeFields(day: DateTime(2026, 1, 5), name: 'Стяжка').keys, ['date', 'name']);
    });
  });

  group('Замечания', () {
    final fixed = <String, dynamic>{
      ..._remark,
      'id': 'r2', 'status': 'fixed', 'status_display': 'Устранено', 'volume': null, 'volume_label': '',
      'fixed_at': '2026-12-09T11:00:00+06:00', 'fixed_by_name': 'Прорабов Тимур',
    };

    test('ответ сервера: список, сколько открыто, право добавлять', () {
      final data = RemarksData({'results': [_remark, fixed], 'count': 2, 'open_count': 1, 'can_add': true});
      expect(data.rows.length, 2);
      expect(data.openCount, 1);
      expect(data.canAdd, isTrue);
      // Числа нет (старый сервер) — считаем сами.
      expect(RemarksData({'results': [_remark, _remark, fixed]}).openCount, 2);
      expect(RemarksData(null).rows, isEmpty);
      expect(RemarksData(null).openCount, 0);
      expect(RemarksData(null).canAdd, isFalse);
    });

    test('статус и кнопка «Отметить исправленным»', () {
      expect(remarkOpen(_remark), isTrue);
      expect(remarkOpen(fixed), isFalse);
      expect(remarkStatusLabel(_remark), 'Открыто');
      expect(remarkStatusLabel({'status': 'fixed'}), 'Устранено');
      expect(remarkTone(_remark), Tone.danger);
      expect(remarkTone(fixed), Tone.good);
      expect(remarkCanFix(_remark), isTrue);
      expect(remarkCanFix(fixed), isFalse);
      expect(remarkCanFix({..._remark, 'can_fix': false}), isFalse);
    });

    test('к чему замечание и кто его закрыл', () {
      expect(remarkTarget(_remark), 'К объёму: 07.12.2026 · Кладка перегородок');
      expect(remarkTarget(fixed), 'К работе');
      expect(remarkMeta(_remark), startsWith('Прорабов Тимур · 08.12.2026'));
      expect(remarkMeta(_remark), isNot(contains('Устранено')));
      expect(remarkMeta(fixed), contains('Устранено 09.12.2026 — подтвердил Прорабов Тимур'));
    });

    test('тела запросов', () {
      expect(remarkBody('  Шов неровный '), {'text': 'Шов неровный'});
      expect(remarkBody('Шов неровный', volumeId: 'v1'), {'text': 'Шов неровный', 'volume': 'v1'});
      expect(remarkBody('Шов неровный', volumeId: ''), {'text': 'Шов неровный'});
      expect(remarkStatusBody(fixed: true), {'status': 'fixed'});
      expect(remarkStatusBody(fixed: false), {'status': 'open'});
    });
  });
}
