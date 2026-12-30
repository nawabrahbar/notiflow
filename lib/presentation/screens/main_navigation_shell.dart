import 'dart:async';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/app_rating_controller.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../data/services/app_update_controller.dart';
import '../theme/app_page_route.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/app_toast.dart';
import '../widgets/rate_app_dialog.dart';
import '../widgets/stitch_header.dart';
import '../widgets/tactile_press.dart';
import '../widgets/whats_new_sheet.dart';
import '../widgets/app_update_notice.dart';
import '../widgets/animated_search_header.dart';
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
  bool _startupReady = false;
  bool _updatesReady = false;
  bool _insightsOpen = false;
  final AppUpdateController _updates = AppUpdateController();
  late final AppRatingController _rating;
  final ValueNotifier<int> _overnightSettingsTrigger = ValueNotifier<int>(0);
  final ValueNotifier<bool> _activityFilterActive = ValueNotifier<bool>(false);
  final HeaderSearchController _activitySearch = HeaderSearchController();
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
    _rating = widget.ratingController ?? AppRatingController();
    AndroidNotificationPlatform.addOpenDigestListener(_onOpenDigest);
    AndroidNotificationPlatform.addOpenWidgetListener(_onOpenWidget);
    AndroidNotificationPlatform.addOpenInsightsListener(_onOpenInsights);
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
    AndroidNotificationPlatform.removeOpenWidgetListener(_onOpenWidget);
    AndroidNotificationPlatform.removeOpenInsightsListener(_onOpenInsights);
    WidgetsBinding.instance.removeObserver(this);
    widget.repository.removeListener(_onRepositoryChanged);
    _overnightSettingsTrigger.dispose();
    _activityFilterActive.dispose();
    _activitySearch.dispose();
    _updates.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      widget.repository.refreshGlobalOverrides().catchError((Object error) {
        debugPrint('Could not refresh Quick Mute on resume: $error');
      });
      InstalledAppsCache.instance.refreshChanges().then((_) async {
        await _checkManagedAppsInstalled(force: true);
        if (!InstalledAppsCache.instance.lastLoadFailed &&
            widget.repository.dormantVaultApps.isNotEmpty) {
          await widget.repository.checkAndActivateDormantApps();
        }
      });
      if (_startupReady) _resumeUpdates();
    }
  }

  Future<void> _warmInstalledApps() async {
    await InstalledAppsCache.instance.ensureLoaded();
    await _checkManagedAppsInstalled();
  }

  void _onRepositoryChanged() {
    _checkManagedAppsInstalled();
  }

  Future<void> _checkManagedAppsInstalled({bool force = false}) =>
      InstalledAppsCache.instance.checkInstalled(
        widget.repository.managedApps.map((a) => a.packageName),
        force: force,
      );

  Future<void> _startupChecks() async {
    await _onOpenWidget();
    if (!mounted) return;
    await _onOpenDigest();
    if (!mounted) return;
    await _onOpenInsights();
    if (!mounted) return;
    await AndroidNotificationPlatform.requestNotificationPermissionOnStartup();
    if (!mounted) return;
    unawaited(widget.repository.refreshDigestSettings(force: true));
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
  }

  bool _canShowDashboardPrompt() {
    if (!_startupReady ||
        !mounted ||
        _showingWhatsNew ||
        _showingRateDialog ||
        _insightsOpen ||
        _currentIndex != MainNavigationShell.dashboardTab ||
        ModalRoute.of(context)?.isCurrent != true ||
        _updates.showNotice) {
      return false;
    }

    final lifecycle = WidgetsBinding.instance.lifecycleState;
    return lifecycle == null || lifecycle == AppLifecycleState.resumed;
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

  Future<void> _resumeUpdates() async {
    await _maybeShowWhatsNew();
    if (mounted && _updatesReady) await _checkUpdates();
  }

  Future<void> _showDashboardPrompts() async {
    await _maybeShowWhatsNew();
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

  Future<void> _onOpenWidget() async {
    final destination =
        await AndroidNotificationPlatform.consumePendingWidgetDestination();
    if (!mounted) return;
    if (destination == 'apps') {
      switchTab(MainNavigationShell.rulesTab);
      _appsKey.currentState?.resetAppsTab();
    } else if (destination == 'digest') {
      _showPendingDigest();
    }
  }

  Future<void> _onOpenDigest() async {
    final pending =
        await AndroidNotificationPlatform.consumePendingDigestOpen();
    if (!pending || !mounted) return;
    _showPendingDigest();
  }

  void _showPendingDigest() {
    openDigest();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _activityKey.currentState?.showDigest(refresh: false);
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
          .push(AppPageRoute<void>(builder: (_) => const InsightsScreen()))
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
            _outgoingFloatingActions = _appsKey.currentState
                ?.buildFloatingActionsExit(onExited);
          } else if (_currentIndex == MainNavigationShell.activityTab) {
            _outgoingFloatingActions = _activityKey.currentState
                ?.buildFloatingActionExit(onExited);
          }
        }
      }
      if (_currentIndex == MainNavigationShell.rulesTab &&
          index != MainNavigationShell.rulesTab) {
        _appsKey.currentState?.resetAppsTab();
      }
      if (_currentIndex == MainNavigationShell.activityTab &&
          index != MainNavigationShell.activityTab) {
        _activitySearch.focus.unfocus();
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
    _activityKey.currentState?.showDigest(refresh: false);
    switchTab(MainNavigationShell.activityTab);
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
      case WhatsNewDestination.insights:
        openInsights();
      case WhatsNewDestination.settings:
      case WhatsNewDestination.notificationsSettings:
      case WhatsNewDestination.appCategories:
      case WhatsNewDestination.privacySettings:
      case WhatsNewDestination.backupSettings:
      case WhatsNewDestination.savedRules:
        openWhatsNewSettingsDestination(
          context,
          widget.repository,
          destination,
        );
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

  Widget? _activityHeaderContent() =>
      _currentIndex == MainNavigationShell.activityTab
      ? AnimatedSearchHeader.activity(
          controller: _activitySearch,
          trailing: ActivityFilterButton(
            active: _activityFilterActive,
            onPressed: () => _activityKey.currentState?.openFilters(),
            onClear: () => _activityKey.currentState?.clearFilters(),
          ),
        )
      : null;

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
            searchController: _activitySearch,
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
                    child: LayoutBuilder(
                      builder: (context, railConstraints) {
                        final compactHeight = railConstraints.maxHeight < 460;
                        final topGap = compactHeight ? 8.0 : 16.0;
                        final emblemGap = compactHeight ? 12.0 : 28.0;
                        final itemGap = compactHeight ? 6.0 : 12.0;

                        return SingleChildScrollView(
                          key: const ValueKey('tablet-nav-rail-scroll'),
                          padding: EdgeInsets.only(
                            top: topGap,
                            bottom: compactHeight ? 8.0 : 16.0,
                          ),
                          child: ConstrainedBox(
                            constraints: BoxConstraints(
                              minHeight:
                                  (railConstraints.maxHeight -
                                          topGap -
                                          (compactHeight ? 8.0 : 16.0))
                                      .clamp(0.0, double.infinity),
                            ),
                            child: Column(
                              children: [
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
                                SizedBox(height: emblemGap),

                                // Navigation Destinations
                                _TabletNavRailItem(
                                  icon: Icons.dashboard_outlined,
                                  label: 'Dashboard',
                                  isSelected:
                                      _currentIndex ==
                                      MainNavigationShell.dashboardTab,
                                  onTap: () => switchTab(
                                    MainNavigationShell.dashboardTab,
                                  ),
                                ),
                                SizedBox(height: itemGap),
                                _TabletNavRailItem(
                                  icon: Icons.tune,
                                  label: 'Apps',
                                  isSelected:
                                      _currentIndex ==
                                      MainNavigationShell.rulesTab,
                                  onTap: () =>
                                      switchTab(MainNavigationShell.rulesTab),
                                ),
                                SizedBox(height: itemGap),
                                _TabletNavRailItem(
                                  icon: Icons.notifications_active_outlined,
                                  label: 'Activity',
                                  isSelected:
                                      _currentIndex ==
                                      MainNavigationShell.activityTab,
                                  onTap: () => switchTab(
                                    MainNavigationShell.activityTab,
                                  ),
                                ),
                                SizedBox(height: itemGap),
                                _TabletNavRailItem(
                                  icon: Icons.settings_outlined,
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
                          ),
                        );
                      },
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
                        content: _activityHeaderContent(),
                      ),
                      if (_updatesReady) AppUpdateNotice(controller: _updates),
                      Expanded(
                        child: _TabTransitionHost(
                          index: _currentIndex,
                          child: IndexedStack(
                            index: _currentIndex,
                            children: screens,
                          ),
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
              content: _activityHeaderContent(),
            ),
            body: Column(
              children: [
                if (_updatesReady) AppUpdateNotice(controller: _updates),
                Expanded(
                  child: _TabTransitionHost(
                    index: _currentIndex,
                    child: IndexedStack(
                      index: _currentIndex,
                      children: screens,
                    ),
                  ),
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
                                      : const Duration(milliseconds: 320),
                                  curve: Curves.easeOutCubic,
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

    return Semantics(
      button: true,
      selected: isSelected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: PresentationMotion.reduce(context)
              ? Duration.zero
              : const Duration(milliseconds: 200),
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
          child: ExcludeSemantics(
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
                  textAlign: TextAlign.center,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                    color: isSelected ? selectedText : unselectedText,
                  ),
                ),
              ],
            ),
          ),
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
        child: TactilePress(
          pressedScale: 0.94,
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
                      : const Duration(milliseconds: 320),
                  curve: Curves.easeOutCubic,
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
      ),
    );
  }
}

class _TabTransitionHost extends StatefulWidget {
  const _TabTransitionHost({required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  State<_TabTransitionHost> createState() => _TabTransitionHostState();
}

class _TabTransitionHostState extends State<_TabTransitionHost>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animation = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 220),
    value: 1,
  );
  bool _reduced = true;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = PresentationMotion.reduce(context);
    _reduced = reduced;
    if (reduced) _animation.value = 1;
  }

  @override
  void didUpdateWidget(covariant _TabTransitionHost oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      if (_reduced) {
        _animation.value = 1;
      } else {
        _animation.forward(from: 0);
      }
    }
  }

  @override
  void dispose() {
    _animation.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _animation,
      child: widget.child,
      builder: (context, child) {
        if (_reduced || _animation.value >= 1) return child!;
        final curved = Curves.easeOutCubic.transform(_animation.value);
        return Opacity(
          opacity: 0.82 + 0.18 * curved,
          child: Transform.translate(
            key: const ValueKey('main-shell-tab-transition'),
            offset: Offset(0, 8 * (1 - curved)),
            child: child,
          ),
        );
      },
    );
  }
}
