/// Куда ведёт уведомление — тот же разбор, что `notificationLink` веб-версии
/// (entities/building/lib/notificationLink.ts). `null` — открывать нечего
/// (доступ к записи отозван или вид без раздела).
String? notificationLink(Map<String, dynamic> note, {bool fullProcurement = true}) {
  final rawId = note['target_id'];
  if (rawId == null || '$rawId'.isEmpty) return null;
  final id = '$rawId';
  final section = '${note['target_section'] ?? ''}';
  switch ('${note['target_type'] ?? ''}') {
    case 'work_entry':
      return '/building/work/$id';
    // Деньги сотрудника: новая заявка на аванс — руководителю в карточку сотрудника;
    // решение по заявке — сотруднику в «Мои деньги» (в приложении это родной экран,
    // см. [opensMyMoney]; адрес — на случай, если его откроют в веб-разделе).
    case 'employee_money':
      return '/building/employees/$id?tab=requests';
    case 'my_money':
      return '/building/me/money?tab=requests';
    case 'contractor':
      return '/building/clients/contractors/$id';
    case 'overpay_confirmation':
    case 'request_approval':
      return '/building/my-approvals';
    case 'crm_deal':
      return '/building/crm?deal=$id';
    case 'client':
      return '/building/clients/$id?tab=feedback';
    case 'contractors_overpaid':
      return '/building/contractors?overpaid=1';
    case 'work_document':
      return '/building/work-documents/$id';
    case 'work_doc_routes':
      return '/building/work-documents/routes?complex=$id';
    case 'tender_dossier':
      return '/building/tender/dossier?status=expiring';
    case 'tender_appeal':
      return '/building/tender/appeals';
    case 'tender':
      return '/building/tender/card/$id';
    case 'tender_contract':
      return '/building/tender/contract/$id';
    case 'tender_debt':
      return '/building/tender/debt';
    case 'tender_guarantee':
      return '/building/tender/guarantees';
    case 'tender_claim':
      return '/building/tender/claims?open=$id';
    case 'task':
      return '/building/notification/$id';
    case 'meeting':
      return '/building/notification/meetings/$id';
    case 'plan':
      return '/building/notification/plans/$id';
    case 'procurement':
      return fullProcurement ? '/building/procurement/$id' : '/building/work/requests/$id';
    case 'warehouse_transfer':
      return '/building/stock?tab=incoming&transfer=$id';
    case 'warehouse_document':
      return '/building/stock?doc=$id';
    case 'warehouse_inventory':
      return '/building/stock?tab=inventory&inventory=$id';
    case 'warehouse_issue':
      return '/building/stock?tab=holders';
    case 'warehouse':
      return '/building/stock?warehouse=$id&manage=1';
    case 'warehouse_request':
      return '/building/stock?tab=requests&request=$id';
    case 'service_request':
      return '/building/work/services/$id';
    case 'content_plan':
      return '/building/marketing/$id';
    case 'supervision_note':
      return '/building/supervision/notes/$id${section == 'discussion' ? '?focus=discussion' : ''}';
    case 'supervision_inspection':
      return '/building/supervision/inspections/$id';
    case 'safety_assignment':
      return section == 'question' ? '/building/safety/assignments/$id' : '/building/me/instructions';
    case 'safety_briefing':
    case 'safety_ppe':
      return '/building/me/instructions';
    case 'safety_instruction':
      return '/building/safety/instructions/$id';
    case 'safety_violation':
      return '/building/safety/violations/$id${section == 'discussion' ? '?focus=discussion' : ''}';
    case 'safety_check':
      return '/building/safety/checks/$id';
    case 'safety_restriction':
      return '/building/safety?tab=field&filter=restrictions';
    case 'safety_report':
      return '/building/safety/reports/$id';
    case 'safety_permit':
      return section == 'review' ? '/building/safety?tab=permits&filter=review' : '/building/me/instructions';
    case 'reconciliation_statement':
      return '/building/settlements/acts/$id';
    default:
      return null;
  }
}

/// Уведомление о решении по заявке на аванс ведёт в родной экран «Мои деньги».
bool opensMyMoney(Map<String, dynamic> note) => '${note['target_type'] ?? ''}' == 'my_money';
