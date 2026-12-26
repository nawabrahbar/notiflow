import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../domain/models/dual_app_detection.dart';
import '../../domain/models/managed_app.dart';
import '../../platform/android_notification_platform.dart';
import '../../platform/notification_platform_interface.dart';
import '../theme/app_page_route.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/app_icon_avatar.dart';
import '../widgets/stitch_header.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_category_chips.dart';
import '../widgets/move_apps_sheet.dart';
import '../widgets/frosted_search_bar.dart';
import '../widgets/app_icon_fallback.dart';
import '../widgets/dual_app_sheet.dart';
import '../widgets/frosted_search_list_fade.dart';
import '../widgets/tactile_press.dart';
import 'app_details_screen.dart';
import 'schedule_editor_screen.dart';
import 'settings_screen.dart';

/// Add Apps screen adhering strictly to Botanical Sanctuary / Nocturne design:
/// - Responsive: Single column on phone (< 600dp), 2-Column Responsive Card Grid on tablet (>= 600dp)
/// - Live search bar & category filter chips (ALL APPS, MESSAGING, SOCIAL, PRODUCTIVITY, SYSTEM)
/// - Real native app icons from PackageManager
/// - Quick "Add Rule" or "Configured" indicator
class AddAppsScreen extends StatefulWidget {
  final ScheduleRepository repository;
  final bool isEmbedded;
  final bool historyManagement;

  const AddAppsScreen({
    super.key,
    required this.repository,
    this.isEmbedded = false,
    this.historyManagement = false,
  });

  @visibleForTesting
  static void clearInstalledAppsCache() =>
      InstalledAppsCache.instance.resetForTest();

  @override
  State<AddAppsScreen> createState() => _AddAppsScreenState();
}

class _AddAppsScreenState extends State<AddAppsScreen>
    with WidgetsBindingObserver {
  final Set<String> _busyPackages = {};
  // Space kept free at the end of the list so the last app can scroll
  // fully above the floating search bar.
  static const double _searchBarReserve = 72;

  // Fast scrolls (pixels per frame) skip icon fetching for rows flying past.
  static const double _flingDelta = 60;

  final TextEditingController _searchController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final InstalledAppsCache _cache = InstalledAppsCache.instance;
  String _selectedCategory = 'all';

  // Icon batching: icons are requested for [_iconStart, _iconEnd) of the
  // filtered list, about two screens at a time. See docs/installed-apps-cache.md.
  List<DiscoveredAppInfo> _shownApps = const [];
  String _shownKey = '';
  int _iconStart = 0;
  int _iconEnd = 0;
  double _viewportHeight = 0;
  bool _tabletLayout = false;
  late List<DiscoveredAppInfo> _lastApps;
  late bool _cacheLoaded;
  final Set<String> _pendingIconPackages = {};
  bool _loadingIcons = false;
  List<DiscoveredAppInfo> _detectedClones = const [];
  int _cloneLoadGeneration = 0;
  bool _cloneLoadFailed = false;
  bool _cloneLoading = false;

  @override
  void initState() {
    super.initState();
    _lastApps = _cache.apps;
    _cacheLoaded = _cache.isLoaded;
    _cache.addListener(_onCacheChanged);
    _cache.ensureLoaded();
    WidgetsBinding.instance.addObserver(this);
    AndroidNotificationPlatform.addDualAppsChangedListener(_refreshClones);
    _refreshClones();
    _searchController.addListener(() => setState(() {}));
    widget.repository.addListener(_onRepositoryChanged);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshClones();
  }

  Future<void> _refreshClones() async {
    final generation = ++_cloneLoadGeneration;
    if (mounted) setState(() => _cloneLoading = true);
    try {
      final detected = await AndroidNotificationPlatform.getDetectedDualApps(
        includeDismissed: true,
      );
      if (!mounted || generation != _cloneLoadGeneration) return;
      setState(() {
        _detectedClones = {
          for (final clone in detected)
            clone.appKey: DiscoveredAppInfo(
              packageName: clone.packageName,
              displayName: clone.displayName,
              userId: clone.userId,
            ),
        }.values.toList();
        _cloneLoadFailed = false;
        _cloneLoading = false;
      });
    } catch (error, stack) {
      debugPrint('Could not load cloned apps: $error\n$stack');
      if (!mounted || generation != _cloneLoadGeneration) return;
      setState(() {
        _cloneLoadFailed = true;
        _cloneLoading = false;
      });
    }
  }

  void _onCacheChanged() {
    if (!mounted ||
        (identical(_lastApps, _cache.apps) &&
            _cacheLoaded == _cache.isLoaded)) {
      return;
    }
    setState(() {
      _lastApps = _cache.apps;
      _cacheLoaded = _cache.isLoaded;
    });
  }

  double get _tabletItemHeight =>
      80 + math.max(0.0, MediaQuery.textScalerOf(context).scale(14) - 14) * 2;
  double get _rowExtent => _tabletLayout ? _tabletItemHeight + 12 : 80;
  int get _columns => _tabletLayout ? 2 : 1;
  int get _perScreen =>
      math.max(1, (_viewportHeight / _rowExtent).ceil()) * _columns;

  void _requestIcons(int from, int to) {
    final apps = _shownApps;
    if (apps.isEmpty) return;
    final start = from.clamp(0, apps.length);
    final end = to.clamp(start, apps.length);
    if (start >= end) return;
    _iconStart = start;
    _iconEnd = end;
    _pendingIconPackages
      ..clear()
      ..addAll(apps.sublist(start, end).map((a) => a.packageName));
    if (!_loadingIcons) _loadIconBatches();
  }

  Future<void> _loadIconBatches() async {
    _loadingIcons = true;
    try {
      while (mounted && _pendingIconPackages.isNotEmpty) {
        final batch = _pendingIconPackages.take(8).toList();
        _pendingIconPackages.removeAll(batch);
        await _cache.loadIcons(batch);
        if (mounted && _pendingIconPackages.isNotEmpty) {
          await WidgetsBinding.instance.endOfFrame;
        }
      }
    } finally {
      _loadingIcons = false;
    }
  }

  (int, int) _visibleRange(ScrollMetrics m) {
    final first = (m.pixels / _rowExtent).floor() * _columns;
    final last =
        ((m.pixels + m.viewportDimension) / _rowExtent).ceil() * _columns;
    return (math.max(0, first), last);
  }

  bool _onScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    final (first, last) = _visibleRange(n.metrics);
    if (n is ScrollUpdateNotification) {
      if ((n.scrollDelta ?? 0).abs() > _flingDelta) return false;
      if (last > (_iconStart + _iconEnd) / 2 || first < _iconStart) {
        _requestIcons(first, last + 2 * _perScreen);
      }
    } else if (n is ScrollEndNotification) {
      _requestIcons(first, last + _perScreen);
    }
    return false;
  }

  /// Search, category or list changes restart batching from what is on screen.
  void _syncShownApps(List<DiscoveredAppInfo> apps, String key) {
    _shownApps = apps;
    if (key == _shownKey) return;
    _shownKey = key;
    _iconStart = 0;
    _iconEnd = 0;
    _pendingIconPackages.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || key != _shownKey) return;
      final offset = _scrollController.hasClients
          ? _scrollController.offset
          : 0.0;
      final first = (offset / _rowExtent).floor() * _columns;
      _requestIcons(first, first + 2 * _perScreen);
    });
  }

  @override
  void didUpdateWidget(covariant AddAppsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_onRepositoryChanged);
      widget.repository.addListener(_onRepositoryChanged);
    }
  }

  void _onRepositoryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    AndroidNotificationPlatform.removeDualAppsChangedListener(_refreshClones);
    WidgetsBinding.instance.removeObserver(this);
    widget.repository.removeListener(_onRepositoryChanged);
    _cache.removeListener(_onCacheChanged);
    _searchController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  Future<void> _runAppAction(
    String appKey,
    Future<void> Function() action,
  ) async {
    if (_busyPackages.contains(appKey)) return;
    setState(() => _busyPackages.add(appKey));
    try {
      await action();
    } catch (error, stack) {
      debugPrint('App action failed for $appKey: $error\n$stack');
      if (!mounted) return;
      final cause = error is NativeSyncException ? error.cause : error;
      AppToast.show(
        context,
        message: cause is PlatformException
            ? cause.message ?? 'Could not update this app. Please try again.'
            : 'Could not update this app. Please try again.',
        type: AppToastType.error,
      );
    } finally {
      if (mounted) setState(() => _busyPackages.remove(appKey));
    }
  }

  Future<void> _recordHistory(DiscoveredAppInfo app) async {
    await widget.repository.startHistoryOnly(
      packageName: app.packageName,
      displayName: app.displayName,
      iconBytes: _cache.iconFor(app.packageName) ?? app.iconBytes,
      userId: app.userId,
    );
    if (!mounted) return;
    AppToast.show(context, message: 'History on for ${app.displayName}');
  }

  Future<void> _addApp(DiscoveredAppInfo app) async {
    await _cache.loadIcons([app.packageName]);
    if (!mounted) return;
    if (app.userId != 0) {
      final original = widget.repository.managedApps
          .where((a) => a.packageName == app.packageName && a.userId == 0)
          .firstOrNull;
      final rules = original == null
          ? null
          : widget.repository.getRulesForApp(original.id);
      if (original != null && rules != null && rules.isNotEmpty) {
        final resetGeneration = widget.repository.resetGeneration;
        final snapshot = jsonEncode(
          rules.map((rule) => rule.toJson()).toList(),
        );
        final dual = DetectedDualApp(
          packageName: app.packageName,
          userId: app.userId,
          displayName: app.displayName,
          detectedAt: DateTime.now(),
        );
        final choice = await showDualAppRulesSheet(
          context,
          dualApp: dual,
          originalApp: original,
          originalRules: rules,
          use24HourFormat: widget.repository.use24HourFormat,
        );
        if (!mounted || choice == null) return;
        if (widget.repository.resetGeneration != resetGeneration) {
          throw StateError('App data changed while choosing rules.');
        }
        if (choice == DualAppRulesChoice.copy) {
          final currentOriginal = widget.repository.managedApps
              .where((a) => a.id == original.id && a.appKey == original.appKey)
              .firstOrNull;
          final target = widget.repository.allManagedApps
              .where((a) => a.appKey == app.appKey)
              .firstOrNull;
          if (currentOriginal == null ||
              (target != null && !target.isHistoryOnly) ||
              jsonEncode(
                    widget.repository
                        .getRulesForApp(original.id)
                        .map((rule) => rule.toJson())
                        .toList(),
                  ) !=
                  snapshot) {
            throw StateError('App rules changed while choosing rules.');
          }
          await widget.repository.applyRulesToDualApp(
            dualApp: dual,
            originalApp: currentOriginal,
          );
          if (mounted) {
            AppToast.show(
              context,
              message: 'Copied rules to ${app.displayName}.',
            );
          }
          return;
        }
      }
    }
    final existing = widget.repository.historyApps
        .where((a) => a.appKey == app.appKey)
        .firstOrNull;
    final now = DateTime.now();
    final pendingApp = ManagedApp(
      id: 'app_${app.packageName}_${now.microsecondsSinceEpoch}',
      displayName: app.displayName,
      packageName: app.packageName,
      userId: app.userId,
      iconBytes: _cache.iconFor(app.packageName) ?? app.iconBytes,
      createdAt: now,
      updatedAt: now,
    );
    final saved = await Navigator.of(context).push<bool>(
      AppPageRoute(
        builder: (_) => ScheduleEditorScreen(
          repository: widget.repository,
          targetApp: existing,
          newApp: existing == null ? pendingApp : null,
        ),
      ),
    );
    if (saved == true && mounted) {
      final savedApp = widget.repository.managedApps
          .where((a) => a.appKey == app.appKey)
          .firstOrNull;
      if (savedApp != null) {
        await Navigator.of(context).push(
          AppPageRoute(
            builder: (_) => AppDetailsScreen(
              app: savedApp,
              repository: widget.repository,
              heroTag: 'add-apps-app-icon-${savedApp.appKey}',
            ),
          ),
        );
      }
    }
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
    final secContainer = isDark
        ? AppTheme.darkSecondaryContainer
        : AppTheme.lightSecondaryContainer;
    final onSecContainer = isDark
        ? AppTheme.darkOnSecondaryContainer
        : AppTheme.lightOnSecondaryContainer;

    final query = _searchController.text.trim().toLowerCase();
    final managedAppKeys =
        (widget.historyManagement
                ? widget.repository.allManagedApps.where(
                    (a) => !a.isHistoryOnly,
                  )
                : widget.repository.managedApps)
            .map((a) => a.appKey)
            .toSet();
    final historyAppKeys = widget.repository.historyApps
        .map((a) => a.appKey)
        .toSet();

    final discoveredApps = [
      ..._cache.apps,
      for (final clone in _detectedClones)
        DiscoveredAppInfo(
          packageName: clone.packageName,
          displayName: clone.displayName,
          userId: clone.userId,
          isSystemApp: _cache.appFor(clone.packageName)?.isSystemApp ?? false,
          androidCategory:
              _cache.appFor(clone.packageName)?.androidCategory ?? -1,
        ),
    ];
    final discoveredKeys = discoveredApps.map((a) => a.appKey).toSet();
    final apps = [
      ...discoveredApps,
      for (final app in widget.repository.allManagedApps)
        if (!discoveredKeys.contains(app.appKey) &&
            (app.userId != 0 ||
                (widget.historyManagement && app.isHistoryOnly)))
          DiscoveredAppInfo(
            packageName: app.packageName,
            displayName: app.displayName,
            iconBytes: app.iconBytes,
            userId: app.userId,
          ),
    ];
    final moveApps = <String, DiscoveredAppInfo>{};
    for (final app in apps) {
      moveApps.putIfAbsent(app.packageName, () => app);
    }
    final displayNameCounts = <String, int>{};
    for (final app in apps) {
      final name = app.displayName.toLowerCase();
      displayNameCounts[name] = (displayNameCounts[name] ?? 0) + 1;
    }
    final filteredApps = apps.where((app) {
      final matchesQuery =
          query.isEmpty ||
          app.displayName.toLowerCase().contains(query) ||
          app.packageName.toLowerCase().contains(query);

      final category = widget.repository.categoryForApp(app);
      final matchesCategory =
          _selectedCategory == 'all' || category == _selectedCategory;

      return matchesQuery && matchesCategory;
    }).toList();
    if (widget.historyManagement) {
      filteredApps.sort((a, b) {
        final selected =
            (historyAppKeys.contains(b.appKey) ? 1 : 0) -
            (historyAppKeys.contains(a.appKey) ? 1 : 0);
        if (selected != 0) return selected;
        final name = a.displayName.toLowerCase().compareTo(
          b.displayName.toLowerCase(),
        );
        return name != 0 ? name : a.appKey.compareTo(b.appKey);
      });
    }
    _syncShownApps(
      filteredApps,
      '$query|$_selectedCategory|${filteredApps.map((app) => app.appKey).join('|')}',
    );

    return Scaffold(
      backgroundColor: bg,
      appBar: widget.isEmbedded
          ? null
          : StitchHeader(
              title: widget.historyManagement
                  ? 'Manage history apps'
                  : 'Add Apps',
            ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isTablet = constraints.maxWidth >= 600;
            final moveStyle = GoogleFonts.plusJakartaSans(
              fontSize: 11,
              fontWeight: FontWeight.w700,
            );
            final moveLabel = TextPainter(
              text: TextSpan(text: 'Move In', style: moveStyle),
              textDirection: Directionality.of(context),
              textScaler: MediaQuery.textScalerOf(context),
            )..layout();
            final moveWidth = math.max(88.0, moveLabel.width + 32);
            moveLabel.dispose();

            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: isTablet ? 1200 : 600),
                child: Padding(
                  padding: EdgeInsets.symmetric(
                    horizontal: isTablet ? 24 : 16,
                    vertical: 8,
                  ),
                  child: Column(
                    children: [
                      if (_cloneLoadFailed)
                        Row(
                          key: const ValueKey('clone-load-error'),
                          children: [
                            const Expanded(
                              child: Text(
                                'Could not refresh cloned apps. Some may be missing.',
                              ),
                            ),
                            TactilePress(
                              pressedScale: 0.96,
                              enabled: !_cloneLoading,
                              child: TextButton(
                                key: const ValueKey('clone-load-retry'),
                                onPressed: _cloneLoading ? null : _refreshClones,
                                child: Text(
                                  _cloneLoading ? 'Retrying…' : 'Retry',
                                ),
                              ),
                            ),
                          ],
                        ),
                      if (widget.historyManagement) ...[
                        const Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text(
                            'Choose apps to record without setting up rules. '
                            'Quick Mute still applies. Unchecking keeps existing history.',
                          ),
                        ),
                      ],
                      // Filter Chips Controls
                      Column(
                        children: [
                          Builder(
                            builder: (context) {
                              final allCats =
                                  widget.repository.allAppCategories;
                              final activeSelected =
                                  allCats.any((c) => c.id == _selectedCategory)
                                  ? _selectedCategory
                                  : 'all';
                              final counts = <String, int>{'all': apps.length};
                              for (final app in apps) {
                                final cat = widget.repository.categoryForApp(
                                  app,
                                );
                                counts[cat] = (counts[cat] ?? 0) + 1;
                              }
                              return AppCategoryChips(
                                selected: activeSelected,
                                categories: allCats,
                                counts: counts,
                                onSelected: (category) => setState(
                                  () => _selectedCategory = category,
                                ),
                                onManageCategories: () =>
                                    Navigator.of(context).push(
                                      AppPageRoute<void>(
                                        builder: (_) => SettingsScreen(
                                          repository: widget.repository,
                                          showBackButton: true,
                                          initialCategory:
                                              SettingsCategory.appCategories,
                                          openInitialCategory: true,
                                        ),
                                      ),
                                    ),
                              );
                            },
                          ),
                        ],
                      ),
                      Expanded(
                        child: Stack(
                          children: [
                            Column(
                              children: [
                                const SizedBox(height: 14),
                                Row(
                                  children: [
                                    Expanded(
                                      child: Text(
                                        'Discovered Applications (${filteredApps.length})',
                                        key: const ValueKey(
                                          'discovered-apps-heading',
                                        ),
                                        style: GoogleFonts.plusJakartaSans(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w700,
                                          color: textMain,
                                        ),
                                      ),
                                    ),
                                    SizedBox(width: moveWidth),
                                  ],
                                ),
                                const SizedBox(height: 10),
                                // The list fades beneath the floating search bar.
                                Expanded(
                                  key: const ValueKey('discovered-apps-list'),
                                  child: Stack(
                                    children: [
                                      Positioned.fill(
                                        child: HeaderScrollTransition(
                                          child: FrostedSearchListFade(
                                            startFromBottom:
                                                _searchBarReserve + 8,
                                            child: !_cache.isLoaded
                                                ? Center(
                                                    child:
                                                        CircularProgressIndicator(
                                                          color: primary,
                                                        ),
                                                  )
                                                : filteredApps.isEmpty
                                                ? Center(
                                                    child: Column(
                                                      mainAxisAlignment:
                                                          MainAxisAlignment
                                                              .center,
                                                      children: [
                                                        Icon(
                                                          Icons
                                                              .search_off_rounded,
                                                          color: textMuted,
                                                          size: 40,
                                                        ),
                                                        const SizedBox(
                                                          height: 10,
                                                        ),
                                                        Text(
                                                          'No matching applications found',
                                                          style:
                                                              GoogleFonts.plusJakartaSans(
                                                                color: textMain,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                        ),
                                                      ],
                                                    ),
                                                  )
                                                : LayoutBuilder(
                                                    builder: (context, listConstraints) {
                                                      _viewportHeight =
                                                          listConstraints
                                                              .maxHeight;
                                                      _tabletLayout = isTablet;
                                                      return NotificationListener<
                                                        ScrollNotification
                                                      >(
                                                        onNotification:
                                                            _onScroll,
                                                        child: isTablet
                                                            ? GridView.builder(
                                                                controller:
                                                                    _scrollController,
                                                                padding:
                                                                    const EdgeInsets.only(
                                                                      top: 4,
                                                                      bottom:
                                                                          _searchBarReserve,
                                                                    ),
                                                                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                                                                  crossAxisCount:
                                                                      2,
                                                                  crossAxisSpacing:
                                                                      14,
                                                                  mainAxisSpacing:
                                                                      12,
                                                                  mainAxisExtent:
                                                                      _tabletItemHeight,
                                                                ),
                                                                itemCount:
                                                                    filteredApps
                                                                        .length,
                                                                itemBuilder: (context, index) {
                                                                  return _buildAppItem(
                                                                    context,
                                                                    app:
                                                                        filteredApps[index],
                                                                    showProfile:
                                                                        filteredApps[index].userId !=
                                                                            0 &&
                                                                        displayNameCounts[filteredApps[index].displayName.toLowerCase()]! >
                                                                            1,
                                                                    isManaged: managedAppKeys.contains(
                                                                      filteredApps[index]
                                                                          .appKey,
                                                                    ),
                                                                    isDark:
                                                                        isDark,
                                                                    container:
                                                                        container,
                                                                    containerLow:
                                                                        containerLow,
                                                                    containerHigh:
                                                                        containerHigh,
                                                                    borderCol:
                                                                        borderCol,
                                                                    textMain:
                                                                        textMain,
                                                                    textMuted:
                                                                        textMuted,
                                                                    primary:
                                                                        primary,
                                                                    secContainer:
                                                                        secContainer,
                                                                    onSecContainer:
                                                                        onSecContainer,
                                                                  );
                                                                },
                                                              )
                                                            : ListView.builder(
                                                                controller:
                                                                    _scrollController,
                                                                padding:
                                                                    const EdgeInsets.only(
                                                                      top: 4,
                                                                      bottom:
                                                                          _searchBarReserve,
                                                                    ),
                                                                itemCount:
                                                                    filteredApps
                                                                        .length,
                                                                itemBuilder: (context, index) {
                                                                  return Padding(
                                                                    padding:
                                                                        const EdgeInsets.only(
                                                                          bottom:
                                                                              10,
                                                                        ),
                                                                    child: _buildAppItem(
                                                                      context,
                                                                      app:
                                                                          filteredApps[index],
                                                                      showProfile:
                                                                          filteredApps[index].userId !=
                                                                              0 &&
                                                                          displayNameCounts[filteredApps[index].displayName.toLowerCase()]! >
                                                                              1,
                                                                      isManaged: managedAppKeys.contains(
                                                                        filteredApps[index]
                                                                            .appKey,
                                                                      ),
                                                                      isDark:
                                                                          isDark,
                                                                      container:
                                                                          container,
                                                                      containerLow:
                                                                          containerLow,
                                                                      containerHigh:
                                                                          containerHigh,
                                                                      borderCol:
                                                                          borderCol,
                                                                      textMain:
                                                                          textMain,
                                                                      textMuted:
                                                                          textMuted,
                                                                      primary:
                                                                          primary,
                                                                      secContainer:
                                                                          secContainer,
                                                                      onSecContainer:
                                                                          onSecContainer,
                                                                    ),
                                                                  );
                                                                },
                                                              ),
                                                      );
                                                    },
                                                  ),
                                          ),
                                        ),
                                      ),
                                      Positioned(
                                        left: 0,
                                        right: 0,
                                        bottom: 0,
                                        child: FrostedSearchBar(
                                          controller: _searchController,
                                          hint: 'Search',
                                          textColor: textMain,
                                          hintColor: textMuted,
                                          backgroundColor: containerLow,
                                          borderColor: borderCol,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            if (_selectedCategory != 'all')
                              Positioned(
                                top: 0,
                                right: 0,
                                child: TactilePress(
                                  pressedScale: 0.96,
                                  enabled: _cache.isLoaded,
                                  child: TextButton(
                                    key: const ValueKey('move-apps-open'),
                                    style: TextButton.styleFrom(
                                      minimumSize: Size(moveWidth, 48),
                                      alignment: const Alignment(0, -0.125),
                                    ),
                                    onPressed: !_cache.isLoaded
                                        ? null
                                        : () async {
                                            final moved = await showMoveAppsSheet(
                                              context,
                                              repository: widget.repository,
                                              category: _selectedCategory,
                                              apps: moveApps.values.toList(),
                                            );
                                            if (moved == true &&
                                                context.mounted) {
                                              AppToast.show(
                                                context,
                                                message: 'Apps moved.',
                                              );
                                            }
                                          },
                                    child: Text('Move In', style: moveStyle),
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
            );
          },
        ),
      ),
    );
  }

  Widget _buildAppItem(
    BuildContext context, {
    required DiscoveredAppInfo app,
    required bool showProfile,
    required bool isManaged,
    required bool isDark,
    required Color container,
    required Color containerLow,
    required Color containerHigh,
    required Color borderCol,
    required Color textMain,
    required Color textMuted,
    required Color primary,
    required Color secContainer,
    required Color onSecContainer,
  }) {
    final historyApp = widget.repository.historyApps
        .where((a) => a.appKey == app.appKey)
        .firstOrNull;
    final busy = _busyPackages.contains(app.appKey);
    final status = historyApp != null
        ? (historyApp.isDormantVault ? 'Waiting for install' : 'History on')
        : widget.historyManagement && isManaged
        ? 'Using rules'
        : widget.repository
              .appCategoryName(widget.repository.categoryForApp(app))
              .toUpperCase();
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: containerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol, width: 1.0),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.15 : 0.02),
            blurRadius: 4,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Row(
        children: [
          // Native App Icon
          AppHeroIcon(
            tag: 'add-apps-app-icon-${app.appKey}',
            child: Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(
                color: containerHigh,
                borderRadius: BorderRadius.circular(10),
              ),
              clipBehavior: Clip.antiAlias,
              child: _AppIcon(
                key: ValueKey('app-icon-${app.appKey}'),
                app: app,
                placeholder: Icon(
                  appIconFallback(app.displayName),
                  color: textMain,
                  size: 22,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),

          // App Name and Category
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(
                  app.displayName,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: textMain,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Text(
                  showProfile ? 'Profile ${app.userId} · $status' : status,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: textMuted,
                    letterSpacing: 0.5,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),

          // Add / Configured Action
          if (!isManaged && widget.historyManagement) ...[
            AnimatedScale(
              scale: historyApp != null ? 1.0 : 0.85,
              duration: PresentationMotion.reduce(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              curve: Curves.easeOutBack,
              child: Checkbox(
                key: ValueKey('history-toggle-${app.appKey}'),
                value: historyApp != null,
                onChanged: busy
                    ? null
                    : (selected) => _runAppAction(app.appKey, () async {
                        if (selected == true) {
                          await _recordHistory(app);
                        } else if (historyApp != null) {
                          await widget.repository.stopHistoryOnly(
                            historyApp.id,
                          );
                          if (!context.mounted) return;
                          AppToast.show(
                            context,
                            message:
                                'Recording stopped. Existing history is kept.',
                          );
                        }
                      }),
              ),
            ),
          ] else if (widget.historyManagement && isManaged) ...[
            const SizedBox.shrink(),
          ] else if (historyApp != null) ...[
            TactilePress(
              pressedScale: 0.96,
              enabled: !busy,
              child: TextButton(
                key: ValueKey('add-app-${app.appKey}'),
                onPressed: busy
                    ? null
                    : () => _runAppAction(app.appKey, () => _addApp(app)),
                child: const Text('Add rules'),
              ),
            ),
          ] else if (isManaged) ...[
            TactilePress(
              pressedScale: 0.96,
              enabled: true,
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: isDark ? const Color(0xFF181F1B) : container,
                  foregroundColor: isDark ? const Color(0xFFD5C3B4) : textMuted,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: BorderSide(
                      color: isDark
                          ? const Color(0xFF2E3932)
                          : Colors.transparent,
                    ),
                  ),
                ),
                onPressed: () {
                  final managedApp = widget.repository.managedApps
                      .where((a) => a.appKey == app.appKey)
                      .firstOrNull;
                  if (managedApp == null) return;
                  Navigator.of(context).push(
                    AppPageRoute(
                      builder: (_) => AppDetailsScreen(
                        repository: widget.repository,
                        app: managedApp,
                        heroTag: 'add-apps-app-icon-${managedApp.appKey}',
                      ),
                    ),
                  );
                },
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 15,
                      color: isDark
                          ? const Color(0xFFA7D4A3)
                          : const Color(0xFF5C6145),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Manage',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: isDark ? FontWeight.w500 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ] else ...[
            TactilePress(
              pressedScale: 0.96,
              enabled: !busy,
              child: ElevatedButton(
                key: ValueKey('add-app-${app.appKey}'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: isDark
                      ? AppTheme.darkPrimaryContainer
                      : AppTheme.lightPrimaryContainer,
                  foregroundColor: isDark
                      ? const Color(0xFF2B1700)
                      : AppTheme.lightOnPrimaryContainer,
                  elevation: 1,
                  shadowColor: Colors.black.withValues(alpha: 0.2),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 8,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
                onPressed: busy
                    ? null
                    : () => _runAppAction(app.appKey, () => _addApp(app)),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.add_rounded,
                      size: MediaQuery.sizeOf(context).width >= 600 ? 18 : 16,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      'Add',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _AppIcon extends StatefulWidget {
  final DiscoveredAppInfo app;
  final Widget placeholder;

  const _AppIcon({super.key, required this.app, required this.placeholder});

  @override
  State<_AppIcon> createState() => _AppIconState();
}

class _AppIconState extends State<_AppIcon> {
  final InstalledAppsCache _cache = InstalledAppsCache.instance;
  Uint8List? _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = _cache.iconFor(widget.app.packageName) ?? widget.app.iconBytes;
    _cache.addListener(_onIconChanged);
  }

  void _onIconChanged() {
    final bytes =
        _cache.iconFor(widget.app.packageName) ?? widget.app.iconBytes;
    if (identical(bytes, _bytes)) return;
    setState(() => _bytes = bytes);
  }

  @override
  void didUpdateWidget(covariant _AppIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _bytes = _cache.iconFor(widget.app.packageName) ?? widget.app.iconBytes;
  }

  @override
  void dispose() {
    _cache.removeListener(_onIconChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bytes = _bytes;
    return bytes == null
        ? widget.placeholder
        : Image.memory(bytes, width: 44, height: 44, fit: BoxFit.cover);
  }
}
