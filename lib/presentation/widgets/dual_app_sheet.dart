import 'package:flutter/material.dart';

import '../../domain/models/dual_app_detection.dart';
import '../../domain/models/managed_app.dart';
import '../../domain/models/schedule_rule.dart';
import '../theme/app_theme.dart';
import 'bottom_sheet_constraints.dart';
import 'sheet_elements.dart';

/// Shows a protocol-compliant modal bottom sheet prompting the user to copy
/// rules from [originalApp] onto a newly detected cloned copy [dualApp].
///
/// Returns `true` if the user taps **Apply same rules**, `false` if they tap
/// **Not now**, or `null` if the sheet is dismissed.
Future<bool?> showDualAppRulesSheet(
  BuildContext context, {
  required DetectedDualApp dualApp,
  required ManagedApp? originalApp,
  required List<ScheduleRule> originalRules,
  required bool use24HourFormat,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return showModalBottomSheet<bool>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    constraints: bottomSheetConstraints(context),
    backgroundColor: isDark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow,
    builder: (sheetContext) {
      final theme = Theme.of(sheetContext);
      final colors = theme.colorScheme;
      return Theme(
        data: theme.copyWith(
          filledButtonTheme: FilledButtonThemeData(
            style: FilledButton.styleFrom(
              backgroundColor: colors.primary,
              foregroundColor: colors.onPrimary,
            ),
          ),
        ),
        child: SafeArea(
          top: false,
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              key: const ValueKey('dual-app-sheet'),
              constraints: BoxConstraints(
                maxWidth: 640,
                maxHeight: MediaQuery.sizeOf(sheetContext).height * 0.85,
              ),
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                child: SizedBox(
                  width: double.infinity,
                  child: _DualAppRulesSheetContent(
                    dualApp: dualApp,
                    originalApp: originalApp,
                    originalRules: originalRules,
                    use24HourFormat: use24HourFormat,
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _DualAppRulesSheetContent extends StatelessWidget {
  const _DualAppRulesSheetContent({
    required this.dualApp,
    required this.originalApp,
    required this.originalRules,
    required this.use24HourFormat,
  });

  final DetectedDualApp dualApp;
  final ManagedApp? originalApp;
  final List<ScheduleRule> originalRules;
  final bool use24HourFormat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final originalName = originalApp == null
        ? null
        : _safeDisplayName(originalApp!.displayName);
    final dualName = _safeDisplayName(dualApp.displayName);
    final showHistoryOnly =
        originalApp?.isHistoryOnly == true && originalRules.isEmpty;
    final canCopy = originalApp != null &&
        (showHistoryOnly || originalRules.isNotEmpty);

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        sheetHeading(context, 'Cloned app detected', Icons.copy_all_rounded),
        const SizedBox(height: 16),
        Text(
          canCopy
              ? 'You have a cloned copy of $originalName ($dualName). '
                  'Would you like to apply the same rules from $originalName?'
              : 'A cloned app was detected: $dualName. '
                  'You can configure it separately in Add Apps.',
          style: theme.textTheme.bodyMedium?.copyWith(
            color: colors.onSurfaceVariant,
            height: 1.45,
          ),
        ),
        const SizedBox(height: 16),
        if (showHistoryOnly)
          sheetPanel(context, [
            sheetSectionHeading(
              context,
              'HISTORY-ONLY RECORDING',
              Icons.history_rounded,
            ),
            const SizedBox(height: 10),
            Text(
              'History-only recording will be enabled',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Notifications from $dualName will be recorded in Activity '
              'without silencing or blocking them.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
                height: 1.4,
              ),
            ),
          ])
        else if (canCopy)
          sheetPanel(context, [
            sheetSectionHeading(
              context,
              'RULES TO APPLY (${originalRules.length})',
              Icons.rule_rounded,
            ),
            const SizedBox(height: 12),
            if (originalRules.isEmpty)
              Text(
                'No schedule rules are currently set for $originalName.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              )
            else
              for (var i = 0; i < originalRules.length; i++) ...[
                _DualAppRuleRow(
                  rule: originalRules[i],
                  use24HourFormat: use24HourFormat,
                ),
                if (i < originalRules.length - 1)
                  Divider(
                    height: 16,
                    color: colors.outlineVariant.withValues(alpha: 0.35),
                  ),
              ],
          ]),
        const SizedBox(height: 12),
        if (canCopy)
          Text(
            'You can edit or separate rules for $dualName anytime in Apps.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
              height: 1.4,
            ),
          ),
        const SizedBox(height: 24),
        Align(
          alignment: Alignment.centerRight,
          child: Wrap(
            alignment: WrapAlignment.end,
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                key: const ValueKey('dual-app-not-now'),
                style: sheetSecondaryStyle(context),
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Not now'),
              ),
              if (canCopy)
                FilledButton(
                  key: const ValueKey('dual-app-apply'),
                  style: sheetPrimaryStyle(context),
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Apply same rules'),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _DualAppRuleRow extends StatelessWidget {
  const _DualAppRuleRow({
    required this.rule,
    required this.use24HourFormat,
  });

  final ScheduleRule rule;
  final bool use24HourFormat;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final isPermanent =
        rule.mode == ScheduleMode.allDayBlock && rule.daysOfWeek.length == 7;
    final isBlock =
        rule.mode == ScheduleMode.blockDuring ||
        rule.mode == ScheduleMode.allDayBlock;

    final badgeLabel = isPermanent
        ? 'Permanent'
        : isBlock
        ? 'Block'
        : 'Allow';
    final badgeBackground = isBlock
        ? colors.errorContainer
        : colors.secondaryContainer;
    final badgeForeground = isBlock
        ? colors.onErrorContainer
        : colors.onSecondaryContainer;

    final title = _ruleTitle(rule, isPermanent: isPermanent);
    final scheduleLine = _formatRuleSchedule(
      rule,
      use24HourFormat: use24HourFormat,
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              title,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
              ),
            ),
            _RuleModeBadge(
              label: badgeLabel,
              backgroundColor: badgeBackground,
              foregroundColor: badgeForeground,
            ),
            if (!rule.enabled)
              _RuleModeBadge(
                label: 'Paused',
                backgroundColor: colors.surfaceContainerHighest,
                foregroundColor: colors.onSurfaceVariant,
              ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          scheduleLine,
          style: theme.textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            height: 1.35,
          ),
        ),
      ],
    );
  }
}

class _RuleModeBadge extends StatelessWidget {
  const _RuleModeBadge({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
          color: foregroundColor,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

String _safeDisplayName(String raw) {
  final trimmed = raw.trim();
  return trimmed.isEmpty ? 'App name unavailable' : trimmed;
}

String _ruleTitle(ScheduleRule rule, {required bool isPermanent}) {
  final customName = rule.name?.trim();
  if (customName != null && customName.isNotEmpty) {
    return customName;
  }
  if (isPermanent) return 'Permanent block';
  return switch (rule.mode) {
    ScheduleMode.allDayBlock => 'All-day block',
    ScheduleMode.allDayAllow => 'All-day allow',
    ScheduleMode.blockDuring => 'Block schedule',
    ScheduleMode.allowDuring => 'Allow schedule',
  };
}

String _formatTime(TimeOfDayValue time, bool use24HourFormat) =>
    use24HourFormat ? time.format24Hour() : time.format12Hour();

String _formatRuleSchedule(
  ScheduleRule rule, {
  required bool use24HourFormat,
}) {
  final daysText = _formatRecurrenceDays(rule.daysOfWeek);
  final isAllDay =
      rule.mode == ScheduleMode.allDayBlock ||
      rule.mode == ScheduleMode.allDayAllow;
  if (isAllDay) {
    return 'All day · $daysText';
  }
  final start = _formatTime(rule.startTime, use24HourFormat);
  final end = _formatTime(rule.endTime, use24HourFormat);
  return '$start – $end · $daysText';
}

String _formatRecurrenceDays(Set<int> days) {
  if (days.length == 7) return 'Every day';
  if (days.length == 5 && days.containsAll(const {1, 2, 3, 4, 5})) {
    return 'Mon–Fri';
  }
  if (days.length == 2 && days.containsAll(const {6, 7})) {
    return 'Weekends';
  }
  const labels = <int, String>{
    1: 'Mon',
    2: 'Tue',
    3: 'Wed',
    4: 'Thu',
    5: 'Fri',
    6: 'Sat',
    7: 'Sun',
  };
  final sorted = days.toList()..sort();
  return sorted.map((day) => labels[day] ?? '$day').join(', ');
}
