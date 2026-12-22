import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/photo_strip.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../stock/pickers.dart';
import '../works/work_volumes.dart';
import 'fleet_fuel_logic.dart';
import 'fleet_job_edit_screen.dart';
import 'fleet_logic.dart';
import 'fleet_report_screen.dart';

/// Карточка работы: всё, что сдал водитель, и кто принял. Приёмщику — «Принять» и «Вернуть»,
/// водителю — «Сдать отчёт» или «Отменить». Руководителю в меню «Ещё» — «Изменить» и «Удалить».
/// Возвращает true, если что-то изменилось.
class FleetJobScreen extends StatefulWidget {
  const FleetJobScreen({
    super.key,
    required this.job,
    required this.objects,
    this.drivers = const [],
    this.pick = pickPhotos,
  });

  /// Откуда брать фото — подменяется в тестах.
  final PhotoPicker pick;
  final Map<String, dynamic> job;
  final List<PickOption> objects;

  /// Сотрудники для «Кто работает» в правке (`home.drivers`).
  final List<Map<String, dynamic>> drivers;

  @override
  State<FleetJobScreen> createState() => _FleetJobScreenState();
}

class _FleetJobScreenState extends State<FleetJobScreen> {
  late Map<String, dynamic> job = widget.job;
  List<PickOption> get objects => widget.objects;

  /// Работу поправили: список за этим экраном надо обновить, даже если вышли кнопкой «назад».
  bool _changed = false;

  Future<void> _decide(bool accept) async {
    final api = AppScope.of(context).api;
    String comment = '';
    if (accept) {
      final ok = await confirm(context,
          title: 'Принять работу?', text: 'Моточасы и топливо попадут в путевые листы техники.', action: 'Принять');
      if (!ok || !mounted) return;
    } else {
      final text = await askText(context,
          title: 'Вернуть на доработку', hint: 'Что исправить в отчёте', action: 'Вернуть отчёт', required: true);
      if (text == null || !mounted) return;
      comment = text;
    }
    final ok = await runAction(
      context,
      () => api.post('$fleetBase/jobs/${job['id']}/decide/', body: {'decision': accept ? 'accept' : 'return', 'comment': comment}),
      success: accept ? 'Работа принята' : 'Отчёт возвращён водителю',
    );
    if (ok && mounted) Navigator.pop(context, true);
  }

  Future<void> _report() async {
    final done = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => FleetReportScreen(job: job, objects: objects)));
    if (done == true && mounted) Navigator.pop(context, true);
  }

  Future<void> _cancel() async {
    final api = AppScope.of(context).api;
    final ok = await confirm(context,
        title: 'Отменить работу?', text: 'Техника снова станет свободной.', action: 'Отменить работу', danger: true);
    if (!ok || !mounted) return;
    final done = await runAction(context, () => api.post('$fleetBase/jobs/${job['id']}/cancel/'), success: 'Работа отменена');
    if (done && mounted) Navigator.pop(context, true);
  }

  /// Правка остаётся на карточке: руководитель сразу видит, что получилось, и может принять работу.
  Future<void> _edit() async {
    final saved = await Navigator.push<Map<String, dynamic>>(
        context, MaterialPageRoute(builder: (_) => FleetJobEditScreen(job: job, objects: objects, drivers: widget.drivers)));
    if (saved == null || !mounted) return;
    setState(() {
      job = {...job, ...saved};
      _changed = true;
    });
    toast(context, 'Работа изменена');
  }

  Future<void> _delete() async {
    final api = AppScope.of(context).api;
    final ok = await confirm(context, title: 'Удалить работу?', text: jobDeleteText(job), action: 'Удалить', danger: true);
    if (!ok || !mounted) return;
    final done = await runAction(context, () => api.delete('$fleetBase/jobs/${job['id']}/'), success: 'Работа удалена');
    if (done && mounted) Navigator.pop(context, true);
  }

  /// После правки фото сервер отдаёт работу целиком; если нет — перечитываем её сами.
  Future<void> _photosChanged(Api api, dynamic reply) async {
    var fresh = asMap(reply);
    if (fresh['photos'] is! List) fresh = asMap(await api.get('$fleetBase/jobs/${job['id']}/'));
    if (!mounted || fresh.isEmpty) return;
    setState(() {
      job = {...job, ...fresh};
      _changed = true;
    });
  }

  /// Водитель досылает фото к сданному отчёту — пока работу не приняли.
  Future<void> _addPhotos() async {
    final api = AppScope.of(context).api;
    final room = jobPhotoRoom(job);
    final picked = await widget.pick(context);
    if (picked.isEmpty || !mounted) return;
    final photos = picked.take(room).toList();
    if (photos.length < picked.length) {
      toast(context, 'К работе — не больше $kMaxPhotos фото, лишние не добавлены.', error: true);
    }
    if (photos.isEmpty) return;
    await runAction(
      context,
      () async => _photosChanged(
          api, await api.multipart('$fleetBase/jobs/${job['id']}/photos/', files: {'photos': photos})),
      success: photos.length == 1 ? 'Фото добавлено' : 'Фото добавлены',
    );
  }

  Future<void> _removePhoto(Map<String, dynamic> photo) async {
    final api = AppScope.of(context).api;
    final ok = await confirm(context, title: 'Убрать фото?', text: 'Фото удалится из отчёта.', action: 'Убрать', danger: true);
    if (!ok || !mounted) return;
    await runAction(
      context,
      () async => _photosChanged(api, await api.delete('$fleetBase/jobs/${job['id']}/photos/${photo['id']}/')),
      success: 'Фото убрано',
    );
  }

  /// Лента фото: листается вбок, нажатие открывает фото на весь экран.
  Widget _photoStrip(List<Map<String, dynamic>> photos, {required bool canChange}) {
    final urls = [for (final photo in photos) '${photo['url']}'];
    return SizedBox(
      height: 104,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: photos.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) => SizedBox(
          width: 104,
          child: Stack(
            fit: StackFit.expand,
            children: [
              GestureDetector(
                onTap: () => openPhotos(context, urls, index: i, title: str(job['equipment_name'], 'Фото')),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: NetPhoto(urls[i], fit: BoxFit.cover),
                ),
              ),
              if (canChange && '${photos[i]['id']}'.isNotEmpty)
                Positioned(
                  right: 0,
                  top: 0,
                  child: InkResponse(
                    radius: 20,
                    onTap: () => _removePhoto(photos[i]),
                    child: Tooltip(
                      message: 'Убрать фото',
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Container(
                          decoration: const BoxDecoration(color: Colors.black54, shape: BoxShape.circle),
                          padding: const EdgeInsets.all(4),
                          child: const Icon(Icons.close, size: 18, color: Colors.white),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final photos = jobPhotos(job);
    final canChangePhotos = canChangeJobPhotos(job);
    final reported = isReported(job);
    final fuel = fuelParts(job);
    final canDecide = job['can_decide'] == true;
    final canReport = job['can_report'] == true;
    final canCancel = job['can_cancel'] == true;
    final canEdit = job['can_edit'] == true;
    final canDelete = job['can_delete'] == true;
    final returned = job['status'] == 'returned' && str(job['decision_comment'], '').isNotEmpty;

    return PopScope<bool>(
      canPop: !_changed,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) Navigator.pop(context, true);
      },
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Работа техники'),
          actions: [
            if (canEdit || canDelete)
              PopupMenuButton<String>(
                tooltip: 'Ещё',
                onSelected: (value) => value == 'edit' ? _edit() : _delete(),
                itemBuilder: (_) => [
                  if (canEdit) const PopupMenuItem(value: 'edit', child: Text('Изменить')),
                  if (canDelete)
                    const PopupMenuItem(value: 'delete', child: Text('Удалить', style: TextStyle(color: Brand.danger))),
                ],
              ),
          ],
        ),
        body: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(str(job['equipment_name']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 2),
                  Text(
                    [str(job['reg_number'], ''), ownershipLabel(job['ownership']).toLowerCase()].where((s) => s.isNotEmpty).join(' · '),
                    style: const TextStyle(color: Brand.muted, fontSize: 13),
                  ),
                ]),
              ),
              const SizedBox(width: 10),
              StatusChip(str(job['status_label']), tone: fleetTone(job['tone'])),
            ]),
            if (returned)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Brand.dangerSoft, borderRadius: BorderRadius.circular(12)),
                child: Text('${str(job['decided_by_name'], 'Приёмщик')} вернул отчёт: ${job['decision_comment']}',
                    style: const TextStyle(color: Brand.danger, fontWeight: FontWeight.w600)),
              ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                child: Column(children: [
                  InfoRow('Водитель', str(job['driver_name'])),
                  InfoRow('Объект', str(job['object_name'], 'без объекта')),
                  InfoRow('Задание', str(job['task'])),
                  if (reported) InfoRow('Выполнено', str(job['work_done'])),
                  InfoRow('Дата и время', [date(job['date']), timeRange(job)].where((s) => s.isNotEmpty).join(', ')),
                  if (reported) ...[
                    InfoRow('Моточасы', number(job['hours'], digits: 1)),
                    InfoRow('Топливо', fuel.isEmpty ? 'не заправляли' : fuel),
                    if ((toNum(job['fuel_bought_liters']) ?? 0) > 0) InfoRow('Цена на АЗС', '${number(job['fuel_price'])} сом за литр'),
                    if ((toNum(job['fuel_cost']) ?? 0) > 0) InfoRow('Сумма топлива', money(job['fuel_cost'])),
                  ],
                  if (!reported && fuel.isNotEmpty) InfoRow('Заправка', fuel),
                  if (str(job['note'], '').isNotEmpty) InfoRow('Примечание', str(job['note'])),
                  if (job['status'] == 'accepted')
                    InfoRow('Работу принял', '${str(job['decided_by_name'])}, ${dateTime(job['decided_at'])}'),
                ]),
              ),
            ),
            if (photos.isNotEmpty || canChangePhotos) ...[
              SectionTitle(
                photos.length > 1 ? 'Фото · ${photos.length}' : 'Фото',
                trailing: canChangePhotos && photos.length < kMaxPhotos
                    ? TextButton.icon(
                        onPressed: _addPhotos,
                        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
                        label: const Text('Добавить фото'),
                      )
                    : null,
              ),
              if (photos.isEmpty)
                const Padding(
                  padding: EdgeInsets.only(bottom: 4),
                  child: Text('Фото пока нет. Счётчик, чек или работу можно дослать, пока отчёт не приняли.',
                      style: TextStyle(color: Brand.muted)),
                )
              else
                _photoStrip(photos, canChange: canChangePhotos),
            ],
            if (canCancel) ...[
              const SizedBox(height: 16),
              TextButton(
                onPressed: _cancel,
                child: const Text('Взял по ошибке — отменить', style: TextStyle(color: Brand.danger)),
              ),
            ],
          ],
        ),
        bottomNavigationBar: !(canDecide || canReport)
            ? null
            : SafeArea(
                minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: canDecide
                    ? Row(children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _decide(false),
                            child: const Text('Вернуть', style: TextStyle(color: Brand.danger)),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton(onPressed: () => _decide(true), child: const Text('Принять работу')),
                        ),
                      ])
                    : FilledButton(
                        onPressed: _report,
                        child: Text(job['status'] == 'returned' ? 'Исправить отчёт' : 'Сдать отчёт'),
                      ),
              ),
      ),
    );
  }
}
