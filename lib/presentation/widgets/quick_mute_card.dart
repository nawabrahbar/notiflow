import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../domain/models/temporary_override.dart';
import '../../platform/platform_factory.dart';
import '../theme/app_theme.dart';
import 'app_toast.dart';

/// "Quick Mute · All apps" dashboard section.
///
/// Mutes every app (managed and unmanaged, except paused ones) for a short
/// time through the shared `global_mute` override. While a mute runs, the
/// presets are replaced by a live status card with Extend and End now.
/// Used by both the phone and tablet dashboards.
class QuickMuteAllCard extends StatefulWidget {
  final ScheduleRepository repository;

  const QuickMuteAllCard({super.key, required this.repository});

  static const String overrideKey = 'global_mute';
  static const List<Duration> presets = [
    Duration(minutes: 15),
    Duration(minutes: 30),
    Duration(hours: 1),
  ];
  static const Duration extendStep = Duration(minutes: 15);

  @override
  State<QuickMuteAllCard> createState() => _QuickMuteAllCardState();
}

class _QuickMuteAllCardState extends State<QuickMuteAllCard> {
  Timer? _ticker;
  bool _busy = false;
  bool _hadActiveMute = false;

  Future<void> _runAction(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      unawaited(
        HapticFeedback.selectionClick().catchError((Object error) {
          debugPrint('Quick Mute haptic feedback failed: $error');
        }),
      );
      await action();
    } on PlatformException catch (error) {
      if (!mounted) return;
      final needsAccess = error.code == 'NOTIFICATION_ACCESS_REQUIRED';
      final response = AppToast.show(
        context,
        message: needsAccess
            ? 'Enable Notification Access to use Quick Mute.'
            : error.code == 'QUICK_MUTE_RECONCILIATION_ERROR'
            ? 'Quick Mute was saved, but held notifications could not be updated. Retry in Notiflow.'
            : 'Could not update Quick Mute. Please try again.',
        type: AppToastType.error,
        actionLabel: needsAccess ? 'Set up' : null,
      );
      if (needsAccess && await response == AppToastClosedReason.action) {
        try {
          await PlatformFactory.createPlatformService()
              .openNotificationAccessSettings();
        } catch (setupError) {
          debugPrint('Could not open Notification Access: $setupError');
          if (mounted) {
            AppToast.show(
              context,
              message: 'Could not open setup. Enable Notification Access in Android settings.',
              type: AppToastType.error,
            );
          }
        }
      }
    } catch (error) {
      debugPrint('Quick Mute action failed: $error');
      if (mounted) {
        AppToast.show(
          context,
          message: 'Could not update Quick Mute. Please try again.',
          type: AppToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final mute = _activeMute;
      if (!mounted) return;
      if (mute == null) {
        if (_hadActiveMute) {
          setState(() => _hadActiveMute = false);
          unawaited(
            widget.repository.refreshGlobalOverrides().catchError((
              Object error,
            ) {
              debugPrint('Quick Mute expiry refresh failed: $error');
            }),
          );
        }
        return;
      }
      final remainingSecs = mute.endDateTime
          .difference(DateTime.now())
          .inSeconds;
      if (remainingSecs <= 60 || DateTime.now().second % 15 == 0) {
        setState(() {});
      }
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  TemporaryOverride? get _activeMute => widget.repository.activeGlobalMute;

  static String _presetLabel(Duration d) =>
      d.inMinutes >= 60 ? '${d.inHours}h' : '${d.inMinutes}m';

  static String _remainingLabel(DateTime end) {
    final secs = end.difference(DateTime.now()).inSeconds;
    if (secs <= 0) return 'Ending now';
    if (secs < 60) return '${secs}s left';
    final mins = (secs / 60).ceil();
    if (mins < 60) return '$mins min left';
    final h = mins ~/ 60;
    final m = mins % 60;
    return m == 0 ? '${h}h left' : '${h}h ${m}m left';
  }

  static double _remainingProgress(TemporaryOverride mute) {
    final totalMs = mute.endDateTime
        .difference(mute.startDateTime)
        .inMilliseconds;
    final remainingMs = mute.endDateTime
        .difference(DateTime.now())
        .inMilliseconds;
    return totalMs > 0 ? (remainingMs / totalMs).clamp(0.0, 1.0) : 0.0;
  }

  static String _clock(BuildContext context, DateTime t) =>
      MaterialLocalizations.of(context).formatTimeOfDay(
        TimeOfDay.fromDateTime(t),
        alwaysUse24HourFormat: MediaQuery.of(context).alwaysUse24HourFormat,
      );

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) => _buildContent(context),
    );
  }

  Widget _buildContent(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final labelColor = colors.onSurfaceVariant;
    final mute = _activeMute;
    _hadActiveMute = mute != null;

    return Column(
      key: const Key('quick_mute_all_card'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'QUICK MUTE · ALL APPS',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 11,
            fontWeight: FontWeight.w700,
            letterSpacing: 1.0,
            color: labelColor,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'Silences notifications for a while.',
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: FontWeight.w500,
            color: labelColor,
          ),
        ),
        const SizedBox(height: 10),
        if (widget.repository.globalOverrideError case final error?) ...[
          Text(
            error,
            key: const Key('quick_mute_refresh_error'),
            style: TextStyle(color: colors.error),
          ),
          TextButton(
            onPressed: _busy
                ? null
                : () => _runAction(widget.repository.refreshGlobalOverrides),
            child: const Text('Retry'),
          ),
        ],
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          child: mute == null
              ? _buildPresets(context, isDark)
              : _buildActive(context, isDark, mute),
        ),
      ],
    );
  }

  Widget _buildPresets(BuildContext context, bool isDark) {
    final children = <Widget>[];
    for (final d in QuickMuteAllCard.presets) {
      if (children.isNotEmpty) children.add(const SizedBox(width: 8));
      children.add(
        Expanded(
          child: _pill(
            context: context,
            isDark: isDark,
            key: Key('quick_mute_all_${d.inMinutes}'),
            icon: Icons.notifications_paused_outlined,
            label: _presetLabel(d),
            onTap: () => _runAction(
              () => widget.repository.setTemporaryMute(
                appId: QuickMuteAllCard.overrideKey,
                duration: d,
              ),
            ),
          ),
        ),
      );
    }
    return Row(key: const ValueKey('presets'), children: children);
  }

  Widget _buildActive(
    BuildContext context,
    bool isDark,
    TemporaryOverride mute,
  ) {
    final colors = Theme.of(context).colorScheme;
    final badgeBg =
        (isDark
                ? AppTheme.darkSurfaceContainerHigh
                : AppTheme.lightSurfaceContainerLowest)
            .withValues(alpha: isDark ? 0.65 : 0.75);
    final extendBg = isDark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLowest;
    final errorBg = isDark
        ? AppTheme.darkErrorContainer
        : AppTheme.lightErrorContainer;
    final errorFg = isDark
        ? AppTheme.darkOnErrorContainer
        : AppTheme.lightOnErrorContainer;
    final remainingText =
        '${_remainingLabel(mute.endDateTime)} · until ${_clock(context, mute.endDateTime)}';

    return Container(
      key: const ValueKey('active'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.45),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: colors.primary.withValues(alpha: isDark ? 0.16 : 0.12),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.notifications_paused_rounded,
                  size: 20,
                  color: colors.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'All apps muted',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 2),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 180),
                      child: Align(
                        key: ValueKey(remainingText),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          remainingText,
                          key: const Key('quick_mute_all_remaining'),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            color: colors.onSecondaryContainer,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: colors.primary,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'ACTIVE',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: colors.primary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: LinearProgressIndicator(
              key: const Key('quick_mute_all_progress'),
              value: _remainingProgress(mute),
              minHeight: 4,
              backgroundColor: colors.onSecondaryContainer.withValues(
                alpha: isDark ? 0.18 : 0.15,
              ),
              valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
            ),
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale = MediaQuery.textScalerOf(context).scale(1);
              final stackButtons =
                  constraints.maxWidth < 240 || textScale > 1.35;
              final extendButton = OutlinedButton.icon(
                key: const Key('quick_mute_all_extend'),
                onPressed: _busy
                    ? null
                    : () => _runAction(
                        () => widget.repository.extendTemporaryMute(
                          appId: QuickMuteAllCard.overrideKey,
                          extra: QuickMuteAllCard.extendStep,
                        ),
                      ),
                style: OutlinedButton.styleFrom(
                  backgroundColor: extendBg,
                  foregroundColor: colors.primary,
                  side: BorderSide(
                    color: colors.primary.withValues(
                      alpha: isDark ? 0.45 : 0.35,
                    ),
                  ),
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: const Icon(Icons.more_time_rounded, size: 18),
                label: Text(
                  '+${_presetLabel(QuickMuteAllCard.extendStep)}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
              final endButton = FilledButton.icon(
                key: const Key('quick_mute_all_end'),
                onPressed: _busy
                    ? null
                    : () => _runAction(
                        () => widget.repository.clearOverride(
                          QuickMuteAllCard.overrideKey,
                        ),
                      ),
                style: FilledButton.styleFrom(
                  backgroundColor: errorBg,
                  foregroundColor: errorFg,
                  elevation: 0,
                  side: BorderSide(
                    color: colors.error.withValues(alpha: isDark ? 0.4 : 0.25),
                  ),
                  minimumSize: const Size(0, 42),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 10,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
                icon: Icon(
                  Icons.stop_circle_outlined,
                  size: 18,
                  color: colors.error,
                ),
                label: Text(
                  'End now',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );

              if (stackButtons) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    extendButton,
                    const SizedBox(height: 8),
                    endButton,
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(child: extendButton),
                  const SizedBox(width: 10),
                  Expanded(child: endButton),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _pill({
    required BuildContext context,
    required bool isDark,
    required Key key,
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    final colors = Theme.of(context).colorScheme;
    final bg = isDark
        ? AppTheme.darkSurfaceContainer
        : AppTheme.lightSurfaceContainer;
    final fg = colors.onSurfaceVariant;
    return Material(
      key: key,
      color: bg,
      elevation: 1,
      shadowColor: colors.shadow.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: _busy ? null : onTap,
        borderRadius: BorderRadius.circular(8),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: colors.outlineVariant.withValues(
                alpha: isDark ? 0.35 : 0.3,
              ),
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 16, color: fg),
              const SizedBox(width: 4),
              Text(
                label,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: fg,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
