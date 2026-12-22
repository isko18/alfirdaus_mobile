import 'dart:io';

import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'work_data.dart';

// Выбор фото — общий для всех разделов, живёт в core.
export '../../core/photo_strip.dart' show pickPhotos;

/// Действия с работой, общие для списка («Ждут моей приёмки») и карточки:
/// решение по приёмке и фото с камеры/галереи.

/// Принять работу: объёмы по позициям (как «Объёмы» в веб-разделе «Мои приёмки»).
/// Пустое поле — позицию не мерили. Возвращает true, если голос ушёл.
Future<bool> acceptWork(BuildContext context, Api api, String workId, {Map<String, dynamic>? entry}) async {
  Map<String, dynamic>? data = entry;
  if (data == null) {
    try {
      data = asMap(await api.get('work-entries/$workId/'));
    } catch (_) {
      data = const {}; // объёмы необязательны — приёмку из-за них не роняем
    }
  }
  if (!context.mounted) return false;
  final items = mapList(data['items']).where((row) => row['quantity'] != null && '${row['quantity']}'.isNotEmpty).toList();
  final controllers = {
    for (final row in items)
      '${row['id']}': TextEditingController(text: row['accepted_quantity'] == null ? '' : number(row['accepted_quantity'], digits: 3).replaceAll(' ', '').replaceAll(' ', '')),
  };
  final ok = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => Padding(
      padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.of(sheet).viewInsets.bottom + 16),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Принять работу', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              items.isEmpty
                  ? 'По этой работе объём не ведут — принимается сама работа.'
                  : 'Сколько приняли. Пустое поле — позицию не мерили.',
              style: const TextStyle(color: Brand.muted),
            ),
            for (final row in items) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(str(row['name']), style: const TextStyle(fontWeight: FontWeight.w600)),
                        Text('план ${number(row['quantity'], digits: 3)} ${str(row['unit'], '')}'.trim(),
                            style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 110,
                    child: TextField(
                      controller: controllers['${row['id']}'],
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      textAlign: TextAlign.right,
                      decoration: const InputDecoration(hintText: '0', isDense: true),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: () => Navigator.pop(sheet, true),
              icon: const Icon(Icons.check),
              label: const Text('Принять'),
            ),
          ],
        ),
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  final accepted = <Map<String, String>>[];
  for (final row in items) {
    final value = decimalText(controllers['${row['id']}']!.text);
    if (value != null) accepted.add({'id': '${row['id']}', 'accepted_quantity': value});
  }
  return runAction(
    context,
    () => api.post('work-entries/$workId/approve/', body: {
      'approved': true,
      'comment': '',
      if (accepted.isNotEmpty) 'items': accepted,
    }),
    success: 'Работа принята',
  );
}

/// Вернуть на доработку: комментарий обязателен — «что нужно переделать».
Future<bool> returnWork(BuildContext context, Api api, String workId) async {
  final comment = await askText(
    context,
    title: 'Вернуть на доработку',
    hint: 'Что нужно переделать — комментарий уйдёт тому, кто запросил приёмку',
    action: 'Вернуть в работу',
    required: true,
  );
  if (comment == null || !context.mounted) return false;
  return runAction(
    context,
    () => api.post('work-entries/$workId/approve/', body: {'approved': false, 'comment': comment}),
    success: 'Работа возвращена на доработку',
  );
}

/// Загрузить фото к работе: поле `photos` (несколько), подпись — `caption`.
Future<void> uploadPhotos(Api api, String workId, List<File> photos, {String caption = ''}) => api.multipart(
      'work-entries/$workId/photos/',
      fields: {if (caption.trim().isNotEmpty) 'caption': caption.trim()},
      files: {'photos': photos},
    );
