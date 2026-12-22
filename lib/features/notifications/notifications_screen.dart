import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../money/my_money_screen.dart';
import '../web/web_screen.dart';
import 'notification_link.dart';

/// Уведомления — как раздел /building/notifications веб-версии: список, непрочитанные
/// выделены, «Только непрочитанные», «Прочитать все». Тап отмечает прочитанным и
/// открывает связанный раздел веб-версии (если у уведомления есть ссылка).
class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key});

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  final _rows = <Map<String, dynamic>>[];
  bool _onlyUnread = false;
  bool _loading = true;
  bool _loadingMore = false;
  Object? _error;
  int _page = 1;
  bool _hasMore = false;
  int _unread = 0;
  bool _started = false;

  Api get _api => AppScope.of(context).api;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_started) {
      _started = true;
      _load();
    }
  }

  Future<void> _load() async {
    if (!_loading || _error != null) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final results = await Future.wait([
        _api.get('notifications/', query: {'page': 1, if (_onlyUnread) 'is_read': 'false'}),
        _api.get('notifications/unread-count/'),
      ]);
      if (!mounted) return;
      final page = results[0];
      setState(() {
        _rows
          ..clear()
          ..addAll(asList(page));
        _page = 1;
        _hasMore = page is Map && page['next'] != null;
        _unread = toNum(asMap(results[1])['unread'])?.round() ?? 0;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error;
        _loading = false;
      });
    }
  }

  Future<void> _more() async {
    setState(() => _loadingMore = true);
    try {
      final page = await _api.get('notifications/', query: {'page': _page + 1, if (_onlyUnread) 'is_read': 'false'});
      if (!mounted) return;
      setState(() {
        _rows.addAll(asList(page));
        _page += 1;
        _hasMore = page is Map && page['next'] != null;
      });
    } catch (error) {
      if (mounted) toast(context, '$error', error: true);
    } finally {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  bool get _fullProcurement {
    final session = AppScope.of(context).session;
    return session.isOwnerLike || session.flag('can_view_building_procurement');
  }

  Future<void> _open(Map<String, dynamic> note) async {
    if (note['is_read'] != true) {
      // Отметка — в фоне: открыть раздел важнее, ошибка отметки не мешает.
      setState(() {
        note['is_read'] = true;
        if (_unread > 0) _unread -= 1;
        if (_onlyUnread) _rows.remove(note);
      });
      _api.post('notifications/${note['id']}/read/').catchError((_) => null);
    }
    if (opensMyMoney(note)) {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const MyMoneyScreen(tab: 'requests')));
      return;
    }
    final link = notificationLink(note, fullProcurement: _fullProcurement);
    if (link == null) return;
    await WebScreen.open(context, link, str(note['title'], 'Уведомление'));
  }

  Future<void> _readAll() async {
    final ok = await runAction(context, () => _api.post('notifications/read-all/'), success: 'Все уведомления прочитаны');
    if (ok) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Уведомления')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('Все'),
                  selected: !_onlyUnread,
                  onSelected: (_) {
                    if (!_onlyUnread) return;
                    setState(() => _onlyUnread = false);
                    _load();
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: Text(_unread > 0 ? 'Непрочитанные · $_unread' : 'Непрочитанные'),
                  selected: _onlyUnread,
                  onSelected: (_) {
                    if (_onlyUnread) return;
                    setState(() => _onlyUnread = true);
                    _load();
                  },
                ),
              ],
            ),
          ),
          Expanded(child: _body()),
        ],
      ),
      bottomNavigationBar: _unread > 0
          ? SafeArea(
              minimum: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton.icon(
                onPressed: _readAll,
                icon: const Icon(Icons.done_all),
                label: const Text('Прочитать все'),
              ),
            )
          : null,
    );
  }

  Widget _body() {
    if (_loading && _rows.isEmpty) return const LoadingView();
    if (_error != null && _rows.isEmpty) {
      return ErrorView(
        message: '$_error',
        onRetry: _load,
        forbidden: _error is ApiException && (_error as ApiException).isForbidden,
      );
    }
    return RefreshList(
      onRefresh: _load,
      empty: EmptyView(
        icon: Icons.notifications_none,
        title: _onlyUnread ? 'Непрочитанных нет' : 'Уведомлений нет',
        hint: _onlyUnread
            ? 'Все уведомления прочитаны. Старые — во вкладке «Все».'
            : 'Сюда придут поручения, заявки и согласования, которые касаются вас.',
      ),
      children: [
        for (final note in _rows) _NoteCard(note: note, onTap: () => _open(note)),
        if (_hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: OutlinedButton(
              onPressed: _loadingMore ? null : _more,
              child: Text(_loadingMore ? 'Загрузка…' : 'Показать ещё'),
            ),
          ),
      ],
    );
  }
}

Tone _kindTone(String kind) => switch (kind) {
      'approval_requested' || 'procurement_assigned' => Tone.gold,
      'approval_rejected' => Tone.danger,
      'work_completed' => Tone.good,
      'material_request' || 'service_request' => Tone.warning,
      _ => Tone.neutral,
    };

class _NoteCard extends StatelessWidget {
  const _NoteCard({required this.note, required this.onTap});
  final Map<String, dynamic> note;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final unread = note['is_read'] != true;
    final kind = '${note['kind'] ?? ''}';
    // У некоторых видов сервер отдаёт код вместо подписи («tender_monitor») — его не показываем.
    final rawLabel = str(note['kind_display'], '');
    final kindLabel = rawLabel == kind || RegExp(r'^[a-z_]+$').hasMatch(rawLabel) ? '' : rawLabel;
    final actor = str(note['actor_name'], '');
    final body = str(note['body'], '');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        color: unread ? Brand.greenSoft : null,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (kindLabel.isNotEmpty) ...[
                        StatusChip(kindLabel, tone: _kindTone(kind)),
                        const SizedBox(height: 8),
                      ],
                      Text(
                        str(note['title']),
                        style: TextStyle(fontSize: 15, fontWeight: unread ? FontWeight.w700 : FontWeight.w600),
                      ),
                      if (body.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(body, style: const TextStyle(fontSize: 13.5, color: Brand.graphite)),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        [if (actor.isNotEmpty) actor, dateTime(note['created_at'])].join(' · '),
                        style: const TextStyle(fontSize: 12, color: Brand.muted),
                      ),
                    ],
                  ),
                ),
                if (unread)
                  Container(
                    margin: const EdgeInsets.only(left: 10, top: 6),
                    width: 9,
                    height: 9,
                    decoration: const BoxDecoration(color: Brand.action, shape: BoxShape.circle),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
