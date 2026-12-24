import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/app_rating_controller.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../data/services/app_update_controller.dart';
import '../../domain/models/dual_app_detection.dart';
import '../../domain/models/managed_app.dart';
import '../../domain/models/schedule_rule.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/app_toast.dart';
import '../widgets/dual_app_sheet.dart';
import '../widgets/rate_app_dialog.dart';
import '../widgets/stitch_header.dart';
import '../widgets/whats_new_sheet.dart';
import '../widgets/app_update_notice.dart';
import 'activity_screen.dart';
import 'dashboard_screen.dart';
import 'insights_screen.dart';
import 'settings_screen.dart';
import '../../platform/android_notification_platform.dart';
import '../../platform/platform_factory.dart';

/// Main navigation shell housing responsive navigation:
/// - Tablet (>= 600dp): Left persistent Navigation Rail (w-22 / 88dp)
/// - Phone (< 600dp): Bottom Navigation Bar
/// Both show Dashboard, Apps, Activity and Settings. Add Apps opens as its own
/// page from the Apps tab.
class MainNavigationShell extends StatefulWidget {
  static const int dashboardTab = 0;
  static const int rulesTab = 1;
  static const int activityTab = 2;
  static const int settingsTab = 3;

  final ScheduleRepository repository;
  final int initialIndex;
  final bool showRestorationBanner;
  final WhatsNewDestination? initialWhatsNewDestination;
  final AppRatingController? ratingController;

  const MainNavigationShell({
    super.key,
    required this.repository,
    this.initialIndex = dashboardTab,
    this.showRestorationBanner = false,
    this.initialWhatsNewDestination,
    this.ratingController,
  });

  static MainNavigationShellState? of(BuildContext context) =>
      context.findAncestorStateOfType<MainNavigationShellState>();

  @override
  State<MainNavigationShell> createState() => MainNavigationShellState();
}

class MainNavigationShellState extends State<MainNavigationShell>
    with WidgetsBindingObserver {
  late int _currentIndex;
  Widget? _outgoingFloatingActions;
  int _floatingActionsExitGeneration = 0;
  static bool _showingWhatsNew = false;
  static bool _showingRateDialog = false;
  static bool _showingDualAppSheet = false;
  bool _startupReady = false;
  bool _startupChecksComplete = false;
  bool _updatesReady = false;
  bool _insightsOpen = false;
  bool _dualAppCheckInProgress = false;
  late int _dualAppResetGeneration;
  final Set<String> _presentedDualAppKeys = {};
  Timer? _dualAppScanTimer;
  final AppUpdateController _updates = AppUpdateController();
  late final AppRatingController _rating;
  final ValueNotifier<int> _overnightSettingsTrigger = ValueNotifier<int>(0);
  final ValueNotifier<bool> _activityFilterActive = ValueNotifier<bool>(false);
  final GlobalKey<ActivityScreenState> _activityKey =
      GlobalKey<ActivityScreenState>();
  final GlobalKey<DashboardScreenState> _dashboardKey =
      GlobalKey<DashboardScreenState>();
  final GlobalKey<DashboardScreenState> _appsKey =
      GlobalKey<DashboardScreenState>();

  @override
  void initState() {
    super.initState();
    _currentIndex = widget.initialIndex;
    _dualAppResetGeneration = widget.repository.resetGeneration;
    _rating = widget.ratingController ?? AppRatingController();
    AndroidNotificationPlatform.addOpenDigestListener(_onOpenDigest);
    AndroidNotificationPlatform.addOpenInsightsListener(_onOpenInsights);
    AndroidNotificationPlatform.addDualAppsChangedListener(_onDualAppsChanged);
    _dualAppScanTimer = Timer.periodic(
      const Duration(seconds: 15),
      (_) => _maybeShowDualAppPrompt(),
    );
    WidgetsBinding.instance.addObserver(this);
    widget.repository.addListener(_onRepositoryChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      // Load the shared app list in the background once the dashboard is visible.
      _warmInstalledApps();
      _startupChecks();
      if (widget.initialWhatsNewDestination case final destination?) {
        openWhatsNewDestination(destination);
      }
    });
  }

  @override
  void dispose() {
    AndroidNotificationPlatform.removeOpenDigestListener(_onOpenDigest);
    AndroidNotificationPlatform.removeOpenInsightsListener(_onOpenInsights);
    AndroidNotificationPlatform.removeDualAppsChangedListener(
      _onDualAppsChanged,
    );
    _dualAppScanTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    widget.repository.removeListener(_onRepositoryChanged);
    _overnightSettingsTrigger.dispose();
    _activityFilterActive.dispose();
    _updates.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.hidden ||
        state == AppLifecycleState.paused) {
      _presentedDualAppKeys.clear();
    }
    if (state == AppLifecycleState.resumed) {
      widget.repository.refreshGlobalOverrides().catchError((Object error) {
        debugPrint('Could not refresh Quick Mute on resume: $error');
      });
      InstalledAppsCache.instance.refreshChanges().then(
        (_) => _checkManagedAppsInstalled(force: true),
      );
      if (_startupReady) _resumeUpdates();
    }
  }

  Future<void> _warmInstalledApps() async {
    await InstalledAppsCache.instance.ensureLoaded();
    await _checkManagedAppsInstalled();
  }

  void _onRepositoryChanged() {
    final generation = widget.repository.resetGeneration;
    if (_dualAppResetGeneration != generation) {
      _dualAppResetGeneration = generation;
      _presentedDualAppKeys.clear();
    }
    _checkManagedAppsInstalled();
  }

  Future<void> _checkManagedAppsInstalled({bool force = false}) =>
      InstalledAppsCache.instance.checkInstalled(
        widget.repository.managedApps.map((a) => a.packageName),
        force: force,
      );

  Future<void> _startupChecks() async {
    await _onOpenDigest();
    if (!mounted) return;
    await _onOpenInsights();
    if (!mounted) return;
    await AndroidNotificationPlatform.requestNotificationPermissionOnStartup();
    if (!mounted) return;
    _startupReady = true;
    await _maybeShowWhatsNew();
    if (!mounted) return;
    setState(() => _updatesReady = true);
    await _checkUpdates();
    if (!mounted) return;
    await _rating.recordActiveSession();
    if (!mounted) return;
    await _maybeShowRatePrompt();
    if (!mounted) return;
    _startupChecksComplete = true;
    await _maybeShowDualAppPrompt();
  }

  bool _canShowDashboardPrompt() {
    if (!_startupReady ||
        !mounted ||
        _showingWhatsNew ||
        _showingRateDialog ||
        _showingDualAppSheet ||
        _insightsOpen ||
        _currentIndex != MainNavigationShell.dashboardTab ||
        ModalRoute.of(context)?.isCurrent != true ||
        _updates.showNotice) {
      return false;
    }

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  bool _canShowDualAppPrompt() {
    if (!_startupChecksComplete ||
        !mounted ||
        _showingWhatsNew ||
        _showingRateDialog ||
        _showingDualAppSheet ||
        _updates.showNotice) {
      return false;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
  }

  void _onDualAppsChanged() {
    _maybeShowDualAppPrompt();
  }

  Future<void> _maybeShowRatePrompt() async {
    if (!_canShowDashboardPrompt()) return;
    final hasAccess = await PlatformFactory.createPlatformService()
        .isNotificationAccessGranted();
    final engaged =
        widget.repository.schedules.isNotEmpty ||
        widget.repository.managedApps.isNotEmpty;
    if (!await _rating.shouldPrompt(
      hasNotificationAccess: hasAccess,
      hasActiveEngagement: engaged,
    )) {
      return;
    }
    if (!_canShowDashboardPrompt()) return;
    _showingRateDialog = true;
    try {
      await _rating.markPromptShown();
      if (!mounted) return;
      final choice = await showRateAppDialog(context);
      if (!mounted) return;
      if (choice == RateAppChoice.rate) {
        try {
          await _rating.openStoreForRating();
        } on Exception catch (error) {
          debugPrint('Could not open Google Play: $error');
          if (mounted) {
            AppToast.show(
              context,
              message: 'Could not open Google Play.',
              type: AppToastType.warning,
            );
          }
        }
      } else if (choice == RateAppChoice.never) {
        await _rating.markRatedOrOptedOut();
      }
    } on Exception catch (error) {
      debugPrint('Could not show rating prompt: $error');
    } finally {
      _showingRateDialog = false;
    }
  }

  Future<void> _maybeShowDualAppPrompt() async {
    if (_dualAppCheckInProgress || !_canShowDualAppPrompt()) {
      return;
    }
    _dualAppCheckInProgress = true;
    try {
      await _checkForDualAppPrompt();
    } finally {
      _dualAppCheckInProgress = false;
    }
  }

  Future<void> _checkForDualAppPrompt() async {
    final resetGeneration = _dualAppResetGeneration;
    List<DetectedDualApp> detected;
    try {
      detected = await AndroidNotificationPlatform.getDetectedDualApps();
    } catch (error, stack) {
      debugPrint('Could not fetch detected dual apps: $error\n$stack');
      return;
    }
    if (!mounted ||
        resetGeneration != _dualAppResetGeneration ||
        !_canShowDualAppPrompt() ||
        detected.isEmpty) {
      return;
    }

    final allActiveApps = [
      ...widget.repository.managedApps,
      ...widget.repository.historyApps,
    ];
    final knownAppKeys = {
      for (final app in widget.repository.allManagedApps) app.appKey,
    };
    final originalsByPackage = <String, ManagedApp>{
      for (final a in allActiveApps)
        if (a.userId == 0) a.packageName: a,
    };

    DetectedDualApp? candidate;
    ManagedApp? originalApp;
    for (final dualApp in detected) {
      if (knownAppKeys.contains(dualApp.appKey) ||
          _presentedDualAppKeys.contains(dualApp.appKey)) {
        continue;
      }
      candidate = dualApp;
      originalApp = originalsByPackage[dualApp.packageName];
      break;
    }

    if (candidate == null || !_canShowDualAppPrompt()) return;
    final selectedCandidate = candidate;
    final selectedOriginal = originalApp;

    var showingSheet = false;
    try {
      if (!await AndroidNotificationPlatform.claimDualAppPrompt(
        selectedCandidate,
      )) {
        return;
      }
      if (!mounted ||
          resetGeneration != _dualAppResetGeneration ||
          !_canShowDualAppPrompt()) {
        await AndroidNotificationPlatform.releaseDualAppPrompt(
          selectedCandidate,
        );
        return;
      }
      _showingDualAppSheet = true;
      showingSheet = true;
      _presentedDualAppKeys.add(selectedCandidate.appKey);
      final originalRules = selectedOriginal == null
          ? <ScheduleRule>[]
          : widget.repository.getRulesForApp(selectedOriginal.id);
      final result = await showDualAppRulesSheet(
        context,
        dualApp: selectedCandidate,
        originalApp: selectedOriginal,
        originalRules: originalRules,
        use24HourFormat: widget.repository.use24HourFormat,
      );
      if (!mounted || resetGeneration != _dualAppResetGeneration) return;
      if (result == true && selectedOriginal != null) {
        try {
          if (widget.repository.allManagedApps.any(
            (app) => app.appKey == selectedCandidate.appKey,
          )) {
            return;
          }
          final currentOriginal = widget.repository.allManagedApps
              .where((app) => app.id == selectedOriginal.id)
              .firstOrNull;
          if (currentOriginal == null ||
              currentOriginal.isDormantVault ||
              currentOriginal.appKey != selectedOriginal.appKey ||
              (!currentOriginal.isHistoryOnly &&
                  widget.repository
                      .getRulesForApp(currentOriginal.id)
                      .isEmpty)) {
            throw StateError('The original app no longer has rules.');
          }
          await widget.repository.applyRulesToDualApp(
            dualApp: selectedCandidate,
            originalApp: currentOriginal,
          );
          if (mounted) {
            AppToast.show(
              context,
              message: 'Applied rules to ${selectedCandidate.displayName}.',
            );
          }
        } catch (error) {
          debugPrint('Could not apply rules to dual app: $error');
          if (mounted) {
            AppToast.show(
              context,
              message:
                  'Could not apply rules to ${selectedCandidate.displayName}.',
              type: AppToastType.error,
            );
          }
        }
      }
    } on Exception catch (error) {
      debugPrint('Could not show dual app sheet: $error');
    } finally {
      if (showingSheet) _showingDualAppSheet = false;
    }
  }

  Future<void> _resumeUpdates() async {
    await _maybeShowWhatsNew();
    if (mounted && _updatesReady) await _checkUpdates();
    if (mounted) await _maybeShowDualAppPrompt();
  }

  Future<void> _showDashboardPrompts() async {
    await _maybeShowWhatsNew();
    if (mounted) await _maybeShowDualAppPrompt();
  }

  Future<void> _checkUpdates() async {
    await _updates.check();
    if (!mounted ||
        !_updatesReady ||
        _showingWhatsNew ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    if (_updates.shouldResumeImmediate) await _updates.act();
  }

  Future<void> _maybeShowWhatsNew() async {
    if (!_startupReady ||
        !mounted ||
        _showingWhatsNew ||
        _insightsOpen ||
        _currentIndex != MainNavigationShell.dashboardTab ||
        ModalRoute.of(context)?.isCurrent != true) {
      return;
    }
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (lifecycle != null && lifecycle != AppLifecycleState.resumed) return;
    _showingWhatsNew = true;
    try {
      final version =
          (await AndroidNotificationPlatform.fetchAppVersion()).version;
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getString(whatsNewSeenVersionKey) == version ||
          !mounted ||
          _currentIndex != MainNavigationShell.dashboardTab ||
          ModalRoute.of(context)?.isCurrent != true) {
        return;
      }
      final currentLifecycle = WidgetsBinding.instance.lifecycleState;
      if (currentLifecycle != null &&
          currentLifecycle != AppLifecycleState.resumed)
        return;
      final destination = await showWhatsNewSheet(context, version: version);
      if (mounted && destination != null) openWhatsNewDestination(destination);
    } on Exception catch (error) {
      debugPrint("Could not show What's New: $error");
    } finally {
      _showingWhatsNew = false;
    }
  }

  Future<void> _onOpenDigest() async {
    final pending =
        await AndroidNotificationPlatform.consumePendingDigestOpen();
    if (!pending || !mounted) return;
    openDigest();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _activityKey.currentState?.showDigest();
    });
  }

  Future<void> _onOpenInsights() async {
    final pending =
        await AndroidNotificationPlatform.consumePendingInsightsOpen();
    if (!pending || !mounted) return;
    openInsights();
  }

  /// Switches to the Dashboard tab and opens Weekly Insights once.
  void openInsights() {
    if (!mounted || _insightsOpen) return;
    _insightsOpen = true;
    switchTab(MainNavigationShell.dashboardTab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        _insightsOpen = false;
        return;
      }
      Navigator.of(context)
          .push(MaterialPageRoute<void>(builder: (_) => const InsightsScreen()))
          .whenComplete(() => _insightsOpen = false);
    });
  }

  void switchTab(int index) {
    if (index >= 0 && index <= MainNavigationShell.settingsTab) {
      if (_currentIndex != index) {
        final generation = ++_floatingActionsExitGeneration;
        void onExited() {
          if (mounted && generation == _floatingActionsExitGeneration) {
            setState(() => _outgoingFloatingActions = null);
          }
        }
        _outgoingFloatingActions = null;
        if (!PresentationMotion.reduce(context)) {
          if (_currentIndex == MainNavigationShell.rulesTab) {
            _outgoingFloatingActions =
                _appsKey.currentState?.buildFloatingActionsExit(onExited);
          } else if (_currentIndex == MainNavigationShell.activityTab) {
            _outgoingFloatingActions =
                _activityKey.currentState?.buildFloatingActionExit(onExited);
          }
        }
      }
      if (_currentIndex == MainNavigationShell.rulesTab &&
          index != MainNavigationShell.rulesTab) {
        _appsKey.currentState?.resetAppsTab();
      }
      setState(() => _currentIndex = index);
      if (index == MainNavigationShell.activityTab) {
        _activityKey.currentState?.refreshLogs();
      } else if (index == MainNavigationShell.dashboardTab) {
        _dashboardKey.currentState?.refreshDigest();
        widget.repository.refreshOvernightTimes().catchError((Object error) {
          debugPrint('Could not refresh overnight times: $error');
        });
        if (_startupReady) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _showDashboardPrompts();
          });
        }
      }
    }
  }

  /// Opens the Activity tab with the Digest filter selected.
  void openDigest() {
    switchTab(MainNavigationShell.activityTab);
    _activityKey.currentState?.showDigest();
  }

  void openAllActivity() {
    switchTab(MainNavigationShell.activityTab);
    _activityKey.currentState?.showAll();
  }

  /// Switches to the Settings tab and focuses the Overnight Quick Mute card.
  void openOvernightSettings() {
    switchTab(MainNavigationShell.settingsTab);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _overnightSettingsTrigger.value++;
      }
    });
  }

  void _openSilencedActivity() {
    switchTab(MainNavigationShell.activityTab);
    _activityKey.currentState?.showSilenced();
  }

  void _openAllowedActivity() {
    switchTab(MainNavigationShell.activityTab);
    _activityKey.currentState?.showAllowed();
  }

  void openWhatsNewDestination(WhatsNewDestination destination) {
    switch (destination) {
      case WhatsNewDestination.history:
        switchTab(MainNavigationShell.activityTab);
        _activityKey.currentState?.showHistory();
      case WhatsNewDestination.digest:
        openDigest();
      case WhatsNewDestination.rules:
        switchTab(MainNavigationShell.rulesTab);
      case WhatsNewDestination.dashboard:
        switchTab(MainNavigationShell.dashboardTab);
    }
  }

  String _getTitle() {
    switch (_currentIndex) {
      case MainNavigationShell.dashboardTab:
        return 'Notiflow';
      case MainNavigationShell.rulesTab:
        return 'Apps';
      case MainNavigationShell.activityTab:
        return 'Activity Log';
      case MainNavigationShell.settingsTab:
        return 'Settings';
      default:
        return 'Notiflow';
    }
  }

  List<Widget> _activityHeaderActions() =>
      _currentIndex == MainNavigationShell.activityTab
      ? [
          ActivityFilterButton(
            active: _activityFilterActive,
            onPressed: () => _activityKey.currentState?.openFilters(),
            onClear: () => _activityKey.currentState?.clearFilters(),
          ),
        ]
      : const [];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppTheme.darkBackground : AppTheme.lightBackground;
    final railBg = isDark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow;
    final borderCol = isDark
        ? AppTheme.darkOutlineVariant.withOpacity(0.3)
        : AppTheme.lightOutlineVariant.withOpacity(0.35);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isTablet = constraints.maxWidth >= 600;

        final screens = [
          DashboardScreen(
            key: _dashboardKey,
            repository: widget.repository,
            view: DashboardView.home,
            isActive: _currentIndex == MainNavigationShell.dashboardTab,
            onOpenDigest: openDigest,
            onOpenSilenced: _openSilencedActivity,
            onOpenAllowed: _openAllowedActivity,
            onOpenOvernightSettings: openOvernightSettings,
            initialShowRestorationBanner: widget.showRestorationBanner,
          ),
          DashboardScreen(
            key: _appsKey,
            repository: widget.repository,
            view: DashboardView.rules,
            isActive: _currentIndex == MainNavigationShell.rulesTab,
          ),
          ActivityScreen(
            key: _activityKey,
            repository: widget.repository,
            isEmbedded: true,
            isActive: _currentIndex == MainNavigationShell.activityTab,
            filterActiveNotifier: _activityFilterActive,
          ),
          SettingsScreen(
            repository: widget.repository,
            onWhatsNewDestination: openWhatsNewDestination,
            updateController: _updates,
            ratingController: _rating,
            scrollToOvernightTrigger: _overnightSettingsTrigger,
          ),
        ];

        if (isTablet) {
          return Scaffold(
            backgroundColor: bg,
            floatingActionButtonAnimator:
                FloatingActionButtonAnimator.noAnimation,
            floatingActionButton: HeroMode(
              enabled: false,
              child: _outgoingFloatingActions ?? const SizedBox.shrink(),
            ),
            body: Row(
              children: [
                // Persistent Left Navigation Rail (Tablet Mode)
                Container(
                  width: 88,
                  decoration: BoxDecoration(
                    color: railBg,
                    border: Border(
                      right: BorderSide(color: borderCol, width: 1.0),
                    ),
                  ),
                  child: SafeArea(
                    right: false,
                    child: Column(
                      children: [
                        const SizedBox(height: 16),
                        // Top Emblem Medallion
                        Container(
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(
                                  isDark ? 0.3 : 0.06,
                                ),
                                blurRadius: 8,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: Image.asset(
                              isDark
                                  ? 'assets/icon/app_icon.png'
                                  : 'assets/icon/app_icon_light.png',
                              fit: BoxFit.cover,
                            ),
                          ),
                        ),
                        const SizedBox(height: 28),

                        // Navigation Destinations
                        _TabletNavRailItem(
                          icon: Icons.dashboard_outlined,
                          label: 'Dashboard',
                          isSelected:
                              _currentIndex == MainNavigationShell.dashboardTab,
                          onTap: () =>
                              switchTab(MainNavigationShell.dashboardTab),
                        ),
                        const SizedBox(height: 12),
                        _TabletNavRailItem(
                          icon: Icons.tune,
                          label: 'Apps',
                          isSelected:
                              _currentIndex == MainNavigationShell.rulesTab,
                          onTap: () => switchTab(MainNavigationShell.rulesTab),
                        ),
                        const SizedBox(height: 12),
                        _TabletNavRailItem(
                          icon: Icons.notifications_active_outlined,
                          label: 'Activity',
                          isSelected:
                              _currentIndex == MainNavigationShell.activityTab,
                          onTap: () =>
                              switchTab(MainNavigationShell.activityTab),
                        ),
                        const SizedBox(height: 12),
                        _TabletNavRailItem(
                          icon: Icons.settings_outlined,
                          label: 'Settings',
                          isSelected:
                              _currentIndex == MainNavigationShell.settingsTab,
                          onTap: () =>
                              switchTab(MainNavigationShell.settingsTab),
                        ),
                        const Spacer(),
                      ],
                    ),
                  ),
                ),

                // Main Content Area with Seamless Header
                Expanded(
                  child: Column(
                    children: [
                      StitchHeader(
                        title: _getTitle(),
                        showEmblem: false,
                        actions: _activityHeaderActions(),
                      ),
                      if (_updatesReady) AppUpdateNotice(controller: _updates),
                      Expanded(
                        child: IndexedStack(
                          index: _currentIndex,
                          children: screens,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          );
        }

        // Phone Layout (< 600dp)
        final reduceNavMotion = PresentationMotion.reduce(context);
        return PopScope(
          canPop: _currentIndex == MainNavigationShell.dashboardTab,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) switchTab(MainNavigationShell.dashboardTab);
          },
          child: Scaffold(
            extendBody: true,
            backgroundColor: bg,
            floatingActionButtonAnimator:
                FloatingActionButtonAnimator.noAnimation,
            floatingActionButton: HeroMode(
              enabled: false,
              child: _outgoingFloatingActions ?? const SizedBox.shrink(),
            ),
            appBar: StitchHeader(
              title: _getTitle(),
              showEmblem: false,
              actions: _activityHeaderActions(),
            ),
            body: Column(
              children: [
                if (_updatesReady) AppUpdateNotice(controller: _updates),
                Expanded(
                  child: IndexedStack(index: _currentIndex, children: screens),
                ),
              ],
            ),
            bottomNavigationBar: AppToastBottomBar(
              child: SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: Container(
                    key: const ValueKey('phone-floating-nav-bar'),
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppTheme.darkSurfaceContainerHigh
                          : AppTheme.lightSurfaceContainerLowest,
                      borderRadius: BorderRadius.circular(32),
                      border: Border.all(
                        color:
                            (isDark
                                    ? AppTheme.darkOutlineVariant
                                    : AppTheme.lightOutlineVariant)
                                .withValues(alpha: isDark ? 0.55 : 0.45),
                        width: 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color:
                              (isDark ? Colors.black : AppTheme.lightOnSurface)
                                  .withValues(alpha: isDark ? 0.45 : 0.08),
                          blurRadius: 20,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 60),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 2,
                          vertical: 4,
                        ),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: IgnorePointer(
                                child: AnimatedAlign(
                                  key: ValueKey(reduceNavMotion),
                                  duration: reduceNavMotion
                                      ? Duration.zero
                                      : const Duration(milliseconds: 500),
                                  curve: Curves.easeInOutCubic,
                                  alignment: AlignmentDirectional(
                                    -1 + 2 * _currentIndex / 3,
                                    0,
                                  ),
                                  child: FractionallySizedBox(
                                    widthFactor: 0.25,
                                    heightFactor: 1,
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 2,
                                      ),
                                      child: DecoratedBox(
                                        key: const ValueKey(
                                          'phone-nav-selection-indicator',
                                        ),
                                        decoration: BoxDecoration(
                                          color: isDark
                                              ? AppTheme.darkPrimary.withValues(
                                                  alpha: 0.16,
                                                )
                                              : AppTheme.lightPrimaryContainer
                                                    .withValues(alpha: 0.24),
                                          borderRadius: BorderRadius.circular(
                                            28,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Row(
                              children: [
                                _PhoneBottomNavItem(
                                  svg: _NavSvgIcons.dashboard,
                                  label: 'Dashboard',
                                  isSelected:
                                      _currentIndex ==
                                      MainNavigationShell.dashboardTab,
                                  onTap: () => switchTab(
                                    MainNavigationShell.dashboardTab,
                                  ),
                                ),
                                _PhoneBottomNavItem(
                                  svg: _NavSvgIcons.rules,
                                  label: 'Apps',
                                  isSelected:
                                      _currentIndex ==
                                      MainNavigationShell.rulesTab,
                                  onTap: () =>
                                      switchTab(MainNavigationShell.rulesTab),
                                ),
                                _PhoneBottomNavItem(
                                  svg: _NavSvgIcons.activity,
                                  label: 'Activity',
                                  isSelected:
                                      _currentIndex ==
                                      MainNavigationShell.activityTab,
                                  onTap: () => switchTab(
                                    MainNavigationShell.activityTab,
                                  ),
                                ),
                                _PhoneBottomNavItem(
                                  svg: _NavSvgIcons.settings,
                                  label: 'Settings',
                                  isSelected:
                                      _currentIndex ==
                                      MainNavigationShell.settingsTab,
                                  onTap: () => switchTab(
                                    MainNavigationShell.settingsTab,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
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
}

class _TabletNavRailItem extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _TabletNavRailItem({
    required this.icon,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedBg = isDark
        ? AppTheme.darkSecondaryContainer
        : AppTheme.lightSecondaryContainer;
    final selectedText = isDark
        ? AppTheme.darkOnSecondaryContainer
        : AppTheme.lightOnSecondaryContainer;
    final unselectedText = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;

    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        width: 80,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? selectedBg : Colors.transparent,
          borderRadius: BorderRadius.circular(24),
          border: isSelected
              ? Border.all(
                  color:
                      (isDark
                              ? AppTheme.darkSecondary
                              : AppTheme.lightSecondary)
                          .withOpacity(0.2),
                  width: 1.0,
                )
              : null,
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ]
              : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 24,
              color: isSelected ? selectedText : unselectedText,
            ),
            const SizedBox(height: 4),
            Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                color: isSelected ? selectedText : unselectedText,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavSvgIcons {
  static const _open =
      '<svg viewBox="0 0 24 24" fill="none" stroke="#000" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">';

  static const rules =
      '$_open'
      '<line x1="4" x2="4" y1="21" y2="14"/><line x1="4" x2="4" y1="10" y2="3"/>'
      '<line x1="12" x2="12" y1="21" y2="12"/><line x1="12" x2="12" y1="8" y2="3"/>'
      '<line x1="20" x2="20" y1="21" y2="16"/><line x1="20" x2="20" y1="12" y2="3"/>'
      '<line x1="1" x2="7" y1="14" y2="14"/><line x1="9" x2="15" y1="8" y2="8"/>'
      '<line x1="17" x2="23" y1="16" y2="16"/></svg>';

  static const activity = '$_open<path d="M22 12h-4l-3 9L9 3l-3 9H2"/></svg>';

  static const dashboard =
      '$_open'
      '<rect width="7" height="9" x="3" y="3" rx="1"/><rect width="7" height="5" x="14" y="3" rx="1"/>'
      '<rect width="7" height="9" x="14" y="12" rx="1"/><rect width="7" height="5" x="3" y="16" rx="1"/></svg>';

  static const settings =
      '$_open<circle cx="12" cy="12" r="3"/>'
      '<path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>';
}

class _PhoneBottomNavItem extends StatelessWidget {
  final String svg;
  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  const _PhoneBottomNavItem({
    required this.svg,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final selectedColor = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final unselectedColor = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final color = isSelected ? selectedColor : unselectedColor;

    return Expanded(
      child: Semantics(
        selected: isSelected,
        button: true,
        child: GestureDetector(
          onTap: onTap,
          behavior: HitTestBehavior.opaque,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Container(
              margin: const EdgeInsets.symmetric(horizontal: 2),
              padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
              child: TweenAnimationBuilder<Color?>(
                key: ValueKey(PresentationMotion.reduce(context)),
                tween: ColorTween(end: color),
                duration: PresentationMotion.reduce(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 500),
                curve: Curves.easeInOutCubic,
                builder: (context, animatedColor, _) => Column(
                  mainAxisSize: MainAxisSize.min,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SvgPicture.string(
                      svg,
                      width: 20,
                      height: 20,
                      colorFilter: ColorFilter.mode(
                        animatedColor!,
                        BlendMode.srcIn,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        height: 16 / 11,
                        fontWeight: FontWeight.w700,
                        color: animatedColor,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
