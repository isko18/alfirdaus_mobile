import 'package:flutter/material.dart';

/// Разделы веб-версии alfirdaus.buildos.kg — тот же состав и подписи, что в её меню.
/// Открываются внутри приложения; права проверяет сама страница.
class WebSection {
  const WebSection(this.label, this.path, this.icon);
  final String label;
  final String path;
  final IconData icon;
}

class WebGroup {
  const WebGroup(this.title, this.items);
  final String title;
  final List<WebSection> items;
}

const webGroups = <WebGroup>[
  WebGroup('Главная', [
    WebSection('Аналитика', '/building/tender/home', Icons.insights_outlined),
    WebSection('Мой кабинет', '/building/me', Icons.person_outline),
    WebSection('Задачи и планы', '/building/notification', Icons.event_note_outlined),
    WebSection('База знаний', '/building/knowledge', Icons.menu_book_outlined),
    WebSection('ИИ-помощник', '/building/ai-assistant', Icons.auto_awesome_outlined),
  ]),
  WebGroup('Тендеры', [
    WebSection('Мониторинг', '/building/tender/monitor', Icons.radar_outlined),
    WebSection('Тендерная воронка', '/building/tender/funnel', Icons.view_kanban_outlined),
    WebSection('Досье компании', '/building/tender/dossier', Icons.folder_copy_outlined),
    WebSection('Конкуренты', '/building/tender/competitors', Icons.groups_outlined),
    WebSection('Гарантии', '/building/tender/guarantees', Icons.verified_user_outlined),
  ]),
  WebGroup('Госконтракты и заказчики', [
    WebSection('Госконтракты', '/building/tender/contracts', Icons.receipt_long_outlined),
    WebSection('Заказчики', '/building/tender/customers', Icons.account_balance_outlined),
    WebSection('Долги заказчиков', '/building/tender/debt', Icons.payments_outlined),
    WebSection('Разъяснения и жалобы', '/building/tender/appeals', Icons.description_outlined),
    WebSection('Претензии и расторжения', '/building/tender/claims', Icons.gavel_outlined),
  ]),
  WebGroup('Объекты и строительство', [
    WebSection('Объекты', '/building/projects', Icons.apartment_outlined),
    WebSection('Сметы', '/building/work-stages', Icons.calculate_outlined),
    WebSection('График работ', '/building/schedule', Icons.view_timeline_outlined),
    WebSection('Строительные работы', '/building/work', Icons.construction_outlined),
    WebSection('Заявки на услуги', '/building/work/services', Icons.handyman_outlined),
    WebSection('Заявки на закуп', '/building/work/requests', Icons.playlist_add_outlined),
    WebSection('Чертежи и проекты', '/building/drawings', Icons.architecture_outlined),
    WebSection('Технадзор и приёмка', '/building/supervision', Icons.fact_check_outlined),
    WebSection('Охрана труда', '/building/safety', Icons.health_and_safety_outlined),
    WebSection('Мои приёмки', '/building/my-approvals', Icons.task_alt_outlined),
  ]),
  WebGroup('Снабжение и склад', [
    WebSection('Закупки', '/building/procurement', Icons.shopping_cart_outlined),
    WebSection('Склады', '/building/stock', Icons.warehouse_outlined),
    WebSection('Имущество и техника', '/building/assets', Icons.inventory_2_outlined),
    WebSection('Техника PRO', '/building/tender/equipment', Icons.local_shipping_outlined),
  ]),
  WebGroup('Контрагенты', [
    WebSection('Поставщики', '/building/clients/suppliers', Icons.store_outlined),
    WebSection('Субподрядчики', '/building/clients/contractors', Icons.engineering_outlined),
  ]),
  WebGroup('Касса и бухгалтерия', [
    WebSection('Касса', '/building/cash-register', Icons.point_of_sale_outlined),
    WebSection('Банк', '/building/money/bank', Icons.account_balance_wallet_outlined),
    WebSection('Платёжный календарь', '/building/money/calendar', Icons.calendar_month_outlined),
    WebSection('Подотчёт', '/building/money/advance', Icons.badge_outlined),
    WebSection('Взаимозачёты и остатки', '/building/money/offsets', Icons.compare_arrows_outlined),
    WebSection('Отчёты по деньгам', '/building/money/reports', Icons.bar_chart_outlined),
    WebSection('Взаиморасчёты', '/building/settlements', Icons.sync_alt_outlined),
    WebSection('Акты сверки', '/building/settlements/acts', Icons.rule_outlined),
    WebSection('Зарплата', '/building/salary', Icons.wallet_outlined),
  ]),
  WebGroup('Документы', [
    WebSection('Договоры', '/building/treaty', Icons.article_outlined),
    WebSection('Акты и авансы', '/building/documents', Icons.request_quote_outlined),
  ]),
  WebGroup('Команда', [
    // Здесь же — деньги сотрудников: карточки со счётом, выплатами и заявками на аванс.
    // Свои деньги сотрудник смотрит в родном экране «Мои деньги» (вкладка «Ещё»).
    WebSection('Сотрудники', '/building/employees', Icons.people_outline),
    WebSection('Отделы и бригады', '/building/departments', Icons.workspaces_outline),
    WebSection('Права в тендерах', '/building/tender/access', Icons.admin_panel_settings_outlined),
    WebSection('Настройки', '/building/settings', Icons.settings_outlined),
  ]),
];
