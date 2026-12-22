import 'package:flutter/material.dart';

import '../../core/app_scope.dart';
import '../approvals/approvals_screen.dart';
import '../fleet/fleet_logic.dart';
import '../fleet/fleet_screen.dart';
import '../more/more_screen.dart';
import '../objects/objects_screen.dart';
import '../stock/stock_screen.dart';
import '../works/works_screen.dart';

/// Нижнее меню: то, что делают на объекте с телефона, — в родных экранах;
/// всё остальное — во вкладке «Ещё» (разделы веб-версии внутри приложения).
/// Водителю спецтехники и снабженцу топлива остальные разделы не открыты: у них «Спецтехника» и «Ещё».
class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _Tab {
  const _Tab(this.label, this.icon, this.selectedIcon, this.screen);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget screen;
}

const _fullTabs = <_Tab>[
  _Tab('Объекты', Icons.apartment_outlined, Icons.apartment, ObjectsScreen()),
  _Tab('Работы', Icons.construction_outlined, Icons.construction, WorksScreen()),
  _Tab('Согласования', Icons.task_alt_outlined, Icons.task_alt, ApprovalsScreen()),
  _Tab('Склад', Icons.warehouse_outlined, Icons.warehouse, StockScreen()),
  _Tab('Ещё', Icons.menu, Icons.menu_open, MoreScreen()),
];

const _driverTabs = <_Tab>[
  _Tab('Спецтехника', Icons.agriculture_outlined, Icons.agriculture, FleetScreen()),
  _Tab('Ещё', Icons.menu, Icons.menu_open, MoreScreen()),
];

class _ShellState extends State<Shell> {
  int _index = 0;
  final _visited = <int>{0};

  @override
  Widget build(BuildContext context) {
    final tabs = isDriverOnly(AppScope.of(context).session.profile) ? _driverTabs : _fullTabs;
    final index = _index < tabs.length ? _index : 0;
    return Scaffold(
      // Вкладки создаются при первом открытии и дальше живут: прокрутка и фильтры не сбрасываются.
      body: IndexedStack(
        index: index,
        children: [
          for (var i = 0; i < tabs.length; i++)
            _visited.contains(i) || i == index ? KeyedSubtree(key: ValueKey(tabs[i].label), child: tabs[i].screen) : const SizedBox.shrink(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        height: 64,
        onDestinationSelected: (i) => setState(() {
          _index = i;
          _visited.add(i);
        }),
        destinations: [
          for (final tab in tabs) NavigationDestination(icon: Icon(tab.icon), selectedIcon: Icon(tab.selectedIcon), label: tab.label),
        ],
      ),
    );
  }
}
