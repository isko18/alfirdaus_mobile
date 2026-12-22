import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../../core/theme.dart';
import '../../core/widgets.dart';
import '../fleet/fleet_logic.dart';
import '../fleet/fleet_screen.dart';
import '../money/my_money_screen.dart';
import '../notifications/notifications_screen.dart';
import '../tasks/tasks_screen.dart';
import '../web/web_screen.dart';
import 'sections.dart';

/// «Ещё»: профиль, мои деньги, уведомления, задачи и все разделы веб-версии.
class MoreScreen extends StatefulWidget {
  const MoreScreen({super.key});

  @override
  State<MoreScreen> createState() => _MoreScreenState();
}

class _MoreScreenState extends State<MoreScreen> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final session = AppScope.of(context).session;
    final q = _query.trim().toLowerCase();
    final groups = webGroups
        .map((g) => WebGroup(g.title, g.items.where((s) => q.isEmpty || s.label.toLowerCase().contains(q)).toList()))
        .where((g) => g.items.isNotEmpty)
        .toList();

    return Scaffold(
      appBar: AppBar(title: const Text('Ещё')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              leading: CircleAvatar(
                backgroundColor: Brand.greenSoft,
                foregroundColor: Brand.action,
                child: Text(session.displayName.isEmpty ? '?' : session.displayName[0].toUpperCase()),
              ),
              title: Text(session.displayName, style: const TextStyle(fontWeight: FontWeight.w600)),
              subtitle: Text([
                '${session.profile['construction_role_display'] ?? ''}',
                session.companyName,
              ].where((s) => s.isNotEmpty).join(' · ')),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Column(children: [
              // Свои деньги открыты каждому сотруднику, поэтому пункт первый и без проверки прав.
              ListTile(
                leading: const Icon(Icons.account_balance_wallet_outlined, color: Brand.action),
                title: const Text('Мои деньги'),
                subtitle: const Text('Счёт, зарплата, расходы и заявки на аванс'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const MyMoneyScreen())),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.notifications_none, color: Brand.action),
                title: const Text('Уведомления'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const NotificationsScreen())),
              ),
              const Divider(),
              ListTile(
                leading: const Icon(Icons.checklist, color: Brand.action),
                title: const Text('Мои задачи'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const TasksScreen())),
              ),
              if (canUseFleet(session.profile) && !isDriverOnly(session.profile)) ...[
                const Divider(),
                ListTile(
                  leading: const Icon(Icons.agriculture_outlined, color: Brand.action),
                  title: const Text('Спецтехника'),
                  subtitle: const Text('Техника, отчёты, приёмка, топливо, сводка'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const FleetScreen())),
                ),
              ],
            ]),
          ),
          const SectionTitle('Все разделы'),
          TextField(
            onChanged: (value) => setState(() => _query = value),
            decoration: const InputDecoration(hintText: 'Найти раздел', prefixIcon: Icon(Icons.search), isDense: true),
          ),
          for (final group in groups) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 16, 4, 6),
              child: Text(group.title.toUpperCase(),
                  style: const TextStyle(fontSize: 11.5, letterSpacing: .6, fontWeight: FontWeight.w700, color: Brand.muted)),
            ),
            Card(
              child: Column(
                children: [
                  for (var i = 0; i < group.items.length; i++) ...[
                    if (i > 0) const Divider(indent: 56),
                    ListTile(
                      dense: true,
                      leading: Icon(group.items[i].icon, color: Brand.graphite),
                      title: Text(group.items[i].label, style: const TextStyle(fontSize: 15)),
                      trailing: const Icon(Icons.chevron_right, size: 20),
                      onTap: () => WebScreen.open(context, group.items[i].path, group.items[i].label),
                    ),
                  ],
                ],
              ),
            ),
          ],
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: () async {
              if (await confirm(context, title: 'Выйти из аккаунта?', action: 'Выйти')) {
                await session.logout();
              }
            },
            icon: const Icon(Icons.logout, color: Brand.danger),
            label: const Text('Выйти', style: TextStyle(color: Brand.danger)),
          ),
        ],
      ),
    );
  }
}
