import 'package:flutter_test/flutter_test.dart';
import 'package:notification_handler/domain/engine/backup_rule_planner.dart';
import 'package:notification_handler/domain/models/managed_app.dart';
import 'package:notification_handler/domain/models/rule_template.dart';
import 'package:notification_handler/domain/models/schedule_rule.dart';

final epoch = DateTime.utc(2026);

ManagedApp app(String id, String package) => ManagedApp(
  id: id,
  packageName: package,
  displayName: package,
  createdAt: epoch,
  updatedAt: epoch,
);

ScheduleRule rule(
  String id,
  String appId,
  int start,
  int end, {
  Set<int> days = const {1},
  ScheduleMode mode = ScheduleMode.blockDuring,
}) => ScheduleRule(
  id: id,
  appId: appId,
  mode: mode,
  startTime: TimeOfDayValue(hour: start ~/ 60, minute: start % 60),
  endTime: TimeOfDayValue(hour: end ~/ 60, minute: end % 60),
  daysOfWeek: days,
  createdAt: epoch,
  updatedAt: epoch,
);

RuleTemplate template(String id, String name, int start) => RuleTemplate(
  id: id,
  name: name,
  mode: ScheduleMode.blockDuring,
  startTime: TimeOfDayValue(hour: start, minute: 0),
  endTime: TimeOfDayValue(hour: start + 1, minute: 0),
  daysOfWeek: const {1},
  createdAt: epoch,
);

void main() {
  test(
    'replacing Dual rules never replaces primary rules for the same package',
    () {
      final primary = app('primary', 'com.example');
      final dual = app('dual', 'com.example').copyWith(userId: 999);
      final plan = planBackupRules(
        existingApps: [primary, dual],
        existingRules: [
          rule('primary-rule', primary.id, 540, 600),
          rule('dual-rule', dual.id, 540, 600),
        ],
        existingTemplates: [],
        incomingApps: [app('remote', 'com.example').copyWith(userId: 999)],
        incomingRules: [rule('new-dual-rule', 'remote', 540, 600)],
        incomingTemplates: [],
        selectedPackages: {'com.example#999'},
        mode: BackupRuleMode.replace,
      );
      expect(plan.rules.map((rule) => rule.id), [
        'primary-rule',
        'new-dual-rule',
      ]);
      expect(plan.rules.last.appId, 'dual');
    },
  );
  test('merge remaps selected apps and reports overlapping rules', () {
    final old = rule('old', 'local', 540, 600);
    final plan = planBackupRules(
      existingApps: [app('local', 'com.example'), app('other', 'com.other')],
      existingRules: [old, rule('other-rule', 'other', 540, 600)],
      existingTemplates: [template('old-template', 'Work', 9)],
      incomingApps: [
        app('remote', 'COM.EXAMPLE'),
        app('remote-other', 'com.other'),
      ],
      incomingRules: [
        rule('overlap', 'remote', 600, 660),
        rule('new', 'remote', 661, 720),
        rule('unselected', 'remote-other', 660, 720),
      ],
      incomingTemplates: [
        template('same-name', 'work', 12),
        template('new-template', 'Later', 14),
      ],
      selectedPackages: {'com.example'},
      mode: BackupRuleMode.merge,
    );
    expect(plan.rules.map((r) => r.id), ['old', 'other-rule', 'new']);
    expect(plan.rules.last.appId, 'local');
    expect(plan.skippedRuleIds, ['overlap']);
    expect(plan.skippedTemplateIds, ['same-name']);
    expect(plan.templates.map((t) => t.id), ['old-template', 'new-template']);
  });

  test('replace affects only selected app rules and retains saved rules', () {
    final plan = planBackupRules(
      existingApps: [app('local', 'com.example'), app('other', 'com.other')],
      existingRules: [
        rule('old', 'local', 540, 600),
        rule('kept', 'other', 540, 600),
      ],
      existingTemplates: [template('saved', 'Work', 9)],
      incomingApps: [app('remote', 'com.example')],
      incomingRules: [rule('replacement', 'remote', 540, 600)],
      incomingTemplates: [template('conflict', 'Work', 12)],
      selectedPackages: {'com.example'},
      mode: BackupRuleMode.replace,
    );
    expect(plan.rules.map((r) => r.id), ['kept', 'replacement']);
    expect(plan.rules.last.appId, 'local');
    expect(plan.templates.single.id, 'saved');
    expect(plan.skippedTemplateIds, ['conflict']);
  });

  test('empty app selection never removes or adds app rules', () {
    final original = rule('old', 'local', 540, 600);
    final plan = planBackupRules(
      existingApps: [app('local', 'com.example')],
      existingRules: [original],
      existingTemplates: [],
      incomingApps: [app('remote', 'com.example')],
      incomingRules: [rule('new', 'remote', 540, 600)],
      incomingTemplates: [],
      selectedPackages: {},
      mode: BackupRuleMode.replace,
    );
    expect(plan.rules, [original]);
  });

  test('detects inclusive boundaries, overnight and week wrap', () {
    expect(
      backupRulesOverlap(rule('a', 'x', 540, 600), rule('b', 'x', 600, 650)),
      isTrue,
    );
    expect(
      backupRulesOverlap(rule('a', 'x', 540, 600), rule('b', 'x', 601, 650)),
      isFalse,
    );
    final overnight = rule('a', 'x', 23 * 60, 60, days: {7});
    expect(backupRulesOverlap(overnight, rule('b', 'x', 30, 90)), isTrue);
    expect(backupRulesOverlap(overnight, rule('b', 'x', 61, 90)), isFalse);
    expect(
      backupRulesOverlap(
        overnight,
        rule('b', 'x', 0, 0, mode: ScheduleMode.allDayBlock),
      ),
      isTrue,
    );
  });

  test('rejects orphaned rules and duplicate app identities without modifying inputs', () {
    final existing = [app('local', 'com.example')];
    expect(
      () => planBackupRules(
        existingApps: existing,
        existingRules: [],
        existingTemplates: [],
        incomingApps: [app('a', 'com.a'), app('a', 'com.b')],
        incomingRules: [],
        incomingTemplates: [],
        selectedPackages: {'com.a'},
        mode: BackupRuleMode.merge,
      ),
      throwsFormatException,
    );
    expect(existing.single.id, 'local');
    expect(
      () => planBackupRules(
        existingApps: existing,
        existingRules: [],
        existingTemplates: [],
        incomingApps: [],
        incomingRules: [rule('orphan', 'missing', 0, 60)],
        incomingTemplates: [],
        selectedPackages: {},
        mode: BackupRuleMode.merge,
      ),
      throwsFormatException,
    );
  });
}
