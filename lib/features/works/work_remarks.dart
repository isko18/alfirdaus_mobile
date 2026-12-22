import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import 'work_field_logic.dart';

/// Замечания по работе: вкладка карточки и блок замечания, общий с карточкой объёма.
/// Пишет и закрывает замечания принимающая сторона — что кому можно, говорит сервер
/// (`can_add`, `can_fix`, `can_edit`), свои правила здесь не заводим.

/// Написать замечание — к работе или к объёму ([volumeId]). true — замечание ушло.
Future<bool> addRemark(BuildContext context, Api api, String workId, {String? volumeId, String? volumeLabel}) async {
  final text = await askText(
    context,
    title: volumeId == null ? 'Замечание к работе' : 'Замечание к объёму',
    hint: volumeLabel == null || volumeLabel.isEmpty
        ? 'Что не так и что нужно исправить'
        : '$volumeLabel — что не так и что нужно исправить',
    action: 'Добавить замечание',
    required: true,
  );
  if (text == null || !context.mounted) return false;
  return runAction(
    context,
    () => api.post('work-entries/$workId/remarks/', body: remarkBody(text, volumeId: volumeId)),
    success: 'Замечание добавлено',
  );
}

/// Отметить замечание исправленным или открыть снова.
Future<bool> setRemarkFixed(BuildContext context, Api api, Map<String, dynamic> remark, {required bool fixed}) async {
  final ok = await confirm(
    context,
    title: fixed ? 'Замечание исправлено?' : 'Открыть замечание снова?',
    text: '«${remark['text']}»',
    action: fixed ? 'Исправлено' : 'Открыть',
  );
  if (!ok || !context.mounted) return false;
  return runAction(
    context,
    () => api.patch('work-remarks/${remark['id']}/', body: remarkStatusBody(fixed: fixed)),
    success: fixed ? 'Замечание отмечено исправленным' : 'Замечание снова открыто',
  );
}

Future<bool> deleteRemark(BuildContext context, Api api, Map<String, dynamic> remark) async {
  final ok = await confirm(context,
      title: 'Удалить замечание?', text: '«${remark['text']}»', action: 'Удалить', danger: true);
  if (!ok || !context.mounted) return false;
  return runAction(context, () => api.delete('work-remarks/${remark['id']}/'), success: 'Замечание удалено');
}

/// Одно замечание: к чему оно, статус, текст, кто написал и кнопки по правам.
/// [onChanged] зовём после любого удачного действия — список перечитывает хозяин.
class RemarkView extends StatelessWidget {
  const RemarkView({super.key, required this.remark, required this.onChanged, this.showTarget = true});
  final Map<String, dynamic> remark;
  final VoidCallback onChanged;

  /// В карточке объёма и так ясно, к чему замечание, — подпись «К объёму…» не нужна.
  final bool showTarget;

  @override
  Widget build(BuildContext context) {
    final api = AppScope.of(context).api;
    final open = remarkOpen(remark);
    final meta = remarkMeta(remark);
    final canFix = remarkCanFix(remark);
    final canReopen = remark['can_fix'] == true && !open;
    final canDelete = remark['can_edit'] == true;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: open ? Brand.dangerSoft : const Color(0xFFF6F4EE),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(showTarget ? remarkTarget(remark) : 'Замечание',
                    style: const TextStyle(fontSize: 12.5, color: Brand.muted, fontWeight: FontWeight.w600)),
              ),
              const SizedBox(width: 8),
              StatusChip(remarkStatusLabel(remark), tone: remarkTone(remark)),
            ],
          ),
          const SizedBox(height: 6),
          Text('${remark['text'] ?? ''}', style: const TextStyle(fontSize: 14.5)),
          if (meta.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(meta, style: const TextStyle(fontSize: 12.5, color: Brand.muted)),
          ],
          if (canFix || canReopen || canDelete) ...[
            const SizedBox(height: 4),
            Row(
              children: [
                if (canFix)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        style: TextButton.styleFrom(foregroundColor: Brand.action, visualDensity: VisualDensity.compact),
                        onPressed: () async {
                          if (await setRemarkFixed(context, api, remark, fixed: true)) onChanged();
                        },
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('Отметить исправленным'),
                      ),
                    ),
                  )
                else if (canReopen)
                  Expanded(
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton(
                        style: TextButton.styleFrom(foregroundColor: Brand.graphite, visualDensity: VisualDensity.compact),
                        onPressed: () async {
                          if (await setRemarkFixed(context, api, remark, fixed: false)) onChanged();
                        },
                        child: const Text('Открыть снова'),
                      ),
                    ),
                  )
                else
                  const Spacer(),
                if (canDelete)
                  IconButton(
                    tooltip: 'Удалить замечание',
                    visualDensity: VisualDensity.compact,
                    onPressed: () async {
                      if (await deleteRemark(context, api, remark)) onChanged();
                    },
                    icon: const Icon(Icons.delete_outline, color: Brand.muted, size: 20),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// Вкладка «Замечания» карточки работы: все замечания — и к работе, и к её объёмам.
class WorkRemarksTab extends StatefulWidget {
  const WorkRemarksTab({super.key, required this.workId, required this.onLoaded, required this.onChanged});
  final String workId;

  /// Данные пришли: хозяину нужны число открытых (значок на вкладке) и право добавлять.
  final ValueChanged<RemarksData> onLoaded;

  /// Замечание добавили, закрыли или удалили — карточки объёмов показывают их же.
  final VoidCallback onChanged;

  @override
  State<WorkRemarksTab> createState() => WorkRemarksTabState();
}

class WorkRemarksTabState extends State<WorkRemarksTab> {
  final _loader = GlobalKey<LoaderState<RemarksData>>();

  Api get _api => AppScope.of(context).api;

  Future<void> reload() async => _loader.currentState?.reload();

  void _changed() {
    reload();
    widget.onChanged();
  }

  /// «Добавить замечание» — кнопка живёт в нижней панели карточки работы.
  Future<void> add() async {
    if (await addRemark(context, _api, widget.workId)) _changed();
  }

  Future<RemarksData> _load() async {
    final data = RemarksData(await _api.get('work-entries/${widget.workId}/remarks/'));
    if (mounted) widget.onLoaded(data);
    return data;
  }

  @override
  Widget build(BuildContext context) {
    return Loader<RemarksData>(
      key: _loader,
      load: _load,
      builder: (context, data, reload) {
        // Сначала то, что ещё не устранено; внутри — свежие сверху.
        final rows = [...data.rows.reversed.where(remarkOpen), ...data.rows.reversed.where((r) => !remarkOpen(r))];
        return RefreshList(
          onRefresh: reload,
          empty: EmptyView(
            icon: Icons.rate_review_outlined,
            title: 'Замечаний нет',
            hint: data.canAdd
                ? 'Есть что исправить — напишите кнопкой «Добавить замечание» внизу.'
                : 'Замечания пишет тот, кто принимает работу. Они появятся здесь.',
          ),
          children: [
            if (rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(2, 4, 2, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text('Замечаний: ${rows.length}', style: const TextStyle(color: Brand.muted, fontSize: 13)),
                    ),
                    data.openCount > 0
                        ? StatusChip('не устранено: ${data.openCount}', tone: Tone.danger)
                        : const StatusChip('все устранены', tone: Tone.good),
                  ],
                ),
              ),
            for (final remark in rows)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: RemarkView(remark: remark, onChanged: _changed),
              ),
          ],
        );
      },
    );
  }
}
