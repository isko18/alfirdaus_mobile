import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'work_data.dart';
import 'work_field_logic.dart';
import 'work_remarks.dart';
import 'work_volume_form_screen.dart';

/// Вкладка «Объёмы» карточки работы: отчёты за день — что сделано, фото и три правила
/// с отметками. Пишет их тот, кто работу делает; принимающий отвечает замечаниями.
class WorkVolumesTab extends StatefulWidget {
  const WorkVolumesTab({
    super.key,
    required this.workId,
    required this.onLoaded,
    required this.onRemarksChanged,
    this.workTitle = '',
    this.closed = false,
  });
  final String workId;
  final String workTitle;

  /// Работа завершена или отменена — объясняем, почему кнопки «Добавить объём» нет.
  final bool closed;

  /// Данные пришли: хозяину нужно право добавлять (кнопка в нижней панели).
  final ValueChanged<VolumesData> onLoaded;

  /// Замечание к объёму добавили или закрыли — вкладка «Замечания» показывает их же.
  final VoidCallback onRemarksChanged;

  @override
  State<WorkVolumesTab> createState() => WorkVolumesTabState();
}

class WorkVolumesTabState extends State<WorkVolumesTab> {
  final _loader = GlobalKey<LoaderState<VolumesData>>();
  VolumesData? _data;

  Api get _api => AppScope.of(context).api;

  Future<void> reload() async => _loader.currentState?.reload();

  Future<VolumesData> _load() async {
    final data = VolumesData(await _api.get('work-entries/${widget.workId}/volumes/'));
    _data = data;
    if (mounted) widget.onLoaded(data);
    return data;
  }

  /// «Добавить объём» — кнопка живёт в нижней панели карточки работы.
  Future<void> add() async {
    final saved = await Navigator.of(context).push<bool>(MaterialPageRoute(
      builder: (_) => WorkVolumeFormScreen(
        workId: widget.workId,
        workTitle: widget.workTitle,
        rules: _data?.rules ?? const [],
      ),
    ));
    if (saved == true && mounted) reload();
  }

  void _remarksChanged() {
    reload();
    widget.onRemarksChanged();
  }

  Future<void> _remark(Map<String, dynamic> volume) async {
    final label = '${date(volume['date'])} · ${str(volume['name'], '')}';
    if (await addRemark(context, _api, widget.workId, volumeId: '${volume['id']}', volumeLabel: label)) {
      _remarksChanged();
    }
  }

  Future<void> _delete(Map<String, dynamic> volume) async {
    final ok = await confirm(context,
        title: 'Удалить объём?',
        text: '${date(volume['date'])} · ${str(volume['name'], '')}. Фото и замечания к нему тоже удалятся.',
        action: 'Удалить',
        danger: true);
    if (!ok || !mounted) return;
    final done = await runAction(context, () => _api.delete('work-volumes/${volume['id']}/'), success: 'Объём удалён');
    // Вместе с объёмом сервер убирает и его замечания.
    if (done) _remarksChanged();
  }

  @override
  Widget build(BuildContext context) {
    return Loader<VolumesData>(
      key: _loader,
      load: _load,
      builder: (context, data, reload) {
        return RefreshList(
          onRefresh: reload,
          empty: EmptyView(
            icon: Icons.fact_check_outlined,
            title: 'Объёмов пока нет',
            hint: data.canAdd
                ? 'В конце дня запишите, что сделали, — кнопкой «Добавить объём» внизу.'
                : widget.closed
                    ? 'Работа закрыта — объёмы по ней больше не добавляют.'
                    : 'Объём записывает тот, кто выполняет работу. Отчёты появятся здесь.',
          ),
          children: [
            if (data.rows.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
                child: Text(
                  'Записей: ${data.rows.length}'
                  '${data.canAdd ? '' : widget.closed ? ' · работа закрыта, новые не добавляют' : ' · добавляет тот, кто выполняет работу'}',
                  style: const TextStyle(color: Brand.muted, fontSize: 13),
                ),
              ),
              for (final volume in data.rows)
                _VolumeCard(
                  volume: volume,
                  onRemark: data.canAddRemark ? () => _remark(volume) : null,
                  onDelete: volume['can_delete'] == true ? () => _delete(volume) : null,
                  onRemarksChanged: _remarksChanged,
                ),
            ],
          ],
        );
      },
    );
  }
}

class _VolumeCard extends StatelessWidget {
  const _VolumeCard({required this.volume, required this.onRemarksChanged, this.onRemark, this.onDelete});
  final Map<String, dynamic> volume;
  final VoidCallback? onRemark;
  final VoidCallback? onDelete;
  final VoidCallback onRemarksChanged;

  @override
  Widget build(BuildContext context) {
    final amount = volumeAmount(volume);
    final note = str(volume['note'], '');
    final rules = volumeRules(volume);
    final photos = volumePhotos(volume);
    final author = volumeAuthor(volume);
    final remarks = mapList(volume['remarks']);
    final title = '${date(volume['date'])} · ${str(volume['name'], '')}';
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.event_outlined, size: 16, color: Brand.muted),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(date(volume['date']), style: const TextStyle(fontSize: 13, color: Brand.muted)),
                  ),
                  if (amount.isNotEmpty)
                    Flexible(
                      child: Text(amount,
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis),
                    ),
                ],
              ),
              const SizedBox(height: 6),
              Text(str(volume['name']), style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600)),
              if (note.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(note, style: const TextStyle(fontSize: 14)),
              ],
              if (rules.isNotEmpty) ...[
                const SizedBox(height: 10),
                for (final rule in rules) _RuleMark(label: str(rule['label'], ''), checked: rule['checked'] == true),
              ],
              if (photos.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (var i = 0; i < photos.length; i++)
                      GestureDetector(
                        onTap: () => openPhotos(context, photos, index: i, title: title),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: SizedBox(width: 72, height: 72, child: NetPhoto(photos[i], fit: BoxFit.cover)),
                        ),
                      ),
                  ],
                ),
              ],
              if (author.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(author, style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
              ],
              for (final remark in remarks) ...[
                const SizedBox(height: 8),
                RemarkView(remark: remark, showTarget: false, onChanged: onRemarksChanged),
              ],
              if (onRemark != null || onDelete != null) ...[
                const SizedBox(height: 4),
                Row(
                  children: [
                    if (onRemark != null)
                      TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Brand.action, visualDensity: VisualDensity.compact),
                        onPressed: onRemark,
                        icon: const Icon(Icons.rate_review_outlined, size: 18),
                        label: const Text('Замечание'),
                      ),
                    const Spacer(),
                    if (onDelete != null)
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: Brand.danger, visualDensity: VisualDensity.compact),
                        onPressed: onDelete,
                        child: const Text('Удалить'),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Правило объёма с отметкой: галочка — соблюдали, крестик — нет.
class _RuleMark extends StatelessWidget {
  const _RuleMark({required this.label, required this.checked});
  final String label;
  final bool checked;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(checked ? Icons.check_circle : Icons.cancel,
              size: 18, color: checked ? Brand.action : Brand.danger, semanticLabel: checked ? 'да' : 'нет'),
          const SizedBox(width: 8),
          Expanded(
            child: Text(label, style: TextStyle(fontSize: 13.5, color: checked ? Brand.graphite : Brand.muted)),
          ),
        ],
      ),
    );
  }
}

/// Картинка с сервера: токен в заголовке — только своему серверу, заглушка при ошибке.
class NetPhoto extends StatelessWidget {
  const NetPhoto(this.url, {super.key, this.fit});
  final String url;
  final BoxFit? fit;

  @override
  Widget build(BuildContext context) {
    final token = AppScope.of(context).session.accessToken;
    return Image.network(
      url,
      fit: fit,
      headers: token == null || !sameHostAsApi(url) ? null : {'Authorization': 'Bearer $token'},
      errorBuilder: (_, _, _) => Container(
        color: Brand.line,
        alignment: Alignment.center,
        child: const Icon(Icons.broken_image_outlined, color: Brand.muted),
      ),
    );
  }
}

/// Фото на весь экран: листаются, увеличиваются щипком.
void openPhotos(BuildContext context, List<String> urls, {int index = 0, String title = ''}) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (_) => Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(title, style: const TextStyle(color: Colors.white, fontSize: 16)),
      ),
      body: PageView(
        controller: PageController(initialPage: index),
        children: [
          for (final url in urls) InteractiveViewer(child: Center(child: NetPhoto(url))),
        ],
      ),
    ),
  ));
}
