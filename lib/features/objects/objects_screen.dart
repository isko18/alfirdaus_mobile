import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'object_detail_screen.dart';
import 'objects_data.dart';

/// Вкладка «Объекты»: объекты компании (в вебе — «Объекты», /building/projects) с готовностью
/// по графику работ, адресом и статусом; сверху — плитки-итоги.
class ObjectsScreen extends StatefulWidget {
  const ObjectsScreen({super.key});

  @override
  State<ObjectsScreen> createState() => _ObjectsScreenState();
}

class _ObjectsScreenState extends State<ObjectsScreen> {
  String _filter = ''; // '' | active | paused — как отбор статуса в вебе

  Future<List<Map<String, dynamic>>> _load() async => asList(await AppScope.of(context).api.get('objects/'));

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Объекты')),
      body: Loader<List<Map<String, dynamic>>>(
        load: _load,
        builder: (context, objects, reload) => RefreshList(
          onRefresh: reload,
          empty: const EmptyView(
            icon: Icons.apartment_outlined,
            title: 'Объектов пока нет',
            hint: 'Объект заводит руководитель в веб-версии. Если он уже есть — попросите открыть вам доступ.',
          ),
          children: objects.isEmpty ? const [] : _content(objects, reload),
        ),
      ),
    );
  }

  List<Widget> _content(List<Map<String, dynamic>> objects, Future<void> Function() reload) {
    final active = objects.where(objectActive).length;
    final paused = objects.length - active;
    final avg = objects.isEmpty ? 0 : objects.map(objectProgress).reduce((a, b) => a + b) / objects.length;
    final shown = objects.where((o) {
      if (_filter == 'active') return objectActive(o);
      if (_filter == 'paused') return !objectActive(o);
      return true;
    }).toList();
    return [
      const SizedBox(height: 4),
      TileGrid(children: [
        StatTile(label: 'Всего объектов', value: '${objects.length}', hint: 'В реестре'),
        StatTile(
          label: 'Активных',
          value: '$active',
          tone: Tone.good,
          hint: objects.isEmpty ? null : '${(active / objects.length * 100).round()}% от общего',
        ),
        StatTile(
          label: 'На паузе',
          value: '$paused',
          tone: paused > 0 ? Tone.warning : Tone.neutral,
          hint: paused > 0 ? 'Требует внимания' : 'Все активны',
        ),
        StatTile(label: 'Средняя готовность', value: percent(avg.round()), tone: Tone.info, hint: 'По графику работ'),
      ]),
      if (paused > 0)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Wrap(
            spacing: 8,
            children: [
              for (final (key, label) in const [('', 'Все'), ('active', 'Активные'), ('paused', 'На паузе')])
                ChoiceChip(
                  label: Text(label),
                  selected: _filter == key,
                  showCheckmark: false,
                  selectedColor: Brand.greenSoft,
                  labelStyle: TextStyle(
                    color: _filter == key ? Brand.action : Brand.graphite,
                    fontWeight: _filter == key ? FontWeight.w700 : FontWeight.w500,
                  ),
                  onSelected: (_) => setState(() => _filter = key),
                ),
            ],
          ),
        ),
      for (final object in shown) _card(object, reload),
    ];
  }

  Widget _card(Map<String, dynamic> object, Future<void> Function() reload) {
    final progress = objectProgress(object);
    final active = objectActive(object);
    final address = str(object['address'], '');
    final manager = str(object['manager_display'], '');
    return RowCard(
      title: str(object['name']),
      subtitle: [if (address.isNotEmpty) address, if (manager.isNotEmpty) 'Руководитель: $manager'].join('\n'),
      trailing: StatusChip(active ? 'Активный' : 'На паузе', tone: active ? Tone.good : Tone.warning),
      onTap: () async {
        await Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => ObjectDetailScreen(object: object)),
        );
        reload();
      },
      bottom: Row(
        children: [
          Expanded(child: ProgressBar(value: progress.toDouble(), color: progressColor(progress))),
          const SizedBox(width: 10),
          SizedBox(
            width: 46,
            child: Text('$progress%',
                textAlign: TextAlign.right, style: const TextStyle(fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }
}

/// Цвет полосы готовности — как в вебе: от 75% зелёная, от 40% — фирменная, ниже — серая.
Color progressColor(int progress) {
  if (progress >= 75) return Brand.green;
  if (progress >= 40) return Brand.action;
  return Brand.muted;
}
