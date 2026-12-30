import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../domain/engine/activity_grouping.dart';
import '../../domain/models/bulk_apply.dart';
import '../../domain/models/managed_app.dart';
import '../../domain/models/insights.dart';
import '../../domain/models/schedule_rule.dart';
import '../../platform/android_notification_platform.dart';
import '../../platform/platform_factory.dart';
import '../theme/app_page_route.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/app_icon_avatar.dart';
import '../widgets/stitch_switch.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_dialog.dart';
import '../widgets/bulk_apply_result_sheet.dart';
import '../widgets/quick_mute_card.dart';
import '../widgets/animated_fab_label.dart';
import '../widgets/apps_floating_actions.dart';
import '../widgets/navigation_aware_fab_location.dart';
import '../widgets/bottom_sheet_constraints.dart';
import '../widgets/stitch_header.dart';
import '../widgets/app_icon_fallback.dart';
import '../widgets/metric_card_style.dart';
import '../widgets/animated_metric_count.dart';
import '../widgets/tactile_press.dart';
import 'add_apps_screen.dart';
import 'app_details_screen.dart';
import 'bulk_apply_screen.dart';
import 'permission_screen.dart';
import 'insights_screen.dart';
import 'schedule_editor_screen.dart';

/// Which part of the home experience a [DashboardScreen] renders.
enum DashboardView {
  /// Dashboard tab: greeting, metrics, Quick Mute card and the digest overview.
  home,

  /// Rules tab: the managed apps catalog.
  rules,
}

/// Dashboard and Rules screens adhering strictly to Botanical Sanctuary / Nocturne design:
/// - Responsive layout: Single column on phone (< 600dp), 2-Column Bento Split (5 : 7) on tablet (>= 600dp)
/// - Home: Editorial Greeting card, Bento metrics (Intercepted & Permitted),
///   Quick Mute · All apps card and the Catch-Up Digest overview card
/// - Rules: Managed Apps catalog with real native app icons from PackageManager
class DashboardScreen extends StatefulWidget {
  final ScheduleRepository repository;
  final DashboardView view;
  final VoidCallback? onOpenDigest;
  final VoidCallback? onOpenSilenced;
  final VoidCallback? onOpenAllowed;
  final VoidCallback? onOpenOvernightSettings;
  final bool initialShowRestorationBanner;
  final bool isActive;

  const DashboardScreen({
    super.key,
    required this.repository,
    this.view = DashboardView.rules,
    this.onOpenDigest,
    this.onOpenSilenced,
    this.onOpenAllowed,
    this.onOpenOvernightSettings,
    this.initialShowRestorationBanner = false,
    this.isActive = true,
  });

  @override
  State<DashboardScreen> createState() => DashboardScreenState();
}

enum _GreetingPeriod { morning, afternoon, evening, night }

class _GreetingIcon extends StatefulWidget {
  const _GreetingIcon({
    super.key,
    required this.icon,
    required this.period,
    required this.active,
    required this.size,
    required this.color,
  });

  final IconData icon;
  final _GreetingPeriod period;
  final bool active;
  final double size;
  final Color color;

  @override
  State<_GreetingIcon> createState() => _GreetingIconState();
}

class _GreetingIconState extends State<_GreetingIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1400),
  );
  bool? _reduceMotion;

  void _start() {
    if (!widget.active || _reduceMotion != false) {
      _animation.value = 1;
    } else {
      _animation.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = PresentationMotion.reduce(context);
    if (_reduceMotion != reduced) {
      _reduceMotion = reduced;
      _start();
    }
  }

  @override
  void didUpdateWidget(covariant _GreetingIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active ||
        widget.period != oldWidget.period) {
      _start();
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ExcludeSemantics(
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: AnimatedBuilder(
          animation: _animation,
          builder: (context, _) {
            final progress = Curves.easeOut.transform(_animation.value);
            final glow = math.sin(math.pi * _animation.value);
            final rise = widget.period == _GreetingPeriod.morning
                ? 3.0 * (1 - progress)
                : 0.0;
            return Stack(
              clipBehavior: Clip.none,
              alignment: Alignment.center,
              children: [
                Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: [
                      BoxShadow(
                        color: widget.color.withValues(alpha: 0.08 + 0.18 * glow),
                        blurRadius: 12 + 5 * glow,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
                Transform.translate(
                  offset: Offset(0, rise),
                  child: Opacity(
                    opacity: 0.65 + 0.35 * progress,
                    child: Icon(
                      widget.icon,
                      size: widget.size,
                      color: widget.color,
                    ),
                  ),
                ),
                if (widget.period == _GreetingPeriod.night) ...[
                  Positioned(
                    top: -3,
                    right: -3,
                    child: Opacity(
                      opacity: 0.45 + 0.55 * glow,
                      child: Icon(
                        Icons.star_rounded,
                        size: 6,
                        color: widget.color,
                      ),
                    ),
                  ),
                  Positioned(
                    bottom: 1,
                    left: -3,
                    child: Opacity(
                      opacity: 0.45 + 0.55 * glow,
                      child: Icon(
                        Icons.star_rounded,
                        size: 4,
                        color: widget.color,
                      ),
                    ),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );
  }
}

class _InsightsEntranceIcon extends StatefulWidget {
  const _InsightsEntranceIcon({required this.active, required this.color});

  final bool active;
  final Color color;

  @override
  State<_InsightsEntranceIcon> createState() => _InsightsEntranceIconState();
}

class _InsightsEntranceIconState extends State<_InsightsEntranceIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  bool? _reduced;
  bool _hasAnimated = false;

  void _syncAnimation() {
    if (_reduced != false) {
      _animation.value = 1;
      return;
    }
    if (!widget.active) {
      _animation.value = 1;
      return;
    }
    if (!_hasAnimated) {
      _hasAnimated = true;
      _animation.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = PresentationMotion.reduce(context);
    if (_reduced != reduced) {
      _reduced = reduced;
      _syncAnimation();
    }
  }

  @override
  void didUpdateWidget(covariant _InsightsEntranceIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncAnimation();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    builder: (context, child) {
      final eased = Curves.easeOutBack.transform(_animation.value).clamp(0.0, 1.08);
      final progress = Curves.easeOut.transform(_animation.value);
      return Transform.translate(
        key: const ValueKey('dashboard-insights-icon-motion'),
        offset: Offset(0, 4 * (1 - progress)),
        child: Transform.scale(
          scale: 0.86 + 0.14 * eased,
          child: Opacity(
            opacity: 0.4 + 0.6 * progress,
            child: child,
          ),
        ),
      );
    },
    child: Icon(Icons.insights_rounded, size: 20, color: widget.color),
  );
}

class _DigestHighlight extends StatefulWidget {
  const _DigestHighlight({
    required this.count,
    required this.active,
    required this.color,
    required this.child,
  });

  final int? count;
  final bool active;
  final Color color;
  final Widget child;

  @override
  State<_DigestHighlight> createState() => _DigestHighlightState();
}

class _DigestHighlightState extends State<_DigestHighlight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  bool _reduced = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = PresentationMotion.reduce(context);
    if (_reduced) _animation.value = 0;
  }

  @override
  void didUpdateWidget(covariant _DigestHighlight oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.active || widget.count == null) {
      _animation.value = 0;
    } else if (!_reduced &&
        oldWidget.count != null &&
        widget.count! > oldWidget.count!) {
      _animation.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _animation,
    child: widget.child,
    builder: (context, child) {
      final t = _animation.value;
      final envelope = math.sin(math.pi * t);
      final angle = t > 0 && t < 1
          ? 0.16 * math.sin(3 * math.pi * t) * (1 - t)
          : 0.0;
      final scale = 1.0 + 0.12 * envelope;
      return DecoratedBox(
        key: const ValueKey('dashboard-digest-icon-highlight'),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: widget.color.withValues(alpha: 0.22 * envelope),
        ),
        child: Transform.rotate(
          angle: angle,
          child: Transform.scale(scale: scale, child: child),
        ),
      );
    },
  );
}

class _DashboardCascadeItem extends StatefulWidget {
  const _DashboardCascadeItem({
    required this.index,
    required this.active,
    required this.child,
  });

  final int index;
  final bool active;
  final Widget child;

  @override
  State<_DashboardCascadeItem> createState() => _DashboardCascadeItemState();
}

class _DashboardCascadeItemState extends State<_DashboardCascadeItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: 280 + widget.index * 45),
  );
  bool? _reduced;
  bool _hasAnimated = false;

  void _syncAnimation() {
    if (_reduced != false || !widget.active) {
      _animation.value = 1;
      return;
    }
    if (!_hasAnimated) {
      _hasAnimated = true;
      _animation.forward(from: 0);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = PresentationMotion.reduce(context);
    if (_reduced != reduced) {
      _reduced = reduced;
      _syncAnimation();
    }
  }

  @override
  void didUpdateWidget(covariant _DashboardCascadeItem oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _syncAnimation();
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final totalMs = 280 + widget.index * 45;
    final begin = (widget.index * 45) / totalMs;
    return AnimatedBuilder(
      animation: _animation,
      child: widget.child,
      builder: (context, child) {
        final settled = _reduced != false || _animation.value >= 1;
        final local = settled
            ? 1.0
            : ((_animation.value - begin) / (1 - begin)).clamp(0.0, 1.0);
        final curved = settled ? 1.0 : Curves.easeOutCubic.transform(local);
        return Opacity(
          opacity: 0.4 + 0.6 * curved,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - curved)),
            child: child,
          ),
        );
      },
    );
  }
}

class DashboardScreenState extends State<DashboardScreen>
    with WidgetsBindingObserver {
  late bool _isPermissionGranted =
      widget.repository.cachedNotificationAccessGranted ?? true;
  late bool _showRestorationBanner;
  final Set<String> _selectedAppIds = <String>{};
  int _unreviewedDigestCount = 0;
  bool _digestHasLoaded = false;
  bool _digestUnavailable = false;
  int _digestLoadVersion = 0;
  int? _silencedCount;
  int? _allowedCount;
  bool _activityCountsUnavailable = false;
  int _activityLoadGeneration = 0;
  bool _dashboardRefreshInFlight = false;
  bool _dashboardRefreshPending = false;
  bool _dashboardDirty = false;
  Insights? _insights;
  bool _fabExtended = true;
  bool _showHistoryApps = false;
  final Set<String> _busyHistoryApps = {};
  final GlobalKey<AppsFloatingActionsState> _appsActionsKey =
      GlobalKey<AppsFloatingActionsState>();
  Timer? _rulesRefreshTimer;
  bool _isForeground = true;

  bool get _isHome => widget.view == DashboardView.home;

  void resetAppsTab() {
    if (!_showHistoryApps && _selectedAppIds.isEmpty) return;
    setState(() {
      _showHistoryApps = false;
      _selectedAppIds.clear();
    });
    _scheduleRulesRefresh();
  }

  @override
  void initState() {
    super.initState();
    _showRestorationBanner = widget.initialShowRestorationBanner;
    WidgetsBinding.instance.addObserver(this);
    _checkPermission();
    InstalledAppsCache.instance.addListener(_onInstalledAppsChanged);
    widget.repository.addListener(_scheduleRulesRefresh);
    _scheduleRulesRefresh();
    if (_isHome) {
      AndroidNotificationPlatform.addActivityUpdatedListener(
        _onActivityUpdated,
      );
      if (widget.isActive) {
        unawaited(_requestDashboardRefresh());
      } else {
        _dashboardDirty = true;
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    InstalledAppsCache.instance.removeListener(_onInstalledAppsChanged);
    widget.repository.removeListener(_scheduleRulesRefresh);
    _rulesRefreshTimer?.cancel();
    AndroidNotificationPlatform.removeActivityUpdatedListener(
      _onActivityUpdated,
    );
    super.dispose();
  }

  void _onActivityUpdated() {
    if (!_isHome || !mounted) return;
    if (!widget.isActive || !_isForeground) {
      _dashboardDirty = true;
      return;
    }
    unawaited(_requestDashboardRefresh());
  }

  void _onInstalledAppsChanged() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(covariant DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_scheduleRulesRefresh);
      widget.repository.addListener(_scheduleRulesRefresh);
    }
    if (oldWidget.repository != widget.repository ||
        oldWidget.isActive != widget.isActive ||
        oldWidget.view != widget.view) {
      _scheduleRulesRefresh();
    }
    if (_isHome &&
        !oldWidget.isActive &&
        widget.isActive &&
        _dashboardDirty &&
        !_dashboardRefreshInFlight) {
      unawaited(_requestDashboardRefresh());
    }
  }

  void _scheduleRulesRefresh() {
    _rulesRefreshTimer?.cancel();
    if (_isHome ||
        !widget.isActive ||
        !_isForeground ||
        _showHistoryApps ||
        widget.repository.managedApps.isEmpty) {
      return;
    }
    final now = DateTime.now();
    var next = DateTime(now.year, now.month, now.day, now.hour, now.minute + 1);
    void consider(DateTime? candidate) {
      if (candidate != null && candidate.isAfter(now) && candidate.isBefore(next)) {
        next = candidate;
      }
    }
    for (final app in widget.repository.managedApps) {
      consider(widget.repository.evaluateApp(app, now).nextTransitionTime);
    }
    consider(widget.repository.scheduledGlobalMute?.startDateTime);
    _rulesRefreshTimer = Timer(next.difference(now), () {
      if (!mounted) return;
      setState(() {});
      _scheduleRulesRefresh();
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    if (_isHome && mounted) setState(() {});
    _scheduleRulesRefresh();
    if (state == AppLifecycleState.resumed) {
      _checkPermission();
      if (!_isHome && widget.isActive && mounted) setState(() {});
      if (_isHome) {
        if (widget.isActive) {
          unawaited(_requestDashboardRefresh());
        } else {
          _dashboardDirty = true;
        }
      }
    }
  }

  /// Reloads the digest overview, e.g. when the Dashboard tab is reselected.
  Future<void> refreshDigest() => _requestDashboardRefresh();

  Future<void> _requestDashboardRefresh() async {
    if (!_isHome || !mounted) return;
    if (_dashboardRefreshInFlight) {
      _dashboardRefreshPending = true;
      return;
    }
    _dashboardDirty = false;
    _dashboardRefreshInFlight = true;
    try {
      do {
        _dashboardRefreshPending = false;
        await Future.wait([_loadDashboardMetrics(), _loadInsights()]);
      } while (_dashboardRefreshPending &&
          mounted &&
          widget.isActive &&
          _isForeground);
      if (_dashboardRefreshPending &&
          mounted &&
          (!widget.isActive || !_isForeground)) {
        _dashboardDirty = true;
        _dashboardRefreshPending = false;
      }
    } finally {
      _dashboardRefreshInFlight = false;
    }
  }

  Future<void> _loadDashboardMetrics() async {
    final activityGeneration = ++_activityLoadGeneration;
    final digestVersion = ++_digestLoadVersion;
    try {
      final metrics = await AndroidNotificationPlatform.fetchDashboardMetrics(
        throwOnError: true,
      );
      if (!mounted ||
          activityGeneration != _activityLoadGeneration ||
          digestVersion != _digestLoadVersion) {
        return;
      }
      if (metrics != null) {
        setState(() {
          _silencedCount = metrics.silencedCount;
          _allowedCount = metrics.allowedCount;
          _activityCountsUnavailable = false;
          _digestUnavailable = false;
          _digestHasLoaded = true;
          _unreviewedDigestCount = metrics.unreviewedDigestCount;
        });
        return;
      }
    } on Exception catch (error) {
      debugPrint('Could not load Dashboard metrics: $error');
      if (!mounted ||
          activityGeneration != _activityLoadGeneration ||
          digestVersion != _digestLoadVersion) {
        return;
      }
      setState(() {
        _silencedCount = null;
        _allowedCount = null;
        _activityCountsUnavailable = true;
        _digestUnavailable = true;
      });
      return;
    }
    await Future.wait([_loadActivityCounts(), _loadDigestSummary()]);
  }

  Future<void> _loadActivityCounts() async {
    final generation = ++_activityLoadGeneration;
    try {
      final events = await AndroidNotificationPlatform.fetchNativeActivityLog(
        throwOnError: true,
      );
      if (!mounted || generation != _activityLoadGeneration) return;
      setState(() {
        _silencedCount = events.where(isSilencedActivityEvent).length;
        _allowedCount = events.where(isAllowedActivityEvent).length;
        _activityCountsUnavailable = false;
      });
    } on Exception catch (error) {
      debugPrint('Could not load Dashboard activity counts: $error');
      if (!mounted || generation != _activityLoadGeneration) return;
      setState(() {
        _silencedCount = null;
        _allowedCount = null;
        _activityCountsUnavailable = true;
      });
    }
  }

  Future<void> _loadInsights() async {
    try {
      final data = await AndroidNotificationPlatform.fetchInsights();
      if (mounted) setState(() => _insights = data);
    } catch (error) {
      debugPrint('Could not load Dashboard Insights: $error');
      if (mounted) setState(() => _insights = null);
    }
  }

  Widget _buildInsightsCard() {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day - 6);
    final data = _insights;
    final silenced = data?.buckets
        .where((b) => !b.hour.isBefore(start) && !b.hour.isAfter(now))
        .fold<int>(0, (total, b) => total + b.silenced);
    return Material(
      color: Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: const ValueKey('dashboard-insights'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => Navigator.of(
          context,
        ).push(AppPageRoute<void>(builder: (_) => const InsightsScreen())),
        child: Ink(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: isDark
                ? AppTheme.darkSurfaceContainerLow
                : AppTheme.lightSurfaceContainerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color:
                  (isDark
                          ? AppTheme.darkOutlineVariant
                          : AppTheme.lightOutlineVariant)
                      .withValues(alpha: isDark ? 0.3 : 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'WEEKLY INSIGHTS',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1,
                  color: textMuted,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: primary.withValues(alpha: isDark ? 0.2 : 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: _InsightsEntranceIcon(
                      active: widget.isActive && _isForeground,
                      color: primary,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Your week at a glance',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: textMain,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          data == null
                              ? 'View your local activity trends'
                              : !data.enabled
                              ? 'Collection paused'
                              : '$silenced recorded notifications silenced · last 7 days',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 12,
                            height: 1.4,
                            color: textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, color: textMuted, size: 22),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _loadDigestSummary() async {
    final version = ++_digestLoadVersion;
    try {
      final windows = await AndroidNotificationPlatform.fetchDigest(
        throwOnError: true,
      );
      if (!mounted || version != _digestLoadVersion) return;
      final count = windows.fold<int>(0, (sum, w) => sum + w.unreadCount);
      setState(() {
        _digestUnavailable = false;
        _digestHasLoaded = true;
        _unreviewedDigestCount = count;
      });
    } on Exception catch (error) {
      debugPrint('Could not load Digest summary: $error');
      if (mounted && version == _digestLoadVersion) {
        setState(() => _digestUnavailable = true);
      }
    }
  }

  Widget _buildDigestOverviewCard({
    required bool isDark,
    required Color containerLow,
    required Color borderCol,
    required Color textMain,
    required Color textMuted,
    required Color primary,
    required Color secContainer,
    required Color onSecContainer,
  }) {
    final count = _unreviewedDigestCount;
    final hasNew = count > 0;
    final title = _digestUnavailable
        ? 'Digest unavailable'
        : hasNew
        ? '$count silenced ${count == 1 ? 'notification' : 'notifications'}'
        : 'All caught up';
    final animate = widget.isActive &&
        _isForeground &&
        !PresentationMotion.reduce(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const Key('digest_overview_card'),
        onTap: widget.onOpenDigest,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: containerLow,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(
              color: hasNew ? primary.withValues(alpha: 0.5) : borderCol,
              width: 1.0,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'CATCH-UP DIGEST',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 1.0,
                  color: textMuted,
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: hasNew
                          ? primary.withValues(alpha: isDark ? 0.2 : 0.12)
                          : secContainer,
                      shape: BoxShape.circle,
                    ),
                    child: _DigestHighlight(
                      count: _digestUnavailable || !_digestHasLoaded
                          ? null
                          : count,
                      active: widget.isActive && _isForeground,
                      color: primary,
                      child: Icon(
                        _digestUnavailable
                            ? Icons.error_outline
                            : hasNew
                            ? Icons.mark_email_unread_outlined
                            : Icons.done_all_rounded,
                        size: 20,
                        color: hasNew ? primary : onSecContainer,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Semantics(
                          label: title,
                          child: ExcludeSemantics(
                            child: AnimatedSwitcher(
                              key: ValueKey(animate),
                              duration: animate
                                  ? const Duration(milliseconds: 220)
                                  : Duration.zero,
                              layoutBuilder: (current, previous) => Stack(
                                alignment: Alignment.centerLeft,
                                children: [...previous, ?current],
                              ),
                              child: Text(
                                title,
                                key: ValueKey(title),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700,
                                  color: textMain,
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _digestUnavailable
                              ? 'Open Digest to try again.'
                              : hasNew
                              ? 'Review now'
                              : 'Notifications silenced by rules are grouped here by app.',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: hasNew
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: hasNew ? primary : textMuted,
                            height: 1.4,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right_rounded, size: 22, color: textMuted),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openBulkApply() async {
    final result = await Navigator.of(context).push<BulkApplyResult>(
      AppPageRoute(
        builder: (_) => BulkApplyScreen(repository: widget.repository),
      ),
    );
    if (result == null || !mounted) return;
    await showBulkApplyResultSheet(
      context,
      result,
      repository: widget.repository,
    );
  }

  /// Shrinks the Apply Rules button to an icon while scrolling down the list.
  bool _onRulesScroll(UserScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final extended = switch (n.direction) {
      ScrollDirection.reverse => false,
      ScrollDirection.forward => true,
      ScrollDirection.idle => _fabExtended,
    };
    if (extended != _fabExtended) setState(() => _fabExtended = extended);
    return false;
  }

  void _openAddApps() {
    Navigator.of(context).push(
      AppPageRoute(
        builder: (_) => AddAppsScreen(
          repository: widget.repository,
          historyManagement: _showHistoryApps,
        ),
      ),
    );
  }

  Future<void> _manageHistory(ManagedApp app) async {
    if (!_busyHistoryApps.add(app.id)) return;
    try {
      final isDark = Theme.of(context).brightness == Brightness.dark;
      final background = isDark
          ? AppTheme.darkSurfaceContainerLow
          : AppTheme.lightSurfaceContainerLow;
      final surface = isDark
          ? AppTheme.darkSurfaceContainer
          : AppTheme.lightSurfaceContainer;
      final textMain = isDark
          ? AppTheme.darkOnSurface
          : AppTheme.lightOnSurface;
      final textMuted = isDark
          ? AppTheme.darkOnSurfaceVariant
          : AppTheme.lightOnSurfaceVariant;
      final border = isDark
          ? AppTheme.darkOutlineVariant.withValues(alpha: 0.3)
          : AppTheme.lightOutlineVariant.withValues(alpha: 0.35);
      final iconBackground = isDark
          ? AppTheme.darkSecondaryContainer
          : AppTheme.lightSecondaryContainer;
      final iconColor = isDark
          ? AppTheme.darkOnSecondaryContainer
          : AppTheme.lightOnSecondaryContainer;
      final action = await showModalBottomSheet<String>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        constraints: bottomSheetConstraints(context, maxWidth: 560),
        builder: (context) => ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * 0.85,
          ),
          child: Container(
            key: const ValueKey('app-action-sheet'),
            decoration: BoxDecoration(
              color: background,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
              border: Border.all(color: border),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 36,
                        height: 4,
                        decoration: BoxDecoration(
                          color: border,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      app.displayName,
                      style: GoogleFonts.newsreader(
                        fontSize: 22,
                        fontWeight: FontWeight.w600,
                        color: textMain,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'History on. Quick Mute still applies.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        height: 1.45,
                        color: textMuted,
                      ),
                    ),
                    const SizedBox(height: 18),
                    for (final item in [
                      (
                        id: 'add-rules',
                        label: 'Add rules',
                        icon: Icons.schedule_rounded,
                      ),
                      (
                        id: 'stop',
                        label: 'Stop recording',
                        icon: Icons.pause_rounded,
                      ),
                      (
                        id: 'delete',
                        label: 'Delete recorded history',
                        icon: Icons.delete_outline,
                      ),
                    ])
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Material(
                          color: surface,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                            side: BorderSide(color: border),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: ListTile(
                            key: ValueKey('history-action-${item.id}'),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 4,
                            ),
                            leading: Container(
                              width: 40,
                              height: 40,
                              decoration: BoxDecoration(
                                color: iconBackground,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Icon(
                                item.icon,
                                size: 22,
                                color: iconColor,
                              ),
                            ),
                            title: Text(
                              item.label,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: textMain,
                              ),
                            ),
                            trailing: Icon(
                              Icons.chevron_right_rounded,
                              size: 20,
                              color: textMuted,
                            ),
                            onTap: () => Navigator.pop(context, item.id),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      if (!mounted || action == null) return;
      if (action == 'add-rules') {
        await Navigator.of(context).push(
          AppPageRoute(
            builder: (_) => ScheduleEditorScreen(
              repository: widget.repository,
              targetApp: app,
            ),
          ),
        );
      } else if (action == 'stop') {
        await widget.repository.stopHistoryOnly(app.id);
        if (mounted) {
          AppToast.show(
            context,
            message: 'Recording stopped. Existing history is kept.',
          );
        }
      } else if (action == 'delete') {
        final displayLabel =
            app.userId != 0 && !app.displayName.toLowerCase().contains('dual')
            ? '${app.displayName} (Profile ${app.userId})'
            : app.displayName;
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AppConfirmationDialog(
            title: 'Delete history for $displayLabel?',
            message:
                'Deletes notifications recorded in History-only mode, including their '
                'digest entries. Recording stays on. Other activity is kept.',
            destructive: true,
            confirmLabel: 'Delete',
            confirmKey: const ValueKey('history-delete-confirm'),
            onCancel: () => Navigator.pop(context, false),
            onConfirm: () => Navigator.pop(context, true),
          ),
        );
        if (confirmed != true || !mounted) return;
        await AndroidNotificationPlatform.deleteHistoryForApp(
          app.packageName,
          userId: app.userId,
        );
        if (mounted) {
          AppToast.show(context, message: 'Recorded history deleted.');
        }
      }
    } catch (error, stack) {
      debugPrint('History app action failed: $error\n$stack');
      if (mounted) {
        AppToast.show(
          context,
          message: error is PlatformException
              ? error.message ?? 'Could not update this app. Please try again.'
              : 'Could not update this app. Please try again.',
          type: AppToastType.error,
        );
      }
    } finally {
      _busyHistoryApps.remove(app.id);
    }
  }

  Widget _buildManagedAppsHeader(
    int count,
    bool isDark, {
    String label = 'MANAGED APPS',
    String countKey = 'managed-apps-count',
    List<ManagedApp>? selectionApps,
    bool showSelectionAction = false,
  }) {
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final background = isDark
        ? AppTheme.darkSecondaryContainer
        : AppTheme.lightSecondaryContainer;
    final foreground = isDark
        ? AppTheme.darkOnSecondaryContainer
        : AppTheme.lightOnSecondaryContainer;
    final allSelected = selectionApps != null &&
        selectionApps.isNotEmpty &&
        selectionApps.every((app) => _selectedAppIds.contains(app.id));
    final action = allSelected ? 'Deselect all' : 'Select all';
    final actionTextStyle = GoogleFonts.plusJakartaSans(
      fontSize: 11,
      fontWeight: FontWeight.w700,
    );
    return Row(
      key: ValueKey('$countKey-header'),
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  label,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: textMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Text(
                  '$count',
                  key: ValueKey(countKey),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: foreground,
                  ),
                ),
              ),
            ],
          ),
        ),
        if (selectionApps != null) ...[
          Stack(
            alignment: Alignment.centerRight,
            children: [
              Visibility(
                visible: false,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text('Deselect all', style: actionTextStyle),
                ),
              ),
              if (showSelectionAction)
                TactilePress(
                  pressedScale: 0.96,
                  enabled: selectionApps.isNotEmpty,
                  child: TextButton(
                    key: ValueKey('$countKey-select-all'),
                    onPressed: selectionApps.isEmpty
                        ? null
                        : () => setState(() {
                            if (allSelected) {
                              _selectedAppIds.removeAll(
                                selectionApps.map((app) => app.id),
                              );
                            } else {
                              _selectedAppIds.addAll(
                                selectionApps.map((app) => app.id),
                              );
                            }
                          }),
                    style: TextButton.styleFrom(
                      minimumSize: Size.zero,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      visualDensity: VisualDensity.standard,
                      textStyle: actionTextStyle,
                    ),
                    child: Semantics(
                      label: '$action ${label.toLowerCase()} apps',
                      child: ExcludeSemantics(child: Text(action)),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _buildHistoryAppsSliver(List<ManagedApp> apps, bool isDark) {
    final sorted = [...apps]
      ..sort((a, b) {
        final byName = a.displayName.toLowerCase().compareTo(
          b.displayName.toLowerCase(),
        );
        return byName != 0 ? byName : a.packageName.compareTo(b.packageName);
      });
    final surface = isDark
        ? AppTheme.darkSurfaceContainer
        : AppTheme.lightSurfaceContainer;
    final containerHigh = isDark
        ? AppTheme.darkSurfaceContainerHigh
        : AppTheme.lightSurfaceContainerHigh;
    final border = isDark
        ? AppTheme.darkOutlineVariant.withOpacity(0.3)
        : AppTheme.lightOutlineVariant.withOpacity(0.35);
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final statusBackground = isDark
        ? AppTheme.darkSecondaryContainer
        : AppTheme.lightSecondaryContainer;
    final statusForeground = isDark
        ? AppTheme.darkOnSecondaryContainer
        : AppTheme.lightOnSecondaryContainer;
    if (sorted.isEmpty) {
      return SliverToBoxAdapter(
        child: Column(
          children: [
            const SizedBox(height: 36),
            Text(
              'No apps recording history yet',
              style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            Text(
              'Choose apps to record without setting up rules.',
              textAlign: TextAlign.center,
              style: TextStyle(color: textMuted),
            ),
            const SizedBox(height: 16),
            TactilePress(
              pressedScale: 0.96,
              child: ElevatedButton.icon(
                onPressed: _openAddApps,
                icon: const Icon(Icons.add_rounded),
                label: const Text('Add Apps'),
              ),
            ),
          ],
        ),
      );
    }
    return SliverList.builder(
      itemCount: sorted.length,
      itemBuilder: (context, index) {
        final app = sorted[index];
        return _buildAppCard(
          key: ValueKey('history-app-${app.appKey}'),
          app: app,
          isDark: isDark,
          container: surface,
          containerHigh: containerHigh,
          borderCol: border,
          textMain: textMain,
          textMuted: textMuted,
          primary: primary,
          statusText: app.isDormantVault ? 'UNINSTALLED' : 'HISTORY ON',
          statusBg: app.isDormantVault ? containerHigh : statusBackground,
          statusFg: app.isDormantVault ? textMuted : statusForeground,
          detailText: app.isDormantVault
              ? 'Waiting for install'
              : 'Recording notifications',
          detailIcon: Icons.history_rounded,
          isDimmed: app.isDormantVault,
          onTap: () => _manageHistory(app),
        );
      },
    );
  }

  Widget _buildAddAppFab(bool isDark) {
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final onPrimary = isDark ? AppTheme.darkOnPrimary : AppTheme.lightOnPrimary;
    return FloatingActionButton.extended(
      key: ValueKey(
        _showHistoryApps ? 'history-add-app-fab' : 'rules-add-app-fab',
      ),
      heroTag: 'apps-add-app-fab',
      onPressed: _openAddApps,
      tooltip: 'Add apps',
      backgroundColor: primary,
      foregroundColor: onPrimary,
      extendedIconLabelSpacing: 0,
      extendedPadding: const EdgeInsets.symmetric(horizontal: 18),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      icon: const Icon(Icons.add_rounded),
      label: AnimatedFabLabel(extended: _fabExtended, label: 'Add app'),
    );
  }

  Widget _buildAppsFabs(bool isDark, {VoidCallback? onExited}) {
    final showAddApp = _showHistoryApps
        ? widget.repository.historyApps.isNotEmpty
        : widget.repository.managedApps.isNotEmpty;
    return AppsFloatingActions(
      key: onExited == null ? _appsActionsKey : UniqueKey(),
      isHistory: _showHistoryApps,
      isActive: onExited == null && widget.isActive,
      exitOnMount: onExited != null,
      onExited: onExited,
      initialModeProgress: onExited == null
          ? null
          : _appsActionsKey.currentState?.modeProgress,
      initialVisibility: onExited == null
          ? null
          : _appsActionsKey.currentState?.visibility,
      addAppButton: showAddApp ? _buildAddAppFab(isDark) : null,
      applyRulesButton: _buildApplyRulesFab(isDark),
    );
  }

  Widget? buildFloatingActionsExit(VoidCallback onExited) {
    if (_selectedAppIds.isNotEmpty ||
        (_showHistoryApps && widget.repository.historyApps.isEmpty)) {
      return null;
    }
    return _buildAppsFabs(
      Theme.of(context).brightness == Brightness.dark,
      onExited: onExited,
    );
  }

  Widget _buildApplyRulesFab(bool isDark) {
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final onPrimary = isDark ? AppTheme.darkOnPrimary : AppTheme.lightOnPrimary;
    return FloatingActionButton.extended(
      key: const ValueKey('rules-apply-fab'),
      heroTag: 'rules-apply-fab',
      onPressed: _openBulkApply,
      tooltip: 'Apply rules to many apps',
      backgroundColor: primary,
      foregroundColor: onPrimary,
      extendedIconLabelSpacing: 0,
      extendedPadding: const EdgeInsets.symmetric(horizontal: 18),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      icon: const Icon(Icons.playlist_add_check_rounded),
      label: AnimatedFabLabel(extended: _fabExtended, label: 'Apply rules'),
    );
  }

  Future<void> _checkPermission() async {
    final granted = await widget.repository.refreshNotificationAccess(
      force: true,
    );
    if (mounted) {
      setState(() => _isPermissionGranted = granted);
    }
  }

  String _getTimeBasedQuote() {
    final hour = DateTime.now().hour;
    final minute = DateTime.now().minute;
    if (hour >= 5 && hour < 12) {
      const morningQuotes = [
        'Guard your attention — clarity lives in the quiet.',
        'Begin your day with purpose. Let silence shape your thoughts.',
        'A calm morning sets the tone for a deliberate day.',
      ];
      return morningQuotes[(minute ~/ 10) % morningQuotes.length];
    } else if (hour >= 12 && hour < 17) {
      const afternoonQuotes = [
        'Deep focus is a superpower in a world full of noise.',
        'Where your attention flows, your life grows.',
        'Distraction is the enemy of craft and deep work.',
      ];
      return afternoonQuotes[(minute ~/ 10) % afternoonQuotes.length];
    } else if (hour >= 17 && hour < 21) {
      const eveningQuotes = [
        'Disconnect to reconnect with what truly matters tonight.',
        'Leave the day\'s chatter behind and reclaim your peace.',
        'Quiet moments in the evening replenish the creative soul.',
      ];
      return eveningQuotes[(minute ~/ 10) % eveningQuotes.length];
    } else {
      const nightQuotes = [
        'Rest is sacred. Let the world wait until tomorrow.',
      ];
      return nightQuotes[0];
    }
  }

  ({String text, IconData icon, _GreetingPeriod period}) _getGreetingData() {
    final hour = DateTime.now().hour;
    if (hour >= 5 && hour < 12) {
      return (
        text: 'Good morning',
        icon: Icons.light_mode_rounded,
        period: _GreetingPeriod.morning,
      );
    } else if (hour >= 12 && hour < 17) {
      return (
        text: 'Good afternoon',
        icon: Icons.wb_sunny_rounded,
        period: _GreetingPeriod.afternoon,
      );
    } else if (hour >= 17 && hour < 21) {
      return (
        text: 'Good evening',
        icon: Icons.bedtime_rounded,
        period: _GreetingPeriod.evening,
      );
    } else {
      return (
        text: 'Good night',
        icon: Icons.nights_stay_rounded,
        period: _GreetingPeriod.night,
      );
    }
  }

  Future<void> _deleteSelectedApps() async {
    final count = _selectedAppIds.length;
    if (count == 0) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AppConfirmationDialog(
        title: 'Delete $count ${count == 1 ? 'Rule' : 'Rules'}?',
        message:
            'This will stop monitoring the selected ${count == 1 ? 'app' : 'apps'} and remove associated schedule rules from the Apps page.',
        confirmLabel: 'Delete',
        destructive: true,
        onCancel: () => Navigator.of(ctx).pop(false),
        onConfirm: () => Navigator.of(ctx).pop(true),
      ),
    );

    if (confirmed == true) {
      final ids = _selectedAppIds.toList();
      await widget.repository.deleteAppsAndRules(ids);
      setState(() => _selectedAppIds.clear());
      if (mounted) {
        AppToast.show(
          context,
          message:
              'Removed $count ${count == 1 ? 'app' : 'apps'} from Apps page',
        );
      }
    }
  }

  Widget _buildMetricCards({
    required bool isDark,
    required bool isTablet,
    required int? blocked,
    required int? allowed,
  }) {
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? const Color(0xFF9AA79B)
        : AppTheme.lightOnSurfaceVariant;
    final interceptedBackground = AppTheme.interceptedCardBackground(
      isDark: isDark,
    );
    final permittedBackground = isDark
        ? Color.alphaBlend(
            AppTheme.darkSecondary.withValues(alpha: 0.16),
            AppTheme.darkSurfaceContainer,
          )
        : AppTheme.permittedSurface;
    if (!isTablet) {
      Widget phoneCard({
        required String label,
        required int? count,
        required String unit,
        required Color background,
        required VoidCallback? onTap,
        required Key key,
      }) {
        return TactilePress(
          enabled: onTap != null,
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              key: key,
              onTap: onTap,
              borderRadius: BorderRadius.circular(12),
              child: Ink(
                padding: const EdgeInsets.all(16),
                decoration: metricCardDecoration(
                  background: background,
                  isDark: isDark,
                  shadowColor: Colors.black.withOpacity(isDark ? 0.2 : 0.05),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: metricCardLabelStyle(
                        isDark: isDark,
                        color: textMuted,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text.rich(
                      TextSpan(
                        children: [
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            child: AnimatedMetricCount(
                              key: ValueKey('dashboard-count-$label'),
                              count: count,
                              active: widget.isActive,
                              style: GoogleFonts.newsreader(
                                fontSize: 26,
                                height: 34 / 26,
                                fontWeight: FontWeight.w400,
                                color: textMain,
                              ),
                            ),
                          ),
                          const TextSpan(text: ' '),
                          WidgetSpan(
                            alignment: PlaceholderAlignment.baseline,
                            baseline: TextBaseline.alphabetic,
                            child: Text(
                              unit,
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: textMuted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      }

      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: phoneCard(
                label: 'Intercepted',
                count: blocked,
                unit: blocked == 1 ? 'item' : 'items',
                background: interceptedBackground,
                onTap: widget.onOpenSilenced,
                key: const ValueKey('dashboard-intercepted'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: phoneCard(
                label: 'Permitted',
                count: allowed,
                unit: allowed == 1 ? 'item' : 'items',
                background: permittedBackground,
                onTap: widget.onOpenAllowed,
                key: const ValueKey('dashboard-permitted'),
              ),
            ),
          ],
        ),
      );
    }

    final cardBorder = isDark
        ? AppTheme.darkSurfaceContainerHigh.withOpacity(0.3)
        : Colors.transparent;
    final iconMutedBg = isDark
        ? AppTheme.darkSurfaceContainerHigh
        : AppTheme.lightSurfaceContainerHigh;
    final iconMutedFg = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final secContainer = isDark
        ? AppTheme.darkSecondaryContainer
        : AppTheme.lightSecondaryContainer;
    final onSecContainer = isDark
        ? AppTheme.darkOnSecondaryContainer
        : AppTheme.lightOnSecondaryContainer;
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final secondary = isDark ? AppTheme.darkSecondary : AppTheme.lightSecondary;

    Widget tabletCard({
      required IconData icon,
      required Color iconBg,
      required Color iconFg,
      required int? count,
      required String label,
      required Color accent,
      required Color background,
      required VoidCallback? onTap,
      required Key key,
    }) {
      return TactilePress(
        enabled: onTap != null,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: key,
            onTap: onTap,
            borderRadius: BorderRadius.circular(12),
            child: Ink(
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: cardBorder),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.2 : 0.05),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                ],
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: iconBg,
                            shape: BoxShape.circle,
                          ),
                          child: Icon(icon, size: 20, color: iconFg),
                        ),
                        const SizedBox(height: 8),
                        AnimatedMetricCount(
                          key: ValueKey('dashboard-count-$label'),
                          count: count,
                          active: widget.isActive,
                          style: GoogleFonts.newsreader(
                            fontSize: 48,
                            height: 56 / 48,
                            fontWeight: FontWeight.w500,
                            color: textMain,
                            letterSpacing: -0.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          label,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: iconMutedFg,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Container(height: 4, color: accent),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Row(
      children: [
        Expanded(
          child: tabletCard(
            icon: Icons.notifications_off_outlined,
            iconBg: iconMutedBg,
            iconFg: iconMutedFg,
            count: blocked,
            label: 'Intercepted',
            background: interceptedBackground,
            accent: primary.withOpacity(isDark ? 0.3 : 0.2),
            onTap: widget.onOpenSilenced,
            key: const ValueKey('dashboard-intercepted'),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: tabletCard(
            icon: Icons.notifications_active,
            iconBg: secContainer,
            iconFg: onSecContainer,
            count: allowed,
            label: 'Permitted',
            background: permittedBackground,
            accent: secondary.withOpacity(0.3),
            onTap: widget.onOpenAllowed,
            key: const ValueKey('dashboard-permitted'),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppTheme.darkBackground : AppTheme.lightBackground;
    final container = isDark
        ? AppTheme.darkSurfaceContainer
        : AppTheme.lightSurfaceContainer;
    final containerLow = isDark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow;
    final containerHigh = isDark
        ? AppTheme.darkSurfaceContainerHigh
        : AppTheme.lightSurfaceContainerHigh;
    final borderCol = isDark
        ? AppTheme.darkOutlineVariant.withOpacity(0.3)
        : AppTheme.lightOutlineVariant.withOpacity(0.35);
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final secondary = isDark ? AppTheme.darkSecondary : AppTheme.lightSecondary;
    final secContainer = isDark
        ? AppTheme.darkSecondaryContainer
        : AppTheme.lightSecondaryContainer;
    final onSecContainer = isDark
        ? AppTheme.darkOnSecondaryContainer
        : AppTheme.lightOnSecondaryContainer;

    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final apps = widget.repository.managedApps;
        final historyApps = widget.repository.historyApps;
        final greeting = _getGreetingData();

        return Scaffold(
          backgroundColor: bg,
          floatingActionButtonAnimator: _selectedAppIds.isNotEmpty
              ? FloatingActionButtonAnimator.scaling
              : FloatingActionButtonAnimator.noAnimation,
          floatingActionButtonLocation: NavigationAwareFabLocation(
            MediaQuery.paddingOf(context).bottom,
          ),
          floatingActionButton: _isHome
              ? null
              : _selectedAppIds.isNotEmpty
              ? FloatingActionButton.extended(
                  key: const ValueKey('rules-delete-selected'),
                  heroTag: 'rules-delete-selected',
                  onPressed: _deleteSelectedApps,
                  tooltip: 'Delete selected',
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                  extendedPadding: const EdgeInsets.symmetric(horizontal: 18),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  icon: const Icon(Icons.delete_outline_rounded),
                  label: Text(
                    'Delete selected',
                    style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
                  ),
                )
              : _buildAppsFabs(isDark),
          body: SafeArea(
            bottom: MediaQuery.sizeOf(context).width >= 600,
            child: HeaderScrollTransition(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final isTablet = constraints.maxWidth >= 600;

                  // Permission Recovery Banner (if access lost)
                  final Widget? permissionBanner = _isPermissionGranted
                      ? null
                      : Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: isDark
                                ? const Color(0xFF2E1A11)
                                : const Color(0xFFFFF1EB),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: primary.withOpacity(0.5)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.warning_amber_rounded,
                                    color: primary,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    'Notification Access Required',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: textMain,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Schedules are paused until Android Notification Access is reconnected.',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: textMuted,
                                ),
                              ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: TactilePress(
                                  pressedScale: 0.96,
                                  child: ElevatedButton(
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: primary,
                                      foregroundColor: isDark
                                          ? AppTheme.darkOnPrimary
                                          : AppTheme.lightOnPrimary,
                                    ),
                                    onPressed: () {
                                      Navigator.of(context).push(
                                        AppPageRoute(
                                          builder: (_) => PermissionScreen(
                                            repository: widget.repository,
                                            isInitialSetup: false,
                                          ),
                                        ),
                                      );
                                    },
                                    child: const Text('Reconnect Access'),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );

                  // LEFT PANEL WIDGET (Greeting + Metrics + Overrides)
                  final leftColumnContent = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Restoration Banner (if access restored)
                      if (_showRestorationBanner) ...[
                        Container(
                          margin: const EdgeInsets.only(bottom: 16),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: secContainer.withOpacity(0.5),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: secondary.withOpacity(0.4),
                            ),
                          ),
                          child: Row(
                            children: [
                              Icon(
                                Icons.check_circle_rounded,
                                color: secondary,
                                size: 24,
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'Focus Shield Online',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 14,
                                        fontWeight: FontWeight.w700,
                                        color: textMain,
                                      ),
                                    ),
                                    Text(
                                      'ACCESS RESTORED',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: secondary,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              TactilePress(
                                pressedScale: 0.96,
                                child: TextButton(
                                  onPressed: () => setState(
                                    () => _showRestorationBanner = false,
                                  ),
                                  child: const Text('Audit Health'),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],

                      ?permissionBanner,

                      // Sanctuary Editorial Greeting Card
                      _DashboardCascadeItem(
                        index: 0,
                        active: widget.isActive && _isForeground,
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          decoration: BoxDecoration(
                            color: containerLow,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: borderCol, width: 1.0),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(
                                  isDark ? 0.2 : 0.03,
                                ),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Flexible(
                                    child: Text(
                                      greeting.text,
                                      style: GoogleFonts.newsreader(
                                        fontSize: isTablet ? 32 : 28,
                                        fontWeight: FontWeight.w600,
                                        color: textMain,
                                        letterSpacing: -0.4,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  _GreetingIcon(
                                    key: const ValueKey(
                                      'dashboard-greeting-icon',
                                    ),
                                    icon: greeting.icon,
                                    period: greeting.period,
                                    active: widget.isActive,
                                    size: isTablet ? 28 : 24,
                                    color: primary,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                _getTimeBasedQuote(),
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13.5,
                                  color: textMuted,
                                  height: 1.45,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Key Metrics (Stacked Bento Split)
                      _DashboardCascadeItem(
                        index: 1,
                        active: widget.isActive && _isForeground,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _activityCountsUnavailable
                                  ? 'Recorded activity unavailable'
                                  : 'Recorded activity · last 30 days',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 12,
                                color: textMuted,
                              ),
                            ),
                            const SizedBox(height: 8),
                            _buildMetricCards(
                              isDark: isDark,
                              isTablet: isTablet,
                              blocked: _silencedCount,
                              allowed: _allowedCount,
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 16),

                      _DashboardCascadeItem(
                        index: 2,
                        active: widget.isActive && _isForeground,
                        child: QuickMuteAllCard(
                          repository: widget.repository,
                          isActive: widget.isActive && _isForeground,
                          overnightStartMinutes:
                              widget.repository.overnightStartMinutes,
                          overnightEndMinutes:
                              widget.repository.overnightEndMinutes,
                          onOvernightTap: () => _runOvernightMuteAction(
                            () => widget.repository.startOvernightMute(),
                          ),
                          onOvernightLongPress: widget.onOpenOvernightSettings,
                          scheduledOvernightStart:
                              widget
                                  .repository
                                  .scheduledGlobalMute
                                  ?.startDateTime,
                          scheduledOvernightEnd:
                              widget
                                  .repository
                                  .scheduledGlobalMute
                                  ?.endDateTime,
                          onCancelScheduledOvernight: () =>
                              _runOvernightMuteAction(
                                () => widget.repository
                                    .cancelScheduledOvernightMute(),
                              ),
                        ),
                      ),
                    ],
                  );

                  final restingApps = <ManagedApp>[];
                  final reachableApps = <ManagedApp>[];
                  final unavailableApps = <ManagedApp>[];
                  final now = DateTime.now();
                  for (final app in apps) {
                    if (!app.enabled ||
                        InstalledAppsCache.instance.isUninstalled(app.packageName)) {
                      unavailableApps.add(app);
                    } else if (widget.repository.evaluateApp(app, now).isBlocked) {
                      restingApps.add(app);
                    } else {
                      reachableApps.add(app);
                    }
                  }
                  final rulesSections = [
                    (
                      label: 'RESTING NOW',
                      countKey: 'rules-resting-count',
                      apps: restingApps,
                      isBlocked: true,
                    ),
                    (
                      label: 'CAN REACH YOU',
                      countKey: 'rules-reachable-count',
                      apps: reachableApps,
                      isBlocked: false,
                    ),
                    if (unavailableApps.isNotEmpty)
                      (
                        label: 'PAUSED & UNAVAILABLE',
                        countKey: 'rules-unavailable-count',
                        apps: unavailableApps,
                        isBlocked: false,
                      ),
                  ];

                  // RIGHT PANEL WIDGET (Managed Apps List)
                  final rightColumnContent = Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final section in rulesSections) ...[
                        _buildManagedAppsHeader(
                          section.apps.length,
                          isDark,
                          label: section.label,
                          countKey: section.countKey,
                          selectionApps: section.apps,
                          showSelectionAction: _selectedAppIds.isNotEmpty,
                        ),
                        const SizedBox(height: 12),
                        for (final app in section.apps)
                          _buildManagedAppCard(
                            context,
                            app: app,
                            isBlocked: section.isBlocked,
                            isDark: isDark,
                            container: container,
                            containerHigh: containerHigh,
                            borderCol: borderCol,
                            textMain: textMain,
                            textMuted: textMuted,
                            primary: primary,
                            secondary: secondary,
                            secContainer: secContainer,
                            onSecContainer: onSecContainer,
                          ),
                      ],
                      if (apps.isEmpty) ...[
                        Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 36,
                            horizontal: 20,
                          ),
                          decoration: BoxDecoration(
                            color: containerLow,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: borderCol),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                Icons.schedule_rounded,
                                size: 40,
                                color: textMuted,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'No apps managed yet',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: textMain,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Select installed apps to apply quiet schedules and silence distractions.',
                                textAlign: TextAlign.center,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  color: textMuted,
                                ),
                              ),
                              const SizedBox(height: 16),
                              TactilePress(
                                pressedScale: 0.96,
                                child: ElevatedButton.icon(
                                  icon: const Icon(Icons.add_rounded, size: 18),
                                  label: const Text('Add Apps'),
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: primary,
                                    foregroundColor: isDark
                                        ? AppTheme.darkOnPrimary
                                        : AppTheme.lightOnPrimary,
                                  ),
                                  onPressed: _openAddApps,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );

                  if (!_isHome) {
                    final colors = Theme.of(context).colorScheme;
                    final reduceTabMotion = PresentationMotion.reduce(context);
                    final tabAnimationDuration = reduceTabMotion
                        ? Duration.zero
                        : const Duration(milliseconds: 500);
                    final tabs = Container(
                      key: const ValueKey('apps-mode-selector'),
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: colors.outlineVariant.withValues(alpha: 0.65),
                        ),
                      ),
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: IgnorePointer(
                              child: AnimatedAlign(
                                key: ValueKey(reduceTabMotion),
                                duration: tabAnimationDuration,
                                curve: Curves.easeInOutCubic,
                                alignment: _showHistoryApps
                                    ? AlignmentDirectional.centerEnd
                                    : AlignmentDirectional.centerStart,
                                child: FractionallySizedBox(
                                  widthFactor: 0.5,
                                  heightFactor: 1,
                                  child: DecoratedBox(
                                    key: const ValueKey('apps-mode-indicator'),
                                    decoration: ShapeDecoration(
                                      color: colors.primary,
                                      shape: const StadiumBorder(),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          Row(
                            children: [
                              for (final (history, label) in const [
                                (false, 'Rules'),
                                (true, 'History'),
                              ])
                                Expanded(
                                  child: MergeSemantics(
                                    child: Semantics(
                                      selected: _showHistoryApps == history,
                                      inMutuallyExclusiveGroup: true,
                                      child: TactilePress(
                                        pressedScale: 0.96,
                                        child: TextButton(
                                          key: ValueKey('apps-mode-$label'),
                                          onPressed: () {
                                            if (_showHistoryApps == history) {
                                              return;
                                            }
                                            setState(() {
                                              _showHistoryApps = history;
                                              _selectedAppIds.clear();
                                              _fabExtended = true;
                                            });
                                            _scheduleRulesRefresh();
                                          },
                                          style: TextButton.styleFrom(
                                            minimumSize: const Size(0, 48),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 12,
                                            ),
                                            shape: const StadiumBorder(),
                                            backgroundColor: Colors.transparent,
                                            foregroundColor:
                                                _showHistoryApps == history
                                                ? colors.onPrimary
                                                : colors.onSurfaceVariant,
                                          ),
                                          child: TweenAnimationBuilder<Color?>(
                                            key: ValueKey(reduceTabMotion),
                                            tween: ColorTween(
                                              end: _showHistoryApps == history
                                                  ? colors.onPrimary
                                                  : colors.onSurfaceVariant,
                                            ),
                                            duration: tabAnimationDuration,
                                            curve: Curves.easeInOutCubic,
                                            builder: (context, color, _) =>
                                                Text(
                                                  label,
                                                  style: TextStyle(
                                                    color: color,
                                                  ),
                                                ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ],
                      ),
                    );
                    // Bottom space keeps the last card clear of the floating buttons.
                    final EdgeInsetsGeometry listPadding = isTablet
                        ? const EdgeInsets.fromLTRB(24, 16, 24, 160)
                        : EdgeInsets.fromLTRB(
                            16,
                            12,
                            16,
                            MediaQuery.paddingOf(context).bottom + 12,
                          );
                    final Widget list = _showHistoryApps
                        ? CustomScrollView(
                            slivers: [
                              SliverPadding(
                                padding: listPadding,
                                sliver: SliverMainAxisGroup(
                                  slivers: [
                                    SliverToBoxAdapter(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.stretch,
                                        children: [
                                          tabs,
                                          const SizedBox(height: 16),
                                          ?permissionBanner,
                                          _buildManagedAppsHeader(
                                            historyApps.length,
                                            isDark,
                                          ),
                                          const SizedBox(height: 12),
                                        ],
                                      ),
                                    ),
                                    _buildHistoryAppsSliver(
                                      historyApps,
                                      isDark,
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : isTablet
                        ? SingleChildScrollView(
                            padding: listPadding,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                tabs,
                                const SizedBox(height: 16),
                                ?permissionBanner,
                                rightColumnContent,
                              ],
                            ),
                          )
                        : ListView(
                            padding: listPadding,
                            children: [
                              tabs,
                              const SizedBox(height: 16),
                              ?permissionBanner,
                              rightColumnContent,
                            ],
                          );
                    return NotificationListener<UserScrollNotification>(
                      onNotification: _onRulesScroll,
                      child: list,
                    );
                  }

                  final digestCard = _buildDigestOverviewCard(
                    isDark: isDark,
                    containerLow: containerLow,
                    borderCol: borderCol,
                    textMain: textMain,
                    textMuted: textMuted,
                    primary: primary,
                    secContainer: secContainer,
                    onSecContainer: onSecContainer,
                  );

                  final animatedDigest = _DashboardCascadeItem(
                    index: 3,
                    active: widget.isActive && _isForeground,
                    child: TactilePress(
                      enabled: widget.onOpenDigest != null,
                      child: digestCard,
                    ),
                  );
                  final animatedInsights = _DashboardCascadeItem(
                    index: 4,
                    active: widget.isActive && _isForeground,
                    child: TactilePress(child: _buildInsightsCard()),
                  );

                  if (isTablet) {
                    // Tablet Mode: 2-Column Bento Split Grid (5 : 7)
                    return SingleChildScrollView(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 24,
                        vertical: 16,
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // Left Column (5 cols / ~42%)
                          Expanded(flex: 5, child: leftColumnContent),
                          const SizedBox(width: 24),
                          // Right Column (7 cols / ~58%)
                          Expanded(
                            flex: 7,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                animatedDigest,
                                const SizedBox(height: 16),
                                animatedInsights,
                              ],
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  // Phone Mode (< 600dp): Single column linear stack
                  final phoneNavInset = MediaQuery.paddingOf(context).bottom;
                  return ListView(
                    padding: EdgeInsets.fromLTRB(
                      16,
                      12,
                      16,
                      phoneNavInset + 12,
                    ),
                    children: [
                      leftColumnContent,
                      const SizedBox(height: 16),
                      animatedDigest,
                      const SizedBox(height: 16),
                      animatedInsights,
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

  Widget _buildManagedAppCard(
    BuildContext context, {
    required ManagedApp app,
    required bool isBlocked,
    required bool isDark,
    required Color container,
    required Color containerHigh,
    required Color borderCol,
    required Color textMain,
    required Color textMuted,
    required Color primary,
    required Color secondary,
    required Color secContainer,
    required Color onSecContainer,
  }) {
    final allRules = widget.repository.getRulesForApp(app.id);
    final rule = widget.repository.getRuleForApp(app.id);
    final isSelected = _selectedAppIds.contains(app.id);
    final isSelectionMode = _selectedAppIds.isNotEmpty;
    // Rules stay so the user can delete them; reinstalling restores the card.
    final isUninstalled = InstalledAppsCache.instance.isUninstalled(
      app.packageName,
    );

    String statusText;
    Color statusBg;
    Color statusFg;
    if (isUninstalled) {
      statusText = 'UNINSTALLED';
      statusBg = containerHigh;
      statusFg = textMuted;
    } else if (!app.enabled) {
      statusText = 'PAUSED';
      statusBg = containerHigh;
      statusFg = textMuted;
    } else if (isBlocked) {
      statusText = 'MUTED';
      statusBg = primary.withOpacity(0.18);
      statusFg = primary;
    } else {
      statusText = 'ALLOWED';
      statusBg = secContainer;
      statusFg = onSecContainer;
    }

    String detailText;
    if (isUninstalled) {
      detailText = 'App not installed';
    } else if (!app.enabled) {
      detailText = 'Monitoring paused';
    } else if (rule != null) {
      final isBlockRule =
          rule.mode == ScheduleMode.blockDuring ||
          rule.mode == ScheduleMode.allDayBlock;
      final mode = isBlockRule ? 'Block' : 'Allow';
      final isPermanentBlock =
          rule.mode == ScheduleMode.allDayBlock &&
          rule.daysOfWeek.length == 7;
      final isAllDay =
          rule.mode == ScheduleMode.allDayBlock ||
          rule.mode == ScheduleMode.allDayAllow;
      final windowStr = isAllDay
          ? 'All Day'
          : '${widget.repository.formatTime(rule.startTime)} - ${widget.repository.formatTime(rule.endTime)}';
      final extraCount = allRules.length > 1
          ? ' (+${allRules.length - 1} more)'
          : '';
      detailText = isPermanentBlock
          ? 'Permanent · All day$extraCount'
          : '$mode · $windowStr$extraCount';
    } else {
      detailText = 'No active schedule rule';
    }

    return _buildAppCard(
      key: ValueKey('rules-app-${app.appKey}'),
      app: app,
      isDark: isDark,
      container: container,
      containerHigh: containerHigh,
      borderCol: borderCol,
      textMain: textMain,
      textMuted: textMuted,
      primary: primary,
      statusText: statusText,
      statusBg: statusBg,
      statusFg: statusFg,
      detailText: detailText,
      isSelected: isSelected,
      isDimmed: isUninstalled,
      trailing: IgnorePointer(
        ignoring: isUninstalled,
        child: StitchSwitch(
          value: app.enabled,
          onChanged: (val) {
            widget.repository.toggleApp(app.id, val);
          },
        ),
      ),
      heroTag: 'dashboard-app-icon-${app.appKey}',
      onLongPress: () {
        setState(() {
          if (_selectedAppIds.contains(app.id)) {
            _selectedAppIds.remove(app.id);
          } else {
            _selectedAppIds.add(app.id);
          }
        });
      },
      onTap: () {
        if (isSelectionMode) {
          setState(() {
            if (_selectedAppIds.contains(app.id)) {
              _selectedAppIds.remove(app.id);
            } else {
              _selectedAppIds.add(app.id);
            }
          });
        } else {
          final heroTag = 'dashboard-app-icon-${app.appKey}';
          Navigator.of(context).push(
            AppPageRoute(
              builder: (_) => AppDetailsScreen(
                repository: widget.repository,
                app: app,
                heroTag: heroTag,
              ),
            ),
          );
        }
      },
    );
  }

  Widget _buildAppCard({
    required Key key,
    required ManagedApp app,
    required bool isDark,
    required Color container,
    required Color containerHigh,
    required Color borderCol,
    required Color textMain,
    required Color textMuted,
    required Color primary,
    required String statusText,
    required Color statusBg,
    required Color statusFg,
    required String detailText,
    required VoidCallback onTap,
    IconData detailIcon = Icons.schedule_rounded,
    Object? heroTag,
    VoidCallback? onLongPress,
    Widget? trailing,
    bool isSelected = false,
    bool isDimmed = false,
  }) {
    return InkWell(
      key: key,
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(16),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 150),
        margin: const EdgeInsets.only(bottom: 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isSelected ? primary.withOpacity(0.12) : container,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isSelected ? primary : borderCol,
            width: isSelected ? 1.5 : 1.0,
          ),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(isDark ? 0.15 : 0.02),
              blurRadius: 6,
              offset: const Offset(0, 2),
            ),
          ],
        ),
        child: Opacity(
          opacity: isDimmed ? 0.55 : 1,
          child: Row(
            children: [
              // Native App Icon from PackageManager
              AppHeroIcon(
                tag: heroTag,
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: containerHigh,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: app.iconBytes != null
                      ? Image.memory(
                          app.iconBytes!,
                          width: 46,
                          height: 46,
                          fit: BoxFit.cover,
                        )
                      : Icon(
                          appIconFallback(app.displayName),
                          color: textMain,
                          size: 24,
                        ),
                ),
              ),
              const SizedBox(width: 14),

              // App Name & Detail Text
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        // Expanded keeps the status badge aligned at the right edge.
                        Expanded(
                          child: Text(
                            app.displayName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 15,
                              fontWeight: FontWeight.w700,
                              color: textMain,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: statusBg,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            statusText,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: statusFg,
                              letterSpacing: 0.3,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Row(
                      children: [
                        Icon(detailIcon, size: 13, color: textMuted),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            detailText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),

              if (trailing != null) ...[trailing, const SizedBox(width: 4)],

              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: textMuted.withOpacity(0.6),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _runOvernightMuteAction(Future<void> Function() action) async {
    try {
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
              message: 'Could not open Notification Access settings.',
              type: AppToastType.error,
            );
          }
        }
      }
    } catch (error) {
      debugPrint('Overnight Quick Mute action failed: $error');
      if (mounted) {
        AppToast.show(
          context,
          message: 'Could not update Quick Mute. Please try again.',
          type: AppToastType.error,
        );
      }
    }
  }
}
