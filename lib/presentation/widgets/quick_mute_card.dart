import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../domain/engine/overnight_schedule.dart';
import '../../domain/models/temporary_override.dart';
import '../../platform/platform_factory.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import 'app_toast.dart';
import 'tactile_press.dart';

/// "Quick Mute · All apps" dashboard section.
///
/// Mutes every app (managed and unmanaged, except paused ones) for a short
/// time through the shared `global_mute` override. While a mute runs, the
/// presets are replaced by a live status card with Extend and End now.
/// Used by both the phone and tablet dashboards.
class QuickMuteAllCard extends StatefulWidget {
  final ScheduleRepository repository;
  final VoidCallback? onOvernightLongPress;
  final int overnightStartMinutes;
  final int overnightEndMinutes;
  final VoidCallback? onOvernightTap;
  final DateTime? scheduledOvernightStart;
  final DateTime? scheduledOvernightEnd;
  final VoidCallback? onCancelScheduledOvernight;
  final bool isActive;

  const QuickMuteAllCard({
    super.key,
    required this.repository,
    this.onOvernightLongPress,
    this.overnightStartMinutes = defaultOvernightStartMinutes,
    this.overnightEndMinutes = defaultOvernightEndMinutes,
    this.onOvernightTap,
    this.scheduledOvernightStart,
    this.scheduledOvernightEnd,
    this.onCancelScheduledOvernight,
    this.isActive = true,
  });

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

class _QuickMuteMorph extends StatefulWidget {
  const _QuickMuteMorph({
    required this.muted,
    required this.animate,
    required this.presets,
    required this.active,
  });

  final bool muted;
  final bool animate;
  final Widget presets;
  final Widget? active;

  @override
  State<_QuickMuteMorph> createState() => _QuickMuteMorphState();
}

class _QuickMuteMorphState extends State<_QuickMuteMorph>
    with SingleTickerProviderStateMixin {
  late final AnimationController _morph = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 320),
    value: widget.muted ? 1 : 0,
  );
  Widget? _lastActive;

  @override
  void initState() {
    super.initState();
    _lastActive = widget.active;
  }

  @override
  void didUpdateWidget(covariant _QuickMuteMorph oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != null) _lastActive = widget.active;
    if (!widget.animate) {
      _morph.value = widget.muted ? 1 : 0;
    } else if (widget.muted != oldWidget.muted) {
      if (widget.muted) {
        _morph.forward();
      } else {
        _morph.reverse();
      }
    }
  }

  @override
  void dispose() {
    _morph.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) {
      return widget.muted ? widget.active! : widget.presets;
    }
    return AnimatedSize(
      alignment: Alignment.topCenter,
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutCubic,
      child: AnimatedBuilder(
        animation: _morph,
        builder: (context, _) {
          if (!_morph.isAnimating || _lastActive == null) {
            return widget.muted ? widget.active! : widget.presets;
          }
          final progress = Curves.easeOutCubic.transform(_morph.value);
          final presetsScale = 1.0 - 0.04 * progress;
          final activeScale = 0.94 + 0.06 * progress;
          return ClipRect(
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                IgnorePointer(
                  ignoring: true,
                  child: ExcludeSemantics(
                    excluding: widget.muted,
                    child: Opacity(
                      opacity: (1.0 - progress).clamp(0.0, 1.0),
                      child: Transform.scale(
                        scale: presetsScale,
                        child: widget.presets,
                      ),
                    ),
                  ),
                ),
                Opacity(
                  opacity: progress.clamp(0.0, 1.0),
                  child: Transform(
                    key: const ValueKey('quick-mute-morph-page'),
                    alignment: Alignment.center,
                    transform: Matrix4.diagonal3Values(
                      activeScale,
                      activeScale,
                      1.0,
                    )..setTranslationRaw(0.0, 6.0 * (1.0 - progress), 0.0),
                    child: IgnorePointer(
                      ignoring: true,
                      child: ExcludeSemantics(
                        excluding: !widget.muted,
                        child: _lastActive!,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _SanctuaryBreathingIcon extends StatefulWidget {
  const _SanctuaryBreathingIcon({
    required this.active,
    required this.pulseToken,
    required this.color,
    required this.isDark,
  });

  final bool active;
  final int pulseToken;
  final Color color;
  final bool isDark;

  @override
  State<_SanctuaryBreathingIcon> createState() =>
      _SanctuaryBreathingIconState();
}

class _SanctuaryBreathingIconState extends State<_SanctuaryBreathingIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1600),
  );
  bool? _reduced;

  void _trigger() {
    if (widget.active && _reduced == false) {
      _breath.forward(from: 0);
    } else {
      _breath.value = 0;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = PresentationMotion.reduce(context);
    if (_reduced != reduced) {
      _reduced = reduced;
      _trigger();
    }
  }

  @override
  void didUpdateWidget(covariant _SanctuaryBreathingIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active) {
      _breath.value = 0;
    } else if (!oldWidget.active || widget.pulseToken != oldWidget.pulseToken) {
      _trigger();
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final baseAlpha = widget.isDark ? 0.16 : 0.12;
    return AnimatedBuilder(
      animation: _breath,
      builder: (context, child) {
        final t = _breath.value;
        // Two gentle breathing waves that settle peacefully to rest.
        final wave = t > 0 && t < 1 ? math.sin(2 * math.pi * t).abs() : 0.0;
        final haloAlpha = baseAlpha + 0.16 * wave;
        final iconScale = 1.0 + 0.07 * wave;
        return Container(
          key: const ValueKey('quick-mute-sanctuary-aura'),
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: widget.color.withValues(alpha: haloAlpha),
            borderRadius: BorderRadius.circular(10),
            boxShadow: wave > 0.01
                ? [
                    BoxShadow(
                      color: widget.color.withValues(alpha: 0.28 * wave),
                      blurRadius: 10 * wave,
                      spreadRadius: 1.5 * wave,
                    ),
                  ]
                : null,
          ),
          child: Transform.scale(scale: iconScale, child: child),
        );
      },
      child: Icon(
        Icons.notifications_paused_rounded,
        size: 20,
        color: widget.color,
      ),
    );
  }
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
    final animate = widget.isActive && !PresentationMotion.reduce(context);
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
        _QuickMuteMorph(
          muted: mute != null,
          animate: animate,
          presets: _buildPresets(context, isDark),
          active: mute == null ? null : _buildActive(context, isDark, mute),
        ),
      ],
    );
  }

  String _overnightWindowLabel() {
    final use24Hour = widget.repository.use24HourFormat;
    final startStr = formatMinutesLabel(
      widget.overnightStartMinutes,
      use24Hour: use24Hour,
    );
    final endStr = formatMinutesLabel(
      widget.overnightEndMinutes,
      use24Hour: use24Hour,
    );
    return '$startStr – $endStr';
  }

  void _handleOvernightTap() {
    if (_busy) return;
    if (widget.onOvernightTap != null) {
      unawaited(
        HapticFeedback.selectionClick().catchError((Object error) {
          debugPrint('Overnight Quick Mute haptic feedback failed: $error');
        }),
      );
      widget.onOvernightTap!.call();
      return;
    }
    final window = computeOvernightWindow(
      now: DateTime.now(),
      startMinutes: widget.overnightStartMinutes,
      endMinutes: widget.overnightEndMinutes,
    );
    if (window.startsImmediately && window.duration > Duration.zero) {
      _runAction(
        () => widget.repository.setTemporaryMute(
          appId: QuickMuteAllCard.overrideKey,
          duration: window.duration,
        ),
      );
    }
  }

  void _handleOvernightLongPress() {
    if (_busy) return;
    unawaited(
      HapticFeedback.mediumImpact().catchError((Object error) {
        debugPrint('Overnight Quick Mute haptic feedback failed: $error');
      }),
    );
    widget.onOvernightLongPress?.call();
  }

  Widget _buildPresets(BuildContext context, bool isDark) {
    final scheduledStart = widget.scheduledOvernightStart;
    final scheduledEnd = widget.scheduledOvernightEnd;
    final hasScheduledOvernight =
        scheduledStart != null && scheduledEnd != null;
    final windowLabel = _overnightWindowLabel();
    const overnightTooltip = 'Tap to mute overnight · Hold to customize times';

    Widget buildDurationPill(Duration d) => _pill(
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
    );

    Widget buildOvernightPill({required bool showWindowInline}) => _pill(
      context: context,
      isDark: isDark,
      key: const Key('quick-mute-overnight'),
      icon: Icons.nights_stay_outlined,
      label: showWindowInline ? 'Overnight · $windowLabel' : 'Overnight',
      tooltip: overnightTooltip,
      semanticLabel:
          'Overnight, $windowLabel. Tap to mute overnight, hold to customize times',
      highlighted: hasScheduledOvernight,
      onTap: _handleOvernightTap,
      onLongPress: _handleOvernightLongPress,
    );

    return Column(
      key: const ValueKey('presets'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        LayoutBuilder(
          builder: (context, constraints) {
            final textScale = MediaQuery.textScalerOf(context).scale(1);
            final singleRow = constraints.maxWidth >= 380 && textScale <= 1.1;

            if (singleRow) {
              return Row(
                children: [
                  for (var i = 0; i < QuickMuteAllCard.presets.length; i++) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: buildDurationPill(QuickMuteAllCard.presets[i]),
                    ),
                  ],
                  const SizedBox(width: 8),
                  Expanded(
                    flex: 3,
                    child: buildOvernightPill(showWindowInline: false),
                  ),
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    for (var i = 0; i < QuickMuteAllCard.presets.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(
                        child: buildDurationPill(QuickMuteAllCard.presets[i]),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 8),
                buildOvernightPill(showWindowInline: true),
              ],
            );
          },
        ),
        if (hasScheduledOvernight) ...[
          const SizedBox(height: 10),
          _buildScheduledOvernightBanner(
            context,
            isDark,
            scheduledStart,
            scheduledEnd,
          ),
        ],
      ],
    );
  }

  Widget _buildScheduledOvernightBanner(
    BuildContext context,
    bool isDark,
    DateTime start,
    DateTime end,
  ) {
    final colors = Theme.of(context).colorScheme;
    final use24Hour = widget.repository.use24HourFormat;
    final startLabel = formatMinutesLabel(
      start.hour * 60 + start.minute,
      use24Hour: use24Hour,
    );
    final endLabel = formatMinutesLabel(
      end.hour * 60 + end.minute,
      use24Hour: use24Hour,
    );
    final summaryText = 'Overnight mute scheduled · $startLabel – $endLabel';

    return Container(
      key: const Key('quick_mute_overnight_scheduled_banner'),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: colors.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: colors.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.45),
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final textScale = MediaQuery.textScalerOf(context).scale(1);
          final stackCancel = constraints.maxWidth < 260 || textScale > 1.35;

          final infoRow = Row(
            children: [
              Icon(
                Icons.nights_stay_rounded,
                size: 18,
                color: colors.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  summaryText,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: colors.onSecondaryContainer,
                  ),
                ),
              ),
            ],
          );

          final cancelButton = TextButton(
            key: const Key('quick-mute-overnight-cancel'),
            onPressed: _busy ? null : widget.onCancelScheduledOvernight,
            style: TextButton.styleFrom(
              foregroundColor: colors.primary,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: const Size(0, 36),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(
              'Cancel',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          );

          if (stackCancel) {
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                infoRow,
                const SizedBox(height: 6),
                Align(alignment: Alignment.centerRight, child: cancelButton),
              ],
            );
          }

          return Row(
            children: [
              Expanded(child: infoRow),
              const SizedBox(width: 8),
              cancelButton,
            ],
          );
        },
      ),
    );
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
    final remainingProgress = _remainingProgress(mute);

    return Container(
      key: const ValueKey('active'),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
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
              _SanctuaryBreathingIcon(
                active: widget.isActive,
                pulseToken: mute.endDateTime.millisecondsSinceEpoch,
                color: colors.primary,
                isDark: isDark,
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
                      key: ValueKey(
                        widget.isActive && !PresentationMotion.reduce(context),
                      ),
                      duration:
                          widget.isActive && !PresentationMotion.reduce(context)
                          ? const Duration(milliseconds: 180)
                          : Duration.zero,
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
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: TweenAnimationBuilder<double>(
              key: ValueKey(
                widget.isActive && !PresentationMotion.reduce(context),
              ),
              tween: Tween(end: remainingProgress),
              duration: widget.isActive && !PresentationMotion.reduce(context)
                  ? const Duration(milliseconds: 250)
                  : Duration.zero,
              curve: Curves.easeOut,
              builder: (context, progress, _) => LinearProgressIndicator(
                key: const Key('quick_mute_all_progress'),
                value: progress,
                semanticsValue: '${(remainingProgress * 100).round()}%',
                minHeight: 4,
                backgroundColor: colors.onSecondaryContainer.withValues(
                  alpha: isDark ? 0.18 : 0.15,
                ),
                valueColor: AlwaysStoppedAnimation<Color>(colors.primary),
              ),
            ),
          ),
          const SizedBox(height: 6),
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
                    TactilePress(
                      enabled: !_busy,
                      pressedScale: 0.96,
                      child: extendButton,
                    ),
                    const SizedBox(height: 8),
                    TactilePress(
                      enabled: !_busy,
                      pressedScale: 0.96,
                      child: endButton,
                    ),
                  ],
                );
              }
              return Row(
                children: [
                  Expanded(
                    child: TactilePress(
                      enabled: !_busy,
                      pressedScale: 0.96,
                      child: extendButton,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TactilePress(
                      enabled: !_busy,
                      pressedScale: 0.96,
                      child: endButton,
                    ),
                  ),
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
    VoidCallback? onLongPress,
    String? tooltip,
    String? semanticLabel,
    bool highlighted = false,
  }) {
    final colors = Theme.of(context).colorScheme;
    final bg = highlighted
        ? colors.secondaryContainer
        : (isDark
            ? AppTheme.darkSurfaceContainer
            : AppTheme.lightSurfaceContainer);
    final fg = highlighted
        ? colors.onSecondaryContainer
        : colors.onSurfaceVariant;
    final borderColor = highlighted
        ? colors.primary.withValues(alpha: isDark ? 0.5 : 0.4)
        : colors.outlineVariant.withValues(alpha: isDark ? 0.35 : 0.3);

    Widget pillContent = Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 16, color: fg),
        const SizedBox(width: 4),
        Flexible(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
        ),
      ],
    );

    if (semanticLabel != null) {
      pillContent = Semantics(
        label: semanticLabel,
        child: ExcludeSemantics(child: pillContent),
      );
    }

    Widget pill = TactilePress(
      enabled: !_busy,
      pressedScale: 0.96,
      child: Material(
        key: key,
        color: bg,
        elevation: 1,
        shadowColor: colors.shadow.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          onTap: _busy ? null : onTap,
          onLongPress: _busy ? null : onLongPress,
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: borderColor),
            ),
            child: pillContent,
          ),
        ),
      ),
    );

    if (tooltip != null) {
      pill = Tooltip(
        message: tooltip,
        triggerMode: onLongPress != null
            ? TooltipTriggerMode.manual
            : TooltipTriggerMode.longPress,
        child: pill,
      );
    }

    return pill;
  }
}
