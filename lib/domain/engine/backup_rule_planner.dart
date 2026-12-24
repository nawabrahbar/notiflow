import '../models/managed_app.dart';
import '../models/rule_template.dart';
import '../models/schedule_rule.dart';

enum BackupRuleMode { merge, replace }

String backupAppKey(ManagedApp app) => app.userId == 0
    ? app.packageName.trim().toLowerCase()
    : '${app.packageName.trim().toLowerCase()}#${app.userId}';

class BackupRulePlan {
  const BackupRulePlan({
    required this.apps,
    required this.rules,
    required this.templates,
    required this.skippedRuleIds,
    required this.skippedTemplateIds,
  });

  final List<ManagedApp> apps;
  final List<ScheduleRule> rules;
  final List<RuleTemplate> templates;
  final List<String> skippedRuleIds;
  final List<String> skippedTemplateIds;
}

/// Plans rule changes without modifying the repository or writing data.
///
/// Package names and mapped destination profiles identify apps. The caller must pass only apps
/// explicitly selected for import; an empty selection selects nothing.
BackupRulePlan planBackupRules({
  required List<ManagedApp> existingApps,
  required List<ScheduleRule> existingRules,
  required List<RuleTemplate> existingTemplates,
  required List<ManagedApp> incomingApps,
  required List<ScheduleRule> incomingRules,
  required List<RuleTemplate> incomingTemplates,
  required Set<String> selectedPackages,
  required BackupRuleMode mode,
}) {
  String packageKey(String package) => package.trim().toLowerCase();
  final selected = selectedPackages.map(packageKey).toSet();
  final apps = [...existingApps];
  final rules = [...existingRules];
  final templates = [...existingTemplates];
  final skippedRules = <String>[];
  final skippedTemplates = <String>[];
  final incomingIds = <String>{};
  final incomingPackages = <String>{};
  final appMap = <String, String>{};

  for (final app in incomingApps) {
    final package = backupAppKey(app);
    if (package.isEmpty ||
        !incomingIds.add(app.id) ||
        !incomingPackages.add(package)) {
      throw const FormatException('Backup contains duplicate or invalid apps.');
    }
    if (!selected.contains(package)) continue;
    final existing = apps
        .where((item) => backupAppKey(item) == package)
        .firstOrNull;
    if (existing != null) {
      appMap[app.id] = existing.id;
    } else {
      if (apps.any((item) => item.id == app.id)) {
        throw const FormatException(
          'Backup app ID conflicts with another app.',
        );
      }
      apps.add(app);
      appMap[app.id] = app.id;
    }
  }

  if (mode == BackupRuleMode.replace) {
    final selectedLocalIds = appMap.values.toSet();
    rules.removeWhere((rule) => selectedLocalIds.contains(rule.appId));
  }

  for (final rule in incomingRules) {
    if (!incomingIds.contains(rule.appId)) {
      throw const FormatException('Backup contains a rule without its app.');
    }
    final targetId = appMap[rule.appId];
    if (targetId == null) continue;
    final duplicateId = rules.any((existing) => existing.id == rule.id);
    final overlap = rules.any(
      (existing) =>
          existing.appId == targetId && backupRulesOverlap(existing, rule),
    );
    if (duplicateId || (mode == BackupRuleMode.merge && overlap)) {
      skippedRules.add(rule.id);
      continue;
    }
    rules.add(rule.copyWith(appId: targetId));
  }

  for (final template in incomingTemplates) {
    final duplicate = templates.any(
      (existing) =>
          existing.id == template.id ||
          existing.name.trim().toLowerCase() ==
              template.name.trim().toLowerCase() ||
          _sameTemplateConfiguration(existing, template),
    );
    if (duplicate) {
      skippedTemplates.add(template.id);
    } else {
      templates.add(template);
    }
  }

  return BackupRulePlan(
    apps: List.unmodifiable(apps),
    rules: List.unmodifiable(rules),
    templates: List.unmodifiable(templates),
    skippedRuleIds: List.unmodifiable(skippedRules),
    skippedTemplateIds: List.unmodifiable(skippedTemplates),
  );
}

bool _sameTemplateConfiguration(RuleTemplate first, RuleTemplate second) =>
    first.mode == second.mode &&
    first.startTime == second.startTime &&
    first.endTime == second.endTime &&
    first.daysOfWeek.length == second.daysOfWeek.length &&
    first.daysOfWeek.containsAll(second.daysOfWeek) &&
    first.allowVipContacts == second.allowVipContacts;

/// Uses the schedule evaluator's inclusive minute boundaries and overnight days.
bool backupRulesOverlap(ScheduleRule first, ScheduleRule second) {
  final firstIntervals = _weeklyIntervals(first);
  final secondIntervals = _weeklyIntervals(second);
  return firstIntervals.any(
    (a) => secondIntervals.any((b) => a.$1 < b.$2 && b.$1 < a.$2),
  );
}

List<(int, int)> _weeklyIntervals(ScheduleRule rule) {
  const dayMinutes = 24 * 60;
  const weekMinutes = 7 * dayMinutes;
  final result = <(int, int)>[];
  final allDay =
      rule.mode == ScheduleMode.allDayAllow ||
      rule.mode == ScheduleMode.allDayBlock;
  for (final day in rule.daysOfWeek) {
    final dayStart = (day - 1) * dayMinutes;
    final start = dayStart + (allDay ? 0 : rule.startTime.totalMinutes);
    final end = allDay
        ? dayStart + dayMinutes
        : dayStart +
              rule.endTime.totalMinutes +
              1 +
              (rule.isOvernight ? dayMinutes : 0);
    if (end > weekMinutes) {
      result.add((start, weekMinutes));
      result.add((0, end - weekMinutes));
    } else {
      result.add((start, end));
    }
  }
  return result;
}
