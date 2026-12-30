import 'dart:async';
import 'dart:isolate' show RemoteError;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:flutter/services.dart' show PlatformException;
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../domain/engine/activity_grouping.dart';
import '../../domain/engine/activity_search.dart';
import '../../domain/models/activity_filters.dart';
import '../../domain/models/digest_window.dart';
import '../../domain/models/global_vip.dart';
import '../../domain/models/managed_app.dart';
import '../../platform/android_notification_platform.dart';
import '../theme/app_page_route.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/stitch_header.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_toast.dart';
import '../widgets/animated_fab_label.dart';
import '../widgets/sliding_floating_action.dart';
import '../widgets/tactile_press.dart';
import '../widgets/navigation_aware_fab_location.dart';
import '../widgets/bottom_sheet_constraints.dart';
import '../widgets/sheet_elements.dart';
import '../widgets/app_icon_fallback.dart';
import '../widgets/activity_filter_sheet.dart';
import '../widgets/global_vip_sheet.dart';
import '../widgets/animated_search_header.dart';
import 'add_apps_screen.dart';

final _trailingNotificationPadding = RegExp(
  r'\r?\n(?:[ \t\u00a0]*\u200c\u2003){3,}[ \t\u00a0]*\u200c?[ \t\u00a0\r\n]*$',
);

String _displayNotificationMessage(String message) =>
    message.replaceFirst(_trailingNotificationPadding, '').trim();

String _activityDisplayTitle(Map<String, dynamic> event) {
  final title = (event['notifTitle'] as String? ?? '').trim();
  if (!isHiddenSensitiveActivityEvent(event)) return title;
  final appName = (event['appName'] as String? ?? '').trim().toLowerCase();
  bool useful(String value) =>
      value.isNotEmpty &&
      value.toLowerCase() != appName &&
      value != 'Sensitive content hidden' &&
      value != 'Sensitive notification content hidden';
  if (useful(title)) return title;
  final sender = (event['senderName'] as String? ?? '').trim();
  return useful(sender) ? sender : 'Sender unavailable';
}

class ActivityFilterButton extends StatefulWidget {
  const ActivityFilterButton({
    super.key,
    required this.active,
    required this.onPressed,
    required this.onClear,
  });

  final ValueListenable<bool> active;
  final VoidCallback onPressed;
  final VoidCallback onClear;

  @override
  State<ActivityFilterButton> createState() => _ActivityFilterButtonState();
}

class _ActivityFilterButtonState extends State<ActivityFilterButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _transition;
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    _transition = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 250),
      value: widget.active.value ? 1 : 0,
    );
    widget.active.addListener(_onActiveChanged);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = PresentationMotion.reduce(context);
    _syncTransition();
  }

  @override
  void didUpdateWidget(ActivityFilterButton oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      oldWidget.active.removeListener(_onActiveChanged);
      widget.active.addListener(_onActiveChanged);
      _syncTransition();
    }
  }

  void _onActiveChanged() {
    _syncTransition();
    if (mounted) setState(() {});
  }

  void _syncTransition() {
    if (_disableAnimations) {
      _transition.value = widget.active.value ? 1 : 0;
    } else if (widget.active.value) {
      _transition.forward();
    } else {
      _transition.reverse();
    }
  }

  @override
  void dispose() {
    widget.active.removeListener(_onActiveChanged);
    _transition.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _transition,
    builder: (context, _) {
      final isActive = widget.active.value;
      final slide = Curves.easeOutCubic.transform(
        (_transition.value / 0.65).clamp(0.0, 1.0),
      );
      final pop = Curves.easeOutCubic.transform(
        ((_transition.value - 0.65) / 0.35).clamp(0.0, 1.0),
      );
      final showClear = isActive || _transition.value > 0;
      final filter = TactilePress(
        pressedScale: 0.96,
        enabled: true,
        child: IconButton(
          key: const ValueKey('activity-open-filters'),
          tooltip: isActive ? 'Activity filters, active' : 'Activity filters',
          onPressed: widget.onPressed,
          icon: Badge(
            isLabelVisible: isActive,
            child: const Icon(Icons.filter_list_rounded),
          ),
        ),
      );
      final borderColor = Theme.of(context).colorScheme.outlineVariant
          .withValues(alpha: 0.65);
      return Material(
        color: Colors.transparent,
        child: Stack(
          key: const ValueKey('activity-filter-actions'),
          clipBehavior: Clip.hardEdge,
          children: [
            SizedBox(width: 48 + 48 * slide, height: 48),
            Positioned(left: 0, top: 0, width: 48, height: 48, child: filter),
            if (showClear)
              Positioned(
                right: 0,
                top: 0,
                width: 48,
                height: 48,
                child: ExcludeSemantics(
                  excluding: !isActive || pop < 1,
                  child: IgnorePointer(
                    ignoring: !isActive || pop < 1,
                    child: Opacity(
                      opacity: pop,
                      child: Transform.scale(
                        scale: 0.7 + 0.3 * pop,
                        child: TactilePress(
                          pressedScale: 0.96,
                          enabled: true,
                          child: IconButton(
                            key: const ValueKey('activity-clear-filters'),
                            tooltip: 'Clear activity filters',
                            onPressed: widget.onClear,
                            icon: const Icon(Icons.close_rounded),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            if (showClear)
              Positioned.fill(
                child: IgnorePointer(
                  child: Opacity(
                    opacity: pop,
                    child: Padding(
                      padding: const EdgeInsets.all(4),
                      child: CustomPaint(
                        key: const ValueKey('activity-filter-outline'),
                        painter: _ActivityFilterOutline(borderColor),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _ActivityFilterOutline extends CustomPainter {
  const _ActivityFilterOutline(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final bounds = (Offset.zero & size).deflate(0.5);
    const radius = 11.5;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1;
    canvas.drawRRect(
      RRect.fromRectAndRadius(bounds, const Radius.circular(radius)),
      paint,
    );
    final middle = size.width / 2;
    final inset = Path()
      ..moveTo(middle + radius, bounds.top)
      ..quadraticBezierTo(middle, bounds.top, middle, bounds.top + radius)
      ..lineTo(middle, bounds.bottom - radius)
      ..quadraticBezierTo(
        middle,
        bounds.bottom,
        middle + radius,
        bounds.bottom,
      );
    canvas.drawPath(inset, paint);
  }

  @override
  bool shouldRepaint(_ActivityFilterOutline oldDelegate) =>
      color != oldDelegate.color;
}

/// Activity Screen (Audit Trail) adhering strictly to Botanical Sanctuary / Nocturne design:
/// - Responsive: Multi-column tablet layout (>= 600dp) with top 3-metric bento spread and wide audit cards
/// - Filter bar (All, Digest, History, Silenced, Allowed) & Clear Log action
/// - Digest: one card per rule window with the unique notifications it silenced
/// - Real native app icons from PackageManager
/// - Notification details inspector bottom sheet
class ActivityScreen extends StatefulWidget {
  final ScheduleRepository repository;
  final bool isEmbedded;
  final bool isActive;
  final ValueNotifier<bool>? filterActiveNotifier;
  final HeaderSearchController? searchController;

  const ActivityScreen({
    super.key,
    required this.repository,
    this.isEmbedded = false,
    this.isActive = true,
    this.filterActiveNotifier,
    this.searchController,
  });

  @override
  State<ActivityScreen> createState() => ActivityScreenState();
}

class ActivityScreenState extends State<ActivityScreen>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  String _selectedFilter = 'all';
  bool _historyFabExtended = true;
  final _historyActionKey = GlobalKey<SlidingFloatingActionState>();
  final ScrollController _filterScrollController = ScrollController();
  List<ActivityEvent> _logs = const [];
  List<ActivityEvent> _digestRows = const [];
  Map<int, DigestWindow> _windows = const {};
  ActivitySearchIndex _index = ActivitySearchIndex([], [], [], {});
  ActivityMatches _all = ActivityMatches.empty;
  ActivityMatches _matches = ActivityMatches.empty;
  Timer? _debounce;
  String _query = '';
  int _request = 0;
  bool _searchPending = false;
  final Set<int> _expandedDigest = {};
  final Map<int, Map<String, int>> _pinnedDigestVersions = {};
  final Set<String> _expandedGroups = {};
  static const double _uninstalledOpacity = 0.55;
  List<Map<String, dynamic>> _rawLogs = const [];
  List<DigestWindow> _rawDigest = const [];
  int _nativeLoadVersion = 0;
  Future<void>? _activeLoadFuture;
  bool _nativeLoadPending = false;
  bool _pendingErrorNonSilent = false;
  Exception? _lastNativeLoadError;
  bool _nativeDirty = false;
  bool _isForeground = true;
  bool _loadFailed = false;
  // Swiped away but not yet deleted natively (Undo is still possible), or
  // deleted natively and waiting for the reload that no longer has them.
  final Set<({String id, int revision})> _hiddenEventVersions = {};
  final InstalledAppsCache _appsCache = InstalledAppsCache.instance;
  late int _resetGeneration;
  late final ValueNotifier<bool> _filterActive;
  late final HeaderSearchController _search;
  bool _deferFilterIndicator = false;
  late final AnimationController _entranceController;
  bool _disableAnimations = false;
  bool _hasLoadedInitialEvents = false;
  int _filterEpoch = 0;

  @override
  void initState() {
    super.initState();
    _entranceController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 380),
      value: 1.0,
    );
    _resetGeneration = widget.repository.resetGeneration;
    _filterActive = widget.filterActiveNotifier ?? ValueNotifier<bool>(false);
    _search = widget.searchController ?? HeaderSearchController();
    _query = _search.text.text.trim().toLowerCase();
    _search.text.addListener(_onSearchChanged);
    WidgetsBinding.instance.addObserver(this);
    widget.repository.addListener(_onRepositoryChanged);
    activityFilters.addListener(_onFiltersChanged);
    _appsCache.addListener(_onAppsCacheChanged);
    AndroidNotificationPlatform.addActivityUpdatedListener(
      _onNativeActivityUpdated,
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _updateFilterIndicator();
    });
    if (widget.isActive) {
      unawaited(_loadNativeEvents());
    } else {
      _nativeDirty = true;
    }
  }

  @override
  void didUpdateWidget(covariant ActivityScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository != widget.repository) {
      oldWidget.repository.removeListener(_onRepositoryChanged);
      widget.repository.addListener(_onRepositoryChanged);
    }
    if (!oldWidget.isActive &&
        widget.isActive &&
        _activeLoadFuture == null &&
        (_nativeDirty || !_hasLoadedInitialEvents)) {
      unawaited(_loadNativeEvents());
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _disableAnimations = PresentationMotion.reduce(context);
    if (_disableAnimations) {
      _entranceController.value = 1.0;
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _entranceController.dispose();
    WidgetsBinding.instance.removeObserver(this);
    widget.repository.removeListener(_onRepositoryChanged);
    activityFilters.removeListener(_onFiltersChanged);
    _search.text.removeListener(_onSearchChanged);
    if (widget.searchController == null) _search.dispose();
    if (widget.filterActiveNotifier == null) _filterActive.dispose();
    _appsCache.removeListener(_onAppsCacheChanged);
    _filterScrollController.dispose();
    AndroidNotificationPlatform.removeActivityUpdatedListener(
      _onNativeActivityUpdated,
    );
    super.dispose();
  }

  void _onNativeActivityUpdated() {
    if (!mounted) return;
    if (!widget.isActive || !_isForeground) {
      _nativeDirty = true;
      return;
    }
    unawaited(_loadNativeEvents());
  }

  void _onRepositoryChanged() {
    if (_resetGeneration != widget.repository.resetGeneration) {
      _resetGeneration = widget.repository.resetGeneration;
      activityFilters.value = ActivityFilters();
      _search.reset();
    }
    if (!widget.isActive || !_isForeground) {
      _nativeDirty = true;
      return;
    }
    unawaited(_loadNativeEvents());
  }

  void _onFiltersChanged() {
    if (!mounted) return;
    _filterEpoch++;
    _pinnedDigestVersions.clear();
    _expandedDigest.clear();
    setState(_rebuildDisplay);
    _updateFilterIndicator();
    _triggerEntrance();
  }

  void _onSearchChanged() {
    if (!mounted) return;
    final query = _search.text.text.trim().toLowerCase();
    if (query == _query) return;
    _query = query;
    _debounce?.cancel();
    final request = ++_request;
    if (query.isEmpty) {
      setState(() => _applyMatches(_all));
      return;
    }
    if (!_searchPending) setState(() => _searchPending = true);
    _debounce = Timer(const Duration(milliseconds: 200), () {
      unawaited(_runSearch(request));
    });
  }

  Future<void> _runSearch(int request) async {
    final ActivityMatches result;
    try {
      result = await _index.search(_query);
    } on Exception catch (error) {
      _onSearchFailure(request, error);
      return;
    } on RemoteError catch (error) {
      _onSearchFailure(request, error);
      return;
    }
    if (!mounted || request != _request) return;
    setState(() => _applyMatches(result));
  }

  void _onSearchFailure(int request, Object error) {
    debugPrint('Activity search failed: $error');
    if (!mounted || request != _request) return;
    setState(() {
      _searchPending = false;
      _loadFailed = true;
    });
  }

  void _triggerEntrance() {
    if (!mounted) return;
    if (_disableAnimations || PresentationMotion.reduce(context)) {
      _entranceController.value = 1.0;
    } else {
      _entranceController.forward(from: 0.0);
    }
  }

  static const int _staggerRowCap = 6;

  Widget _staggeredEntrance(int index, Widget child) {
    if (index >= _staggerRowCap ||
        _disableAnimations ||
        _entranceController.status == AnimationStatus.completed) {
      return child;
    }
    final start = (index * 0.08).clamp(0.0, 0.45);
    final end = (start + 0.55).clamp(0.0, 1.0);
    return AnimatedBuilder(
      animation: _entranceController,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(
          ((_entranceController.value - start) / (end - start)).clamp(0.0, 1.0),
        );
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, 10 * (1 - t)),
            child: child,
          ),
        );
      },
      child: child,
    );
  }

  Widget _wrapFilterTransition(
    BuildContext context, {
    required bool isEmpty,
    required Widget child,
  }) {
    final reduced = PresentationMotion.reduce(context);
    return AnimatedSwitcher(
      duration: reduced ? Duration.zero : const Duration(milliseconds: 180),
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      transitionBuilder: (child, animation) {
        if (reduced) return child;
        return AnimatedBuilder(
          animation: animation,
          builder: (context, child) => Transform.translate(
            offset: Offset(0, 6 * (1 - animation.value)),
            child: child,
          ),
          child: FadeTransition(opacity: animation, child: child),
        );
      },
      child: KeyedSubtree(
        key: ValueKey((_selectedFilter, _filterEpoch, isEmpty)),
        child: IgnorePointer(ignoring: _searchPending, child: child),
      ),
    );
  }

  void _updateFilterIndicator() {
    if (_deferFilterIndicator) return;
    _filterActive.value = activityFilters.value.hasActiveFor(
      isDigest: _selectedFilter == 'digest',
    );
  }

  Widget _filterButton() => ActivityFilterButton(
    active: _filterActive,
    onPressed: openFilters,
    onClear: clearFilters,
  );

  void clearFilters() {
    activityFilters.value = activityFilters.value.reset();
  }

  Future<void> openFilters() async {
    final appsByKey = <ActivityAppKey, ActivityFilterApp>{};
    final managed = {
      for (final app in widget.repository.allManagedApps) app.appKey: app,
    };
    final events = [
      ..._rawLogs,
      for (final window in _rawDigest) ...window.events,
    ];
    final originalPackages = {
      for (final event in events)
        if (((event['userId'] as num?)?.toInt() ?? 0) == 0 &&
            event['packageName'] is String)
          event['packageName'] as String,
      for (final app in widget.repository.allManagedApps)
        if (app.userId == 0) app.packageName,
    };
    final secondaryProfiles = <String, Set<int>>{};
    for (final event in events) {
      final package = event['packageName'];
      final userId = (event['userId'] as num?)?.toInt() ?? 0;
      if (package is String && userId != 0) {
        secondaryProfiles.putIfAbsent(package, () => {}).add(userId);
      }
    }
    void addApp(Map<String, dynamic> event, [String? fallbackName]) {
      final package = event['packageName'] as String? ?? '';
      if (package.isEmpty) return;
      final userId = (event['userId'] as num?)?.toInt() ?? 0;
      final key = ActivityAppKey(packageName: package, userId: userId);
      final managedApp = managed[_appKey(package, userId)];
      final name =
          [
                managedApp?.displayName,
                event['appName'] as String?,
                fallbackName,
                if (userId == 0) _appsCache.appFor(package)?.displayName,
              ]
              .map((value) => value?.trim() ?? '')
              .firstWhere(
                (value) => value.isNotEmpty && value != package,
                orElse: () => 'App name unavailable',
              );
      final icon = _appsCache.iconFor(package) ?? managedApp?.iconBytes;
      appsByKey[key] = ActivityFilterApp(
        key: key,
        displayName: name,
        profileName: userId == 0
            ? null
            : originalPackages.contains(package) ||
                  _appsCache.appFor(package) != null
            ? (secondaryProfiles[package]?.length ?? 0) > 1
                  ? 'Cloned · Profile $userId'
                  : 'Cloned'
            : 'Profile $userId',
        icon: icon == null
            ? null
            : SizedBox(
                width: 32,
                height: 32,
                child: Image.memory(
                  icon,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                ),
              ),
      );
    }

    for (final event in _rawLogs) {
      addApp(event);
    }
    for (final window in _rawDigest) {
      for (final event in window.events) {
        addApp(event, window.appName);
      }
    }
    await showActivityFilterSheet(
      context,
      initial: activityFilters.value,
      apps: appsByKey.values.toList(),
      isDigest: _selectedFilter == 'digest',
      onApplied: (result) {
        if (!mounted) return;
        _deferFilterIndicator = !PresentationMotion.reduce(context);
        activityFilters.value = result;
      },
    );
    if (mounted) {
      _deferFilterIndicator = false;
      _updateFilterIndicator();
    }
  }

  void _onAppsCacheChanged() {
    if (mounted) setState(_cacheDisplay);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _isForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      if (widget.isActive) {
        unawaited(_loadNativeEvents());
      } else {
        _nativeDirty = true;
      }
    }
  }

  Future<void> refreshLogs() => _loadNativeEvents();

  void showAll() {
    if (!mounted) return;
    _selectFilter('all');
    if (_filterScrollController.hasClients) {
      _filterScrollController.jumpTo(0);
    }
  }

  /// Switches to the Digest filter (used by the Dashboard "review now" card).
  void showDigest({bool refresh = true}) {
    if (!mounted) return;
    _selectFilter('digest');
    if (refresh) unawaited(_loadNativeEvents());
  }

  void showHistory() {
    if (!mounted) return;
    _selectFilter('history');
    _loadNativeEvents();
  }

  void showSilenced() => _showDashboardFilter('silenced');

  void showAllowed() => _showDashboardFilter('allowed');

  void _showDashboardFilter(String filter) {
    if (!mounted) return;
    _selectFilter(filter);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _filterScrollController.hasClients) {
        _filterScrollController.jumpTo(
          _filterScrollController.position.maxScrollExtent,
        );
      }
    });
  }

  /// Formats as "12 Sept, 11:40 PM" (or "12 Sept, 23:40" in 24-hour mode).
  String _formatShortTime(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sept',
      'Oct',
      'Nov',
      'Dec',
    ];
    return '${dt.day} ${months[dt.month - 1]}, ${_formatClock(dt)}';
  }

  String _formatClock(DateTime dt, {bool includeSeconds = false}) {
    final mm = dt.minute.toString().padLeft(2, '0');
    final ss = includeSeconds ? ':${dt.second.toString().padLeft(2, '0')}' : '';
    if (widget.repository.use24HourFormat) {
      return '${dt.hour.toString().padLeft(2, '0')}:$mm$ss';
    }
    final hour12 = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
    final hh = includeSeconds ? hour12.toString().padLeft(2, '0') : '$hour12';
    return '$hh:$mm$ss ${dt.hour >= 12 ? 'PM' : 'AM'}';
  }

  /// "12 Sept, 9:00 AM – 5:00 PM", or both dates when the window crosses midnight.
  String _formatWindowRange(DateTime start, DateTime end) {
    final sameDay =
        start.year == end.year &&
        start.month == end.month &&
        start.day == end.day;
    return sameDay
        ? '${_formatShortTime(start)} – ${_formatClock(end)}'
        : '${_formatShortTime(start)} – ${_formatShortTime(end)}';
  }

  String _formatFullDateTime(DateTime dt) {
    const months = [
      'Jan',
      'Feb',
      'Mar',
      'Apr',
      'May',
      'Jun',
      'Jul',
      'Aug',
      'Sep',
      'Oct',
      'Nov',
      'Dec',
    ];
    final hm = _formatClock(dt, includeSeconds: true);
    return '${months[dt.month - 1]} ${dt.day}, ${dt.year} at $hm';
  }

  Future<void> _loadNativeEvents({bool throwOnDigestError = false}) async {
    if (_activeLoadFuture != null) {
      _nativeLoadPending = true;
      if (!throwOnDigestError) _pendingErrorNonSilent = true;
      await _activeLoadFuture;
      if (throwOnDigestError && _lastNativeLoadError != null) {
        throw _lastNativeLoadError!;
      }
      return;
    }
    _nativeDirty = false;
    final completer = Completer<void>();
    _activeLoadFuture = completer.future;
    var suppressUiError = throwOnDigestError;
    try {
      do {
        _nativeLoadPending = false;
        _pendingErrorNonSilent = false;
        _lastNativeLoadError = null;
        await _fetchNativeEventsOnce(suppressUiError: suppressUiError);
        suppressUiError = !_pendingErrorNonSilent;
      } while (_nativeLoadPending && mounted);
    } finally {
      _activeLoadFuture = null;
      completer.complete();
    }
    if (throwOnDigestError && _lastNativeLoadError != null) {
      throw _lastNativeLoadError!;
    }
  }

  Future<void> _fetchNativeEventsOnce({required bool suppressUiError}) async {
    // Log and digest load together; app names and icons come from the shared
    // cache so the list shows without waiting for the installed-apps scan.
    final version = ++_nativeLoadVersion;
    try {
      final results = await Future.wait<Object>([
        AndroidNotificationPlatform.fetchNativeActivityLog(throwOnError: true),
        AndroidNotificationPlatform.fetchDigest(throwOnError: true),
      ]);
      if (!mounted || version != _nativeLoadVersion) return;
      _rawLogs = results[0] as List<Map<String, dynamic>>;
      _rawDigest = DigestWindow.sorted(results[1] as List<DigestWindow>);
      _windows = {for (final window in _rawDigest) window.id: window};
      final isInitialLoad = !_hasLoadedInitialEvents;
      _hasLoadedInitialEvents = true;
      setState(() {
        _loadFailed = false;
        _cacheDisplay();
      });
      if (isInitialLoad) _triggerEntrance();
      _loadAppDetails();
    } on Exception catch (error) {
      _lastNativeLoadError = error;
      if (!suppressUiError) {
        debugPrint('Could not load Activity and Digest: $error');
        if (mounted && version == _nativeLoadVersion) {
          setState(() => _loadFailed = true);
        }
      }
    }
  }

  Future<void> _loadAppDetails() async {
    final packages = <String>{
      for (final e in _rawLogs)
        if (e['packageName'] is String) e['packageName'] as String,
      for (final w in _rawDigest)
        for (final e in w.events)
          if (e['packageName'] is String) e['packageName'] as String,
    };
    if (packages.isEmpty) return;
    await _appsCache.ensureLoaded();
    await Future.wait([
      _appsCache.loadIcons(packages),
      _appsCache.checkInstalled(packages),
    ]);
  }

  List<ActivityEvent> _cachedLogs = const [];
  Map<int, List<ActivityEvent>> _cachedDigest = const {};

  void _cacheDisplay() {
    final Map<String, ManagedApp> appsByKey = {
      for (final a in widget.repository.allManagedApps) a.appKey: a,
    };

    Map<String, dynamic> toDisplay(Map<String, dynamic> raw) {
      final pkg = raw['packageName'] as String? ?? 'Unknown App';
      final userId = (raw['userId'] as num?)?.toInt() ?? 0;
      final managedApp = appsByKey[userId == 0 ? pkg : '$pkg#$userId'];
      final installedApp = _appsCache.appFor(pkg);
      final rawAppName = (raw['appName'] as String?)?.trim() ?? '';
      final displayName =
          [
                managedApp?.displayName,
                rawAppName,
                if (userId == 0) installedApp?.displayName,
              ]
              .map((name) => name?.trim() ?? '')
              .firstWhere(
                (name) => name.isNotEmpty && name != pkg,
                orElse: () => 'App name unavailable',
              );
      final iconBytes = _appsCache.iconFor(pkg) ?? managedApp?.iconBytes;

      final tsMs = (raw['timestampMs'] as num?)?.toInt() ?? 0;
      final dt = DateTime.fromMillisecondsSinceEpoch(tsMs);

      final isBlocked = raw['isBlocked'] as bool? ?? false;
      final storedReason =
          (raw['reason'] as String?)?.trim() ??
          (isBlocked ? 'Silenced while app was muted' : 'Allowed by schedule');
      final reason =
          storedReason == 'Recorded for history; no app-specific rules'
          ? 'Recorded for history, no app-specific rules'
          : storedReason;

      final appKey = userId == 0 ? pkg : '$pkg#$userId';
      return <String, dynamic>{
        'id': raw['id']?.toString() ?? '',
        'packageName': pkg,
        'userId': userId,
        'appKey': appKey,
        'icon': appIconFallback(displayName, context: AppIconContext.activity),
        'iconBytes': iconBytes,
        'appName': displayName,
        'isUninstalled': _appsCache.isUninstalled(pkg),
        'notifTitle': (raw['title'] as String?)?.trim() ?? '',
        'notifMessage': _displayNotificationMessage(
          raw['message'] as String? ?? '',
        ),
        'subText': (raw['subText'] as String?)?.trim() ?? '',
        'senderName': (raw['senderName'] as String?)?.trim() ?? '',
        'conversationKey': (raw['conversationKey'] as String?)?.trim() ?? '',
        'notificationKey': (raw['notificationKey'] as String?)?.trim() ?? '',
        'time': _formatShortTime(dt),
        'fullDateTime': _formatFullDateTime(dt),
        'timestampMs': tsMs,
        'isBlocked': isBlocked,
        'isHistoryOnly': raw['isHistoryOnly'] == true,
        'digestRead': raw['digestRead'] == true,
        'digestRevision': (raw['digestRevision'] as num?)?.toInt() ?? 1,
        'activityRevision': (raw['activityRevision'] as num?)?.toInt(),
        'hiddenSummaryVersions': raw['hiddenSummaryVersions'],
        'reason': reason,
      };
    }

    _cachedLogs = _rawLogs.map(toDisplay).toList(growable: false);
    _cachedDigest = {
      for (final window in _rawDigest)
        window.id: [
          for (final event in window.events)
            toDisplay({...event, 'appName': event['appName'] ?? window.appName}),
        ],
    };
    _rebuildDisplay();
  }

  void _rebuildDisplay() {
    bool visible(Map<String, dynamic> raw) => !_hiddenEventVersions.contains((
      id: raw['id']?.toString() ?? '',
      revision: (raw['activityRevision'] as num?)?.toInt() ?? -1,
    ));

    _logs = [
      for (var i = 0; i < _rawLogs.length; i++)
        if (visible(_rawLogs[i]) &&
            activityFilters.value.matches(_rawLogs[i], isDigest: false))
          _cachedLogs[i],
    ];
    final windowIds = <int>[];
    _digestRows = [];
    final pinnedRows = <int>{};
    final filterUnread = _selectedFilter == 'digest';
    for (final window in _rawDigest) {
      final pins = _pinnedDigestVersions[window.id];
      for (var i = 0; i < window.events.length; i++) {
        final event = window.events[i];
        if (!visible(event)) continue;
        final matches = activityFilters.value.matches(
          event,
          isDigest: filterUnread,
        );
        final id = event['id']?.toString() ?? '';
        final revision = (event['digestRevision'] as num?)?.toInt() ?? 1;
        final pinned =
            filterUnread &&
            activityFilters.value.unreadOnly &&
            pins?[id] == revision &&
            activityFilters.value.matches(event, isDigest: false);
        if (!matches && !pinned) continue;
        if (!matches) pinnedRows.add(_digestRows.length);
        _digestRows.add(_cachedDigest[window.id]![i]);
        windowIds.add(window.id);
      }
    }
    _index = ActivitySearchIndex(_logs, _digestRows, windowIds, pinnedRows);
    _all = _index.match('');
    if (_query.isEmpty) {
      _applyMatches(_all);
    } else {
      // The previous positions belong to a different snapshot.
      _searchPending = true;
      _matches = ActivityMatches.empty;
      if (_debounce?.isActive != true) unawaited(_runSearch(++_request));
    }
  }

  void _applyMatches(ActivityMatches result) {
    _searchPending = false;
    _matches = result;
    _expandedDigest.retainWhere(result.digest.containsKey);
    final pinned = _pinnedDigestVersions.length;
    _pinnedDigestVersions.removeWhere((id, _) => !_expandedDigest.contains(id));
    // A search can close an unread window. Do not restore its read rows
    // from the cached unfiltered snapshot when the query is cleared.
    if (_pinnedDigestVersions.length != pinned) _rebuildDisplay();
  }

  int get _silencedCount => _matches.silenced;
  int get _allowedCount => _matches.allowed;
  int get _historyCount => _matches.history;

  List<Map<String, dynamic>> _filterByTab(List<Map<String, dynamic>> events) {
    if (_selectedFilter == 'history') {
      return events.where((e) => e['isHistoryOnly'] == true).toList();
    } else if (_selectedFilter == 'silenced') {
      return events.where(isSilencedActivityEvent).toList();
    } else if (_selectedFilter == 'allowed') {
      return events.where(isAllowedActivityEvent).toList();
    }
    return events;
  }

  List<ActivityEvent> get _filteredEvents =>
      _filterByTab([for (final i in _matches.hits) _logs[i]]);

  void _selectFilter(String filter) {
    final changed = _selectedFilter != filter;
    final changesUnread = activityFilters.value.unreadOnly &&
        (_selectedFilter == 'digest' || filter == 'digest');
    if (changed) _filterEpoch++;
    setState(() {
      _selectedFilter = filter;
      _historyFabExtended = true;
      _pinnedDigestVersions.clear();
      _expandedDigest.clear();
      if (changesUnread) _rebuildDisplay();
    });
    _updateFilterIndicator();
    if (changed) _triggerEntrance();
  }

  bool _onActivityScroll(UserScrollNotification notification) {
    if (notification.metrics.axis != Axis.vertical ||
        notification.direction == ScrollDirection.idle) {
      return false;
    }
    final extended = notification.direction == ScrollDirection.forward;
    if (extended != _historyFabExtended) {
      setState(() => _historyFabExtended = extended);
    }
    return false;
  }

  String _appKey(String packageName, int userId) =>
      userId == 0 ? packageName : '$packageName#$userId';

  Future<void> _manageHistoryApps() async {
    await Navigator.of(context).push(
      AppPageRoute(
        builder: (_) => AddAppsScreen(
          repository: widget.repository,
          historyManagement: true,
        ),
      ),
    );
    if (mounted) await _loadNativeEvents();
  }

  Color _eventAccentColor({
    required bool isBlocked,
    required bool isHistoryOnly,
    required bool isDark,
  }) {
    final alpha = isDark ? 0.38 : 0.42;
    if (isHistoryOnly) {
      return (isDark ? const Color(0xFF7B8B83) : const Color(0xFF64748B))
          .withValues(alpha: alpha);
    }
    if (isBlocked) {
      return (isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary).withValues(
        alpha: alpha,
      );
    }
    return (isDark ? const Color(0xFFA7D4A3) : AppTheme.lightSecondary)
        .withValues(alpha: alpha);
  }

  Widget _eventStatusBadge({
    required bool isBlocked,
    required bool isHistoryOnly,
    required bool isDark,
  }) {
    final background = isHistoryOnly
        ? (isDark
              ? AppTheme.darkSecondaryContainer
              : AppTheme.lightSecondaryContainer)
        : isBlocked
        ? (isDark
              ? AppTheme.darkSecondaryContainer.withOpacity(0.6)
              : AppTheme.lightSecondaryContainer)
        : isDark
        ? AppTheme.darkPrimaryContainer.withOpacity(0.2)
        : const Color(0xFFFFDCBD);
    final foreground = isHistoryOnly || !isBlocked
        ? (isDark
              ? isHistoryOnly
                    ? AppTheme.darkOnSecondaryContainer
                    : AppTheme.darkPrimary
              : isHistoryOnly
              ? AppTheme.lightOnSecondaryContainer
              : const Color(0xFF623F18))
        : (isDark
              ? AppTheme.darkOnSecondaryContainer
              : AppTheme.lightOnSecondaryContainer);
    final border = isHistoryOnly
        ? Colors.transparent
        : isBlocked
        ? (isDark
              ? AppTheme.darkOnSecondaryContainer.withOpacity(0.2)
              : Colors.transparent)
        : (isDark
              ? AppTheme.darkPrimaryContainer.withOpacity(0.3)
              : Colors.transparent);
    final dot = isHistoryOnly
        ? (isDark
              ? AppTheme.darkOnSecondaryContainer
              : AppTheme.lightOnSecondaryContainer)
        : isBlocked
        ? (isDark
              ? AppTheme.darkPrimaryContainer
              : AppTheme.lightPrimaryContainer)
        : (isDark ? const Color(0xFFA7D4A3) : AppTheme.lightSecondary);

    return Container(
      key: const ValueKey('activity-event-status-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
          ),
          const SizedBox(width: 4),
          Text(
            isHistoryOnly
                ? 'HISTORY'
                : isBlocked
                ? 'SILENCED'
                : 'ALLOWED',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: foreground,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openNotificationTarget({
    String? notificationKey,
    required String packageName,
    required int userId,
  }) async {
    final opened = await AndroidNotificationPlatform.openNotification(
      notificationKey: notificationKey != null && notificationKey.isNotEmpty
          ? notificationKey
          : null,
      packageName: packageName,
      userId: userId,
    );
    if (!opened && mounted) {
      AppToast.show(
        context,
        message: userId != 0
            ? 'Could not open this Dual app directly because the original notification is no longer active.'
            : 'Could not open this app.',
        type: userId != 0 ? AppToastType.info : AppToastType.warning,
      );
    }
  }

  bool _isVipBreakthrough(Map<String, dynamic> evt) =>
      (evt['reason'] as String? ?? '').trim() == 'Allowed: VIP breakthrough';

  Widget _vipBadge(bool isDark) {
    final bg = isDark
        ? AppTheme.darkPrimary.withValues(alpha: 0.2)
        : AppTheme.lightPrimary.withValues(alpha: 0.14);
    final fg = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    return Container(
      key: const ValueKey('activity-vip-badge'),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: fg.withValues(alpha: 0.35)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.star_rounded, size: 12, color: fg),
          const SizedBox(width: 4),
          Text(
            'VIP',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              color: fg,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }

  void _confirmClearActivity() {
    if (_searchPending) return;
    final scope = _selectedFilter;
    final searchActive = _search.text.text.trim().isNotEmpty;
    final scopedEvents = scope == 'digest'
        ? [
            for (final id in _matches.matching.keys)
              ..._matches.digestRows(_digestRows, id),
          ]
        : _filteredEvents;
    final appsByPackage =
        <
          String,
          ({
            String packageName,
            String appKey,
            int userId,
            String displayName,
            Uint8List? iconBytes,
            IconData fallbackIcon,
          })
        >{};
    for (final event in scopedEvents) {
      final package = event['packageName'] as String? ?? '';
      if (package.isEmpty) continue;
      final userId = (event['userId'] as num?)?.toInt() ?? 0;
      final appKey = _appKey(package, userId);
      final appName = (event['appName'] as String? ?? '').trim();
      final displayName = appName.isNotEmpty && appName != package
          ? appName
          : 'App name unavailable';
      final iconBytes = event['iconBytes'] as Uint8List?;
      final fallbackIcon =
          event['icon'] as IconData? ??
          appIconFallback(displayName, context: AppIconContext.activity);
      final existing = appsByPackage[appKey];
      if (existing == null) {
        appsByPackage[appKey] = (
          packageName: package,
          appKey: appKey,
          userId: userId,
          displayName: displayName,
          iconBytes: iconBytes,
          fallbackIcon: fallbackIcon,
        );
      } else if (existing.iconBytes == null && iconBytes != null) {
        appsByPackage[appKey] = (
          packageName: existing.packageName,
          appKey: existing.appKey,
          userId: existing.userId,
          displayName: existing.displayName,
          iconBytes: iconBytes,
          fallbackIcon: existing.fallbackIcon,
        );
      }
    }
    final apps = appsByPackage.values.toList(growable: false);
    final copy = _clearScopeCopy(scope, apps.length);
    if (scopedEvents.isEmpty || apps.isEmpty) {
      AppToast.show(context, message: copy.emptyToast, type: AppToastType.info);
      return;
    }
    final selected = <String>{};
    final isDark = Theme.of(context).brightness == Brightness.dark;
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: bottomSheetConstraints(context),
      backgroundColor: isDark
          ? AppTheme.darkSurfaceContainerLow
          : AppTheme.lightSurfaceContainerLow,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, update) {
          final colors = Theme.of(context).colorScheme;

          return SafeArea(
            top: false,
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: 640,
                  maxHeight: MediaQuery.sizeOf(context).height * 0.85,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
                  child: SizedBox(
                    width: double.infinity,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        sheetHeading(
                          context,
                          copy.sheetTitle,
                          Icons.delete_sweep_outlined,
                        ),
                        const SizedBox(height: 16),
                        activitySheetPanel(context, [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                Icons.warning_amber_rounded,
                                size: 20,
                                color: colors.error,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  searchActive
                                      ? '${copy.warningText} Only search results are included.'
                                      : copy.warningText,
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                            ],
                          ),
                        ]),
                        const SizedBox(height: 12),
                        activitySheetPanel(context, [
                          LayoutBuilder(
                            builder: (context, boxConstraints) {
                              final textScale = MediaQuery.textScalerOf(context)
                                  .scale(1);
                              final compact =
                                  boxConstraints.maxWidth < 260 ||
                                  textScale > 1.25;
                              final summary = Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    copy.clearAllTitle,
                                    style: Theme.of(context)
                                        .textTheme
                                        .bodyMedium
                                        ?.copyWith(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    copy.clearAllSubtitle,
                                    style: Theme.of(context).textTheme.bodySmall
                                        ?.copyWith(
                                          color: colors.onSurfaceVariant,
                                        ),
                                  ),
                                ],
                              );
                              final clearAllButton = TactilePress(
                                pressedScale: 0.96,
                                enabled: true,
                                child: IconButton.outlined(
                                  key: const ValueKey(
                                    'clear-activity-all-button',
                                  ),
                                  tooltip: copy.clearAllTitle,
                                  onPressed: () async {
                                    final confirmed = await showDialog<bool>(
                                      context: sheetContext,
                                      builder: (dialogContext) =>
                                          AppConfirmationDialog(
                                            title: copy.confirmTitle,
                                            icon: Icons.delete_forever_outlined,
                                            message: searchActive
                                                ? '${copy.confirmMessage} Only search results are included.'
                                                : copy.confirmMessage,
                                            confirmLabel: 'Clear All',
                                            confirmKey: const ValueKey(
                                              'confirm-clear-all-activity',
                                            ),
                                            destructive: true,
                                            onCancel: () => Navigator.pop(
                                              dialogContext,
                                              false,
                                            ),
                                            onConfirm: () => Navigator.pop(
                                              dialogContext,
                                              true,
                                            ),
                                          ),
                                    );
                                    if (confirmed == true &&
                                        sheetContext.mounted) {
                                      Navigator.pop(sheetContext);
                                      _clearActivityEvents(
                                        scopedEvents,
                                        scope: scope,
                                      );
                                    }
                                  },
                                  style: IconButton.styleFrom(
                                    foregroundColor: colors.error,
                                    side: BorderSide(
                                      color: colors.error.withValues(
                                        alpha: 0.45,
                                      ),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  icon: const Icon(
                                    Icons.delete_forever_outlined,
                                    size: 18,
                                  ),
                                ),
                              );
                              if (compact) {
                                return Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    summary,
                                    const SizedBox(height: 12),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: clearAllButton,
                                    ),
                                  ],
                                );
                              }
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.center,
                                children: [
                                  Expanded(child: summary),
                                  const SizedBox(width: 12),
                                  clearAllButton,
                                ],
                              );
                            },
                          ),
                        ]),
                        const SizedBox(height: 16),
                        sheetSectionHeading(
                          context,
                          'APPS TO CLEAR',
                          Icons.apps_rounded,
                          compact: true,
                        ),
                        const SizedBox(height: 8),
                        activitySheetPanel(context, [
                          for (final app in apps)
                            sheetAppSelectionTile(
                              context,
                              key: ValueKey('clear-activity-${app.appKey}'),
                              icon: ListenableBuilder(
                                listenable: _appsCache,
                                builder: (context, _) {
                                  final iconBytes =
                                      _appsCache.iconFor(app.packageName) ??
                                      app.iconBytes;
                                  return sheetAppIcon(
                                    context,
                                    key: ValueKey(
                                      'clear-activity-icon-${app.appKey}',
                                    ),
                                    image: iconBytes != null
                                        ? Image.memory(
                                            iconBytes,
                                            width: 32,
                                            height: 32,
                                            fit: BoxFit.cover,
                                            gaplessPlayback: true,
                                          )
                                        : null,
                                    fallbackIcon: app.fallbackIcon,
                                  );
                                },
                              ),
                              name: app.displayName,
                              subtitle: app.userId == 0
                                  ? null
                                  : Text('Profile ${app.userId}'),
                              selected: selected.contains(app.appKey),
                              onChanged: (value) => update(() {
                                if (value == true) {
                                  selected.add(app.appKey);
                                } else {
                                  selected.remove(app.appKey);
                                }
                              }),
                            ),
                        ]),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            Expanded(
                              child: TactilePress(
                                pressedScale: 0.96,
                                enabled: true,
                                child: OutlinedButton(
                                  onPressed: () => Navigator.pop(sheetContext),
                                  style: activitySheetSecondaryStyle(),
                                  child: const Text('Cancel'),
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              flex: 2,
                              child: TactilePress(
                                pressedScale: 0.96,
                                enabled: selected.isNotEmpty,
                                child: FilledButton.icon(
                                  onPressed: selected.isEmpty
                                      ? null
                                      : () {
                                          final selectedEvents = scopedEvents
                                              .where(
                                                (event) => selected.contains(
                                                  _appKey(
                                                    event['packageName']
                                                            as String? ??
                                                        '',
                                                    (event['userId'] as num?)
                                                            ?.toInt() ??
                                                        0,
                                                  ),
                                                ),
                                              )
                                              .toList();
                                          final selectedCount = selected.length;
                                          Navigator.pop(sheetContext);
                                          _clearActivityEvents(
                                            selectedEvents,
                                            scope: scope,
                                            appCount: selectedCount,
                                          );
                                        },
                                  style: activitySheetPrimaryStyle(
                                    context,
                                    destructive: true,
                                  ),
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                  ),
                                  label: Text(
                                    'Clear selected (${selected.length})',
                                    textAlign: TextAlign.center,
                                  ),
                                ),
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
          );
        },
      ),
    );
  }

  Future<void> _clearActivityEvents(
    List<Map<String, dynamic>> events, {
    String scope = 'all',
    int? appCount,
  }) async {
    final copy = _clearScopeCopy(scope, appCount ?? 0);
    try {
      final result =
          await AndroidNotificationPlatform.deleteActivityEventVersions(
            _snapshotEvents(events),
          );
      if (!mounted) return;
      await _loadNativeEvents();
      if (mounted) {
        AppToast.show(
          context,
          message: result.staleIds.isNotEmpty
              ? '${result.deletedIds.length} deleted. ${result.staleIds.length} changed or were already removed.'
              : appCount == null
              ? copy.clearedAllToast
              : copy.clearedAppsToast(appCount),
          type: result.staleIds.isNotEmpty
              ? AppToastType.warning
              : AppToastType.info,
        );
      }
    } on Exception catch (error) {
      debugPrint('Could not clear Activity: $error');
      if (mounted) {
        await _loadNativeEvents();
        if (!mounted) return;
        AppToast.show(
          context,
          message: _activityDeletionFailureMessage(error),
          type: AppToastType.warning,
        );
      }
    }
  }

  String _activityDeletionFailureMessage(Object error) =>
      error is PlatformException &&
          error.code == 'ACTIVITY_RECONCILIATION_ERROR'
      ? 'Deletion finished, but notification updates failed.'
      : 'Could not delete Activity. Please try again.';

  List<Map<String, dynamic>> _snapshotEvents(
    List<Map<String, dynamic>> events,
  ) {
    final result = <String, Map<String, dynamic>>{};
    for (final event in events) {
      final id = event['id']?.toString() ?? '';
      final revision = event['activityRevision'];
      final summaries = event['hiddenSummaryVersions'];
      if ((int.tryParse(id) ?? 0) <= 0 ||
          revision is! int ||
          revision <= 0 ||
          summaries is! List) {
        throw const FormatException(
          'Activity record is missing a valid version',
        );
      }
      result[id] = {
        'id': id,
        'activityRevision': revision,
        'hiddenSummaryVersions': List<dynamic>.from(summaries),
      };
    }
    return result.values.toList(growable: false);
  }

  /// Ids of every message a (possibly grouped) log card stands for.
  List<String> _eventIds(Map<String, dynamic> evt) {
    final group = (evt['groupEvents'] as List?)?.cast<Map<String, dynamic>>();
    return [
      for (final e in group ?? [evt])
        if ((e['id'] as String? ?? '').isNotEmpty) e['id'] as String,
    ];
  }

  void _deleteLogCard(Map<String, dynamic> evt) {
    if (_searchPending) return;
    final events =
        (evt['groupEvents'] as List?)?.cast<Map<String, dynamic>>() ?? [evt];
    if (events.isEmpty) return;
    final count = events.length;
    _deleteWithUndo(
      events: events,
      message: count > 1 ? '$count messages deleted' : 'Message deleted',
    );
  }

  void _deleteDigestWindow(DigestWindow window) {
    if (_searchPending) return;
    final events = _matches.digestRows(_digestRows, window.id);
    if (events.isEmpty) return;
    final count = events.length;
    _deleteWithUndo(
      events: events,
      message: 'Digest deleted · $count message${count == 1 ? '' : 's'}',
    );
  }

  /// Hides the items at once and deletes them natively when the toast
  /// closes without Undo. Showing another toast closes (and commits) the
  /// previous one.
  void _deleteWithUndo({
    required List<Map<String, dynamic>> events,
    required String message,
  }) {
    final List<Map<String, dynamic>> snapshot;
    try {
      snapshot = _snapshotEvents(events);
    } on FormatException catch (error) {
      debugPrint('Could not prepare Activity deletion: $error');
      AppToast.show(
        context,
        message: 'Could not delete Activity. Please refresh and try again.',
        type: AppToastType.warning,
      );
      return;
    }
    final versions = {
      for (final event in snapshot)
        (id: event['id'] as String, revision: event['activityRevision'] as int),
    };
    setState(() {
      _hiddenEventVersions.addAll(versions);
      _rebuildDisplay();
    });

    AppToast.show(
      context,
      message: message,
      type: AppToastType.info,
      actionLabel: 'Undo',
    ).then((reason) async {
      if (reason == AppToastClosedReason.action) {
        if (!mounted) return;
        setState(() {
          _hiddenEventVersions.removeAll(versions);
          _rebuildDisplay();
        });
        return;
      }
      ActivityDeletionResult? result;
      Object? failure;
      try {
        result = await AndroidNotificationPlatform.deleteActivityEventVersions(
          snapshot,
        );
      } on Exception catch (error) {
        failure = error;
        debugPrint('Could not delete Activity: $error');
      }
      _hiddenEventVersions.removeAll(versions);
      if (!mounted) return;
      await _loadNativeEvents();
      if (!mounted) return;
      if (failure != null || result == null || result.staleIds.isNotEmpty) {
        AppToast.show(
          context,
          message: failure != null || result == null
              ? _activityDeletionFailureMessage(
                  failure ?? StateError('No result'),
                )
              : '${result.deletedIds.length} deleted. ${result.staleIds.length} changed or were already removed.',
          type: AppToastType.warning,
        );
      }
    });
  }

  /// Swipe-right-to-delete wrapper shared by log and digest cards.
  Widget _swipeToDelete({
    required Key key,
    required VoidCallback onDelete,
    required BorderRadius radius,
    required Widget child,
    double bottomGap = 0,
  }) => Padding(
    key: key,
    padding: EdgeInsets.only(bottom: bottomGap),
    child: _SwipeToDelete(
      dismissKey: key,
      radius: radius,
      onDelete: onDelete,
      child: child,
    ),
  );

  /// Card time, plus the message count when the card groups several messages.
  String _timeWithCount(Map<String, dynamic> evt) {
    final time = evt['time'] as String? ?? '';
    final count = evt['groupCount'] as int? ?? 1;
    return count > 1 ? '$time · $count messages' : time;
  }

  /// Stable id of a grouped card: its app and oldest message, which stay the
  /// same while newer messages join the card.
  String _groupId(Map<String, dynamic> evt) {
    final group = (evt['groupEvents'] as List?)?.cast<Map<String, dynamic>>();
    final oldest = group?.last ?? evt;
    return '${evt['packageName']}|${oldest['timestampMs']}';
  }

  String _vipSender(Map<String, dynamic> evt) {
    if (isHiddenSensitiveActivityEvent(evt)) return '';
    final sender = (evt['senderName'] as String? ?? '').trim();
    final title = (evt['notifTitle'] as String? ?? '').trim();
    final name = sender.isNotEmpty ? sender : title;
    final appName = (evt['appName'] as String? ?? '').trim();
    if (name.isEmpty ||
        name == 'Sensitive content hidden' ||
        name.toLowerCase() == appName.toLowerCase()) {
      return '';
    }
    return name;
  }

  GlobalVip? _configuredVip(String name) {
    for (final vip in widget.repository.globalVips) {
      if (vip.matchesConfiguredName(name)) return vip;
    }
    return null;
  }

  Widget _activityVipPill(
    Map<String, dynamic> evt, {
    bool alignBottom = false,
    bool reserveSpace = false,
  }) {
    final name = _vipSender(evt);
    if (name.isEmpty) return const SizedBox.shrink();
    return AnimatedBuilder(
      animation: widget.repository,
      builder: (context, _) {
        final vip = _configuredVip(name);
        final color = Theme.of(context).colorScheme.primary;
        final face = Container(
          key: reserveSpace ? null : const ValueKey('activity-vip-pill-face'),
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (vip == null) ...[
                Icon(Icons.add, size: 14, color: color),
                const SizedBox(width: 2),
              ],
              Text(
                'VIP',
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: color, fontWeight: FontWeight.w700),
              ),
            ],
          ),
        );
        if (reserveSpace) {
          return ExcludeSemantics(
            child: IgnorePointer(
              child: Opacity(
                opacity: 0,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minWidth: 48),
                  child: face,
                ),
              ),
            ),
          );
        }
        return Semantics(
          button: true,
          label: vip == null ? 'Add $name as a VIP' : 'Edit VIP $name',
          child: ExcludeSemantics(
            child: InkWell(
              key: const ValueKey('activity-vip-pill'),
              borderRadius: BorderRadius.circular(24),
              onTap: () => showGlobalVipEditor(
                context,
                repository: widget.repository,
                senderName: name,
                vip: vip,
              ),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48, minWidth: 48),
                child: Align(
                  alignment: alignBottom
                      ? Alignment.bottomCenter
                      : Alignment.center,
                  widthFactor: 1,
                  heightFactor: 1,
                  child: face,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  void _showNotificationDetailsSheet(Map<String, dynamic> evt, bool isDark) {
    final containerLow = isDark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow;
    final containerHigh = isDark
        ? AppTheme.darkSurfaceContainerHigh
        : AppTheme.lightSurfaceContainerHigh;
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final String appName = evt['appName'] as String? ?? 'Application';
    final Uint8List? iconBytes = evt['iconBytes'] as Uint8List?;
    final IconData fallbackIcon =
        evt['icon'] as IconData? ?? Icons.notifications_paused_rounded;
    final String notifTitle = _activityDisplayTitle(evt);
    final String notifMessage = evt['notifMessage'] as String? ?? '';
    final String subText = evt['subText'] as String? ?? '';
    final String fullDateTime =
        evt['fullDateTime'] as String? ?? (evt['time'] as String? ?? '');
    final bool isBlocked = evt['isBlocked'] as bool? ?? false;
    final bool isHistoryOnly = evt['isHistoryOnly'] == true;
    final bool isUninstalled = evt['isUninstalled'] == true;
    final String packageName = (evt['packageName'] as String? ?? '').trim();
    final String notificationKey = (evt['notificationKey'] as String? ?? '')
        .trim();
    final String reason = evt['reason'] as String? ?? '';
    final List<Map<String, dynamic>> groupEvents =
        (evt['groupEvents'] as List?)?.cast<Map<String, dynamic>>() ?? [evt];

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: bottomSheetConstraints(context),
      backgroundColor: containerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        top: false,
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 640,
              maxHeight: MediaQuery.sizeOf(ctx).height * 0.85,
            ),
            child: Scrollbar(
              child: SingleChildScrollView(
                key: const ValueKey('activity-detail-scroll'),
                primary: true,
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 22),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 4,
                        decoration: BoxDecoration(
                          color: containerHigh,
                          borderRadius: BorderRadius.circular(2),
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Container(
                          key: const ValueKey('activity-detail-app-icon'),
                          width: 42,
                          height: 42,
                          decoration: BoxDecoration(
                            color: containerHigh,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          clipBehavior: Clip.antiAlias,
                          child: iconBytes != null
                              ? Image.memory(
                                  iconBytes,
                                  width: 42,
                                  height: 42,
                                  fit: BoxFit.cover,
                                )
                              : Icon(fallbackIcon, color: textMain, size: 20),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                appName,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w700,
                                  color: textMain,
                                ),
                              ),
                              if (subText.isNotEmpty) ...[
                                const SizedBox(height: 2),
                                Text(
                                  subText,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    color: textMuted,
                                  ),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ],
                          ),
                        ),
                        _eventStatusBadge(
                          isBlocked: isBlocked,
                          isHistoryOnly: isHistoryOnly,
                          isDark: isDark,
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    if (groupEvents.length > 1) ...[
                      Text(
                        notifTitle.isNotEmpty
                            ? '$notifTitle · ${groupEvents.length} messages'
                            : '${groupEvents.length} messages',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: textMain,
                        ),
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.of(ctx).size.height * 0.45,
                        ),
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: containerHigh.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: ListView.separated(
                            primary: false,
                            shrinkWrap: true,
                            padding: const EdgeInsets.all(14),
                            // Oldest first so the conversation reads top to bottom.
                            itemCount: groupEvents.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 10),
                            itemBuilder: (_, i) {
                              final e = groupEvents[groupEvents.length - 1 - i];
                              final msg = (e['notifMessage'] as String? ?? '')
                                  .trim();
                              return Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Expanded(
                                    child: Text(
                                      msg.isNotEmpty
                                          ? msg
                                          : 'No preview content available.',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 13,
                                        color: textMain,
                                        height: 1.4,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Text(
                                    e['time'] as String? ?? '',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 11,
                                      color: textMuted,
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                      ),
                    ] else
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxHeight: MediaQuery.sizeOf(ctx).height * 0.45,
                        ),
                        child: Container(
                          width: double.infinity,
                          decoration: BoxDecoration(
                            color: containerHigh.withValues(alpha: 0.5),
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: _ScrollableDetailMessageBox(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (notifTitle.isNotEmpty) ...[
                                  Text(
                                    notifTitle,
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: textMain,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                ],
                                Text(
                                  notifMessage.isNotEmpty
                                      ? notifMessage
                                      : 'No preview content available.',
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 13,
                                    color: textMuted,
                                    height: 1.4,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        Icon(Icons.shield_outlined, size: 16, color: primary),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            reason,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: primary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Icon(
                          Icons.access_time_rounded,
                          size: 16,
                          color: textMuted,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            fullDateTime,
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              color: textMuted,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_vipSender(evt).isNotEmpty) ...[
                      const SizedBox(height: 14),
                      AnimatedBuilder(
                        animation: widget.repository,
                        builder: (context, _) {
                          final name = _vipSender(evt);
                          final vip = _configuredVip(name);
                          return SizedBox(
                            width: double.infinity,
                            child: TactilePress(
                              pressedScale: 0.96,
                              enabled: true,
                              child: OutlinedButton.icon(
                                key: const ValueKey(
                                  'activity-detail-vip-button',
                                ),
                                style: OutlinedButton.styleFrom(
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                ),
                                onPressed: () => showGlobalVipEditor(
                                  ctx,
                                  repository: widget.repository,
                                  senderName: name,
                                  vip: vip,
                                ),
                                icon: Icon(
                                  vip == null
                                      ? Icons.person_add_alt_1_outlined
                                      : Icons.person_outline,
                                  size: 18,
                                ),
                                label: Text(
                                  vip == null ? 'Add to VIP' : 'Edit VIP',
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ],
                    if (_eventIds(evt).isNotEmpty ||
                        (packageName.isNotEmpty && !isUninstalled)) ...[
                      SizedBox(height: _vipSender(evt).isNotEmpty ? 10 : 14),
                      Row(
                        children: [
                          if (packageName.isNotEmpty && !isUninstalled) ...[
                            Expanded(
                              flex: 2,
                              child: TactilePress(
                                pressedScale: 0.96,
                                enabled: true,
                                child: FilledButton.tonalIcon(
                                  key: const ValueKey(
                                    'activity-detail-open-button',
                                  ),
                                  style: FilledButton.styleFrom(
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () {
                                    final userId =
                                        (evt['userId'] as num?)?.toInt() ?? 0;
                                    Navigator.pop(ctx);
                                    unawaited(
                                      _openNotificationTarget(
                                        notificationKey: notificationKey,
                                        packageName: packageName,
                                        userId: userId,
                                      ),
                                    );
                                  },
                                  icon: const Icon(
                                    Icons.open_in_new_rounded,
                                    size: 18,
                                  ),
                                  label: const Text(
                                    'Open',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                            if (_eventIds(evt).isNotEmpty)
                              const SizedBox(width: 10),
                          ],
                          if (_eventIds(evt).isNotEmpty)
                            Expanded(
                              flex: groupEvents.length > 1 ? 3 : 2,
                              child: TactilePress(
                                pressedScale: 0.96,
                                enabled: true,
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: isDark
                                        ? AppTheme.darkError
                                        : AppTheme.lightError,
                                    side: BorderSide(
                                      color:
                                          (isDark
                                                  ? AppTheme.darkError
                                                  : AppTheme.lightError)
                                              .withValues(alpha: 0.5),
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: () {
                                    Navigator.pop(ctx);
                                    _deleteLogCard(evt);
                                  },
                                  icon: const Icon(
                                    Icons.delete_outline_rounded,
                                    size: 18,
                                  ),
                                  label: Text(
                                    groupEvents.length > 1
                                        ? 'Delete ${groupEvents.length} messages'
                                        : 'Delete',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHistoryAction({VoidCallback? onExited}) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return SlidingFloatingAction(
      key: onExited == null ? _historyActionKey : UniqueKey(),
      isVisible: !_loadFailed && _selectedFilter == 'history',
      isActive: onExited == null && widget.isActive,
      exitOnMount: onExited != null,
      initialVisibility: onExited == null
          ? null
          : _historyActionKey.currentState?.visibility,
      onExited: onExited,
      child: FloatingActionButton.extended(
        key: const ValueKey('history-manage-apps-fab'),
        heroTag: 'history-manage-apps-fab',
        onPressed: _manageHistoryApps,
        tooltip: 'Manage history apps',
        backgroundColor: isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary,
        foregroundColor: isDark
            ? AppTheme.darkOnPrimary
            : AppTheme.lightOnPrimary,
        extendedIconLabelSpacing: 0,
        extendedPadding: const EdgeInsets.symmetric(horizontal: 18),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        icon: const Icon(Icons.apps_rounded),
        label: AnimatedFabLabel(
          extended: _historyFabExtended,
          label: 'Manage apps',
        ),
      ),
    );
  }

  Widget? buildFloatingActionExit(VoidCallback onExited) {
    if ((_historyActionKey.currentState?.visibility ?? 0) == 0) return null;
    return _buildHistoryAction(onExited: onExited);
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

    final events = _matches.cards(_logs, _selectedFilter);

    return Scaffold(
      backgroundColor: bg,
      floatingActionButtonAnimator: FloatingActionButtonAnimator.noAnimation,
      floatingActionButtonLocation: NavigationAwareFabLocation(
        widget.isEmbedded && MediaQuery.sizeOf(context).width < 600
            ? MediaQuery.paddingOf(context).bottom
            : 0,
      ),
      appBar: widget.isEmbedded
          ? null
          : StitchHeader(
              title: 'Activity Log',
              content: AnimatedSearchHeader.activity(
                controller: _search,
                trailing: _filterButton(),
              ),
            ),
      floatingActionButton: _buildHistoryAction(),
      body: _loadFailed
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Could not load Activity and Digest.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    TactilePress(
                      pressedScale: 0.96,
                      enabled: true,
                      child: OutlinedButton(
                        onPressed: _loadNativeEvents,
                        child: const Text('Retry'),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : NotificationListener<UserScrollNotification>(
              onNotification: _onActivityScroll,
              child: SafeArea(
                bottom:
                    !widget.isEmbedded ||
                    MediaQuery.sizeOf(context).width >= 600,
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final isTablet = constraints.maxWidth >= 600;

                    return Center(
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: isTablet ? 1200 : 600,
                        ),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isTablet ? 24 : 16,
                            vertical: 8,
                          ),
                          child: !isTablet
                              ? _buildPhoneLayout(isDark, events)
                              : Column(
                                  children: [
                                    // Bento Metrics (Intercepted, Permitted)
                                    Row(
                                      children: [
                                        Expanded(
                                          child: _buildMetricCard(
                                            title: 'Intercepted',
                                            count: '$_silencedCount',
                                            tag: 'MUTED',
                                            icon:
                                                Icons.notifications_off_rounded,
                                            isDark: isDark,
                                            container: container,
                                            containerHigh: containerHigh,
                                            borderCol: borderCol,
                                            textMain: textMain,
                                            textMuted: textMuted,
                                            accent: primary,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: _buildMetricCard(
                                            title: 'Permitted',
                                            count: '$_allowedCount',
                                            tag: 'ALERTS',
                                            icon: Icons
                                                .notifications_active_rounded,
                                            isDark: isDark,
                                            container: container,
                                            containerHigh: secContainer,
                                            borderCol: borderCol,
                                            textMain: textMain,
                                            textMuted: textMuted,
                                            accent: onSecContainer,
                                          ),
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 14),

                                    // Filter Bar & Clear Action
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 8,
                                      ),
                                      decoration: BoxDecoration(
                                        color: containerLow,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: borderCol,
                                          width: 1.0,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          // Filter Pills
                                          Expanded(
                                            child: SingleChildScrollView(
                                              controller:
                                                  _filterScrollController,
                                              scrollDirection: Axis.horizontal,
                                              child: Row(
                                                children: [
                                                  _buildFilterPill(
                                                    'all',
                                                    'All',
                                                    _matches.hits.length,
                                                    isDark,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  _buildFilterPill(
                                                    'digest',
                                                    'Digest',
                                                    _matches.matching.length,
                                                    isDark,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  _buildFilterPill(
                                                    'history',
                                                    'History',
                                                    _historyCount,
                                                    isDark,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  _buildFilterPill(
                                                    'silenced',
                                                    'Silenced',
                                                    _silencedCount,
                                                    isDark,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  _buildFilterPill(
                                                    'allowed',
                                                    'Allowed',
                                                    _allowedCount,
                                                    isDark,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          // Clear Button
                                          GestureDetector(
                                            onTap: _searchPending ? null : _confirmClearActivity,
                                            child: Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 10,
                                                    vertical: 6,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: containerHigh,
                                                borderRadius:
                                                    BorderRadius.circular(10),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Icon(
                                                    Icons.delete_sweep_rounded,
                                                    size: 16,
                                                    color: textMuted,
                                                  ),
                                                  const SizedBox(width: 4),
                                                  Text(
                                                    'Clear Log',
                                                    style:
                                                        GoogleFonts.plusJakartaSans(
                                                          fontSize: 11.5,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                          color: textMuted,
                                                        ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(height: 12),

                                    // Recorded Events List
                                    Expanded(
                                      child: _wrapFilterTransition(
                                        context,
                                        isEmpty: _selectedFilter == 'digest'
                                            ? _matches.digest.isEmpty
                                            : events.isEmpty,
                                        child: _selectedFilter == 'digest'
                                            ? _buildDigestList(
                                                isDark,
                                                textMain,
                                                textMuted,
                                              )
                                            : events.isEmpty
                                            ? Center(
                                                child: Column(
                                                  mainAxisAlignment:
                                                      MainAxisAlignment.center,
                                                  children: [
                                                    Icon(
                                                      Icons
                                                          .history_toggle_off_rounded,
                                                      size: 40,
                                                      color: textMuted,
                                                    ),
                                                    const SizedBox(height: 10),
                                                    Text(
                                                      _search.text.text
                                                              .trim()
                                                              .isNotEmpty
                                                          ? 'No search results'
                                                          : 'No notification events recorded',
                                                      style:
                                                          GoogleFonts.plusJakartaSans(
                                                            fontSize: 15,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                            color: textMain,
                                                          ),
                                                    ),
                                                    const SizedBox(height: 4),
                                                    Text(
                                                      _search.text.text
                                                              .trim()
                                                              .isNotEmpty
                                                          ? 'Try another search or change your filters.'
                                                          : _selectedFilter ==
                                                              'history'
                                                          ? 'Use Manage apps to choose apps to record. Quick Mute still applies.'
                                                          : 'Notifications intercepted or permitted will appear here in real-time.',
                                                      textAlign:
                                                          TextAlign.center,
                                                      style:
                                                          GoogleFonts.plusJakartaSans(
                                                            fontSize: 12.5,
                                                            color: textMuted,
                                                          ),
                                                    ),
                                                  ],
                                                ),
                                              )
                                            : HeaderScrollTransition(
                                                child: ListView.builder(
                                                  padding: EdgeInsets.only(
                                                    top: 4,
                                                    bottom:
                                                        _selectedFilter ==
                                                            'history'
                                                        ? 96
                                                        : 24,
                                                  ),
                                                  itemCount: events.length,
                                                  itemBuilder: (context, index) {
                                                    final evt = events[index];
                                                    final isBlocked =
                                                        evt['isBlocked']
                                                            as bool? ??
                                                        false;
                                                    final Uint8List? iconBytes =
                                                        evt['iconBytes']
                                                            as Uint8List?;

                                                    final uninstalled =
                                                        evt['isUninstalled'] ==
                                                        true;
                                                    final isHistoryOnly =
                                                        evt['isHistoryOnly'] ==
                                                        true;
                                                    final accentColor =
                                                        _eventAccentColor(
                                                          isBlocked: isBlocked,
                                                          isHistoryOnly:
                                                              isHistoryOnly,
                                                          isDark: isDark,
                                                        );

                                                    return _staggeredEntrance(
                                                      index,
                                                      _swipeToDelete(
                                                      key: ValueKey(
                                                        'log-${_groupId(evt)}',
                                                      ),
                                                    radius:
                                                        BorderRadius.circular(
                                                          14,
                                                        ),
                                                    bottomGap: 10,
                                                    onDelete: () =>
                                                        _deleteLogCard(evt),
                                                    child: TactilePress(
                                                      pressedScale: 0.98,
                                                      child: InkWell(
                                                      onTap: () =>
                                                          _showNotificationDetailsSheet(
                                                            evt,
                                                            isDark,
                                                          ),
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            14,
                                                          ),
                                                      child: Opacity(
                                                        opacity: uninstalled
                                                            ? _uninstalledOpacity
                                                            : 1,
                                                        child: Container(
                                                          decoration: BoxDecoration(
                                                            color: containerLow,
                                                            borderRadius:
                                                                BorderRadius.circular(
                                                                  14,
                                                                ),
                                                            border: Border.all(
                                                              color: borderCol,
                                                              width: 1.0,
                                                            ),
                                                          ),
                                                          child: Stack(
                                                            children: [
                                                              Positioned(
                                                                left: 5,
                                                                top: 10,
                                                                bottom: 10,
                                                                child: Container(
                                                                  width: 3,
                                                                  decoration: BoxDecoration(
                                                                          color:
                                                                              accentColor,
                                                                          borderRadius: BorderRadius.circular(
                                                                            999,
                                                                          ),
                                                                  ),
                                                                ),
                                                              ),
                                                              Padding(
                                                                padding: const EdgeInsets.fromLTRB(
                                                                  15,
                                                                  12,
                                                                  12,
                                                                  12,
                                                                ),
                                                                child: Row(
                                                            children: [
                                                              // App Icon with Small Status Indicator
                                                              Stack(
                                                                children: [
                                                                  Container(
                                                                    width: 42,
                                                                    height: 42,
                                                                                decoration: BoxDecoration(color: containerHigh, borderRadius: BorderRadius.circular(10)),
                                                                                clipBehavior: Clip.antiAlias,
                                                                                child: iconBytes != null
                                                                                    ? Image.memory(iconBytes, width: 42, height: 42, fit: BoxFit.cover)
                                                                                    : Icon(evt['icon'] as IconData? ?? Icons.notifications, size: 20, color: textMain),
                                                                  ),
                                                                  Positioned(
                                                                    bottom: 0,
                                                                    right: 0,
                                                                    child: Container(
                                                                      width: 12,
                                                                      height:
                                                                          12,
                                                                      decoration: BoxDecoration(
                                                                                    color: isBlocked ? primary : secondary,
                                                                                    shape: BoxShape.circle,
                                                                                    border: Border.all(color: containerLow, width: 1.5),
                                                                      ),
                                                                    ),
                                                                  ),
                                                                ],
                                                              ),
                                                              const SizedBox(
                                                                width: 12,
                                                              ),

                                                              // Content Details
                                                              Expanded(
                                                                child: Column(
                                                                  crossAxisAlignment:
                                                                      CrossAxisAlignment
                                                                          .start,
                                                                  children: [
                                                                    Row(
                                                                      children: [
                                                                        Text(
                                                                          evt['appName'] as String? ?? 'App',
                                                                                      style: GoogleFonts.plusJakartaSans(fontSize: 13.5, fontWeight: FontWeight.w700, color: textMain),
                                                                        ),
                                                                        if (_activityDisplayTitle(evt).isNotEmpty) ...[
                                                                          Flexible(
                                                                            child: Text(
                                                                              ' · ${_activityDisplayTitle(evt)}',
                                                                                          style: GoogleFonts.plusJakartaSans(fontSize: 12.5, fontWeight: FontWeight.w600, color: textMain),
                                                                              maxLines: 1,
                                                                              overflow: TextOverflow.ellipsis,
                                                                            ),
                                                                          ),
                                                                        ],
                                                                        const Spacer(),
                                                                        Text(
                                                                                      uninstalled ? 'Uninstalled · ${_timeWithCount(evt)}' : _timeWithCount(evt),
                                                                                      style: GoogleFonts.plusJakartaSans(fontSize: 11, color: textMuted),
                                                                        ),
                                                                      ],
                                                                    ),
                                                                                if (evt['isHistoryOnly'] == true) ...[
                                                                                  const SizedBox(height: 4),
                                                                                  _eventStatusBadge(isBlocked: isBlocked, isHistoryOnly: true, isDark: isDark),
                                                                    ],
                                                                                if (_isVipBreakthrough(evt)) ...[const SizedBox(height: 4), _vipBadge(isDark)],
                                                                                const SizedBox(height: 2),
                                                                    Row(
                                                                      children: [
                                                                        Expanded(
                                                                          child: Text(
                                                                                        (evt['notifMessage'] as String? ?? '').isNotEmpty ? '“${evt['notifMessage']}”' : evt['reason'] as String? ?? '',
                                                                                        style: GoogleFonts.plusJakartaSans(fontSize: 12, fontStyle: FontStyle.italic, color: textMuted),
                                                                                        maxLines: 1,
                                                                                        overflow: TextOverflow.ellipsis,
                                                                        ),
                                                                        ),
                                                                                    _activityVipPill(evt),
                                                                      ],
                                                                    ),
                                                                  ],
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
                                                    ),
                                                    ),
                                                  );
                                                },
                                              ),
                                            ),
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
            ),
    );
  }

  Widget _buildPhoneLayout(bool isDark, List<Map<String, dynamic>> events) {
    final textMain = isDark ? const Color(0xFFF3F4F1) : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final chipBg = isDark
        ? const Color(0xFF1E2621)
        : AppTheme.lightSurfaceContainer;
    final chipBorder = isDark ? const Color(0xFF2A362F) : Colors.transparent;
    final isDigest = _selectedFilter == 'digest';

    Widget filterPill(String key, String label, int count) {
      final selected = _selectedFilter == key;
      return Semantics(
        button: true,
        selected: selected,
        label: '$label, $count',
        child: GestureDetector(
          key: ValueKey('activity-filter-$key'),
          onTap: () => _selectFilter(key),
          behavior: HitTestBehavior.opaque,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              constraints: const BoxConstraints(minHeight: 32),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: selected
                    ? (isDark
                          ? AppTheme.darkPrimaryContainer
                          : AppTheme.lightPrimaryContainer)
                    : chipBg,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(
                  color: selected ? Colors.transparent : chipBorder,
                ),
              ),
              child: ExcludeSemantics(
                child: Text(
                  '$label $count',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: selected
                        ? (isDark
                              ? const Color(0xFF2B1700)
                              : AppTheme.lightOnPrimaryContainer)
                        : (isDark ? const Color(0xFFE0E3E0) : textMuted),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 8),
        SingleChildScrollView(
          controller: _filterScrollController,
          scrollDirection: Axis.horizontal,
          // Let chips scroll under the page padding up to the screen edges.
          clipBehavior: Clip.none,
          child: Row(
            children: [
              filterPill('all', 'All', _matches.hits.length),
              const SizedBox(width: 8),
              filterPill('digest', 'Digest', _matches.matching.length),
              const SizedBox(width: 8),
              filterPill('history', 'History', _historyCount),
              const SizedBox(width: 8),
              filterPill('silenced', 'Silenced', _silencedCount),
              const SizedBox(width: 8),
              filterPill('allowed', 'Allowed', _allowedCount),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                Text(
                  isDigest ? 'Catch-up' : 'Recorded',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: textMain,
                  ),
                ),
                Container(
                  width: 4,
                  height: 4,
                  decoration: BoxDecoration(
                    color: textMuted.withValues(alpha: 0.6),
                    shape: BoxShape.circle,
                  ),
                ),
                Text(
                  isDigest
                      ? '${_matches.matching.length} ${_matches.matching.length == 1 ? 'Window' : 'Windows'}'
                      : '${events.length} ${events.length == 1 ? 'Event' : 'Events'}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    color: textMuted,
                  ),
                ),
              ],
            ),
            GestureDetector(
              onTap: _searchPending ? null : _confirmClearActivity,
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: chipBg,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: chipBorder),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.delete_sweep_outlined,
                      size: 15,
                      color: isDark
                          ? AppTheme.darkPrimary
                          : AppTheme.lightPrimary,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Clear Log',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? AppTheme.darkPrimary
                            : AppTheme.lightPrimary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Expanded(
          child: _wrapFilterTransition(
            context,
            isEmpty: isDigest ? _matches.digest.isEmpty : events.isEmpty,
            child: isDigest
                ? _buildDigestList(isDark, textMain, textMuted)
                : events.isEmpty
                ? _buildPhoneEmptyState(
                    isDark,
                    textMain,
                    textMuted,
                    message: _search.text.text.trim().isNotEmpty
                        ? 'Try another search or change your filters.'
                        : _selectedFilter == 'history'
                        ? 'No history recorded yet. Use Manage apps to choose apps. '
                              'Quick Mute still applies.'
                        : 'No notifications matching this filter or the log was recently refreshed.',
                  )
                : HeaderScrollTransition(
                    child: ListView.separated(
                      padding: EdgeInsets.only(
                        bottom: 12 + MediaQuery.paddingOf(context).bottom,
                      ),
                      itemCount: events.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 14),
                      itemBuilder: (context, index) => _staggeredEntrance(
                        index,
                        _swipeToDelete(
                          key: ValueKey('log-${_groupId(events[index])}'),
                          radius: BorderRadius.circular(12),
                          onDelete: () => _deleteLogCard(events[index]),
                          child: _buildPhoneEventCard(
                            events[index],
                            isDark,
                            textMain,
                            textMuted,
                          ),
                        ),
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }

  int get unreviewedDigestCount => _matches.matching.keys
      .expand((id) => _matches.digestRows(_digestRows, id))
      .where((event) => event['digestRead'] != true)
      .length;

  int _windowCount(DigestWindow w) => w.events.length;

  Future<void> _toggleDigestWindow(DigestWindow window) async {
    if (_searchPending) return;
    final wasExpanded = _expandedDigest.contains(window.id);
    setState(() {
      if (wasExpanded) {
        _expandedDigest.remove(window.id);
        if (_pinnedDigestVersions.remove(window.id) != null) _rebuildDisplay();
      } else {
        _expandedDigest.add(window.id);
        if (activityFilters.value.unreadOnly) {
          _pinnedDigestVersions[window.id] = {
            for (final event in window.events)
              event['id'].toString():
                  (event['digestRevision'] as num?)?.toInt() ?? 1,
          };
        }
      }
    });
    if (!wasExpanded && !window.reviewed) {
      try {
        await AndroidNotificationPlatform.markDigestReviewed(window);
        await _loadNativeEvents(throwOnDigestError: true);
      } on Exception catch (error) {
        debugPrint('Could not mark Digest as read: $error');
        if (mounted) {
          AppToast.show(
            context,
            message: 'Could not mark Digest as read. Please try again.',
            type: AppToastType.warning,
          );
        }
      }
    }
  }

  Widget _buildDigestList(bool isDark, Color textMain, Color textMuted) {
    if (_matches.digest.isEmpty) {
      final hasSearch = _search.text.text.trim().isNotEmpty;
      final hasFilters = _filterActive.value;
      final hiddenCount = _rawDigest.length;
      final isFilteredEmpty = (hasSearch || hasFilters) && hiddenCount > 0;
      return _buildPhoneEmptyState(
        isDark,
        textMain,
        textMuted,
        message: isFilteredEmpty
            ? 'Search or filters are hiding $hiddenCount Digest ${hiddenCount == 1 ? 'group' : 'groups'}.'
            : hasSearch
            ? 'Try another search or change your filters.'
            : 'Nothing to catch up on. Notifications silenced by active and ended rules are grouped here by app.',
        action: isFilteredEmpty
            ? OutlinedButton(
                key: const ValueKey('digest-show-all-results'),
                onPressed: () {
                  _search.reset();
                  clearFilters();
                },
                child: const Text('Show all Digest'),
              )
            : null,
      );
    }

    final result = _matches;
    final windows = _windows;
    final rows = _digestRows;
    return HeaderScrollTransition(
      child: ListView.separated(
        padding: EdgeInsets.only(
          top: 4,
          bottom: 12 + MediaQuery.paddingOf(context).bottom,
        ),
        itemCount: result.windowIds.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, i) {
          final id = result.windowIds[i];
          final source = windows[id]!;
          final window = DigestWindow(
            id: id,
            packageName: source.packageName,
            appName: source.appName,
            ruleName: source.ruleName,
            start: source.start,
            end: source.end,
            reviewed: !result.unread.contains(id),
            isPriority: source.isPriority,
            events: result.digestRows(rows, id, includePinned: true),
          );
          final card = _buildDigestCard(window, isDark, textMain, textMuted);
          final row = activityFilters.value.unreadOnly &&
                  _pinnedDigestVersions.containsKey(id)
              ? card
              : _swipeToDelete(
                  key: ValueKey('digest-$id'),
                  radius: BorderRadius.circular(12),
                  onDelete: () => _deleteDigestWindow(window),
                  child: card,
                );
          return _staggeredEntrance(i, row);
        },
      ),
    );
  }

  Widget _digestDetailsButton(Map<String, dynamic> evt, bool isDark) {
    final id = int.tryParse(evt['id']?.toString() ?? '');
    return TactilePress(
      pressedScale: 0.96,
      enabled: true,
      child: IconButton(
        tooltip: 'Notification details',
        icon: const Icon(Icons.info_outline_rounded),
        constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
        visualDensity: VisualDensity.standard,
        onPressed: () => _showNotificationDetailsSheet(
          id != null && id > 0 ? evt : {...evt, 'id': ''},
          isDark,
        ),
      ),
    );
  }

  Widget _buildDigestCard(
    DigestWindow window,
    bool isDark,
    Color textMain,
    Color textMuted,
  ) {
    final events = window.events;
    final header = events.isNotEmpty ? events.first : null;
    final iconBytes = header?['iconBytes'] as Uint8List?;
    final appName = header?['appName'] as String? ?? window.displayName;
    final expanded = _expandedDigest.contains(window.id);
    final unreviewed = !window.reviewed;
    final reduced = PresentationMotion.reduce(context);
    final accent = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final cardBg = isDark
        ? const Color(0xFF1A211D)
        : AppTheme.lightSurfaceContainer;
    final cardBorder = unreviewed
        ? accent.withValues(alpha: isDark ? 0.5 : 0.35)
        : (isDark ? const Color(0xFF2A362F) : Colors.transparent);
    final countBg = isDark
        ? AppTheme.darkSecondaryContainer.withValues(alpha: 0.6)
        : AppTheme.lightSecondaryContainer;
    final countFg = isDark
        ? AppTheme.darkOnSecondaryContainer
        : AppTheme.lightOnSecondaryContainer;

    return Container(
      key: ValueKey('digest_window_${window.id}'),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: cardBorder),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 2,
            offset: const Offset(0, 1),
          ),
        ],
      ),
      child: Stack(
        children: [
          Positioned(
            left: 6,
            top: 12,
            bottom: 12,
            child: Container(
              width: 3,
              decoration: BoxDecoration(
                color: _eventAccentColor(
                  isBlocked: true,
                  isHistoryOnly: false,
                  isDark: isDark,
                ),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TactilePress(
                pressedScale: 0.98,
                child: InkWell(
                  onTap: () => _toggleDigestWindow(window),
                  borderRadius: BorderRadius.circular(12),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
                    child: Row(
                children: [
                  Container(
                    key: ValueKey('digest-app-icon-${window.id}'),
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppTheme.darkSurfaceContainerHigh
                          : AppTheme.lightSurfaceContainerHigh,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: iconBytes != null
                        ? Image.memory(
                            iconBytes,
                            width: 34,
                            height: 34,
                            fit: BoxFit.cover,
                          )
                        : Icon(
                            appIconFallback(
                              appName,
                              context: AppIconContext.activity,
                            ),
                            size: 18,
                            color: textMain,
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                appName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: textMain,
                                  height: 1.3,
                                ),
                              ),
                            ),
                            if (unreviewed) ...[
                              const SizedBox(width: 6),
                              Container(
                                      key: ValueKey(
                                        'digest_unreviewed_${window.id}',
                                      ),
                                width: 7,
                                height: 7,
                                decoration: BoxDecoration(
                                  color: accent,
                                  shape: BoxShape.circle,
                                ),
                              ),
                            ],
                          ],
                        ),
                        Text(
                          _formatWindowRange(window.start, window.end),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: textMuted,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: countBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '${_windowCount(window)} silenced',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: countFg,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  AnimatedSwitcher(
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    switchInCurve: Curves.easeOutCubic,
                    switchOutCurve: Curves.easeInCubic,
                    child: Icon(
                      expanded
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      key: ValueKey(expanded),
                      size: 20,
                      color: textMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
          ),
          AnimatedSize(
            duration: reduced
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Divider(
                        height: 1,
                        indent: 18,
                        endIndent: 16,
                        color: isDark
                            ? const Color(0xFF2A362F)
                            : AppTheme.lightOutlineVariant.withValues(
                                alpha: 0.5,
                              ),
                      ),
                      Stack(
                        children: [
                          if (!isDark)
                            Positioned.fill(
                              left: 14,
                              right: 8,
                              child: DecoratedBox(
                                    key: ValueKey(
                                      'digest-message-panel-${window.id}',
                                    ),
                                decoration: BoxDecoration(
                                  color: AppTheme.lightSurfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                              ),
                            ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (final evt in events)
                                _buildDigestEventRow(
                                  window,
                                  evt,
                                  textMain,
                                  textMuted,
                                ),
                              if (activityFilters.value.unreadOnly &&
                                      _pinnedDigestVersions.containsKey(
                                        window.id,
                                      ))
                                Padding(
                                      padding: const EdgeInsets.fromLTRB(
                                        16,
                                        4,
                                        16,
                                        8,
                                      ),
                                  child: Text(
                                    'Read items stay visible until you close this card.',
                                    style: Theme.of(context).textTheme.bodySmall,
                                  ),
                                ),
                              const SizedBox(height: 6),
                            ],
                          ),
                        ],
                      ),
                    ],
                  )
                : const SizedBox.shrink(),
          ),
        ],
      ),
        ],
      ),
    );
  }

  Widget _buildDigestEventRow(
    DigestWindow window,
    Map<String, dynamic> evt,
    Color textMain,
    Color textMuted,
  ) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final title = _activityDisplayTitle(evt);
    final message = (evt['notifMessage'] as String? ?? '').trim();
    final notificationKey = (evt['notificationKey'] as String? ?? '').trim();
    final isVip = _isVipBreakthrough(evt);
    final time = _formatClock(
      DateTime.fromMillisecondsSinceEpoch(evt['timestampMs'] as int? ?? 0),
    );
    final timeStyle = GoogleFonts.plusJakartaSans(
      fontSize: 11,
      color: textMuted,
      height: 1.6,
    );
    final timePainter = TextPainter(
      text: TextSpan(text: time, style: timeStyle),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final fitsIconColumn = timePainter.width <= 54;
    final timeHeight = timePainter.height;
    timePainter.dispose();
    final timeLabel = Text(
      time,
      key: const ValueKey('digest-event-time'),
      textAlign: TextAlign.center,
      softWrap: false,
      style: timeStyle,
    );

    return TactilePress(
      pressedScale: 0.98,
      child: InkWell(
        onTap: () {
          final eventUserId =
              (evt['userId'] as num?)?.toInt() ?? window.userId;
          unawaited(
            _openNotificationTarget(
              notificationKey: notificationKey,
              packageName: window.packageName,
              userId: eventUserId,
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 10, 16, 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (fitsIconColumn) ...[
                SizedBox(
                  width: 34,
                  height: timeHeight,
                  child: OverflowBox(
                    minWidth: 54,
                    maxWidth: 54,
                    child: timeLabel,
                  ),
                ),
                const SizedBox(width: 10),
              ] else
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 34),
                    child: timeLabel,
                  ),
                ),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (title.isNotEmpty)
                              Text(
                                title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                  color: textMain,
                                  height: 1.4,
                                ),
                              ),
                            if (message.isNotEmpty)
                              Text(
                                message,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 13,
                                  color: textMain,
                                  height: 1.4,
                                ),
                              ),
                          ],
                        ),
                      ),
                      _digestDetailsButton(evt, isDark),
                    ],
                  ),
                  if (isVip) ...[
                    const SizedBox(height: 6),
                    _vipBadge(isDark),
                  ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPhoneEmptyState(
    bool isDark,
    Color textMain,
    Color textMuted, {
    String message = 'No notifications matching this filter or the log was recently refreshed.',
    Widget? action,
  }) {
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 40),
        decoration: BoxDecoration(
          color: isDark
              ? const Color(0xFF1A211D)
              : AppTheme.lightSurfaceContainerLow,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isDark ? const Color(0xFF2A362F) : Colors.transparent,
          ),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: isDark
                    ? AppTheme.darkSecondaryContainer
                    : AppTheme.lightSecondaryContainer,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.notifications_paused_outlined,
                size: 24,
                color: isDark
                    ? AppTheme.darkOnSecondaryContainer
                    : AppTheme.lightOnSecondaryContainer,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              _search.text.text.trim().isNotEmpty
                  ? 'No search results'
                  : 'All caught up',
              style: GoogleFonts.plusJakartaSans(
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: textMain,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              message,
              textAlign: TextAlign.center,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 13,
                color: textMuted,
                height: 1.5,
              ),
            ),
            if (action != null) ...[
              const SizedBox(height: 16),
              action,
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildPhoneEventCard(
    Map<String, dynamic> evt,
    bool isDark,
    Color textMain,
    Color textMuted,
  ) {
    final isBlocked = evt['isBlocked'] as bool? ?? false;
    final isHistoryOnly = evt['isHistoryOnly'] == true;
    final iconBytes = evt['iconBytes'] as Uint8List?;
    final title = _activityDisplayTitle(evt);
    final message = (evt['notifMessage'] as String? ?? '').trim();
    final reason = (evt['reason'] as String? ?? '').trim();
    final group =
        (evt['groupEvents'] as List?)?.cast<Map<String, dynamic>>() ?? [evt];
    final isGroup = group.length > 1;
    final groupId = _groupId(evt);
    final expanded = isGroup && _expandedGroups.contains(groupId);
    final previews = expanded
        ? group.reversed
              .map((event) => (event['notifMessage'] as String? ?? '').trim())
              .toList()
        : <String>[
            message.isNotEmpty ? message : (title.isEmpty ? reason : ''),
          ];

    final uninstalled = evt['isUninstalled'] == true;
    final reduced = PresentationMotion.reduce(context);
    final accentColor = _eventAccentColor(
      isBlocked: isBlocked,
      isHistoryOnly: isHistoryOnly,
      isDark: isDark,
    );

    Widget previewText(String value) => Text(
      value,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: GoogleFonts.plusJakartaSans(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        color: textMuted,
        height: 1.4,
      ),
    );

    return TactilePress(
      pressedScale: 0.98,
      child: InkWell(
        onTap: () => _showNotificationDetailsSheet(evt, isDark),
        borderRadius: BorderRadius.circular(12),
        child: Opacity(
          opacity: uninstalled ? _uninstalledOpacity : 1,
          child: Container(
            key: const ValueKey('activity-record-card'),
            decoration: BoxDecoration(
              color: isDark
                  ? const Color(0xFF1A211D)
                  : AppTheme.lightSurfaceContainer,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: isDark ? const Color(0xFF2A362F) : Colors.transparent,
              ),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withOpacity(isDark ? 0.2 : 0.04),
                  blurRadius: 2,
                  offset: const Offset(0, 1),
                ),
              ],
            ),
            child: Stack(
              children: [
                Positioned(
                  left: 6,
                  top: 12,
                  bottom: 12,
                  child: Container(
                    width: 3,
                    decoration: BoxDecoration(
                      color: accentColor,
                      borderRadius: BorderRadius.circular(999),
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 16, 16, 16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: isDark
                          ? AppTheme.darkSurfaceContainerHigh
                          : AppTheme.lightSurfaceContainerHigh,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: iconBytes != null
                        ? Image.memory(
                            iconBytes,
                            width: 34,
                            height: 34,
                            fit: BoxFit.cover,
                          )
                        : Icon(
                            evt['icon'] as IconData? ?? Icons.notifications,
                            size: 18,
                            color: textMain,
                          ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          evt['appName'] as String? ?? 'App',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: textMain,
                            height: 1.3,
                          ),
                        ),
                        Text(
                          uninstalled
                              ? 'Uninstalled · ${_timeWithCount(evt)}'
                              : _timeWithCount(evt),
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 13,
                            color: textMuted,
                            height: 1.3,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (_isVipBreakthrough(evt)) ...[
                    _vipBadge(isDark),
                    const SizedBox(width: 6),
                  ],
                  _eventStatusBadge(
                    isBlocked: isBlocked,
                    isHistoryOnly: isHistoryOnly,
                    isDark: isDark,
                  ),
                ],
              ),
              if (title.isNotEmpty ||
                  message.isNotEmpty ||
                  reason.isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  key: const ValueKey('activity-message-panel'),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF222B25)
                        : AppTheme.lightSurfaceContainerHigh,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: isDark
                          ? const Color(0xFF2A362F).withOpacity(0.5)
                          : Colors.transparent,
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: _vipSender(evt).isNotEmpty
                              ? 48 + (previews.length > 1 ? 3 : 10)
                              : 0,
                        ),
                        child: Stack(
                          children: [
                            if (_vipSender(evt).isNotEmpty)
                              Positioned(
                                right: 10,
                                bottom: previews.length > 1 ? 3 : 10,
                                        child: _activityVipPill(
                                          evt,
                                          alignBottom: true,
                                        ),
                              ),
                            Padding(
                              padding: EdgeInsets.fromLTRB(
                                10,
                                10,
                                10,
                                previews.length > 1 ? 3 : 10,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  if (title.isNotEmpty || isGroup)
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Text(
                                            title,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700,
                                              color: textMain,
                                            ),
                                          ),
                                        ),
                                        if (isGroup) ...[
                                          Container(
                                            key: const ValueKey(
                                              'activity-group-count-pill',
                                            ),
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 6,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: isDark
                                                          ? const Color(
                                                              0xFF2D3831,
                                                            )
                                                  : AppTheme
                                                        .lightSurfaceContainerHighest,
                                              borderRadius:
                                                          BorderRadius.circular(
                                                            999,
                                                          ),
                                            ),
                                            child: Text(
                                              '${group.length}',
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 11,
                                                    fontWeight: FontWeight.w700,
                                                    color: textMuted,
                                                  ),
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          SizedBox(
                                            width: 48,
                                            child: InkResponse(
                                              radius: 20,
                                              onTap: () => setState(
                                                () => expanded
                                                    ? _expandedGroups.remove(
                                                        groupId,
                                                      )
                                                            : _expandedGroups
                                                                  .add(groupId),
                                              ),
                                              child: Padding(
                                                padding: const EdgeInsets.all(
                                                  4,
                                                ),
                                                child: AnimatedSwitcher(
                                                  duration: reduced
                                                      ? Duration.zero
                                                      : const Duration(
                                                          milliseconds: 200,
                                                        ),
                                                  switchInCurve:
                                                      Curves.easeOutCubic,
                                                  switchOutCurve:
                                                      Curves.easeInCubic,
                                                  child: Icon(
                                                    expanded
                                                        ? Icons
                                                              .expand_less_rounded
                                                        : Icons
                                                              .expand_more_rounded,
                                                            key: ValueKey(
                                                              expanded,
                                                            ),
                                                    size: 22,
                                                    color: textMuted,
                                                  ),
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Expanded(
                                        child: Padding(
                                          padding: const EdgeInsets.only(
                                            top: 3,
                                          ),
                                                  child: previewText(
                                                    previews.first,
                                        ),
                                      ),
                                              ),
                                              _activityVipPill(
                                                evt,
                                                reserveSpace: true,
                                              ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      AnimatedSize(
                        duration: reduced
                            ? Duration.zero
                            : const Duration(milliseconds: 200),
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: previews.length > 1
                            ? Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  10,
                                  0,
                                  10,
                                  10,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          for (final (index, preview)
                                              in previews.skip(1).indexed) ...[
                                            if (index > 0)
                                              const SizedBox(height: 6),
                                            previewText(preview),
                                          ],
                                        ],
                                      ),
                                    ),
                                            _activityVipPill(
                                              evt,
                                              reserveSpace: true,
                                            ),
                                  ],
                                ),
                              )
                            : const SizedBox.shrink(),
                      ),
                    ],
                  ),
                ),
              ],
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

  Widget _buildMetricCard({
    required String title,
    required String count,
    required String tag,
    required IconData icon,
    required bool isDark,
    required Color container,
    required Color containerHigh,
    required Color borderCol,
    required Color textMain,
    required Color textMuted,
    required Color accent,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: container,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderCol, width: 1.0),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Icon(icon, size: 16, color: accent),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 5,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: containerHigh,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Text(
                  tag,
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w800,
                    color: accent,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            count,
            style: GoogleFonts.newsreader(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: textMain,
              letterSpacing: -0.4,
            ),
          ),
          Text(
            title,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w600,
              color: textMuted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterPill(String key, String label, int count, bool isDark) {
    final isSelected = _selectedFilter == key;
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final containerHigh = isDark
        ? AppTheme.darkSurfaceContainerHigh
        : AppTheme.lightSurfaceContainerHigh;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;

    return Semantics(
      button: true,
      selected: isSelected,
      label: '$label, $count',
      child: GestureDetector(
        key: ValueKey('activity-filter-$key'),
        onTap: () => _selectFilter(key),
        behavior: HitTestBehavior.opaque,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              color: isSelected ? primary : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
            ),
            child: ExcludeSemantics(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                      color: isSelected
                          ? (isDark
                                ? AppTheme.darkOnPrimary
                                : AppTheme.lightOnPrimary)
                          : textMuted,
                    ),
                  ),
                  const SizedBox(width: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? (isDark
                                ? AppTheme.darkOnPrimary.withOpacity(0.2)
                                : AppTheme.lightOnPrimary.withOpacity(0.2))
                          : containerHigh,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '$count',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: isSelected
                            ? (isDark
                                  ? AppTheme.darkOnPrimary
                                  : AppTheme.lightOnPrimary)
                            : textMuted,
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
  }
}

/// Dismissible clips its own background to a straight-edged strip, which
/// shows the page behind the card's rounded corners. This paints the soft red
/// under the whole card instead, only while it is being swiped, and clips
/// both to the card's rounded shape.
class _SwipeToDelete extends StatefulWidget {
  const _SwipeToDelete({
    required this.dismissKey,
    required this.radius,
    required this.onDelete,
    required this.child,
  });

  final Key dismissKey;
  final BorderRadius radius;
  final VoidCallback onDelete;
  final Widget child;

  @override
  State<_SwipeToDelete> createState() => _SwipeToDeleteState();
}

class _SwipeToDeleteState extends State<_SwipeToDelete> {
  bool _swiping = false;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final onColor = isDark
        ? AppTheme.darkOnErrorContainer
        : AppTheme.lightOnErrorContainer;
    return ClipRRect(
      borderRadius: widget.radius,
      child: Stack(
        children: [
          if (_swiping)
            Positioned.fill(
              child: Container(
                alignment: Alignment.centerLeft,
                padding: const EdgeInsets.only(left: 24),
                color: isDark
                    ? AppTheme.darkErrorContainer
                    : AppTheme.lightErrorContainer,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.delete_outline_rounded, color: onColor),
                    const SizedBox(width: 6),
                    Text(
                      'Delete',
                      style: GoogleFonts.plusJakartaSans(
                        color: onColor,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          Dismissible(
            key: widget.dismissKey,
            direction: DismissDirection.startToEnd,
            onUpdate: (details) {
              final swiping = details.progress > 0;
              if (swiping != _swiping) setState(() => _swiping = swiping);
            },
            confirmDismiss: (_) async {
              widget.onDelete();
              return false;
            },
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

class _ScrollableDetailMessageBox extends StatefulWidget {
  const _ScrollableDetailMessageBox({required this.child});

  final Widget child;

  @override
  State<_ScrollableDetailMessageBox> createState() =>
      _ScrollableDetailMessageBoxState();
}

class _ScrollableDetailMessageBoxState
    extends State<_ScrollableDetailMessageBox> {
  final ScrollController _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scrollbar(
      controller: _controller,
      child: SingleChildScrollView(
        key: const ValueKey('activity-detail-message-scroll'),
        controller: _controller,
        primary: false,
        padding: const EdgeInsets.all(14),
        child: widget.child,
      ),
    );
  }
}

typedef _ClearScopeCopy = ({
  String emptyToast,
  String sheetTitle,
  String warningText,
  String clearAllTitle,
  String clearAllSubtitle,
  String confirmTitle,
  String confirmMessage,
  String clearedAllToast,
  String Function(int count) clearedAppsToast,
});

_ClearScopeCopy _clearScopeCopy(String scope, int appCount) {
  final appsPhrase = '$appCount ${appCount == 1 ? 'app' : 'apps'}';
  const warning =
      'Matching records are deleted from all Activity tabs, including Digest. '
      'Insights counts and held notifications remain.';
  return switch (scope) {
    'digest' => (
      emptyToast: 'Digest is already empty.',
      sheetTitle: 'Clear Digest?',
      warningText: warning,
      clearAllTitle: 'Clear matching Digest',
      clearAllSubtitle: 'Remove matching records for all $appsPhrase',
      confirmTitle: 'Clear all Digest?',
      confirmMessage:
          'Delete matching Digest records for all $appsPhrase from every Activity tab? '
          'Insights counts and held notifications remain.',
      clearedAllToast: 'Digest cleared.',
      clearedAppsToast: (n) =>
          'Cleared Digest for $n ${n == 1 ? 'app' : 'apps'}.',
    ),
    'history' => (
      emptyToast: 'History is already empty.',
      sheetTitle: 'Clear History?',
      warningText: warning,
      clearAllTitle: 'Clear matching History',
      clearAllSubtitle: 'Remove matching records for all $appsPhrase',
      confirmTitle: 'Clear all History?',
      confirmMessage:
          'Delete matching History records for all $appsPhrase from every Activity tab? '
          'Insights counts and held notifications remain.',
      clearedAllToast: 'History cleared.',
      clearedAppsToast: (n) =>
          'Cleared History for $n ${n == 1 ? 'app' : 'apps'}.',
    ),
    'silenced' => (
      emptyToast: 'Silenced log is already empty.',
      sheetTitle: 'Clear Silenced?',
      warningText: warning,
      clearAllTitle: 'Clear matching Silenced',
      clearAllSubtitle: 'Remove matching records for all $appsPhrase',
      confirmTitle: 'Clear all Silenced?',
      confirmMessage:
          'Delete matching Silenced records for all $appsPhrase from every Activity tab? '
          'Insights counts and held notifications remain.',
      clearedAllToast: 'Silenced log cleared.',
      clearedAppsToast: (n) =>
          'Cleared Silenced for $n ${n == 1 ? 'app' : 'apps'}.',
    ),
    'allowed' => (
      emptyToast: 'Allowed log is already empty.',
      sheetTitle: 'Clear Allowed?',
      warningText: warning,
      clearAllTitle: 'Clear matching Allowed',
      clearAllSubtitle: 'Remove matching records for all $appsPhrase',
      confirmTitle: 'Clear all Allowed?',
      confirmMessage:
          'Delete matching Allowed records for all $appsPhrase from every Activity tab? '
          'Insights counts and held notifications remain.',
      clearedAllToast: 'Allowed log cleared.',
      clearedAppsToast: (n) =>
          'Cleared Allowed for $n ${n == 1 ? 'app' : 'apps'}.',
    ),
    _ => (
      emptyToast: 'Activity log is already empty.',
      sheetTitle: 'Clear Activity Log?',
      warningText: warning,
      clearAllTitle: 'Clear matching activity',
      clearAllSubtitle: 'Remove matching records for all $appsPhrase',
      confirmTitle: 'Clear all activity?',
      confirmMessage:
          'Delete matching records for all $appsPhrase from every Activity tab? '
          'Insights counts and held notifications remain.',
      clearedAllToast: 'Activity details cleared.',
      clearedAppsToast: (n) =>
          'Cleared activity for $n ${n == 1 ? 'app' : 'apps'}.',
    ),
  };
}
