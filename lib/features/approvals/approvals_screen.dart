import 'package:flutter/material.dart';

import '../../core/api.dart';
import '../../core/app_scope.dart';
import '../../core/format.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../web/web_screen.dart';
import 'approvals_data.dart';
import 'cash_decision_screen.dart';
import 'procurement_decision_screen.dart';
import 'queue_detail_screen.dart';

/// «Согласования»: всё, что ждёт решения человека, в одном месте — закупки на одобрении,
/// оплата закупок в кассе, заявки мастеров, акты и авансы, приёмка работ, переплаты
/// подрядчикам и входящие заявки на услуги. Ручки и права — как на веб-странице
/// «Мои приёмки» и во вкладке кассы «Закупки на согласовании».
class ApprovalsScreen extends StatefulWidget {
  const ApprovalsScreen({super.key});

  @override
  State<ApprovalsScreen> createState() => _ApprovalsScreenState();
}

/// Итог загрузки одной очереди: закрыта по правам, ошибка или строки.
class _QueueState {
  const _QueueState({this.entries = const [], this.forbidden = false, this.error});
  final List<ApprovalEntry> entries;
  final bool forbidden;
  final String? error;
}

class _ApprovalsScreenState extends State<ApprovalsScreen> {
  Map<Queue, _QueueState> _queues = {};
  bool _loading = true;
  bool _started = false;
  Queue? _filter;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _load();
  }

  Future<_QueueState> _fetch(Future<dynamic> Function() call, List<ApprovalEntry> Function(dynamic) parse) async {
    try {
      return _QueueState(entries: parse(await call()));
    } on ApiException catch (error) {
      // Нет права или ручки (404) — очередь просто не показываем, как веб прячет пустые панели.
      if (error.isForbidden || error.status == 404) return const _QueueState(forbidden: true);
      return _QueueState(error: error.message);
    } catch (error) {
      return _QueueState(error: '$error');
    }
  }

  Future<void> _load() async {
    final scope = AppScope.of(context);
    final api = scope.api;
    final session = scope.session;
    final canCash = session.isOwnerLike || session.flag('can_view_building_cash_register');
    final results = await Future.wait([
      _fetch(() => api.get('procurements/approvals/my/', query: {'page_size': 100}), parseProcurementApprovals),
      canCash
          ? _fetch(() => api.get('cash/procurements/pending/'), parseCashProcurements)
          : Future.value(const _QueueState(forbidden: true)),
      _fetch(() => api.get('request-approvals/mine/'), parseRequestApprovals),
      _fetch(() => api.get('work-documents/my-approvals/'), parseWorkDocuments),
      _fetch(() => api.get('my-approvals/'), parseWorkApprovals),
      _fetch(() => api.get('overpay-confirmations/'), parseOverpay),
      _fetch(() => api.get('service-requests/', query: {'box': 'inbox', 'page_size': 100}), parseServiceRequests),
    ]);
    if (!mounted) return;
    setState(() {
      _queues = {for (var i = 0; i < Queue.values.length; i++) Queue.values[i]: results[i]};
      _loading = false;
      if (_filter != null && (_queues[_filter]?.forbidden ?? true)) _filter = null;
    });
  }

  Future<void> _open(ApprovalEntry entry) async {
    final Widget screen = switch (entry.queue) {
      Queue.procurement => ProcurementDecisionScreen(procurementId: entry.id),
      Queue.cash => CashDecisionScreen(procurement: entry.raw),
      _ => QueueDetailScreen(entry: entry),
    };
    final changed = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => screen));
    if (changed == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Согласования')),
      body: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading && _queues.isEmpty) return const LoadingView();
    final available = Queue.values.where((q) => !(_queues[q]?.forbidden ?? true)).toList();
    final errors = available.where((q) => _queues[q]?.error != null).toList();
    if (available.isNotEmpty && errors.length == available.length) {
      return ErrorView(message: _queues[errors.first]!.error!, onRetry: _load);
    }
    final total = available.fold<int>(0, (sum, q) => sum + _queues[q]!.entries.length);
    final shown = _filter == null ? available : [_filter!];
    final session = AppScope.of(context).session;
    final canCash = session.isOwnerLike || session.flag('can_view_building_cash_register');

    final children = <Widget>[
      if (available.isNotEmpty) _chips(available, total),
      for (final q in errors)
        if (shown.contains(q))
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: RowCard(
              leading: const Icon(Icons.cloud_off_outlined, color: Brand.danger),
              title: 'Не загрузилось: ${q.label}',
              subtitle: _queues[q]!.error,
              trailing: const Icon(Icons.refresh, color: Brand.muted),
              onTap: _load,
            ),
          ),
    ];

    final visible = [for (final q in shown) ...?_queues[q]?.entries];
    if (visible.isEmpty) {
      children.add(EmptyView(
        icon: Icons.task_alt,
        title: 'Всё согласовано',
        hint: _filter == null
            ? 'Новые заявки, акты и оплаты появятся здесь. Потяните вниз, чтобы обновить.'
            : 'В очереди «${_filter!.label}» ничего не ждёт решения.',
      ));
    } else {
      for (final q in shown) {
        final entries = _queues[q]?.entries ?? const [];
        if (entries.isEmpty) continue;
        children.add(SectionTitle(q.title, trailing: Text('${entries.length}', style: const TextStyle(color: Brand.muted))));
        if (q == Queue.cash) children.add(_cashTotal(entries));
        children.addAll(entries.map(_card));
      }
    }

    // Чего нет в родных экранах — в полной версии, теми же адресами, что веб.
    children
      ..add(const SectionTitle('В полной версии'))
      ..add(RowCard(
        leading: const Icon(Icons.task_alt_outlined, color: Brand.action),
        title: 'Мои приёмки',
        subtitle: 'Объёмы по позициям работ, поручения по закупкам',
        trailing: const Icon(Icons.open_in_new, size: 18, color: Brand.muted),
        onTap: () => WebScreen.open(context, '/building/my-approvals', 'Мои приёмки'),
      ));
    if (canCash) {
      children.add(RowCard(
        leading: const Icon(Icons.point_of_sale_outlined, color: Brand.action),
        title: 'Заявки в кассу и авансы',
        subtitle: 'Выплаты подрядчикам, взносы, авансы по зарплате',
        trailing: const Icon(Icons.open_in_new, size: 18, color: Brand.muted),
        onTap: () => WebScreen.open(context, '/building/cash-register', 'Касса'),
      ));
    }

    return RefreshList(onRefresh: _load, children: children);
  }

  Widget _chips(List<Queue> available, int total) {
    Widget chip(String label, int count, bool selected, VoidCallback onTap) => Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ChoiceChip(
            label: Text(count > 0 ? '$label · $count' : label),
            selected: selected,
            showCheckmark: false,
            onSelected: (_) => onTap(),
            selectedColor: Brand.greenSoft,
            backgroundColor: Brand.surface,
            side: BorderSide(color: selected ? Brand.action : Brand.line),
            shape: const StadiumBorder(),
            labelStyle: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected ? Brand.action : (count > 0 ? Brand.graphite : Brand.muted),
            ),
          ),
        );
    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          chip('Все', total, _filter == null, () => setState(() => _filter = null)),
          for (final q in available)
            chip(q.label, _queues[q]!.entries.length, _filter == q, () => setState(() => _filter = _filter == q ? null : q)),
        ],
      ),
    );
  }

  /// Итог кассы: сколько закупок и сколько денег к выдаче — как подвал вкладки веба.
  Widget _cashTotal(List<ApprovalEntry> entries) {
    final payable = entries.fold<double>(0, (sum, e) => sum + (e.amount ?? 0));
    final waiting = entries.where((e) => bankOrderOf(e.raw) != null).length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: TileGrid(children: [
        StatTile(label: 'К оплате', value: moneyShort(payable), tone: Tone.gold, hint: '${entries.length} закуп.'),
        StatTile(
          label: 'Ждут выписки',
          value: '$waiting',
          tone: waiting > 0 ? Tone.info : Tone.neutral,
          hint: waiting > 0 ? 'платёжки в банке' : 'платёжек нет',
        ),
      ]),
    );
  }

  Widget _card(ApprovalEntry entry) {
    return RowCard(
      title: entry.title,
      subtitle: entry.subtitle,
      trailing: entry.amount == null
          ? const Icon(Icons.chevron_right, color: Brand.muted)
          : Text(money(entry.amount), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
      bottom: entry.badge == null
          ? null
          : Row(children: [Flexible(child: StatusChip(entry.badge!, tone: entry.badgeTone))]),
      onTap: () => _open(entry),
    );
  }
}
