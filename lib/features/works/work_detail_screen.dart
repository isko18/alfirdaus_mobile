import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/config.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'work_actions.dart';
import 'work_data.dart';
import 'work_field_logic.dart';
import 'work_remarks.dart';
import 'work_volumes.dart';

/// Карточка работы — как карточка в веб-разделе «Строительные работы», в три вкладки:
/// «Обзор» (ход, кто делает, деньги и сроки, состав, фото и файлы, приёмка и история),
/// «Объёмы» (отчёты за день) и «Замечания». Кнопка внизу — главное действие вкладки:
/// на «Обзоре» — то, что веб показывает для этого статуса.
class WorkDetailScreen extends StatefulWidget {
  const WorkDetailScreen({super.key, required this.workId});
  final String workId;

  @override
  State<WorkDetailScreen> createState() => _WorkDetailScreenState();
}

class _WorkData {
  _WorkData(this.entry, this.approvals);
  final Map<String, dynamic> entry;
  final List<Map<String, dynamic>> approvals;
}

class _WorkDetailScreenState extends State<WorkDetailScreen> {
  final _loader = GlobalKey<LoaderState<_WorkData>>();
  _WorkData? _data;

  // Вкладки живут все сразу: прокрутка не сбрасывается, а значок с числом
  // открытых замечаний виден ещё до того, как вкладку открыли.
  String _tab = 'overview';
  final _volumesKey = GlobalKey<WorkVolumesTabState>();
  final _remarksKey = GlobalKey<WorkRemarksTabState>();
  VolumesData? _volumes;
  RemarksData? _remarks;

  Api get _api => AppScope.of(context).api;
  String get _id => widget.workId;

  Future<_WorkData> _load() async {
    final entry = asMap(await _api.get('work-entries/$_id/'));
    List<Map<String, dynamic>> approvals = const [];
    try {
      approvals = asList(await _api.get('work-entries/$_id/approvals/'));
    } catch (_) {
      // Список голосов — справка: без него карточка работает.
    }
    final data = _WorkData(entry, approvals);
    _data = data;
    return data;
  }

  /// После действия со статусом перечитываем всё: закрытой работе объёмы уже не добавляют.
  Future<void> _reload() async {
    _volumesKey.currentState?.reload();
    _remarksKey.currentState?.reload();
    await _loader.currentState?.reload();
  }

  Widget? _bottomBar(_WorkData? data) => switch (_tab) {
        'volumes' => _volumes?.canAdd == true
            ? _addBar('Добавить объём', () => _volumesKey.currentState?.add())
            : null,
        'remarks' => _remarks?.canAdd == true
            ? _addBar('Добавить замечание', () => _remarksKey.currentState?.add())
            : null,
        _ => data == null ? null : _actionsBar(data),
      };

  Widget _addBar(String label, VoidCallback onPressed) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(onPressed: onPressed, icon: const Icon(Icons.add), label: Text(label)),
        ),
      );

  Widget _tabs() {
    final open = _remarks?.openCount ?? 0;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: SizedBox(
        width: double.infinity,
        child: SegmentedButton<String>(
          showSelectedIcon: false,
          segments: [
            const ButtonSegment(value: 'overview', label: Text('Обзор')),
            const ButtonSegment(value: 'volumes', label: Text('Объёмы')),
            ButtonSegment(
              value: 'remarks',
              // Число неустранённых — значком: в подписи оно не помещается на узком экране.
              label: Badge(
                isLabelVisible: open > 0,
                label: Text('$open'),
                backgroundColor: Brand.danger,
                offset: const Offset(12, -8),
                child: const Text('Замечания'),
              ),
            ),
          ],
          selected: {_tab},
          onSelectionChanged: (value) => setState(() => _tab = value.first),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Работа'),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Ещё',
            onSelected: _menu,
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'web', child: Text('Открыть в полной версии')),
              if (data != null && !workClosed(data.entry))
                const PopupMenuItem(value: 'cancel', child: Text('Отменить работу', style: TextStyle(color: Brand.danger))),
              if (data != null && const ['planned', 'draft'].contains('${data.entry['work_status']}'))
                const PopupMenuItem(value: 'delete', child: Text('Удалить работу', style: TextStyle(color: Brand.danger))),
            ],
          ),
        ],
      ),
      bottomNavigationBar: _bottomBar(data),
      body: Column(
        children: [
          _tabs(),
          Expanded(
            child: IndexedStack(
              index: const ['overview', 'volumes', 'remarks'].indexOf(_tab),
              children: [
                Loader<_WorkData>(
                  key: _loader,
                  load: _load,
                  builder: (context, data, reload) {
                    // Нижняя панель зависит от статуса: перерисовываем экран, когда данные пришли.
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted && !identical(_shown, data)) setState(() => _shown = data);
                    });
                    return RefreshList(onRefresh: reload, children: _content(data));
                  },
                ),
                WorkVolumesTab(
                  key: _volumesKey,
                  workId: _id,
                  workTitle: str(data?.entry['title'], ''),
                  closed: data != null && workClosed(data.entry),
                  onLoaded: (volumes) {
                    if (mounted) setState(() => _volumes = volumes);
                  },
                  onRemarksChanged: () => _remarksKey.currentState?.reload(),
                ),
                WorkRemarksTab(
                  key: _remarksKey,
                  workId: _id,
                  onLoaded: (remarks) {
                    if (mounted) setState(() => _remarks = remarks);
                  },
                  onChanged: () => _volumesKey.currentState?.reload(),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  _WorkData? _shown;

  // ---------- Содержимое ----------

  List<Widget> _content(_WorkData data) {
    final e = data.entry;
    final status = '${e['work_status']}';
    final overdue = toNum(e['overdue_days']) ?? 0;
    // Этапы и сметы компания не ведёт — в подписи только объект и блок.
    final where = [str(e['residential_complex_name'], ''), str(e['block_name'], '')]
        .where((s) => s.isNotEmpty)
        .join(' · ');
    final items = mapList(e['items']);
    final photos = mapList(e['photos']);
    final files = mapList(e['files']);
    final description = str(e['description'], '');
    final assignee = str(e['assignee_display'], '');
    return [
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(str(e['title'], 'Работа без названия'),
                  style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
              if (where.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(where, style: const TextStyle(color: Brand.muted)),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  StatusChip(workStatusLabel(status), tone: workStatusTone(status)),
                  if (overdue > 0 && !workClosed(e)) StatusChip('просрочка ${overdue.toInt()} дн.', tone: Tone.danger),
                  if (e['by_avr'] == true) const StatusChip('Оплата по АВР', tone: Tone.gold),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                'Запись от ${date(e['occurred_at'] ?? e['created_at'])}'
                '${str(e['created_by_display'], '').isEmpty ? '' : ' · завёл ${e['created_by_display']}'}',
                style: const TextStyle(fontSize: 12.5, color: Brand.muted),
              ),
            ],
          ),
        ),
      ),
      if (status == 'paused' && str(e['pause_reason'], '').isNotEmpty) ...[
        const SizedBox(height: 10),
        _banner('Приостановлено: ${e['pause_reason']}',
            '${str(e['paused_by_display'], '')}${e['paused_at'] == null ? '' : ' · ${dateTime(e['paused_at'])}'}',
            Tone.warning),
      ],
      if (status == 'cancelled') ...[
        const SizedBox(height: 10),
        _banner('Работа отменена — действия по ней закрыты.', '', Tone.danger),
      ],
      const SectionTitle('Кто и сколько'),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          child: Column(
            children: [
              InfoRow('Кто делает', workDoer(e)),
              InfoRow('Ответственный', assignee.isEmpty ? 'никому не поручена' : assignee),
              InfoRow('Сумма', workAmount(e)),
              InfoRow('Сроки', workTerm(e)),
              if (e['actual_start'] != null)
                InfoRow('Факт', '${date(e['actual_start'])}${e['actual_end'] == null ? '' : ' — ${date(e['actual_end'])}'}'),
              if (str(e['treaty_number'], '').isNotEmpty) InfoRow('Договор', '№ ${e['treaty_number']}'),
            ],
          ),
        ),
      ),
      const SectionTitle('Состав работ'),
      if (items.isEmpty)
        const Card(
          child: Padding(
            padding: EdgeInsets.all(14),
            child: Text(
              'Состав не расписан — для работы он необязателен. Что сделано за день, пишут во вкладке «Объёмы».',
              style: TextStyle(color: Brand.muted),
            ),
          ),
        )
      else
        for (final item in items) _itemCard(item),
      if (description.isNotEmpty) ...[
        const SectionTitle('Описание'),
        Card(child: Padding(padding: const EdgeInsets.all(14), child: Text(description))),
      ],
      SectionTitle('Фото', trailing: status == 'cancelled' ? null : TextButton.icon(
        onPressed: _addPhoto,
        icon: const Icon(Icons.add_a_photo_outlined, size: 18),
        label: const Text('Добавить'),
      )),
      if (photos.isEmpty)
        const Padding(
          padding: EdgeInsets.only(bottom: 4),
          child: Text('Фото пока нет. Снимите работу на камеру — оно появится и в веб-версии.',
              style: TextStyle(color: Brand.muted)),
        )
      else
        _photoGrid(photos),
      if (files.isNotEmpty) ...[
        const SectionTitle('Файлы'),
        for (final file in files)
          RowCard(
            leading: const Icon(Icons.insert_drive_file_outlined, color: Brand.muted),
            title: str(file['title'] ?? file['name'], 'Файл'),
            subtitle: file['created_at'] == null ? null : date(file['created_at']),
            onTap: () => _openFile(file),
          ),
      ],
      ..._approvalSection(data),
      ..._history(data),
    ];
  }

  Widget _banner(String title, String hint, Tone tone) => Container(
        width: double.infinity,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: toneSoft(tone), borderRadius: BorderRadius.circular(12)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: TextStyle(color: toneColor(tone), fontWeight: FontWeight.w600)),
            if (hint.trim().isNotEmpty) ...[
              const SizedBox(height: 2),
              Text(hint, style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
            ],
          ],
        ),
      );

  Widget _itemCard(Map<String, dynamic> item) {
    final amount = toNum(item['amount']) ?? 0;
    final fact = toNum(item['fact_amount']) ?? 0;
    final volume = itemVolume(item);
    final pct = toNum(item['progress_percent']);
    return RowCard(
      title: str(item['name']),
      subtitle: [
        if (volume.isNotEmpty) volume,
        if (toNum(item['unit_price']) != null && toNum(item['unit_price'])! > 0)
          '${money(item['unit_price'])} за ${str(item['unit'], 'ед.')}',
      ].join('\n'),
      trailing: Text(amount > 0 ? money(amount) : (fact > 0 ? money(fact) : '—'),
          style: const TextStyle(fontWeight: FontWeight.w600)),
      bottom: pct == null ? null : ProgressBar(value: pct),
    );
  }

  Widget _photoGrid(List<Map<String, dynamic>> photos) {
    final token = AppScope.of(context).session.accessToken;
    return GridView.count(
      crossAxisCount: 3,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 8,
      crossAxisSpacing: 8,
      children: [
        for (final photo in photos)
          GestureDetector(
            onTap: () => _viewPhoto(photo),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(10),
              child: Image.network(
                _abs(photo['image_url'] ?? photo['image']),
                fit: BoxFit.cover,
                headers: token == null ? null : {'Authorization': 'Bearer $token'},
                errorBuilder: (_, _, _) => Container(
                  color: Brand.line,
                  child: const Icon(Icons.broken_image_outlined, color: Brand.muted),
                ),
              ),
            ),
          ),
      ],
    );
  }

  String _abs(dynamic url) {
    final text = '${url ?? ''}';
    if (text.startsWith('http')) return text;
    return '$kBaseUrl${text.startsWith('/') ? '' : '/'}$text';
  }

  void _viewPhoto(Map<String, dynamic> photo) {
    final token = AppScope.of(context).session.accessToken;
    final caption = str(photo['caption'], '');
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => Scaffold(
        backgroundColor: Colors.black,
        appBar: AppBar(
          backgroundColor: Colors.black,
          foregroundColor: Colors.white,
          title: Text(date(photo['created_at']), style: const TextStyle(color: Colors.white, fontSize: 16)),
        ),
        body: Column(
          children: [
            Expanded(
              child: InteractiveViewer(
                child: Center(
                  child: Image.network(
                    _abs(photo['image_url'] ?? photo['image']),
                    headers: token == null ? null : {'Authorization': 'Bearer $token'},
                  ),
                ),
              ),
            ),
            if (caption.isNotEmpty)
              SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Text(caption, style: const TextStyle(color: Colors.white)),
                ),
              ),
          ],
        ),
      ),
    ));
  }

  Future<void> _openFile(Map<String, dynamic> file) async {
    final url = file['file_url'] ?? file['url'] ?? file['file'];
    if (url == null) return;
    final ok = await launchUrl(Uri.parse(_abs(url)), mode: LaunchMode.externalApplication);
    if (!ok && mounted) toast(context, 'Не удалось открыть файл', error: true);
  }

  // ---------- Приёмка и история ----------

  String get _myId => '${AppScope.of(context).session.profile['id'] ?? ''}';

  /// Работа на проверке, а я среди принимающих и ещё не принял — «Принять / Вернуть».
  /// Не только `pending`: после повторной отправки сервер оставляет прежний голос
  /// «вернул», и без этого принимающему негде было бы решить.
  bool _myTurn(_WorkData data) =>
      '${data.entry['work_status']}' == 'pending_approval' &&
      data.approvals.any((a) => '${a['approver']}' == _myId && '${a['decision']}' != 'approved');

  List<Widget> _approvalSection(_WorkData data) {
    final approvers = mapList(data.entry['approvers_detail']);
    if (approvers.isEmpty && data.approvals.isEmpty) return const [];
    final byApprover = {for (final a in data.approvals) '${a['approver']}': a};
    final rows = approvers.isNotEmpty
        ? approvers.map((p) => (str(p['name'], str(p['email'])), byApprover['${p['id']}'])).toList()
        : data.approvals.map((a) => (str(a['approver_name']), a)).toList();
    return [
      const SectionTitle('Приёмка'),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              for (final (name, vote) in rows)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(name, style: const TextStyle(fontWeight: FontWeight.w600)),
                            if (vote != null && str(vote['comment'], '').isNotEmpty)
                              Text('«${vote['comment']}»', style: const TextStyle(color: Brand.muted, fontSize: 13)),
                          ],
                        ),
                      ),
                      vote == null
                          ? const StatusChip('Не запрашивали')
                          : StatusChip(decisionLabel(vote['decision']), tone: decisionTone(vote['decision'])),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  List<Widget> _history(_WorkData data) {
    final e = data.entry;
    final events = <(DateTime, String, String)>[];
    void add(dynamic when, String text, [String who = '']) {
      final at = parseDate(when);
      if (at != null) events.add((at, text, who));
    }

    add(e['created_at'], 'Работу завели', str(e['created_by_display'], ''));
    add(e['assigned_at'], 'Поручена: ${str(e['assignee_display'], '—')}');
    add(e['actual_start'], 'Начали работы');
    if ('${e['work_status']}' == 'paused') {
      add(e['paused_at'], 'Приостановлена: ${str(e['pause_reason'], 'без причины')}', str(e['paused_by_display'], ''));
    }
    for (final a in data.approvals) {
      add(a['requested_at'], 'Отправлена на приёмку', str(a['requested_by_name'], ''));
      if ('${a['decision']}' != 'pending') {
        final comment = str(a['comment'], '');
        add(a['decided_at'], '${decisionLabel(a['decision'])}${comment.isEmpty ? '' : ': «$comment»'}',
            str(a['approver_name'], ''));
      }
    }
    for (final p in mapList(e['photos'])) {
      final caption = str(p['caption'], '');
      add(p['created_at'], caption.isEmpty ? 'Добавлено фото' : 'Фото: «$caption»');
    }
    add(e['actual_end'], 'Закончили работы');
    if (events.isEmpty) return const [];
    events.sort((a, b) => b.$1.compareTo(a.$1));
    // Одинаковые подряд (несколько отправок на приёмку разом) — одной строкой.
    final unique = <(DateTime, String, String)>[];
    for (final ev in events) {
      if (unique.isNotEmpty && unique.last.$2 == ev.$2 && unique.last.$3 == ev.$3 &&
          unique.last.$1.difference(ev.$1).inMinutes.abs() < 1) {
        continue;
      }
      unique.add(ev);
    }
    return [
      const SectionTitle('История'),
      Card(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(
            children: [
              for (final (at, text, who) in unique)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SizedBox(
                        width: 92,
                        child: Text(dateTime(at.toIso8601String()).replaceFirst(', ', '\n'),
                            style: const TextStyle(fontSize: 12, color: Brand.muted)),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(text),
                            if (who.isNotEmpty) Text(who, style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    ];
  }

  // ---------- Действия ----------

  Widget? _actionsBar(_WorkData data) {
    final e = data.entry;
    final status = '${e['work_status']}';
    final hasApprovers = mapList(e['approvers_detail']).isNotEmpty;
    final completeLabel = hasApprovers ? 'На приёмку' : 'Завершить работу';
    Widget? secondary;
    Widget? primary;
    if (_myTurn(data)) {
      secondary = OutlinedButton(onPressed: () => _decide(false), child: const Text('Вернуть'));
      primary = FilledButton.icon(onPressed: () => _decide(true), icon: const Icon(Icons.check), label: const Text('Принять'));
    } else if (status == 'planned' || status == 'draft') {
      secondary = OutlinedButton.icon(onPressed: _addPhoto, icon: const Icon(Icons.add_a_photo_outlined), label: const Text('Фото'));
      primary = FilledButton.icon(onPressed: _start, icon: const Icon(Icons.play_arrow), label: const Text('В работу'));
    } else if (status == 'in_progress') {
      secondary = OutlinedButton(onPressed: _pause, child: const Text('Приостановить'));
      primary = FilledButton(onPressed: () => _complete(e, hasApprovers), child: Text(completeLabel));
    } else if (status == 'paused') {
      secondary = OutlinedButton(onPressed: () => _complete(e, hasApprovers), child: Text(hasApprovers ? 'На приёмку' : 'Завершить'));
      primary = FilledButton.icon(onPressed: _resume, icon: const Icon(Icons.play_arrow), label: const Text('В работу'));
    } else if (status != 'cancelled') {
      primary = FilledButton.icon(onPressed: _addPhoto, icon: const Icon(Icons.add_a_photo_outlined), label: const Text('Добавить фото'));
    }
    if (primary == null) return null;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
        child: Row(
          children: [
            if (secondary != null) ...[Expanded(child: secondary), const SizedBox(width: 10)],
            Expanded(child: primary),
          ],
        ),
      ),
    );
  }

  Future<void> _decide(bool approve) async {
    final api = _api;
    final Future<bool> action =
        approve ? acceptWork(context, api, _id, entry: _data?.entry) : returnWork(context, api, _id);
    if (await action) _reload();
  }

  Future<void> _start() async {
    if (!await confirm(context, title: 'Перевести работу в статус «В работе»?', action: 'В работу')) return;
    if (!mounted) return;
    final ok = await runAction(context, () => _api.patch('work-entries/$_id/', body: {'work_status': 'in_progress'}),
        success: 'Работа переведена в работу');
    if (ok) _reload();
  }

  Future<void> _pause() async {
    final reason = await askText(context,
        title: 'Приостановить работы', hint: 'Причина: чего ждём, что мешает', action: 'Приостановить', required: true);
    if (reason == null || !mounted) return;
    final ok = await runAction(context, () => _api.post('work-entries/$_id/pause/', body: {'reason': reason}),
        success: 'Работы приостановлены');
    if (ok) _reload();
  }

  Future<void> _resume() async {
    if (!await confirm(context, title: 'Возобновить работы?', text: 'Статус станет «В работе».', action: 'Возобновить')) return;
    if (!mounted) return;
    final ok = await runAction(context, () => _api.delete('work-entries/$_id/pause/'), success: 'Работы возобновлены');
    if (ok) _reload();
  }

  /// Как в вебе: есть принимающие — отправляем на приёмку, нет — завершаем
  /// (с субподрядчиком и суммой сервер сам заведёт заявку на выплату в кассу).
  Future<void> _complete(Map<String, dynamic> e, bool hasApprovers) async {
    if (hasApprovers) {
      final count = mapList(e['approvers_detail']).length;
      if (!await confirm(context,
          title: 'Отправить работу на приёмку?', text: 'Одобрить должны все назначенные ($count).', action: 'Отправить')) {
        return;
      }
      if (!mounted) return;
      final ok = await runAction(context, () => _api.post('work-entries/$_id/request-completion/'),
          success: 'Работа отправлена на приёмку');
      if (ok) _reload();
      return;
    }
    final paid = e['contractor'] != null && (toNum(e['contract_amount']) ?? 0) > 0;
    final barter = '${e['payment_mode']}'.contains('barter');
    final text = !paid
        ? 'Работа завершится без оформления выплаты через кассу.'
        : barter
            ? 'Режим «Бартер»: заявки на выплату не будет.'
            : 'В кассу уйдёт заявка на выплату субподрядчику за вычетом выданного аванса.';
    if (!await confirm(context, title: 'Завершить работу?', text: text, action: 'Завершить')) return;
    if (!mounted) return;
    Map<String, dynamic> result = const {};
    final ok = await runAction(context, () async => result = asMap(await _api.post('work-entries/$_id/complete/')));
    if (!ok || !mounted) return;
    toast(context,
        '${result['work_status']}' == 'pending_approval' ? 'Работа отправлена на приёмку' : 'Работа завершена');
    _reload();
  }

  Future<void> _addPhoto() async {
    final photos = await pickPhotos(context);
    if (photos.isEmpty || !mounted) return;
    final caption = await askText(context,
        title: photos.length == 1 ? 'Комментарий к фото' : 'Комментарий к ${photos.length} фото',
        hint: 'Необязательно: что на фото, какой участок',
        action: 'Загрузить');
    if (caption == null || !mounted) return;
    final ok = await runAction(context, () => uploadPhotos(_api, _id, photos, caption: caption),
        success: photos.length == 1 ? 'Фото добавлено' : 'Фото добавлены');
    if (ok) _reload();
  }

  Future<void> _menu(String action) async {
    switch (action) {
      case 'web':
        await WebScreen.open(context, '/building/work/$_id', 'Работа');
        if (mounted) _reload();
      case 'cancel':
        if (!await confirm(context,
            title: 'Отменить работу?', text: 'Статус станет «Отменено».', action: 'Отменить работу', danger: true)) {
          return;
        }
        if (!mounted) return;
        final ok = await runAction(context, () => _api.patch('work-entries/$_id/', body: {'work_status': 'cancelled'}),
            success: 'Работа отменена');
        if (ok) _reload();
      case 'delete':
        if (!await confirm(context,
            title: 'Удалить работу?', text: 'Пока по ней нет актов, оплат и выдач со склада.', action: 'Удалить', danger: true)) {
          return;
        }
        if (!mounted) return;
        final ok = await runAction(context, () => _api.delete('work-entries/$_id/'), success: 'Работа удалена');
        if (ok && mounted) Navigator.of(context).pop();
    }
  }
}
