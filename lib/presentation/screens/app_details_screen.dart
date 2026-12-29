import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../domain/models/managed_app.dart';
import '../../domain/models/schedule_rule.dart';
import '../../domain/models/temporary_override.dart';
import '../theme/app_page_route.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/app_icon_avatar.dart';
import '../widgets/sliding_floating_action.dart';
import '../widgets/stitch_header.dart';
import '../widgets/stitch_switch.dart';
import '../widgets/tactile_press.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_icon_fallback.dart';
import 'main_navigation_shell.dart';
import 'schedule_editor_screen.dart';

/// Returns true when the app's enabled block rules continuously cover all
/// 1440 minutes of every day of the week (Monday through Sunday).
bool isCovered24x7ByBlockRules(List<ScheduleRule> rules) {
  final activeBlocks = rules.where(
    (r) =>
        r.enabled &&
        (r.mode == ScheduleMode.allDayBlock ||
            r.mode == ScheduleMode.blockDuring),
  );
  if (activeBlocks.isEmpty) return false;

  for (var day = 1; day <= 7; day++) {
    final prevDay = day == 1 ? 7 : day - 1;
    final intervals = <(int, int)>[];

    for (final rule in activeBlocks) {
      if (rule.mode == ScheduleMode.allDayBlock) {
        if (rule.daysOfWeek.contains(day)) {
          intervals.add((0, 1440));
        }
        continue;
      }

      final start = rule.startTime.totalMinutes;
      final end = rule.endTime.totalMinutes;
      if (!rule.isOvernight) {
        if (rule.daysOfWeek.contains(day)) {
          intervals.add((start, end + 1));
        }
      } else {
        if (rule.daysOfWeek.contains(day)) {
          intervals.add((start, 1440));
        }
        if (rule.daysOfWeek.contains(prevDay)) {
          intervals.add((0, end + 1));
        }
      }
    }

    if (intervals.isEmpty) return false;
    intervals.sort((a, b) => a.$1.compareTo(b.$1));
    var coveredEnd = 0;
    for (final (s, e) in intervals) {
      if (s > coveredEnd) return false;
      if (e > coveredEnd) coveredEnd = e;
      if (coveredEnd >= 1440) break;
    }
    if (coveredEnd < 1440) return false;
  }

  return true;
}

/// App Details Screen matching Botanical Sanctuary & Nocturne specifications:
/// - Seamless header (no bottom border, integrated canvas)
/// - Top App Profile card with real native app icon from PackageManager
/// - Real-Time Triage simulator card (Silenced / Permitted status)
/// - Quick temporary override mute pills (15m, 30m, 1h, Today 24h)
/// - Multi-Schedule Rules support: Active Schedule Rules (N) with individual toggles & delete actions
/// - Dashed "+ Add Schedule Rule" button to configure multiple schedules per app
class AppDetailsScreen extends StatelessWidget {
  final ScheduleRepository repository;
  final ManagedApp app;
  final Object? heroTag;

  const AppDetailsScreen({
    super.key,
    required this.repository,
    required this.app,
    this.heroTag,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppTheme.darkBackground : AppTheme.lightBackground;
    final cardBg = isDark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow;
    final cardBgHighest = isDark
        ? AppTheme.darkSurfaceContainerHighest
        : AppTheme.lightSurfaceContainer;
    final borderCol = isDark
        ? AppTheme.darkOutlineVariant
        : AppTheme.lightOutlineVariant;
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final primaryCol = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final secondaryContainerCol = isDark
        ? AppTheme.darkSecondaryContainer
        : AppTheme.lightSecondaryContainer;
    final onSecondaryContainerCol = isDark
        ? AppTheme.darkOnSecondaryContainer
        : AppTheme.lightOnSecondaryContainer;

    return ListenableBuilder(
      listenable: repository,
      builder: (context, _) {
        final currentApp = repository.managedApps.firstWhere(
          (a) => a.id == app.id,
          orElse: () => app,
        );
        final categoryOverride = repository.assignedCategoryForPackage(
          currentApp.packageName,
        );
        final discovered = InstalledAppsCache.instance.appFor(
          currentApp.packageName,
        );
        final category = categoryOverride != null
            ? repository.appCategoryName(categoryOverride)
            : discovered != null
            ? repository.appCategoryName(repository.categoryForApp(discovered))
            : currentApp.category ?? 'Applications';

        final rules = repository.getRulesForApp(currentApp.id);
        final hasFullWeekBlock = isCovered24x7ByBlockRules(rules);
        final override = repository.getOverrideForApp(currentApp.id);
        final reducedMotion = PresentationMotion.reduce(context);
        final animDuration = reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 220);
        final shortAnimDuration = reducedMotion
            ? Duration.zero
            : const Duration(milliseconds: 180);

        final isOverrideActive = override != null && override.isActive;
        final shieldStatusKey = !currentApp.enabled
            ? 'paused'
            : isOverrideActive
            ? 'muted'
            : 'active';
        final shieldLabel = !currentApp.enabled
            ? 'Shield Paused'
            : isOverrideActive
            ? 'Temporarily Muted'
            : 'Shield Active';
        final shieldIcon = !currentApp.enabled
            ? Icons.pause_circle_outline_rounded
            : isOverrideActive
            ? Icons.notifications_off_rounded
            : Icons.shield_rounded;
        final shieldBg = !currentApp.enabled
            ? cardBgHighest
            : isOverrideActive
            ? (isDark
                  ? AppTheme.signalHeld.withValues(alpha: 0.18)
                  : const Color(0xFFFEE2E2))
            : primaryCol.withValues(alpha: isDark ? 0.2 : 0.12);
        final shieldFg = !currentApp.enabled
            ? textMuted
            : isOverrideActive
            ? AppTheme.signalHeld
            : primaryCol;
        final shieldBorder = !currentApp.enabled
            ? borderCol
            : isOverrideActive
            ? AppTheme.signalHeld.withValues(alpha: 0.35)
            : primaryCol.withValues(alpha: 0.35);

        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, result) {
            if (didPop) return;
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              Navigator.of(context).pushReplacement(
                AppPageRoute(
                  builder: (_) => MainNavigationShell(
                    repository: repository,
                    initialIndex: MainNavigationShell.rulesTab,
                  ),
                ),
              );
            }
          },
          child: Scaffold(
            backgroundColor: bg,
            floatingActionButton: SlidingFloatingAction(
              isVisible: true,
              exitWithRoute: true,
              child: FloatingActionButton.extended(
                key: const ValueKey('app-details-done-fab'),
                heroTag: 'app-details-done-fab',
                onPressed: () {
                  if (Navigator.of(context).canPop()) {
                    Navigator.of(context).pop();
                  } else {
                    Navigator.of(context).pushReplacement(
                      AppPageRoute(
                        builder: (_) => MainNavigationShell(
                          repository: repository,
                          initialIndex: MainNavigationShell.rulesTab,
                        ),
                      ),
                    );
                  }
                },
                backgroundColor: primaryCol,
                foregroundColor: isDark
                    ? AppTheme.darkOnPrimary
                    : AppTheme.lightOnPrimary,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                icon: const Icon(Icons.check_rounded, size: 20),
                label: Text(
                  'Done',
                  style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            appBar: PreferredSize(
              preferredSize: const Size.fromHeight(60),
              child: Container(
                color: bg,
                padding: EdgeInsets.only(
                  top: MediaQuery.of(context).padding.top,
                  left: 20,
                  right: 16,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'App Details',
                        style: AppTheme.headerTitleStyle(context, textMain),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            body: HeaderScrollTransition(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isTablet = constraints.maxWidth >= 600;

                  final leftCardColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Top Profile Card: App Icon, Name, Category, Master Switch
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: cardBg,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: borderCol),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(
                                alpha: isDark ? 0.2 : 0.03,
                              ),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                        ),
                        child: Row(
                          children: [
                            AppHeroIcon(
                              tag: heroTag,
                              child: Container(
                                width: 52,
                                height: 52,
                                decoration: BoxDecoration(
                                  color: isDark
                                      ? AppTheme.darkSurfaceContainer
                                      : AppTheme.lightSurfaceContainer,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: borderCol,
                                    width: 1.0,
                                  ),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: currentApp.iconBytes != null
                                    ? Image.memory(
                                        currentApp.iconBytes!,
                                        width: 52,
                                        height: 52,
                                        fit: BoxFit.cover,
                                      )
                                    : Icon(
                                        appIconFallback(
                                          currentApp.displayName,
                                          context: AppIconContext.details,
                                        ),
                                        color: textMain,
                                        size: 26,
                                      ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    currentApp.displayName,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                      color: textMain,
                                      letterSpacing: -0.3,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    category,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: textMuted,
                                    ),
                                  ),
                                  const SizedBox(height: 6),
                                  AnimatedSwitcher(
                                    duration: shortAnimDuration,
                                    switchInCurve: Curves.easeOut,
                                    switchOutCurve: Curves.easeIn,
                                    transitionBuilder: (child, animation) =>
                                        FadeTransition(
                                          opacity: animation,
                                          child: ScaleTransition(
                                            scale: Tween<double>(
                                              begin: 0.94,
                                              end: 1.0,
                                            ).animate(animation),
                                            alignment: Alignment.centerLeft,
                                            child: child,
                                          ),
                                        ),
                                    child: Container(
                                      key: ValueKey(
                                        'app-header-shield-status-$shieldStatusKey',
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 8,
                                        vertical: 3,
                                      ),
                                      decoration: BoxDecoration(
                                        color: shieldBg,
                                        borderRadius: BorderRadius.circular(
                                          20,
                                        ),
                                        border: Border.all(
                                          color: shieldBorder,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Icon(
                                            shieldIcon,
                                            size: 12,
                                            color: shieldFg,
                                          ),
                                          const SizedBox(width: 5),
                                          Text(
                                            shieldLabel,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 11,
                                              fontWeight: FontWeight.w700,
                                              color: shieldFg,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            StitchSwitch(
                              value: currentApp.enabled,
                              onChanged: (val) => repository
                                  .toggleAppMonitoring(currentApp.id, val),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 22),

                      // Quick Temporary Block
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Flexible(
                            child: Text(
                              'QUICK TEMPORARY BLOCK',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: textMuted,
                              ),
                            ),
                          ),
                          AnimatedSize(
                            duration: shortAnimDuration,
                            curve: Curves.easeOutCubic,
                            child: AnimatedSwitcher(
                              duration: shortAnimDuration,
                              child: isOverrideActive
                                  ? Container(
                                      key: const ValueKey(
                                        'override-badge-active',
                                      ),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 7,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isDark
                                            ? AppTheme.signalHeld.withValues(
                                                alpha: 0.2,
                                              )
                                            : const Color(0xFFFEE2E2),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(
                                          color: AppTheme.signalHeld.withValues(
                                            alpha: 0.4,
                                          ),
                                        ),
                                      ),
                                      child: Text(
                                        _formatRemainingBadge(
                                          override.remainingMinutes,
                                        ),
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 10,
                                          fontWeight: FontWeight.w800,
                                          letterSpacing: 0.5,
                                          color: AppTheme.signalHeld,
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(
                                      key: ValueKey('override-badge-none'),
                                    ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Builder(
                        builder: (context) {
                          final isStandardPill =
                              override != null &&
                              override.mode == OverrideMode.block &&
                              (override.durationMinutes == 15 ||
                                  override.durationMinutes == 30 ||
                                  override.durationMinutes == 60);

                          final isCustomActive =
                              override != null &&
                              override.mode == OverrideMode.block &&
                              !isStandardPill;

                          final customHours = isCustomActive
                              ? (override.durationMinutes / 60).round()
                              : null;
                          final customPillLabel = isCustomActive
                              ? (customHours != null && customHours >= 1
                                    ? '${customHours}h Mute'
                                    : '${override.durationMinutes}m Mute')
                              : '+ Custom';

                          return Row(
                            children: [
                              _buildOverridePill(
                                label: '15m Mute',
                                isActive:
                                    override?.mode == OverrideMode.block &&
                                    override?.durationMinutes == 15,
                                onTap: () {
                                  if (override?.mode == OverrideMode.block &&
                                      override?.durationMinutes == 15) {
                                    repository.clearOverride(currentApp.id);
                                    AppToast.show(
                                      context,
                                      message:
                                          'Cleared temporary override for "${currentApp.displayName}"',
                                      type: AppToastType.info,
                                    );
                                  } else {
                                    repository.setTemporaryMute(
                                      appId: currentApp.id,
                                      duration: const Duration(minutes: 15),
                                    );
                                    AppToast.show(
                                      context,
                                      message:
                                          'Muted "${currentApp.displayName}" for 15 minutes',
                                    );
                                  }
                                },
                                isDark: isDark,
                                primaryCol: primaryCol,
                                cardBg: cardBg,
                                borderCol: borderCol,
                                textMain: textMain,
                              ),
                              const SizedBox(width: 8),
                              _buildOverridePill(
                                label: '30m Mute',
                                isActive:
                                    override?.mode == OverrideMode.block &&
                                    override?.durationMinutes == 30,
                                onTap: () {
                                  if (override?.mode == OverrideMode.block &&
                                      override?.durationMinutes == 30) {
                                    repository.clearOverride(currentApp.id);
                                    AppToast.show(
                                      context,
                                      message:
                                          'Cleared temporary override for "${currentApp.displayName}"',
                                      type: AppToastType.info,
                                    );
                                  } else {
                                    repository.setTemporaryMute(
                                      appId: currentApp.id,
                                      duration: const Duration(minutes: 30),
                                    );
                                    AppToast.show(
                                      context,
                                      message:
                                          'Muted "${currentApp.displayName}" for 30 minutes',
                                    );
                                  }
                                },
                                isDark: isDark,
                                primaryCol: primaryCol,
                                cardBg: cardBg,
                                borderCol: borderCol,
                                textMain: textMain,
                              ),
                              const SizedBox(width: 8),
                              _buildOverridePill(
                                label: '1h Mute',
                                isActive:
                                    override?.mode == OverrideMode.block &&
                                    override?.durationMinutes == 60,
                                onTap: () {
                                  if (override?.mode == OverrideMode.block &&
                                      override?.durationMinutes == 60) {
                                    repository.clearOverride(currentApp.id);
                                    AppToast.show(
                                      context,
                                      message:
                                          'Cleared temporary override for "${currentApp.displayName}"',
                                      type: AppToastType.info,
                                    );
                                  } else {
                                    repository.setTemporaryMute(
                                      appId: currentApp.id,
                                      duration: const Duration(hours: 1),
                                    );
                                    AppToast.show(
                                      context,
                                      message:
                                          'Muted "${currentApp.displayName}" for 1 hour',
                                    );
                                  }
                                },
                                isDark: isDark,
                                primaryCol: primaryCol,
                                cardBg: cardBg,
                                borderCol: borderCol,
                                textMain: textMain,
                              ),
                              const SizedBox(width: 8),
                              _buildOverridePill(
                                label: customPillLabel,
                                isActive: isCustomActive,
                                onTap: () {
                                  if (isCustomActive) {
                                    repository.clearOverride(currentApp.id);
                                    AppToast.show(
                                      context,
                                      message:
                                          'Cleared temporary override for "${currentApp.displayName}"',
                                      type: AppToastType.info,
                                    );
                                  } else {
                                    _showCustomMuteDialog(
                                      context,
                                      repository,
                                      currentApp,
                                      isDark: isDark,
                                      primaryCol: primaryCol,
                                      cardBg: cardBg,
                                      borderCol: borderCol,
                                      textMain: textMain,
                                      textMuted: textMuted,
                                    );
                                  }
                                },
                                isDark: isDark,
                                primaryCol: primaryCol,
                                cardBg: cardBg,
                                borderCol: borderCol,
                                textMain: textMain,
                              ),
                            ],
                          );
                        },
                      ),
                      AnimatedSize(
                        duration: animDuration,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: AnimatedSwitcher(
                          duration: shortAnimDuration,
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          child: override != null
                              ? Padding(
                                  key: const ValueKey(
                                    'clear-override-visible',
                                  ),
                                  padding: const EdgeInsets.only(top: 8),
                                  child: TactilePress(
                                    pressedScale: 0.96,
                                    child: TextButton.icon(
                                      onPressed: () {
                                        repository.clearOverride(currentApp.id);
                                        AppToast.show(
                                          context,
                                          message:
                                              'Cleared temporary override for "${currentApp.displayName}"',
                                          type: AppToastType.info,
                                        );
                                      },
                                      icon: const Icon(
                                        Icons.refresh_rounded,
                                        size: 16,
                                      ),
                                      label: const Text(
                                        'Clear Temporary Override',
                                      ),
                                      style: TextButton.styleFrom(
                                        foregroundColor: primaryCol,
                                      ),
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey('clear-override-empty'),
                                ),
                        ),
                      ),
                    ],
                  );

                  final rightRulesColumn = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Active Schedule Rules (N) Section
                      Text(
                        'ACTIVE SCHEDULE RULES (${rules.length})',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),

                      // Multi-Schedule Rules List
                      AnimatedSize(
                        duration: animDuration,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: AnimatedSwitcher(
                          duration: shortAnimDuration,
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          layoutBuilder: (currentChild, previousChildren) {
                            return Stack(
                              alignment: Alignment.topCenter,
                              children: [...previousChildren, ?currentChild],
                            );
                          },
                          child: rules.isEmpty
                              ? Container(
                                  key: const ValueKey('rules-empty-state'),
                                  padding: const EdgeInsets.symmetric(
                                    vertical: 28,
                                    horizontal: 16,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(16),
                                    border: Border.all(color: borderCol),
                                    boxShadow: [
                                      BoxShadow(
                                        color: Colors.black.withValues(
                                          alpha: isDark ? 0.2 : 0.03,
                                        ),
                                        blurRadius: 4,
                                        offset: const Offset(0, 1),
                                      ),
                                    ],
                                  ),
                                  child: Column(
                                    children: [
                                      Icon(
                                        Icons.event_busy_rounded,
                                        color: textMuted,
                                        size: 36,
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        'No schedule rules configured',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontWeight: FontWeight.w700,
                                          color: textMain,
                                          fontSize: 15,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        'Define custom quiet hours to automatically silence notifications.',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 13,
                                          color: textMuted,
                                        ),
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                  ),
                                )
                              : Column(
                                  key: const ValueKey('rules-list-column'),
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: rules.map((rule) {
                          final isBlock =
                              rule.mode == ScheduleMode.blockDuring ||
                              rule.mode == ScheduleMode.allDayBlock;
                          final isAllDayBlock =
                              rule.mode == ScheduleMode.allDayBlock;
                          final isPermanent =
                              isAllDayBlock && rule.daysOfWeek.length == 7;
                          final isAllDay =
                              isAllDayBlock ||
                              rule.mode == ScheduleMode.allDayAllow;
                          final scheduleWindowText = isPermanent
                              ? 'All day · Every day'
                              : isAllDay
                              ? 'All day · ${_formatDaysSummary(rule.daysOfWeek)}'
                              : '${repository.formatTime(rule.startTime)} → ${repository.formatTime(rule.endTime)}';
                          final badgeLabel = isPermanent
                              ? 'PERMANENT'
                              : isAllDayBlock
                              ? 'All-Day Block'
                              : isBlock
                              ? 'Silent Hold'
                              : 'Allow Window';

                          return TactilePress(
                            key: ValueKey('rule-card-${rule.id}'),
                            child: AnimatedOpacity(
                              opacity: rule.enabled ? 1.0 : 0.65,
                              duration: shortAnimDuration,
                              child: AnimatedContainer(
                                duration: shortAnimDuration,
                                margin: const EdgeInsets.only(bottom: 12),
                                padding: const EdgeInsets.all(16),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(16),
                                  border: Border.all(
                                    color: rule.enabled
                                        ? borderCol
                                        : borderCol.withValues(alpha: 0.6),
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.2 : 0.03,
                                      ),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () {
                                          Navigator.push(
                                            context,
                                            AppPageRoute(
                                              builder: (_) =>
                                                  ScheduleEditorScreen(
                                                    repository: repository,
                                                    targetApp: currentApp,
                                                    existingRule: rule,
                                                  ),
                                            ),
                                          );
                                        },
                                        behavior: HitTestBehavior.opaque,
                                        child: Row(
                                          children: [
                                            Container(
                                              width: 36,
                                              height: 36,
                                              decoration: BoxDecoration(
                                                color: secondaryContainerCol
                                                    .withValues(alpha: 0.7),
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                                border: Border.all(
                                                  color: onSecondaryContainerCol
                                                      .withValues(alpha: 0.25),
                                                ),
                                              ),
                                              child: Icon(
                                                isAllDayBlock
                                                    ? Icons
                                                          .all_inclusive_rounded
                                                    : rule.isOvernight
                                                    ? Icons.nights_stay_rounded
                                                    : Icons.schedule_rounded,
                                                size: 18,
                                                color: onSecondaryContainerCol,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    (rule.name != null &&
                                                            rule.name!
                                                                .trim()
                                                                .isNotEmpty)
                                                        ? rule.name!.trim()
                                                        : (isPermanent
                                                              ? 'Permanent Block'
                                                              : isBlock
                                                              ? 'Silent Hold Window'
                                                              : 'Allow Window'),
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style:
                                                        GoogleFonts.plusJakartaSans(
                                                          fontSize: 15,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: textMain,
                                                        ),
                                                  ),
                                                  const SizedBox(height: 2),
                                                  Row(
                                                    children: [
                                                      Icon(
                                                        isAllDayBlock
                                                            ? Icons
                                                                  .all_inclusive_rounded
                                                            : Icons
                                                                  .schedule_rounded,
                                                        size: 13,
                                                        color: textMuted,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Flexible(
                                                        child: Text(
                                                          scheduleWindowText,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style:
                                                              GoogleFonts.plusJakartaSans(
                                                                fontSize: 12.5,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w500,
                                                                color:
                                                                    textMuted,
                                                              ),
                                                        ),
                                                      ),
                                                      if (!isAllDay &&
                                                          rule.isOvernight) ...[
                                                        const SizedBox(
                                                          width: 6,
                                                        ),
                                                        Container(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 5,
                                                                vertical: 1,
                                                              ),
                                                          decoration: BoxDecoration(
                                                            color:
                                                                cardBgHighest,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  4,
                                                                ),
                                                          ),
                                                          child: Text(
                                                            '+1 DAY',
                                                            style:
                                                                GoogleFonts.plusJakartaSans(
                                                                  fontSize: 9,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                  color:
                                                                      primaryCol,
                                                                ),
                                                          ),
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    StitchSwitch(
                                      value: rule.enabled,
                                      onChanged: (val) => repository
                                          .toggleRuleEnabled(rule.id, val),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Row(
                                        children: [
                                          AnimatedSwitcher(
                                            duration: shortAnimDuration,
                                            child: Container(
                                              key: ValueKey(
                                                '${rule.id}-${rule.enabled}-$badgeLabel',
                                              ),
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 8,
                                                    vertical: 3,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: isBlock
                                                    ? secondaryContainerCol
                                                    : (isDark
                                                          ? const Color(
                                                              0xFF052E16,
                                                            )
                                                          : const Color(
                                                              0xFFDCFCE7,
                                                            )),
                                                borderRadius:
                                                    BorderRadius.circular(20),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Container(
                                                    width: 5,
                                                    height: 5,
                                                    decoration: BoxDecoration(
                                                      color: isBlock
                                                          ? onSecondaryContainerCol
                                                          : const Color(
                                                              0xFF22C55E,
                                                            ),
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                                  const SizedBox(width: 5),
                                                  Text(
                                                    badgeLabel,
                                                    style:
                                                        GoogleFonts.plusJakartaSans(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: isBlock
                                                              ? onSecondaryContainerCol
                                                              : const Color(
                                                                  0xFF16A34A,
                                                                ),
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Flexible(
                                            child: Text(
                                              isPermanent
                                                  ? '24/7'
                                                  : _formatDaysSummary(
                                                      rule.daysOfWeek,
                                                    ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 12,
                                                    color: textMuted,
                                                  ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        TactilePress(
                                          pressedScale: 0.96,
                                          child: IconButton(
                                            icon: Icon(
                                              Icons.edit_outlined,
                                              size: 18,
                                              color: textMuted,
                                            ),
                                            tooltip: 'Edit Schedule',
                                            onPressed: () {
                                              Navigator.push(
                                                context,
                                                AppPageRoute(
                                                  builder: (_) =>
                                                      ScheduleEditorScreen(
                                                        repository: repository,
                                                        targetApp: currentApp,
                                                        existingRule: rule,
                                                      ),
                                                ),
                                              );
                                            },
                                            constraints: const BoxConstraints(
                                              minWidth: 32,
                                              minHeight: 32,
                                            ),
                                            padding: EdgeInsets.zero,
                                            style: const ButtonStyle(
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                          ),
                                        ),
                                        TactilePress(
                                          pressedScale: 0.96,
                                          child: IconButton(
                                            icon: const Icon(
                                              Icons.delete_outline_rounded,
                                              size: 18,
                                              color: Color(0xFFEF4444),
                                            ),
                                            tooltip: 'Delete Rule',
                                            onPressed: () async {
                                              await repository.deleteRule(
                                                rule.id,
                                              );
                                              if (!context.mounted) return;
                                              AppToast.show(
                                                context,
                                                message:
                                                    'Schedule rule removed.',
                                              );
                                            },
                                            constraints: const BoxConstraints(
                                              minWidth: 32,
                                              minHeight: 32,
                                            ),
                                            padding: EdgeInsets.zero,
                                            alignment: Alignment.centerRight,
                                            style: const ButtonStyle(
                                              tapTargetSize:
                                                  MaterialTapTargetSize
                                                      .shrinkWrap,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                ],
                              ),
                            ),
                            ),
                          );
                        }).toList(),
                              ),
                        ),
                      ),

                      AnimatedSize(
                        duration: animDuration,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: AnimatedSwitcher(
                          duration: shortAnimDuration,
                          child: hasFullWeekBlock
                              ? Container(
                                  key: const ValueKey(
                                    'app-details-24-7-info-note',
                                  ),
                                  margin: const EdgeInsets.only(bottom: 12),
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: isDark
                                        ? AppTheme.darkSurfaceContainerHigh
                                        : AppTheme.lightSurfaceContainerHigh,
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: primaryCol.withValues(alpha: 0.35),
                                    ),
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(top: 1),
                                        child: Icon(
                                          Icons.info_outline_rounded,
                                          size: 18,
                                          color: primaryCol,
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              '24/7 silencing active',
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 13,
                                                    fontWeight: FontWeight.w700,
                                                    color: textMain,
                                                  ),
                                            ),
                                            const SizedBox(height: 2),
                                            Text(
                                              'Notifications are cancelled immediately and saved to Activity rather than held for Catch-up Digest.',
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 12.5,
                                                    height: 1.4,
                                                    color: textMuted,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey('app-details-24-7-empty'),
                                ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      // Dashed "+ Add Schedule Rule" Card Button
                      TactilePress(
                        enabled: !hasFullWeekBlock,
                        pressedScale: 0.97,
                        child: Semantics(
                          button: true,
                          enabled: !hasFullWeekBlock,
                          child: GestureDetector(
                            key: const ValueKey('add-schedule-rule'),
                          onTap: hasFullWeekBlock
                              ? null
                              : () {
                                  Navigator.push(
                                    context,
                                    AppPageRoute(
                                      builder: (_) => ScheduleEditorScreen(
                                        repository: repository,
                                        targetApp: currentApp,
                                        existingRule: null,
                                      ),
                                    ),
                                  );
                                },
                          behavior: HitTestBehavior.opaque,
                          child: Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 14,
                            ),
                            decoration: BoxDecoration(
                              color: hasFullWeekBlock
                                  ? Color.alphaBlend(
                                      textMain.withValues(alpha: 0.12),
                                      cardBg,
                                    )
                                  : cardBg,
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: hasFullWeekBlock
                                    ? textMain.withValues(alpha: 0.2)
                                    : primaryCol.withValues(alpha: 0.5),
                                style: BorderStyle.solid,
                                width: 1.5,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withValues(
                                    alpha: isDark ? 0.2 : 0.03,
                                  ),
                                  blurRadius: 4,
                                  offset: const Offset(0, 1),
                                ),
                              ],
                            ),
                            child: Row(
                              children: [
                                Container(
                                  width: 40,
                                  height: 40,
                                  decoration: BoxDecoration(
                                    color: hasFullWeekBlock
                                        ? textMain.withValues(alpha: 0.12)
                                        : primaryCol.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Icon(
                                    Icons.add_circle_outline_rounded,
                                    color: hasFullWeekBlock
                                        ? textMain.withValues(alpha: 0.6)
                                        : primaryCol,
                                    size: 22,
                                  ),
                                ),
                                const SizedBox(width: 14),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        'Add Schedule Rule',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 14.5,
                                          fontWeight: FontWeight.w700,
                                          color: hasFullWeekBlock
                                              ? textMain.withValues(alpha: 0.6)
                                              : textMain,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        'Define custom quiet hours & focus',
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 12,
                                          color: textMuted,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                Icon(
                                  Icons.chevron_right_rounded,
                                  color: textMuted,
                                  size: 20,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                    ],
                  );

                  // Destructive "Remove from Apps Page" Button
                  final removeFromRulesButton = TactilePress(
                    pressedScale: 0.97,
                    child: OutlinedButton.icon(
                      onPressed: () async {
                        await repository.deleteAppsAndRules([currentApp.id]);
                        if (!context.mounted) return;
                        AppToast.show(
                          context,
                          message:
                              'Removed "${currentApp.displayName}" from Apps page!',
                        );
                        if (Navigator.of(context).canPop()) {
                          Navigator.of(context).pop();
                        } else {
                          Navigator.of(context).pushReplacement(
                            AppPageRoute(
                              builder: (_) => MainNavigationShell(
                                repository: repository,
                                initialIndex: MainNavigationShell.rulesTab,
                              ),
                            ),
                          );
                        }
                      },
                      icon: const Icon(
                        Icons.delete_sweep_rounded,
                        size: 18,
                        color: Color(0xFFEF4444),
                      ),
                      label: const Text(
                        'Remove from Apps Page',
                        style: TextStyle(color: Color(0xFFEF4444)),
                      ),
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(
                          color: Color(0xFFEF4444),
                          width: 1.0,
                        ),
                        padding: const EdgeInsets.symmetric(vertical: 14),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                    ),
                  );

                  if (isTablet) {
                    return ListView(
                      padding: const EdgeInsets.fromLTRB(28, 16, 28, 96),
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 5, child: leftCardColumn),
                            const SizedBox(width: 24),
                            Expanded(flex: 7, child: rightRulesColumn),
                          ],
                        ),
                        const SizedBox(height: 20),
                        removeFromRulesButton,
                      ],
                    );
                  }

                  return ListView(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
                    children: [
                      leftCardColumn,
                      const SizedBox(height: 28),
                      rightRulesColumn,
                      const SizedBox(height: 20),
                      removeFromRulesButton,
                    ],
                  );
                },
              ),
            ),
          ),
        );
      },
    );
  }

  String _formatDaysSummary(Set<int> days) {
    if (days.length == 7) return 'Everyday';
    if (days.length == 5 &&
        days.contains(1) &&
        days.contains(2) &&
        days.contains(3) &&
        days.contains(4) &&
        days.contains(5)) {
      return 'Mon-Fri';
    }
    if (days.length == 2 && days.contains(6) && days.contains(7)) {
      return 'Weekends';
    }
    return '${days.length} days/wk';
  }

  String _formatRemainingBadge(int minutes) {
    if (minutes < 1) return '1m LEFT';
    if (minutes < 60) return '${minutes}m LEFT';
    final h = minutes ~/ 60;
    final m = minutes % 60;
    return m == 0 ? '${h}h LEFT' : '${h}h ${m}m LEFT';
  }

  Future<void> _showCustomMuteDialog(
    BuildContext context,
    ScheduleRepository repository,
    ManagedApp app, {
    required bool isDark,
    required Color primaryCol,
    required Color cardBg,
    required Color borderCol,
    required Color textMain,
    required Color textMuted,
  }) async {
    int selectedHours = 3;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final now = DateTime.now();
            final endTime = now.add(Duration(hours: selectedHours));
            final formattedEndTime = repository.formatTimeOfDay(
              endTime.hour,
              endTime.minute,
            );

            const quickPresets = [2, 3, 4, 8, 12, 24];

            return AlertDialog(
              backgroundColor: appDialogSurface(context),
              shape: appDialogShape(),
              contentPadding: const EdgeInsets.fromLTRB(20, 20, 20, 16),
              titlePadding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: primaryCol.withValues(alpha: isDark ? 0.2 : 0.1),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      Icons.hourglass_top_rounded,
                      color: primaryCol,
                      size: 20,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      'Custom mute',
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                ],
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const SizedBox(height: 8),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Text(
                        'QUICK SELECT',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: textMuted,
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      alignment: WrapAlignment.center,
                      children: quickPresets.map((h) {
                        final isSelected = selectedHours == h;
                        final label = h == 8
                            ? '8h Work'
                            : (h == 24 ? '24h Day' : '${h}h');
                        return ChoiceChip(
                          label: Text(label),
                          labelStyle: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: isSelected
                                ? FontWeight.w700
                                : FontWeight.w600,
                            color: isSelected ? primaryCol : textMain,
                          ),
                          selected: isSelected,
                          onSelected: (_) =>
                              setDialogState(() => selectedHours = h),
                          backgroundColor: isDark
                              ? AppTheme.darkSurfaceContainerHigh
                              : AppTheme.lightSurfaceContainerHigh,
                          selectedColor: isDark
                              ? primaryCol.withValues(alpha: 0.25)
                              : primaryCol.withValues(alpha: 0.15),
                          side: BorderSide(
                            color: isSelected ? primaryCol : borderCol,
                            width: isSelected ? 1.5 : 1.0,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                          showCheckmark: false,
                        );
                      }).toList(),
                    ),
                    const SizedBox(height: 16),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: isDark
                            ? AppTheme.darkSurfaceContainerHigh
                            : AppTheme.lightSurfaceContainerHigh,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: borderCol),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          TactilePress(
                            pressedScale: 0.96,
                            enabled: selectedHours > 2,
                            child: IconButton(
                              onPressed: selectedHours > 2
                                  ? () => setDialogState(() => selectedHours--)
                                  : null,
                              icon: const Icon(
                                Icons.remove_circle_outline_rounded,
                              ),
                              color: primaryCol,
                              disabledColor: textMuted.withValues(alpha: 0.3),
                              tooltip: 'Decrease 1 hour',
                            ),
                          ),
                          Flexible(
                            child: Column(
                              children: [
                                Text(
                                  '$selectedHours Hours',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 20,
                                    fontWeight: FontWeight.w800,
                                    color: textMain,
                                    letterSpacing: -0.3,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'Muted until $formattedEndTime',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600,
                                    color: primaryCol,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          TactilePress(
                            pressedScale: 0.96,
                            enabled: selectedHours < 24,
                            child: IconButton(
                              onPressed: selectedHours < 24
                                  ? () => setDialogState(() => selectedHours++)
                                  : null,
                              icon: const Icon(
                                Icons.add_circle_outline_rounded,
                              ),
                              color: primaryCol,
                              disabledColor: textMuted.withValues(alpha: 0.3),
                              tooltip: 'Increase 1 hour',
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              actions: [
                Row(
                  children: [
                    TactilePress(
                      pressedScale: 0.96,
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(dialogContext).pop(),
                        style: appDialogSecondaryStyle(context).copyWith(
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                          ),
                        ),
                        child: const Text('Cancel'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: TactilePress(
                        pressedScale: 0.96,
                        child: FilledButton(
                          onPressed: () async {
                            Navigator.of(dialogContext).pop();
                            await repository.setTemporaryMute(
                              appId: app.id,
                              duration: Duration(hours: selectedHours),
                            );
                            if (!context.mounted) return;
                            AppToast.show(
                              context,
                              message:
                                  'Muted "${app.displayName}" for $selectedHours hours',
                            );
                          },
                          style: appDialogPrimaryStyle(context).copyWith(
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 8, vertical: 14),
                            ),
                          ),
                          child: Text(
                            'Mute for $selectedHours hrs',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          },
        );
      },
    );
  }

  Widget _buildOverridePill({
    required String label,
    required bool isActive,
    required VoidCallback onTap,
    required bool isDark,
    required Color primaryCol,
    required Color cardBg,
    required Color borderCol,
    required Color textMain,
    IconData? icon,
  }) {
    return Expanded(
      child: TactilePress(
        pressedScale: 0.95,
        child: GestureDetector(
          onTap: onTap,
          child: Container(
          height: 48,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: BoxDecoration(
            color: isActive
                ? (isDark
                      ? primaryCol.withValues(alpha: 0.25)
                      : primaryCol.withValues(alpha: 0.15))
                : cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
              color: isActive ? primaryCol : borderCol,
              width: isActive ? 1.5 : 1,
            ),
          ),
          alignment: Alignment.center,
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 16, color: isActive ? primaryCol : textMain),
                  const SizedBox(width: 6),
                ],
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: isActive ? primaryCol : textMain,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ),
    );
  }
}
