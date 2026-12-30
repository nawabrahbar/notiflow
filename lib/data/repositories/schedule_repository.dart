import 'dart:async';
import 'dart:convert';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:shared_preferences/shared_preferences.dart';

import '../../domain/engine/schedule_evaluator.dart';
import '../../domain/engine/app_category.dart';
import '../../domain/engine/backup_rule_planner.dart';
import '../../domain/engine/overnight_schedule.dart';
import '../services/backup_codec.dart';
import '../services/backup_inspection.dart';
import '../services/installed_apps_cache.dart';
import '../../domain/models/bulk_apply.dart';
import '../../domain/models/dual_app_detection.dart';
import '../../domain/models/import_report.dart';
import '../../domain/models/managed_app.dart';
import '../../domain/models/schedule_decision.dart';
import '../../domain/models/schedule_rule.dart';
import '../../domain/models/global_vip.dart';
import '../../domain/models/temporary_override.dart';
import '../../domain/models/rule_preset.dart';
import '../../domain/models/rule_template.dart';
import '../../platform/android_notification_platform.dart';
import '../../platform/notification_platform_interface.dart';
import '../../platform/platform_factory.dart';
import '../../platform/quick_mute_platform.dart';

/// Thrown when schedule changes were persisted locally in preferences,
/// but syncing them to the native notification service failed.
class NativeSyncException implements Exception {
  final Object cause;
  const NativeSyncException(this.cause);

  @override
  String toString() => 'NativeSyncException: $cause';
}

/// Thrown when a selective backup restore failed and rolling back the
/// partially written configuration also failed.
class BackupRollbackException implements Exception {
  final Object cause;
  final Object rollbackCause;
  const BackupRollbackException({
    required this.cause,
    required this.rollbackCause,
  });

  String get userMessage =>
      'Import failed and previous settings could not be fully restored. Review your rules and settings.';

  @override
  String toString() =>
      'BackupRollbackException: restore failed ($cause), rollback failed ($rollbackCause)';
}

class _MutationQueue {
  Future<void>? _pending;

  Future<T> run<T>(Future<T> Function() action) async {
    final previous = _pending;
    final completed = Completer<void>();
    final pending = completed.future;
    _pending = pending;
    try {
      if (previous != null) {
        await previous;
      }
      return await action();
    } finally {
      if (identical(_pending, pending)) {
        _pending = null;
      }
      completed.complete();
    }
  }
}

/// Central repository managing active applications, schedules, saved templates, and overrides.
/// Extends [ChangeNotifier] for reactive Flutter UI state updates.
class ScheduleRepository extends ChangeNotifier {
  static const String _keyManagedApps = 'pref_managed_apps';
  static const String _keySchedules = 'pref_schedule_rules';
  static const String _keyRuleTemplates = 'pref_rule_templates';
  static const String _keyOverrides = 'pref_temporary_overrides';
  static const String _keyUnmanagedUntouched = 'pref_unmanaged_untouched';
  static const String _keyVipBypass = 'pref_vip_bypass';
  static const String _keyDefaultScheduleMode = 'pref_default_schedule_mode';
  static const String _keyUse24HourFormat = 'pref_use_24_hour_format';
  static const String _keyAppCategories = 'pref_app_categories';
  static const String _keyManagedAppCategories = 'pref_managed_app_categories';
  static const String _keyCategorySort = 'pref_app_category_sort';
  static const String _keySenderRules = 'pref_sender_rules';
  // One atomic record keeps explicit legacy imports crash-safe.
  static const String _keyVipState = 'pref_vip_state';

  final NotificationPlatformInterface _platformService;
  final ScheduleEvaluator _evaluator;
  bool? _notificationAccessGranted;
  DigestNotificationSettings? _digestSettings;

  bool? get cachedNotificationAccessGranted => _notificationAccessGranted;
  DigestNotificationSettings? get cachedDigestSettings => _digestSettings;

  Future<bool> refreshNotificationAccess({bool force = false}) async {
    if (!force && _notificationAccessGranted != null) {
      return _notificationAccessGranted!;
    }
    final granted = await _platformService.isNotificationAccessGranted();
    if (_disposed) return granted;
    if (_notificationAccessGranted != granted) {
      _notificationAccessGranted = granted;
      notifyListeners();
    }
    return granted;
  }

  Future<DigestNotificationSettings?> refreshDigestSettings({
    bool force = false,
  }) async {
    if (!force && _digestSettings != null) {
      return _digestSettings;
    }
    final settings = await AndroidNotificationPlatform.fetchDigestSettings();
    if (_disposed) return settings;
    if (_digestSettings != settings) {
      _digestSettings = settings;
      notifyListeners();
    }
    return settings;
  }

  void updateCachedDigestSettings(DigestNotificationSettings? settings) {
    if (_disposed || _digestSettings == settings) return;
    _digestSettings = settings;
    notifyListeners();
  }
  final bool Function()? _system24HourFormatProvider;

  List<ManagedApp> _managedApps = [];
  List<ScheduleRule> _schedules = [];
  List<RuleTemplate> _ruleTemplates = [];
  Map<String, TemporaryOverride> _overrides = {}; // appId -> override
  Map<String, String> _appCategories = {};
  List<AppCategoryItem> _managedCategories = List.of(
    defaultAssignableAppCategories,
  );
  AppCategorySort _categorySort = AppCategorySort.defaultOrder;
  List<String> _customCategoryOrder = const [];
  (List<DiscoveredAppInfo>, Map<String, String>, List<AppCategoryItem>)?
  _countInputs;
  Map<String, int> _categoryCounts = const {};
  List<GlobalVip> _globalVips = [];
  final _vipMutations = _MutationQueue();
  final _configurationWrites = _MutationQueue();

  bool _unmanagedAppsUntouched = true;
  bool _vipEmergencyBypass = true;
  String _defaultScheduleMode = 'allow';
  bool _use24HourFormat = false;
  int _overnightStartMinutes = defaultOvernightStartMinutes;
  int _overnightEndMinutes = defaultOvernightEndMinutes;
  bool _isInitialized = false;
  int _resetGeneration = 0;
  int _globalRequest = 0;
  int _globalMutations = 0;
  bool _nativeGlobalsInitialized = false;
  bool _disposed = false;
  String? _globalOverrideError;

  QuickMutePlatform? get _quickMutePlatform => switch (_platformService) {
    QuickMutePlatform platform => platform,
    _ => null,
  };

  String? get globalOverrideError => _globalOverrideError;

  TemporaryOverride? get activeGlobalMute {
    final effective =
        _overrides['global_mute'] ??
        _overrides['global_allow'] ??
        _overrides['global'];
    return effective != null &&
            effective.mode == OverrideMode.block &&
            effective.isActive
        ? effective
        : null;
  }

  TemporaryOverride? get scheduledGlobalMute {
    final effective =
        _overrides['global_mute'] ??
        _overrides['global_allow'] ??
        _overrides['global'];
    if (effective == null || effective.mode != OverrideMode.block) {
      return null;
    }
    final now = DateTime.now();
    return effective.startDateTime.isAfter(now) &&
            effective.endDateTime.isAfter(effective.startDateTime)
        ? effective
        : null;
  }

  Future<void> refreshGlobalOverrides() async {
    final platform = _quickMutePlatform;
    if (platform == null || _globalMutations > 0) return;
    final request = ++_globalRequest;
    try {
      final state = await platform.readGlobalOverrides();
      if (_disposed || request != _globalRequest) return;
      _applyGlobalState(state);
      _globalOverrideError = null;
      notifyListeners();
    } catch (error) {
      if (!_disposed && request == _globalRequest) {
        _globalOverrideError =
            'Could not refresh Quick Mute. Try again in Notiflow.';
        notifyListeners();
      }
      rethrow;
    }
  }

  void _applyGlobalState(GlobalOverrideState state) {
    if (!state.initialized) return;
    _nativeGlobalsInitialized = true;
    _overrides.removeWhere((key, _) => _globalOverrideKeys.contains(key));
    final byKey = {for (final item in state.overrides) item.appId: item};
    final effective =
        byKey['global_mute'] ?? byKey['global_allow'] ?? byKey['global'];
    if (effective != null) _overrides[effective.appId] = effective;
  }

  void _onGlobalOverridesUpdated() {
    unawaited(
      refreshGlobalOverrides().catchError((Object error) {
        debugPrint('Quick Mute refresh failed: $error');
      }),
    );
  }

  Future<void> _changeNativeGlobal({
    required String action,
    Duration? duration,
    TemporaryOverride? replacement,
  }) async {
    final platform = _quickMutePlatform;
    if (platform == null) return;
    final request = ++_globalRequest;
    ++_globalMutations;
    try {
      final state = await platform.changeGlobalOverride(
        action: action,
        duration: duration,
        replacement: replacement,
      );
      if (_disposed || request != _globalRequest) return;
      _applyGlobalState(state);
      _globalOverrideError = null;
      notifyListeners();
    } finally {
      --_globalMutations;
      if (!_disposed && _globalMutations == 0) _onGlobalOverridesUpdated();
    }
  }

  ScheduleRepository({
    NotificationPlatformInterface? platformService,
    this._evaluator = const ScheduleEvaluator(),
    bool Function()? system24HourFormatProvider,
  }) : _platformService =
           platformService ?? PlatformFactory.createPlatformService(),
       _system24HourFormatProvider = system24HourFormatProvider;

  bool _defaultUse24HourFormat() {
    if (_system24HourFormatProvider != null) {
      return _system24HourFormatProvider();
    }
    try {
      return PlatformDispatcher.instance.alwaysUse24HourFormat;
    } catch (_) {
      return false;
    }
  }

  bool get isInitialized => _isInitialized;
  int get resetGeneration => _resetGeneration;
  bool get unmanagedAppsUntouched => _unmanagedAppsUntouched;
  bool get vipEmergencyBypass => _vipEmergencyBypass;
  String get defaultScheduleMode => _defaultScheduleMode;
  bool get use24HourFormat => _use24HourFormat;
  int get overnightStartMinutes => _overnightStartMinutes;
  int get overnightEndMinutes => _overnightEndMinutes;
  List<ManagedApp> get managedApps => List.unmodifiable(
    _managedApps.where((a) => !a.isDormantVault && !a.isHistoryOnly),
  );
  List<ManagedApp> get historyApps =>
      List.unmodifiable(_managedApps.where((a) => a.isHistoryOnly));
  List<ManagedApp> get allManagedApps => List.unmodifiable(_managedApps);
  List<ManagedApp> get dormantVaultApps =>
      List.unmodifiable(_managedApps.where((a) => a.isDormantVault));
  List<ScheduleRule> get schedules => List.unmodifiable(_schedules);
  List<RuleTemplate> get ruleTemplates => List.unmodifiable(_ruleTemplates);
  List<RuleTemplate> get savedTemplates => ruleTemplates;
  List<GlobalVip> get globalVips => List.unmodifiable(_globalVips);

  Future<T> _queueVipMutation<T>(Future<T> Function() mutation) =>
      _vipMutations.run(mutation);

  Future<T> _serializeConfigurationWrite<T>(Future<T> Function() write) =>
      _configurationWrites.run(write);

  Future<void> saveGlobalVip(GlobalVip vip) => _queueVipMutation(() async {
    if (vip.id.trim().isEmpty || vip.name.trim().isEmpty) {
      throw ArgumentError('A VIP must have an ID and a name.');
    }
    final next = [
      for (final existing in _globalVips)
        if (existing.id != vip.id) existing,
      vip.copyWith(aliases: List<String>.unmodifiable(vip.aliases)),
    ];
    await _commitVipState(next);
  });

  Future<void> deleteGlobalVip(String id) => _queueVipMutation(() async {
    await _commitVipState(_globalVips.where((vip) => vip.id != id).toList());
  });

  String _encodeVipState(List<GlobalVip> vips) =>
      jsonEncode({'globalVips': vips.map((vip) => vip.toJson()).toList()});

  Future<void> _discardLegacySenderRules(SharedPreferences prefs) async {
    if (prefs.containsKey(_keySenderRules) &&
        !await prefs.remove(_keySenderRules)) {
      throw StateError('Could not clear obsolete sender rules.');
    }
  }

  Future<void> _commitVipState(
    List<GlobalVip> vips,
  ) => _serializeConfigurationWrite(() async {
    final prefs = await SharedPreferences.getInstance();
    try {
      await _discardLegacySenderRules(prefs);
      await _syncToNativeUnlocked(globalVips: vips);
      if (!await prefs.setString(_keyVipState, _encodeVipState(vips))) {
        throw StateError('Could not save VIP data.');
      }
    } catch (error) {
      try {
        await prefs.reload();
        await _syncToNativeUnlocked();
      } catch (rollbackError) {
        throw StateError(
          'VIP save failed ($error); native rollback failed ($rollbackError).',
        );
      }
      rethrow;
    }
    _globalVips = List.of(vips);
    notifyListeners();
  });

  AppCategorySort get categorySort => _categorySort;

  // Use the same installed apps for ranking even when a screen also lists
  // dormant apps or multiple profiles of one app.
  Map<String, int> get installedCategoryCounts {
    // Discovery, assignment and definition updates replace these collections.
    // Icon loads and search keystrokes should not reclassify the full app list.
    final apps = InstalledAppsCache.instance.apps;
    final inputs = (apps, _appCategories, _managedCategories);
    if (_countInputs == inputs) return _categoryCounts;
    final counts = <String, int>{};
    final seen = <String>{};
    for (final app in apps) {
      if (!seen.add(app.packageName)) continue;
      final category = categoryForApp(app);
      counts[category] = (counts[category] ?? 0) + 1;
    }
    _countInputs = inputs;
    _categoryCounts = Map.unmodifiable(counts);
    return _categoryCounts;
  }

  int get appCategoryCount => _managedCategories.length;

  List<AppCategoryItem> get allAppCategories =>
      List.unmodifiable([allAppsCategoryItem, ...editableAppCategories]);

  List<AppCategoryItem> get editableAppCategories =>
      _orderedCategories(_categorySort);

  List<AppCategoryItem> get customAppCategories => _orderedCategories(
    _customCategoryOrder.isEmpty ? _categorySort : AppCategorySort.custom,
  );

  List<AppCategoryItem> _orderedCategories(AppCategorySort sort) {
    final items = List.of(_managedCategories);
    int byName(AppCategoryItem a, AppCategoryItem b) =>
        a.label.toLowerCase().compareTo(b.label.toLowerCase());
    switch (sort) {
      case AppCategorySort.nameAscending:
        items.sort(byName);
      case AppCategorySort.nameDescending:
        items.sort((a, b) => byName(b, a));
      case AppCategorySort.mostApps:
      case AppCategorySort.fewestApps:
        final counts = installedCategoryCounts;
        items.sort((a, b) {
          final diff = (counts[a.id] ?? 0).compareTo(counts[b.id] ?? 0);
          if (diff == 0) return byName(a, b);
          return sort == AppCategorySort.mostApps ? -diff : diff;
        });
      case AppCategorySort.defaultOrder:
        break;
      case AppCategorySort.custom:
        final remaining = {for (final item in items) item.id: item};
        return List.unmodifiable([
          for (final id in _customCategoryOrder)
            if (remaining.remove(id) case final item?) item,
          ...remaining.values,
        ]);
    }
    return List.unmodifiable(items);
  }

  Future<void> setCategorySort(AppCategorySort sort, {List<String>? order}) =>
      _serializeConfigurationWrite(() async {
        if (sort == AppCategorySort.custom) {
          final ids = _managedCategories.map((c) => c.id).toSet();
          if (order == null ||
              order.length != ids.length ||
              !order.toSet().containsAll(ids)) {
            throw ArgumentError(
              'Category order must include each category once',
            );
          }
        } else if (order != null) {
          throw ArgumentError('Only custom sorting accepts a category order');
        }
        final savedOrder = List<String>.unmodifiable(
          order ?? _customCategoryOrder,
        );
        final prefs = await SharedPreferences.getInstance();
        if (!await prefs.setString(
          _keyCategorySort,
          jsonEncode({'sort': sort.name, 'order': savedOrder}),
        )) {
          throw StateError('Could not save category order');
        }
        _categorySort = sort;
        _customCategoryOrder = savedOrder;
        notifyListeners();
      });

  bool isAssignableCategory(String id) =>
      isAssignableAppCategory(id, categories: _managedCategories);

  String appCategoryName(String id) =>
      appCategoryLabel(id, categories: _managedCategories);

  String appCategoryIconId(String id) {
    if (id == allAppsCategoryItem.id) return allAppsCategoryItem.iconId;
    for (final category in _managedCategories) {
      if (category.id == id) return category.iconId;
    }
    return 'apps';
  }

  bool get hasModifiedDefaultCategories {
    if (_managedCategories.length != defaultAssignableAppCategories.length) {
      return true;
    }
    for (var i = 0; i < _managedCategories.length; i++) {
      final a = _managedCategories[i];
      final b = defaultAssignableAppCategories[i];
      if (a.id != b.id || a.label != b.label || a.iconId != b.iconId) {
        return true;
      }
    }
    return false;
  }

  int manualAssignmentCountForCategory(String categoryId) =>
      _appCategories.values.where((catId) => catId == categoryId).length;

  int manualAssignmentCountRemovedOnRestoreDefaults() {
    final validIds = {for (final c in defaultAssignableAppCategories) c.id};
    return _appCategories.values
        .where((catId) => !validIds.contains(catId))
        .length;
  }

  String categoryForApp(DiscoveredAppInfo app) {
    final override = _appCategories[app.packageName];
    if (override != null && isAssignableCategory(override)) {
      return override;
    }
    final inferred = appCategoryFor(app);
    return isAssignableCategory(inferred) ? inferred : 'uncategorized';
  }

  String? assignedCategoryForPackage(String packageName) {
    final assigned = _appCategories[packageName];
    if (assigned == null || !isAssignableCategory(assigned)) return null;
    return assigned;
  }

  Future<void> moveAppsToCategory(Set<String> packages, String category) async {
    if (!isAssignableCategory(category) || packages.any((p) => p.isEmpty)) {
      throw ArgumentError('Invalid app category or app identifier');
    }
    if (packages.isEmpty) return;
    final updated = {..._appCategories, for (final p in packages) p: category};
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_keyAppCategories, jsonEncode(updated))) {
      throw StateError('Could not save app categories');
    }
    _appCategories = updated;
    notifyListeners();
  }

  void _validateCategoryName(String trimmed, {String? excludingId}) {
    if (trimmed.isEmpty) {
      throw ArgumentError('Category name cannot be empty');
    }
    if (trimmed.length > 30) {
      throw ArgumentError('Category name must be 30 characters or fewer');
    }
    final lower = trimmed.toLowerCase();
    if (lower == allAppsCategoryItem.label.toLowerCase()) {
      throw ArgumentError('A category with that name already exists');
    }
    for (final existing in _managedCategories) {
      if (existing.id != excludingId && existing.label.toLowerCase() == lower) {
        throw ArgumentError('A category with that name already exists');
      }
    }
  }

  Future<AppCategoryItem> createAppCategory({
    required String name,
    required String iconId,
  }) async {
    final trimmed = name.trim();
    _validateCategoryName(trimmed);
    final normalizedIcon = iconId.trim().isEmpty ? 'apps' : iconId.trim();
    final id = 'custom_${DateTime.now().microsecondsSinceEpoch}';
    final created = AppCategoryItem(
      id: id,
      label: trimmed,
      iconId: normalizedIcon,
      isBuiltIn: false,
    );
    final updated = [..._managedCategories, created];
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _keyManagedAppCategories,
      jsonEncode(updated.map((c) => c.toJson()).toList()),
    )) {
      throw StateError('Could not save app categories');
    }
    _managedCategories = updated;
    notifyListeners();
    return created;
  }

  Future<void> updateAppCategory({
    required String id,
    required String name,
    required String iconId,
  }) async {
    if (id == allAppsCategoryItem.id) {
      throw ArgumentError('All apps cannot be modified');
    }
    final index = _managedCategories.indexWhere((c) => c.id == id);
    if (index < 0) {
      throw ArgumentError('Unknown app category');
    }
    final trimmed = name.trim();
    _validateCategoryName(trimmed, excludingId: id);
    final normalizedIcon = iconId.trim().isEmpty ? 'apps' : iconId.trim();
    final updated = List<AppCategoryItem>.of(_managedCategories);
    updated[index] = updated[index].copyWith(
      label: trimmed,
      iconId: normalizedIcon,
    );
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(
      _keyManagedAppCategories,
      jsonEncode(updated.map((c) => c.toJson()).toList()),
    )) {
      throw StateError('Could not save app categories');
    }
    _managedCategories = updated;
    notifyListeners();
  }

  Future<void> _restoreOptionalPrefString(
    SharedPreferences prefs,
    String key,
    String? previous,
  ) async {
    if (previous == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, previous);
    }
  }

  Future<void> deleteAppCategory(String id) =>
      _serializeConfigurationWrite(() async {
        if (id == allAppsCategoryItem.id) {
          throw ArgumentError('All apps cannot be deleted');
        }
        final exists = _managedCategories.any((c) => c.id == id);
        if (!exists) return;
        final updatedCategories = _managedCategories
            .where((c) => c.id != id)
            .toList();
        final updatedAssignments = Map<String, String>.of(_appCategories)
          ..removeWhere((_, catId) => catId == id);
        final prefs = await SharedPreferences.getInstance();
        final previousCategories = prefs.getString(_keyManagedAppCategories);
        if (!await prefs.setString(
          _keyManagedAppCategories,
          jsonEncode(updatedCategories.map((c) => c.toJson()).toList()),
        )) {
          throw StateError('Could not save app categories');
        }
        try {
          if (!await prefs.setString(
            _keyAppCategories,
            jsonEncode(updatedAssignments),
          )) {
            throw StateError('Could not update app category assignments');
          }
        } catch (_) {
          try {
            await _restoreOptionalPrefString(
              prefs,
              _keyManagedAppCategories,
              previousCategories,
            );
          } catch (rollbackError) {
            debugPrint(
              'Could not roll back app categories after assignment failure: $rollbackError',
            );
          }
          rethrow;
        }
        _managedCategories = updatedCategories;
        _appCategories = updatedAssignments;
        notifyListeners();
      });

  Future<void> restoreDefaultAppCategories() =>
      _serializeConfigurationWrite(() async {
        final defaults = List<AppCategoryItem>.of(
          defaultAssignableAppCategories,
        );
        final validIds = {for (final c in defaults) c.id};
        final updatedAssignments = Map<String, String>.of(_appCategories)
          ..removeWhere((_, catId) => !validIds.contains(catId));
        final prefs = await SharedPreferences.getInstance();
        final previousCategories = prefs.getString(_keyManagedAppCategories);
        final previousAssignments = prefs.getString(_keyAppCategories);
        final previousSort = prefs.getString(_keyCategorySort);
        if (!await prefs.remove(_keyManagedAppCategories)) {
          throw StateError('Could not restore default app categories');
        }
        var assignmentsWritten = false;
        try {
          if (!await prefs.setString(
            _keyAppCategories,
            jsonEncode(updatedAssignments),
          )) {
            throw StateError('Could not update app category assignments');
          }
          assignmentsWritten = true;
          if (!await prefs.remove(_keyCategorySort)) {
            throw StateError('Could not restore default category order');
          }
        } catch (_) {
          try {
            await _restoreOptionalPrefString(
              prefs,
              _keyManagedAppCategories,
              previousCategories,
            );
            if (assignmentsWritten) {
              await _restoreOptionalPrefString(
                prefs,
                _keyAppCategories,
                previousAssignments,
              );
            }
            await _restoreOptionalPrefString(
              prefs,
              _keyCategorySort,
              previousSort,
            );
          } catch (rollbackError) {
            debugPrint(
              'Could not roll back default app category restoration: $rollbackError',
            );
          }
          rethrow;
        }
        _categorySort = AppCategorySort.defaultOrder;
        _customCategoryOrder = const [];
        _managedCategories = defaults;
        _appCategories = updatedAssignments;
        notifyListeners();
      });

  /// Formats a [TimeOfDayValue] adhering to the user's 12h or 24h preference.
  String formatTime(TimeOfDayValue time) {
    return _use24HourFormat ? time.format24Hour() : time.format12Hour();
  }

  /// Formats raw hour and minute adhering to the user's 12h or 24h preference.
  String formatTimeOfDay(int hour, int minute) {
    return formatTime(TimeOfDayValue(hour: hour, minute: minute));
  }

  List<TemporaryOverride> get overrides {
    final now = DateTime.now();
    _overrides.removeWhere((_, o) => !o.endDateTime.isAfter(now));
    return List.unmodifiable(_overrides.values);
  }

  /// Initializes local storage and syncs active configuration with native Android layer.
  ///
  /// Startup can defer dormant-app discovery and native synchronization so
  /// those operations don't delay the first screen. Other callers retain the
  /// original fully-awaited initialization behavior by default.
  Future<void> initialize({bool deferStartupMaintenance = false}) async {
    final prefs = await SharedPreferences.getInstance();

    final managedCategoriesJson = prefs.getString(_keyManagedAppCategories);
    if (managedCategoriesJson != null) {
      final decoded = jsonDecode(managedCategoriesJson);
      if (decoded is! List) {
        throw const FormatException('Invalid saved managed app categories');
      }
      final loaded = <AppCategoryItem>[];
      final seenIds = <String>{allAppsCategoryItem.id};
      for (final raw in decoded) {
        if (raw is! Map) {
          throw const FormatException('Invalid saved managed app category');
        }
        final item = AppCategoryItem.fromJson(Map<String, dynamic>.from(raw));
        if (seenIds.add(item.id)) {
          loaded.add(item);
        }
      }
      _managedCategories = loaded;
    } else {
      _managedCategories = List.of(defaultAssignableAppCategories);
    }

    final sortJson = prefs.getString(_keyCategorySort);
    _categorySort = AppCategorySort.defaultOrder;
    _customCategoryOrder = const [];
    if (sortJson != null) {
      try {
        final saved = jsonDecode(sortJson);
        if (saved is! Map ||
            saved['order'] is! List ||
            saved['sort'] is! String) {
          throw const FormatException('Invalid saved category order');
        }
        final sort = AppCategorySort.values.asNameMap()[saved['sort']];
        final order = saved['order'] as List;
        if (sort == null || order.any((id) => id is! String)) {
          throw const FormatException('Unknown category sort or invalid IDs');
        }
        _categorySort = sort;
        _customCategoryOrder = order.cast<String>();
      } on FormatException catch (error) {
        debugPrint('Could not load category order, using default: $error');
      }
    }

    final categoriesJson = prefs.getString(_keyAppCategories);
    if (categoriesJson != null) {
      final decoded = jsonDecode(categoriesJson);
      if (decoded is! Map ||
          decoded.entries.any(
            (entry) => entry.key is! String || entry.value is! String,
          )) {
        throw const FormatException('Invalid saved app categories');
      }
      _appCategories = {
        for (final entry in decoded.entries)
          if (isAssignableCategory(entry.value as String))
            entry.key as String: entry.value as String,
      };
    }

    final appsJson = prefs.getString(_keyManagedApps);
    if (appsJson != null) {
      final List<dynamic> decoded = jsonDecode(appsJson);
      _managedApps = decoded
          .map((e) => ManagedApp.fromJson(e as Map<String, dynamic>))
          .toList();
    }

    final rulesJson = prefs.getString(_keySchedules);
    if (rulesJson != null) {
      final List<dynamic> decoded = jsonDecode(rulesJson);
      _schedules = decoded
          .map((e) => ScheduleRule.fromJson(e as Map<String, dynamic>))
          .toList();
      final validAppIds = _managedApps.map((a) => a.id).toSet();
      final beforeOrphanCleanup = _schedules.length;
      _schedules.removeWhere((rule) => !validAppIds.contains(rule.appId));
      final hadOrphans = _schedules.length != beforeOrphanCleanup;
      if (hadOrphans ||
          decoded.any(
            (entry) => entry is Map && entry.containsKey('silencePhone'),
          )) {
        if (!await prefs.setString(
          _keySchedules,
          jsonEncode(_schedules.map((rule) => rule.toJson()).toList()),
        )) {
          throw StateError('Could not remove obsolete schedule settings');
        }
      }
    }

    final templatesJson = prefs.getString(_keyRuleTemplates);
    if (templatesJson != null) {
      try {
        final List<dynamic> decoded = jsonDecode(templatesJson);
        _ruleTemplates = decoded
            .map(
              (e) => RuleTemplate.fromJson(Map<String, dynamic>.from(e as Map)),
            )
            .toList();
        if (decoded.any(
          (entry) => entry is Map && entry.containsKey('silencePhone'),
        )) {
          if (!await prefs.setString(
            _keyRuleTemplates,
            jsonEncode(
              _ruleTemplates.map((template) => template.toJson()).toList(),
            ),
          )) {
            throw StateError('Could not remove obsolete saved-rule settings');
          }
        }
      } catch (e) {
        debugPrint('Failed to decode saved rule templates: $e');
        _ruleTemplates = [RuleTemplate.defaultWorkFocus];
      }
    }

    _ensureDefaultTemplate(seedIfMissing: templatesJson == null);

    final overridesJson = prefs.getString(_keyOverrides);
    if (overridesJson != null) {
      final List<dynamic> decoded = jsonDecode(overridesJson);
      _overrides = {
        for (var o in decoded.map(
          (e) => TemporaryOverride.fromJson(e as Map<String, dynamic>),
        ))
          o.appId: o,
      };
    }

    final vipStateJson = prefs.getString(_keyVipState);
    var hadLegacyVipState = false;
    if (vipStateJson != null) {
      try {
        final state = jsonDecode(vipStateJson) as Map<String, dynamic>;
        final rawVips = state['globalVips'];
        if (rawVips != null && rawVips is! List) {
          throw const FormatException('VIP list is invalid.');
        }
        if (rawVips is List) {
          _globalVips = rawVips
              .map(
                (item) =>
                    GlobalVip.fromJson(Map<String, dynamic>.from(item as Map)),
              )
              .toList();
        }
        hadLegacyVipState = state.containsKey('senderRules');
      } catch (error) {
        throw FormatException('Could not read VIP data: $error');
      }
    }
    await _discardLegacySenderRules(prefs);
    if (hadLegacyVipState) {
      if (!await prefs.setString(_keyVipState, _encodeVipState(_globalVips))) {
        throw StateError(
          'Could not remove obsolete sender rules from VIP data.',
        );
      }
    }

    _unmanagedAppsUntouched = prefs.getBool(_keyUnmanagedUntouched) ?? true;
    _vipEmergencyBypass = prefs.getBool(_keyVipBypass) ?? true;
    _defaultScheduleMode = prefs.getString(_keyDefaultScheduleMode) ?? 'allow';
    _use24HourFormat =
        prefs.getBool(_keyUse24HourFormat) ?? _defaultUse24HourFormat();
    final savedOvernightStart =
        prefs.getInt(prefOvernightStartMinutesKey) ??
        defaultOvernightStartMinutes;
    final savedOvernightEnd =
        prefs.getInt(prefOvernightEndMinutesKey) ?? defaultOvernightEndMinutes;
    if (savedOvernightStart >= 0 &&
        savedOvernightStart < 24 * 60 &&
        savedOvernightEnd >= 0 &&
        savedOvernightEnd < 24 * 60 &&
        isValidOvernightGap(savedOvernightStart, savedOvernightEnd)) {
      _overnightStartMinutes = savedOvernightStart;
      _overnightEndMinutes = savedOvernightEnd;
    } else {
      _overnightStartMinutes = defaultOvernightStartMinutes;
      _overnightEndMinutes = defaultOvernightEndMinutes;
    }

    _quickMutePlatform?.addGlobalOverridesListener(_onGlobalOverridesUpdated);
    await refreshGlobalOverrides();
    _isInitialized = true;
    notifyListeners();

    if (deferStartupMaintenance) {
      unawaited(_finishDeferredStartupMaintenance());
    } else {
      await checkAndActivateDormantApps(notify: false);
      await _syncToNative();
    }
  }

  Future<void> _finishDeferredStartupMaintenance() async {
    try {
      await checkAndActivateDormantApps(notify: false);
      await _syncToNative();
    } on Exception catch (error, stackTrace) {
      debugPrint('Deferred startup maintenance failed: $error\n$stackTrace');
    }
  }

  /// Updates whether 24-hour time format is used across the app.
  Future<void> setUse24HourFormat(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_keyUse24HourFormat, value)) {
      throw StateError('Could not save time format preference.');
    }
    _use24HourFormat = value;
    notifyListeners();
  }

  /// Updates customized Overnight Quick Mute start and end times (in minutes from midnight).
  Future<void> setOvernightTimes(int startMinutes, int endMinutes) async {
    if (startMinutes < 0 ||
        startMinutes >= 24 * 60 ||
        endMinutes < 0 ||
        endMinutes >= 24 * 60 ||
        !isValidOvernightGap(startMinutes, endMinutes)) {
      throw ArgumentError(
        'Overnight start and end times must be valid minutes at least $minOvernightGapMinutes minutes apart.',
      );
    }
    final prefs = await SharedPreferences.getInstance();
    final previousStart = prefs.getInt(prefOvernightStartMinutesKey);
    if (!await prefs.setInt(prefOvernightStartMinutesKey, startMinutes)) {
      throw StateError('Could not save overnight start time.');
    }
    if (!await prefs.setInt(prefOvernightEndMinutesKey, endMinutes)) {
      try {
        if (previousStart == null) {
          await prefs.remove(prefOvernightStartMinutesKey);
        } else {
          await prefs.setInt(prefOvernightStartMinutesKey, previousStart);
        }
      } catch (rollbackError) {
        debugPrint('Could not roll back overnight start time: $rollbackError');
      }
      throw StateError('Could not save overnight end time.');
    }
    _overnightStartMinutes = startMinutes;
    _overnightEndMinutes = endMinutes;
    notifyListeners();
  }

  /// Updates whether unmanaged apps pass through untouched.
  Future<void> setUnmanagedAppsUntouched(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_keyUnmanagedUntouched, value)) {
      throw StateError('Could not save unmanaged-apps preference.');
    }
    _unmanagedAppsUntouched = value;
    notifyListeners();
    await _syncToNative();
  }

  /// Updates emergency VIP bypass setting.
  Future<void> setVipEmergencyBypass(bool value) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setBool(_keyVipBypass, value)) {
      throw StateError('Could not save VIP bypass preference.');
    }
    _vipEmergencyBypass = value;
    notifyListeners();
    await _syncToNative();
  }

  /// Updates default schedule mode for newly discovered apps.
  Future<void> setDefaultScheduleMode(String mode) async {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(_keyDefaultScheduleMode, mode)) {
      throw StateError('Could not save default schedule mode.');
    }
    _defaultScheduleMode = mode;
    notifyListeners();
  }

  /// Resets all managed apps, rules, overrides, and native activity logs.
  Future<void> resetAllRules() => _queueVipMutation(
    () => _serializeConfigurationWrite(() async {
      await _changeNativeGlobal(action: 'end');
      _managedApps.clear();
      _schedules.clear();
      _globalVips.clear();
      _overrides.clear();
      _ruleTemplates = [RuleTemplate.defaultWorkFocus];
      await AndroidNotificationPlatform.clearNativeActivityLog();
      await _persistUnlocked();
    }),
  );

  /// Clears local configuration after the native reset has completed.
  Future<void> resetAllData() => _queueVipMutation(
    () => _serializeConfigurationWrite(() async {
      ++_resetGeneration;
      ++_globalRequest;
      _globalOverrideError = null;
      _managedApps.clear();
      _schedules.clear();
      _globalVips.clear();
      _overrides.clear();
      _ruleTemplates.clear();
      _unmanagedAppsUntouched = true;
      _vipEmergencyBypass = true;
      _defaultScheduleMode = 'allow';
      _use24HourFormat = _defaultUse24HourFormat();
      _overnightStartMinutes = defaultOvernightStartMinutes;
      _overnightEndMinutes = defaultOvernightEndMinutes;
      _appCategories.clear();
      _countInputs = null;
      _categoryCounts = const {};
      _managedCategories = List.of(defaultAssignableAppCategories);
      _categorySort = AppCategorySort.defaultOrder;
      _customCategoryOrder = const [];
      notifyListeners();

      await _syncToNativeUnlocked();
      final prefs = await SharedPreferences.getInstance();
      if (!await prefs.setString(_keyRuleTemplates, '[]')) {
        throw StateError('Could not clear saved rules');
      }
      for (final key in prefs.getKeys()) {
        if (key == 'pref_onboarding_completed' ||
            key == 'pref_whats_new_seen_version' ||
            key == _keyRuleTemplates) {
          continue;
        }
        if (!await prefs.remove(key)) {
          throw StateError('Could not clear app preferences');
        }
      }
    }),
  );

  /// Adds a new managed application.
  Future<void> addApp(ManagedApp app) async {
    if (_managedApps.any((a) => a.id == app.id && a.appKey != app.appKey)) {
      throw StateError('An app with this ID already exists.');
    }
    _managedApps.removeWhere(
      (a) =>
          a.id == app.id ||
          (a.packageName.toLowerCase() == app.packageName.toLowerCase() &&
              a.userId == app.userId),
    );
    _managedApps.add(app);
    await _persist();
  }

  /// Helper to create and add a managed app from package details.
  Future<ManagedApp> addAppFromPackage({
    required String packageName,
    required String displayName,
    Uint8List? iconBytes,
    String? category,
  }) async {
    final now = DateTime.now();
    final existing = _managedAppForPackage(packageName);
    if (existing != null) {
      final app = existing.copyWith(
        isHistoryOnly: false,
        isDormantVault: false,
        updatedAt: now,
      );
      await addApp(app);
      return app;
    }
    final app = ManagedApp(
      id: 'app_${packageName}_${now.millisecondsSinceEpoch}',
      packageName: packageName,
      displayName: displayName,
      iconBytes: iconBytes,
      category: category,
      enabled: true,
      createdAt: now,
      updatedAt: now,
    );
    await addApp(app);
    return app;
  }

  Future<void> startHistoryOnly({
    required String packageName,
    required String displayName,
    Uint8List? iconBytes,
    int userId = 0,
  }) async {
    final existing = _managedAppForPackage(packageName, userId: userId);
    if (existing != null) {
      if (!existing.isHistoryOnly) {
        throw StateError(
          'Apps with rules already record notification activity.',
        );
      }
      return;
    }
    final now = DateTime.now();
    await addApp(
      ManagedApp(
        id: 'history_${packageName}_${now.microsecondsSinceEpoch}',
        packageName: packageName,
        userId: userId,
        displayName: displayName,
        iconBytes: iconBytes,
        isHistoryOnly: true,
        createdAt: now,
        updatedAt: now,
      ),
    );
  }

  /// Stops future History-only capture without deleting stored notifications.
  Future<void> stopHistoryOnly(String appId) async {
    final app = _managedApps.where((a) => a.id == appId).firstOrNull;
    if (app == null || !app.isHistoryOnly) {
      throw StateError('This app is not recording history only.');
    }
    await removeApp(appId);
  }

  void _promoteHistoryApp(String appId) {
    final index = _managedApps.indexWhere(
      (a) => a.id == appId && a.isHistoryOnly,
    );
    if (index < 0) return;
    _managedApps[index] = _managedApps[index].copyWith(
      isHistoryOnly: false,
      updatedAt: DateTime.now(),
    );
  }

  /// Removes an app and all its associated schedule rules and overrides.
  Future<void> removeApp(String appId) async {
    _managedApps.removeWhere((a) => a.id == appId);
    _schedules.removeWhere((r) => r.appId == appId);
    _overrides.remove(appId);
    await _persist();
  }

  /// Toggles whether scheduling is enabled for an application.
  Future<void> toggleAppEnabled(String appId, bool enabled) async {
    final index = _managedApps.indexWhere((a) => a.id == appId);
    if (index != -1) {
      _managedApps[index] = _managedApps[index].copyWith(
        enabled: enabled,
        updatedAt: DateTime.now(),
      );
      await _persist();
    }
  }

  /// Alias for toggleAppEnabled.
  Future<void> toggleApp(String appId, bool enabled) =>
      toggleAppEnabled(appId, enabled);

  /// Alias for toggleAppEnabled (UI nomenclature).
  Future<void> toggleAppMonitoring(String appId, bool enabled) =>
      toggleAppEnabled(appId, enabled);

  /// Gets all schedule rules configured for [appId].
  List<ScheduleRule> getRulesForApp(String appId) {
    return _schedules.where((r) => r.appId == appId).toList();
  }

  /// Gets the primary schedule rule configured for [appId], or null.
  /// Prefers enabled rules when multiple rules exist for the same app.
  ScheduleRule? getRuleForApp(String appId) {
    final rules = getRulesForApp(appId);
    if (rules.isEmpty) return null;
    return rules.firstWhere((r) => r.enabled, orElse: () => rules.first);
  }

  /// Adds or updates a schedule rule, and automatically evaluates caching it as a saved template.
  ///
  /// When [ensureApp] is provided and no managed app currently exists for
  /// [rule.appId] (for example after deleting an app's last rule while still
  /// on AppDetailsScreen), the app is atomically restored or remapped to an
  /// existing entry for the same package and user so orphaned schedules cannot
  /// occur.
  Future<void> saveRule(
    ScheduleRule rule, {
    bool autoSaveTemplate = true,
    ManagedApp? newApp,
    ManagedApp? ensureApp,
  }) async {
    var effectiveRule = rule;
    if (newApp != null) {
      final existing = _managedAppForIdentity(newApp);
      if (newApp.id != effectiveRule.appId ||
          (existing != null && existing.id != newApp.id) ||
          _managedApps.any(
            (app) =>
                app.id == newApp.id &&
                (app.packageName.toLowerCase() !=
                        newApp.packageName.toLowerCase() ||
                    app.userId != newApp.userId),
          )) {
        throw StateError('The selected app configuration has changed.');
      }
      if (existing == null) _managedApps.add(newApp);
    } else if (ensureApp != null) {
      final existingById = _managedApps
          .where((app) => app.id == effectiveRule.appId)
          .firstOrNull;
      final existingByIdentity = _managedAppForIdentity(ensureApp);
      if (existingById != null && existingById != existingByIdentity) {
        throw StateError('The selected app configuration has changed.');
      }
      if (existingById == null) {
        if (existingByIdentity != null) {
          effectiveRule = effectiveRule.copyWith(appId: existingByIdentity.id);
        } else {
          _managedApps.add(
            ensureApp.copyWith(
              id: effectiveRule.appId,
              isHistoryOnly: false,
              isDormantVault: false,
              updatedAt: DateTime.now(),
            ),
          );
        }
      }
    }
    _promoteHistoryApp(effectiveRule.appId);
    final index = _schedules.indexWhere((r) => r.id == effectiveRule.id);
    if (index != -1) {
      _schedules[index] = effectiveRule;
    } else {
      _schedules.add(effectiveRule);
    }

    if (autoSaveTemplate) {
      _maybeCacheRuleAsTemplate(effectiveRule);
    }

    await _persist();
  }

  /// Saves a new rule template with deduplication.
  /// If a template with matching mode, start time, end time, and days already exists,
  /// returns the existing template. Otherwise adds and persists the new template.
  Future<RuleTemplate> saveRuleTemplate(RuleTemplate template) async {
    final existingIndex = _ruleTemplates.indexWhere(
      (t) =>
          t.id == template.id ||
          t.matchesConfiguration(
            targetMode: template.mode,
            targetStartTime: template.startTime,
            targetEndTime: template.endTime,
            targetDaysOfWeek: template.daysOfWeek,
          ),
    );

    if (existingIndex != -1) {
      return _ruleTemplates[existingIndex];
    }

    _ruleTemplates.add(template);
    await _persist();
    return template;
  }

  /// Helper to cache a custom schedule rule into saved templates if not already present.
  bool _maybeCacheRuleAsTemplate(ScheduleRule rule) {
    final isDuplicate = _ruleTemplates.any(
      (t) => t.matchesConfiguration(
        targetMode: rule.mode,
        targetStartTime: rule.startTime,
        targetEndTime: rule.endTime,
        targetDaysOfWeek: rule.daysOfWeek,
      ),
    );

    if (isDuplicate) {
      return false;
    }

    final String name = (rule.name != null && rule.name!.trim().isNotEmpty)
        ? rule.name!.trim()
        : '${rule.startTime.format12Hour()} - ${rule.endTime.format12Hour()}';

    final newTemplate = RuleTemplate(
      id: 'template_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      mode: rule.mode,
      startTime: rule.startTime,
      endTime: rule.endTime,
      daysOfWeek: rule.daysOfWeek,
      allowVipContacts: rule.allowVipContacts,
      createdAt: DateTime.now(),
    );

    _ruleTemplates.add(newTemplate);
    return true;
  }

  /// Seeds a fresh install and migrates the legacy default template name.
  void _ensureDefaultTemplate({bool seedIfMissing = false}) {
    final index = _ruleTemplates.indexWhere(
      (t) => t.id == RuleTemplate.defaultWorkFocus.id,
    );
    if (index == -1 && seedIfMissing) {
      _ruleTemplates.insert(0, RuleTemplate.defaultWorkFocus);
    } else if (index != -1 &&
        _ruleTemplates[index].name == _legacyDefaultTemplateName) {
      _ruleTemplates[index] = _ruleTemplates[index].copyWith(
        name: RuleTemplate.defaultWorkFocus.name,
      );
    }
  }

  static const String _legacyDefaultTemplateName = 'Work Focus Hours';

  /// Returns another saved rule with the same mode, times and days as
  /// [template], or null.
  RuleTemplate? findDuplicateTemplate(RuleTemplate template) {
    for (final t in _ruleTemplates) {
      if (t.id == template.id) continue;
      if (t.matchesConfiguration(
        targetMode: template.mode,
        targetStartTime: template.startTime,
        targetEndTime: template.endTime,
        targetDaysOfWeek: template.daysOfWeek,
      )) {
        return t;
      }
    }
    return null;
  }

  /// Replaces a saved rule's name, mode, times, days and VIP setting.
  /// The pre-seeded default cannot be edited; blank names and empty days are ignored.
  /// Schedules already applied to apps are not changed.
  Future<bool> updateRuleTemplate(RuleTemplate template) async {
    if (template.id == RuleTemplate.defaultWorkFocus.id) return false;
    final name = template.name.trim();
    if (name.isEmpty || template.daysOfWeek.isEmpty) return false;
    final index = _ruleTemplates.indexWhere((t) => t.id == template.id);
    if (index == -1) return false;
    final existing = _ruleTemplates[index];
    _ruleTemplates[index] = template.copyWith(
      name: name,
      isPreSeeded: existing.isPreSeeded,
      createdAt: existing.createdAt,
    );
    await _persist();
    return true;
  }

  /// Deletes a custom rule template by [templateId] (cannot delete pre-seeded default).
  Future<void> deleteRuleTemplate(String templateId) async {
    if (templateId == RuleTemplate.defaultWorkFocus.id) return;
    _ruleTemplates.removeWhere((t) => t.id == templateId);
    await _persist();
  }

  /// Deletes a specific schedule rule by [ruleId].
  /// If the associated app has no remaining rules, removes the app from managedApps.
  Future<void> deleteRule(String ruleId) async {
    final ruleIndex = _schedules.indexWhere((r) => r.id == ruleId);
    String? appId;
    if (ruleIndex != -1) {
      appId = _schedules[ruleIndex].appId;
      _schedules.removeAt(ruleIndex);
    }
    if (appId != null) {
      final hasOtherRules = _schedules.any((r) => r.appId == appId);
      if (!hasOtherRules) {
        _managedApps.removeWhere((a) => a.id == appId);
        _overrides.remove(appId);
      }
    }
    await _persist();
  }

  /// Batch deletes rules and monitoring for the given list of [appIds].
  Future<void> deleteAppsAndRules(List<String> appIds) async {
    final idSet = appIds.toSet();
    _managedApps.removeWhere((a) => idSet.contains(a.id));
    _schedules.removeWhere((r) => idSet.contains(r.appId));
    for (final id in idSet) {
      _overrides.remove(id);
    }
    await _persist();
  }

  ManagedApp? _managedAppForPackage(String packageName, {int userId = 0}) {
    final lower = packageName.toLowerCase();
    for (final a in _managedApps) {
      if (a.packageName.toLowerCase() == lower && a.userId == userId) return a;
    }
    return null;
  }

  ManagedApp? _managedAppForIdentity(ManagedApp app) {
    final lower = app.packageName.toLowerCase();
    for (final existing in _managedApps) {
      if (existing.packageName.toLowerCase() == lower &&
          existing.userId == app.userId) {
        return existing;
      }
    }
    return null;
  }

  (String packageName, int userId) _parseProfileKey(String key) {
    final hash = key.lastIndexOf('#');
    if (hash > 0 && hash < key.length - 1) {
      final parsedUser = int.tryParse(key.substring(hash + 1));
      if (parsedUser != null && parsedUser >= 0) {
        return (key.substring(0, hash), parsedUser);
      }
    }
    return (key, 0);
  }

  /// How many schedules applying [templates] to [packageNames] (or profile
  /// keys `<packageName>#<userId>`) would create, and how many would be
  /// skipped because the app profile already has them.
  ({int toAdd, int skipped}) previewBulkApply(
    List<RuleTemplate> templates,
    Iterable<String> packageNames,
  ) {
    var toAdd = 0;
    var skipped = 0;
    for (final entry in packageNames) {
      final (pkg, userId) = _parseProfileKey(entry);
      final app = _managedAppForPackage(pkg, userId: userId);
      final rules = app == null
          ? const <ScheduleRule>[]
          : getRulesForApp(app.id);
      for (final t in templates) {
        if (templateAlreadyApplied(t, rules)) {
          skipped++;
        } else {
          toAdd++;
        }
      }
    }
    return (toAdd: toAdd, skipped: skipped);
  }

  /// Applies every saved rule in [templates] to every app in [targets] in one
  /// save. Unmanaged apps are added first; schedules an app already has are
  /// skipped.
  Future<BulkApplyResult> applyTemplatesToApps({
    required List<RuleTemplate> templates,
    required List<BulkApplyTarget> targets,
  }) async {
    final now = DateTime.now();
    final stamp = now.millisecondsSinceEpoch;
    var seq = 0;
    final results = <BulkApplyAppResult>[];

    for (final target in targets) {
      var app = _managedAppForPackage(
        target.packageName,
        userId: target.userId,
      );
      final appAdded = app == null;
      final wasHistoryOnly = app?.isHistoryOnly ?? false;
      if (app == null) {
        app = ManagedApp(
          id: target.userId == 0
              ? 'app_${target.packageName}_${stamp}_${seq++}'
              : 'app_${target.packageName}_u${target.userId}_${stamp}_${seq++}',
          packageName: target.packageName,
          displayName: target.displayName,
          iconBytes: target.iconBytes,
          enabled: true,
          createdAt: now,
          updatedAt: now,
          userId: target.userId,
        );
        _managedApps.add(app);
      } else if (app.isDormantVault) {
        // The picker only lists installed apps, so a vaulted entry is live again.
        final index = _managedApps.indexOf(app);
        app = app.copyWith(isDormantVault: false, updatedAt: now);
        _managedApps[index] = app;
      }

      final existing = getRulesForApp(app.id);
      final added = <ScheduleRule>[];
      final skipped = <RuleTemplate>[];
      for (final t in templates) {
        if (templateAlreadyApplied(t, existing) ||
            templateAlreadyApplied(t, added)) {
          skipped.add(t);
          continue;
        }
        added.add(
          ScheduleRule(
            id: 'rule_${app.id}_${stamp}_${seq++}',
            appId: app.id,
            name: t.name,
            mode: t.mode,
            startTime: t.startTime,
            endTime: t.endTime,
            daysOfWeek: Set<int>.from(t.daysOfWeek),
            allowVipContacts: t.allowVipContacts,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
      _schedules.addAll(added);
      if (added.isNotEmpty) {
        _promoteHistoryApp(app.id);
      }
      results.add(
        BulkApplyAppResult(
          app: app,
          appAdded: appAdded,
          wasHistoryOnly: wasHistoryOnly,
          addedRules: added,
          skipped: skipped,
        ),
      );
    }

    await _persist();
    return BulkApplyResult(results);
  }

  /// Removes schedules created by a bulk apply. Apps in [addedAppIds] (added by
  /// that batch) are removed too once they have no schedules left; apps that
  /// were managed before are kept, restoring History-only mode when applicable.
  Future<void> removeBulkAppliedRules(
    Iterable<String> ruleIds, {
    Set<String> addedAppIds = const {},
    Set<String> historyAppIds = const {},
  }) async {
    final ids = ruleIds.toSet();
    _schedules.removeWhere((r) => ids.contains(r.id));
    for (final appId in addedAppIds) {
      if (!_schedules.any((r) => r.appId == appId)) {
        _managedApps.removeWhere((a) => a.id == appId);
        _overrides.remove(appId);
      }
    }
    for (final appId in historyAppIds) {
      if (_schedules.any((r) => r.appId == appId)) continue;
      final index = _managedApps.indexWhere((a) => a.id == appId);
      if (index >= 0) {
        _managedApps[index] = _managedApps[index].copyWith(
          isHistoryOnly: true,
          updatedAt: DateTime.now(),
        );
      }
    }
    await _persist();
  }

  /// Toggles whether a specific schedule rule is enabled.
  Future<void> toggleRuleEnabled(String ruleId, bool enabled) async {
    final index = _schedules.indexWhere((r) => r.id == ruleId);
    if (index != -1) {
      _schedules[index] = _schedules[index].copyWith(
        enabled: enabled,
        updatedAt: DateTime.now(),
      );
      await _persist();
    }
  }

  static const Set<String> _globalOverrideKeys = {
    'global',
    'global_mute',
    'global_allow',
  };

  /// Sets a temporary override for an application (or globally).
  Future<void> setOverride(TemporaryOverride override) async {
    if (_globalOverrideKeys.contains(override.appId) &&
        _quickMutePlatform != null) {
      await _changeNativeGlobal(action: 'replace', replacement: override);
      await _persist();
      return;
    }
    if (_globalOverrideKeys.contains(override.appId)) {
      for (final key in _globalOverrideKeys) {
        _overrides.remove(key);
      }
    }
    _overrides[override.appId] = override;
    await _persist();
  }

  /// Sets a temporary mute override for [appId] lasting [duration].
  Future<void> setTemporaryMute({
    required String appId,
    required Duration duration,
  }) async {
    if (appId == 'global_mute' && _quickMutePlatform != null) {
      await _changeNativeGlobal(action: 'start', duration: duration);
      await _persist();
      return;
    }
    final now = DateTime.now();
    final override = TemporaryOverride(
      id: 'override_${now.millisecondsSinceEpoch}',
      appId: appId,
      mode: OverrideMode.block,
      startDateTime: now,
      endDateTime: now.add(duration),
      createdAt: now,
    );
    await setOverride(override);
  }

  /// Reloads customized Overnight Quick Mute times from SharedPreferences.
  Future<void> refreshOvernightTimes() async {
    final prefs = await SharedPreferences.getInstance();
    final start =
        prefs.getInt(prefOvernightStartMinutesKey) ??
        defaultOvernightStartMinutes;
    final end =
        prefs.getInt(prefOvernightEndMinutesKey) ?? defaultOvernightEndMinutes;
    final valid =
        start >= 0 &&
        start < 24 * 60 &&
        end >= 0 &&
        end < 24 * 60 &&
        isValidOvernightGap(start, end);
    final nextStart = valid ? start : defaultOvernightStartMinutes;
    final nextEnd = valid ? end : defaultOvernightEndMinutes;
    if (nextStart != _overnightStartMinutes ||
        nextEnd != _overnightEndMinutes) {
      _overnightStartMinutes = nextStart;
      _overnightEndMinutes = nextEnd;
      notifyListeners();
    }
  }

  /// Starts an overnight mute immediately if [now] is inside the configured
  /// overnight window, or schedules it for the next upcoming window start.
  Future<void> startOvernightMute({DateTime? now}) async {
    await refreshOvernightTimes();
    final current = now ?? DateTime.now();
    final window = computeOvernightWindow(
      now: current,
      startMinutes: _overnightStartMinutes,
      endMinutes: _overnightEndMinutes,
    );
    if (window.startsImmediately) {
      await setTemporaryMute(appId: 'global_mute', duration: window.duration);
      return;
    }
    final override = TemporaryOverride(
      id: 'override_overnight_${current.millisecondsSinceEpoch}',
      appId: 'global_mute',
      mode: OverrideMode.block,
      startDateTime: window.start,
      endDateTime: window.end,
      createdAt: current,
    );
    if (_quickMutePlatform != null) {
      await _changeNativeGlobal(action: 'replace', replacement: override);
      await _persist();
      return;
    }
    for (final key in _globalOverrideKeys) {
      _overrides.remove(key);
    }
    _overrides['global_mute'] = override;
    await _persist();
  }

  /// Cancels any scheduled (or active) global overnight mute override.
  Future<void> cancelScheduledOvernightMute() => clearOverride('global_mute');

  /// Adds a detected cloned [dualApp] to managed apps and copies every rule
  /// from [originalApp] (or mirrors its History-only mode) in a single persist + sync.
  Future<ManagedApp> applyRulesToDualApp({
    required DetectedDualApp dualApp,
    required ManagedApp originalApp,
  }) async {
    final now = DateTime.now();
    final existingIndex = _managedApps.indexWhere(
      (a) => a.appKey == dualApp.appKey,
    );
    final appId = existingIndex >= 0
        ? _managedApps[existingIndex].id
        : 'app_${dualApp.packageName}_u${dualApp.userId}_${now.millisecondsSinceEpoch}';
    final createdApp = ManagedApp(
      id: appId,
      packageName: dualApp.packageName,
      displayName: dualApp.displayName,
      iconBytes: originalApp.iconBytes,
      enabled: originalApp.enabled,
      category: originalApp.category,
      createdAt: existingIndex >= 0
          ? _managedApps[existingIndex].createdAt
          : now,
      updatedAt: now,
      isDormantVault: false,
      isHistoryOnly: originalApp.isHistoryOnly,
      userId: dualApp.userId,
    );

    if (existingIndex >= 0) {
      _managedApps[existingIndex] = createdApp;
    } else {
      _managedApps.add(createdApp);
    }

    final sourceRules = getRulesForApp(originalApp.id);
    if (sourceRules.isNotEmpty) {
      _schedules.removeWhere((r) => r.appId == appId);
      var index = 0;
      for (final rule in sourceRules) {
        _schedules.add(
          rule.copyWith(
            id: 'rule_${appId}_${now.millisecondsSinceEpoch}_${index++}',
            appId: appId,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
    }

    await _persist();
    return createdApp;
  }

  /// Pushes the end of the active override for [appId] out by [extra].
  /// Starts a fresh mute if nothing is active.
  Future<void> extendTemporaryMute({
    required String appId,
    required Duration extra,
  }) async {
    if (appId == 'global_mute' && _quickMutePlatform != null) {
      await _changeNativeGlobal(action: 'extend', duration: extra);
      await _persist();
      return;
    }
    final current = _overrides[appId];
    if (current == null || !current.isActive) {
      await setTemporaryMute(appId: appId, duration: extra);
      return;
    }
    _overrides[appId] = TemporaryOverride(
      id: current.id,
      appId: current.appId,
      mode: current.mode,
      startDateTime: current.startDateTime,
      endDateTime: current.endDateTime.add(extra),
      createdAt: current.createdAt,
    );
    await _persist();
  }

  /// Sets a temporary allow override for [appId] lasting [duration].
  Future<void> setTemporaryAllow({
    required String appId,
    required Duration duration,
  }) async {
    final now = DateTime.now();
    final override = TemporaryOverride(
      id: 'override_${now.millisecondsSinceEpoch}',
      appId: appId,
      mode: OverrideMode.allow,
      startDateTime: now,
      endDateTime: now.add(duration),
      createdAt: now,
    );
    await setOverride(override);
  }

  /// Clears any active temporary override for [appId].
  Future<void> clearOverride(String appId) async {
    if (_globalOverrideKeys.contains(appId) && _quickMutePlatform != null) {
      await _changeNativeGlobal(action: 'end');
      await _persist();
      return;
    }
    bool removed = _overrides.remove(appId) != null;
    if (_globalOverrideKeys.contains(appId)) {
      for (final key in _globalOverrideKeys) {
        if (_overrides.remove(key) != null) removed = true;
      }
    }

    // Also check if this appId maps to a managed app id or packageName
    for (final app in _managedApps) {
      if (app.id == appId) {
        if (_overrides.remove(app.packageName) != null) removed = true;
      } else if (app.packageName == appId) {
        if (_overrides.remove(app.id) != null) removed = true;
      }
    }

    if (removed) {
      await _persist();
    }
  }

  /// Gets any active temporary override for [appId] (checking per-app first, then global).
  TemporaryOverride? getActiveOverride(
    String appId, [
    DateTime? targetDateTime,
  ]) {
    final checkTime = targetDateTime ?? DateTime.now();

    final appOv = _overrides[appId];
    if (appOv != null && appOv.isActiveAt(checkTime)) {
      return appOv;
    }

    // Also check by package name / app id alternate key
    for (final app in _managedApps) {
      if (app.id == appId && app.packageName.isNotEmpty) {
        final alt = _overrides[app.packageName];
        if (alt != null && alt.isActiveAt(checkTime)) return alt;
      } else if (app.packageName == appId && app.id.isNotEmpty) {
        final alt = _overrides[app.id];
        if (alt != null && alt.isActiveAt(checkTime)) return alt;
      }
    }

    final globalMute = _overrides['global_mute'];
    if (globalMute != null && globalMute.isActiveAt(checkTime)) {
      return globalMute;
    }

    final globalAllow = _overrides['global_allow'];
    if (globalAllow != null && globalAllow.isActiveAt(checkTime)) {
      return globalAllow;
    }

    final globalGeneric = _overrides['global'];
    if (globalGeneric != null && globalGeneric.isActiveAt(checkTime)) {
      return globalGeneric;
    }

    return null;
  }

  /// Alias for getActiveOverride with optional targetDateTime support.
  TemporaryOverride? getOverrideForApp(
    String appId, [
    DateTime? targetDateTime,
  ]) {
    return getActiveOverride(appId, targetDateTime);
  }

  /// Evaluates an application by its [appId].
  ScheduleDecision evaluateAppById(String appId, [DateTime? targetDateTime]) {
    final app = _managedApps.firstWhere(
      (a) => a.id == appId,
      orElse: () => ManagedApp(
        id: appId,
        packageName: '',
        displayName: '',
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
      ),
    );
    return evaluateApp(app, targetDateTime);
  }

  /// Evaluates the decision for [app] at [dateTime].
  ScheduleDecision evaluateApp(ManagedApp app, [DateTime? dateTime]) {
    final dt = dateTime ?? DateTime.now();
    final override = getActiveOverride(app.id, dt);
    return _evaluator.evaluate(
      app: app,
      schedules: _schedules,
      override: override,
      currentDateTime: dt,
      unmanagedAppsUntouched: _unmanagedAppsUntouched,
    );
  }

  /// Helper to calculate current active focus metrics.
  ({int total, int blocked, int allowed}) getMetrics([DateTime? dateTime]) {
    final dt = dateTime ?? DateTime.now();
    int blockedCount = 0;
    int allowedCount = 0;

    final activeApps = managedApps;
    for (final app in activeApps) {
      if (!app.enabled) {
        allowedCount++;
        continue;
      }
      final decision = evaluateApp(app, dt);
      if (decision.isBlocked) {
        blockedCount++;
      } else {
        allowedCount++;
      }
    }

    return (
      total: activeApps.length,
      blocked: blockedCount,
      allowed: allowedCount,
    );
  }

  /// Alias for getMetrics.
  ({int total, int blocked, int allowed}) getSummary([
    DateTime? targetDateTime,
  ]) {
    return getMetrics(targetDateTime);
  }

  /// Exports active rules, templates, and managed applications as a formatted .notiflow JSON payload.
  String exportRulesJson() {
    final payload = {
      'app': 'Notiflow',
      'version': '1.6.1',
      'format': 'notiflow-backup-v1',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'managedApps': _managedApps.map((a) => a.toJson()).toList(),
      'schedules': _schedules.map((r) => r.toJson()).toList(),
      'ruleTemplates': _ruleTemplates.map((t) => t.toJson()).toList(),
      'globalVips': _globalVips.map((vip) => vip.toJson()).toList(),
      'unmanagedAppsUntouched': _unmanagedAppsUntouched,
      'vipEmergencyBypass': _vipEmergencyBypass,
      'defaultScheduleMode': _defaultScheduleMode,
      'use24HourFormat': _use24HourFormat,
      'overnightStartMinutes': _overnightStartMinutes,
      'overnightEndMinutes': _overnightEndMinutes,
    };
    return const JsonEncoder.withIndent('  ').convert(payload);
  }

  /// Writes a portable version-2 backup containing only explicitly selected
  /// optional sections. Rules and saved rules are always included.
  Future<String?> exportSelectiveBackupToFile(
    BackupExportSelection selection,
  ) async {
    const categories = {'history', 'digest', 'silenced', 'allowed'};
    if (!categories.containsAll(selection.activityCategories)) {
      throw const FormatException('Unknown Activity backup category.');
    }
    final snapshot = await _platformService.readBackupSnapshot(
      categories: selection.activityCategories,
      includeInsights: selection.includeInsights,
    );
    final payload = <String, dynamic>{
      'app': 'Notiflow',
      'version': '1.6.1',
      'format': 'notiflow-backup-v2',
      'exportedAt': DateTime.now().toUtc().toIso8601String(),
      'managedApps': _managedApps.map((a) => a.toJson()).toList(),
      'schedules': _schedules.map((r) => r.toJson()).toList(),
      'ruleTemplates': _ruleTemplates.map((t) => t.toJson()).toList(),
      'globalVips': _globalVips.map((vip) => vip.toJson()).toList(),
    };
    if (selection.includeSettings) {
      payload['settings'] = {
        'unmanagedAppsUntouched': _unmanagedAppsUntouched,
        'vipEmergencyBypass': _vipEmergencyBypass,
        'defaultScheduleMode': _defaultScheduleMode,
        'use24HourFormat': _use24HourFormat,
        'overnightStartMinutes': _overnightStartMinutes,
        'overnightEndMinutes': _overnightEndMinutes,
      };
    }
    if (selection.includeAppCategories) {
      payload['appCategories'] = {
        'items': _managedCategories
            .map((category) => category.toJson())
            .toList(),
        'assignments': {..._appCategories},
      };
      payload['sectionVersions'] = {'appCategories': 1};
    }
    if (selection.activityCategories.isNotEmpty &&
        snapshot.containsKey('activity')) {
      payload['activity'] = snapshot['activity'];
    }
    if (selection.includeInsights && snapshot.containsKey('insights')) {
      payload['insights'] = snapshot['insights'];
    }
    final content = BackupCodec.encode(payload);
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    return _platformService.exportBackupFile(
      fileName: 'notiflow_backup_$timestamp.notiflow',
      content: content,
    );
  }

  Future<InspectedBackup> inspectBackupForImport(String content) async {
    final backup = await inspectBackup(content);
    final activity = backup.payload['activity'] as Map?;
    final sourceProfiles = <String, Set<int>>{};
    void record(String package, int userId) {
      if (userId != 0) {
        sourceProfiles.putIfAbsent(package.toLowerCase(), () => {}).add(userId);
      }
    }

    for (final app in backup.apps) {
      record(app.packageName, app.userId);
    }
    for (final key in ['events', 'windows']) {
      for (final row in (activity?[key] as List? ?? []).whereType<Map>()) {
        record(row['packageName'] as String, row['userId'] as int? ?? 0);
      }
    }
    if (sourceProfiles.isEmpty) return backup;
    var detected = <DetectedDualApp>[];
    var discoveryFailed = false;
    void discoveryFailure(Object error, StackTrace stack) {
      discoveryFailed = true;
      debugPrint('Backup Dual profile discovery failed: $error\n$stack');
    }

    try {
      detected = await AndroidNotificationPlatform.getDetectedDualApps(
        includeDismissed: true,
      );
    } on PlatformException catch (error, stack) {
      discoveryFailure(error, stack);
    } on StateError catch (error, stack) {
      discoveryFailure(error, stack);
    } on FormatException catch (error, stack) {
      discoveryFailure(error, stack);
    }
    final destinations = <String, Set<int>>{};
    for (final app in detected) {
      if (app.userId != 0) {
        destinations
            .putIfAbsent(app.packageName.toLowerCase(), () => {})
            .add(app.userId);
      }
    }
    final unavailable = {...backup.unavailableSections};
    final mappings = <String, int>{};
    for (final entry in sourceProfiles.entries) {
      final targets = destinations[entry.key] ?? {};
      if (entry.value.length == 1 && targets.length == 1) {
        mappings['${entry.key}#${entry.value.single}'] = targets.single;
      }
    }
    final apps = <ManagedApp>[];
    for (final app in backup.apps) {
      if (app.userId == 0) {
        apps.add(app);
      } else {
        final target = mappings[backupAppKey(app)];
        if (target != null) {
          apps.add(app.copyWith(userId: target));
        } else {
          unavailable['Dual app: ${app.displayName}'] =
              '${discoveryFailed ? 'Could not check Dual copies on this phone.' : 'No unambiguous Dual copy is available on this phone.'} '
              'This copy and its rules will not be imported.';
        }
      }
    }
    final ids = apps.map((app) => app.id).toSet();
    final rules = backup.rules
        .where((rule) => ids.contains(rule.appId))
        .toList();
    final payload = {
      ...backup.payload,
      'managedApps': apps.map((app) => app.toJson()).toList(),
      if (backup.payload.containsKey('schedules'))
        'schedules': rules.map((rule) => rule.toJson()).toList(),
    };
    if (activity != null) {
      final allMapped = ['events', 'windows', 'ranges'].every(
        (key) => (activity[key] as List).whereType<Map>().every(
          (row) =>
              (row['userId'] as int? ?? 0) == 0 ||
              mappings.containsKey(
                '${(row['packageName'] as String).toLowerCase()}#${row['userId']}',
              ),
        ),
      );
      if (!allMapped) {
        payload.remove('activity');
        unavailable['activity'] =
            'Activity contains an unmatched Dual copy. Its linked events and '
            'coverage cannot be safely restored. Other sections remain available.';
      } else {
        payload['activity'] = {
          ...activity,
          for (final key in ['events', 'windows', 'ranges'])
            key: [
              for (final row in (activity[key] as List).whereType<Map>())
                {
                  ...row,
                  if (row.containsKey('userId') &&
                      (row['userId'] as int? ?? 0) != 0)
                    'userId':
                        mappings['${(row['packageName'] as String).toLowerCase()}#${row['userId']}'],
                },
            ],
        };
      }
    }
    return InspectedBackup(
      payload: payload,
      apps: apps,
      rules: rules,
      templates: backup.templates,
      unavailableSections: unavailable,
    );
  }

  /// Restores only user-selected sections after inspecting the file.
  /// Optional database changes are committed transactionally by the native
  /// store. Flutter configuration is persisted first and rolled back if the
  /// native operation fails; process-death recovery across both stores is not
  /// available.
  Future<SelectiveBackupResult> importSelectiveBackup(
    String rawContent,
    BackupImportSelection selection,
  ) => _queueVipMutation(() => _importSelectiveBackup(rawContent, selection));

  Future<SelectiveBackupResult> _importSelectiveBackup(
    String rawContent,
    BackupImportSelection selection,
  ) async {
    final backup = await inspectBackupForImport(rawContent);
    final payload = backup.payload;
    if (selection.importGlobalVips && payload['globalVips'] is! List) {
      throw const FormatException('Selected global VIPs are unavailable.');
    }
    final incomingByPackage = {
      for (final app in backup.apps) backupAppKey(app): app,
    };
    if (!incomingByPackage.keys.toSet().containsAll(
      selection.rulePackages.map((package) => package.toLowerCase()),
    )) {
      throw const FormatException('A selected rules app is not in the backup.');
    }
    final activity = payload['activity'];
    final insights = payload['insights'];
    if (selection.importSettings && payload['settings'] is! Map) {
      throw const FormatException('Selected Settings are unavailable.');
    }
    if (selection.activityCategories.isNotEmpty && activity == null) {
      throw const FormatException(
        'Selected Activity data is not in the backup.',
      );
    }
    if (selection.insightsPackages.isNotEmpty && insights == null) {
      throw const FormatException(
        'Selected Insights data is not in the backup.',
      );
    }

    final installed = await _platformService.getInstalledApplications();
    final installedPackages = installed
        .map((app) => app.packageName.toLowerCase())
        .toSet();
    final requestedPackages = selection.rulePackages
        .map((package) => package.toLowerCase())
        .toSet();
    final skippedUninstalled = <String>[];
    final selectedRulePackages = <String>{};
    final incomingApps = <ManagedApp>[];
    for (final app in backup.apps) {
      final package = app.packageName.toLowerCase();
      final key = backupAppKey(app);
      if (!requestedPackages.contains(key)) continue;
      final isUninstalled =
          installed.isNotEmpty && !installedPackages.contains(package);
      if (isUninstalled && !selection.vaultUninstalled) {
        skippedUninstalled.add(package);
        continue;
      }
      selectedRulePackages.add(key);
      incomingApps.add(
        isUninstalled
            ? app.copyWith(isDormantVault: true)
            : app.copyWith(isDormantVault: false),
      );
    }
    final selectedAppIds = incomingApps.map((app) => app.id).toSet();
    final incomingRules = backup.rules
        .where((rule) => selectedAppIds.contains(rule.appId))
        .toList();
    final plan = planBackupRules(
      existingApps: _managedApps,
      existingRules: _schedules,
      existingTemplates: _ruleTemplates,
      incomingApps: incomingApps,
      incomingRules: incomingRules,
      incomingTemplates: backup.templates,
      selectedPackages: selectedRulePackages,
      mode:
          selection.ruleMode == BackupDataMode.replace &&
              payload.containsKey('schedules')
          ? BackupRuleMode.replace
          : BackupRuleMode.merge,
    );
    final restoredRuleIds = incomingRules
        .where(
          (rule) =>
              !plan.skippedRuleIds.contains(rule.id) &&
              plan.rules.any((planned) => planned.id == rule.id),
        )
        .map((rule) => rule.id)
        .toSet();
    final oldTemplateIds = _ruleTemplates
        .map((template) => template.id)
        .toSet();
    final restoredTemplateNames = backup.templates
        .where(
          (template) =>
              !plan.skippedTemplateIds.contains(template.id) &&
              !oldTemplateIds.contains(template.id) &&
              plan.templates.any((planned) => planned.id == template.id),
        )
        .map((template) => template.name)
        .toList();

    final activityPackages = selection.activityCategories.isEmpty
        ? <String>{}
        : selection.activityPackages
              .map((package) => package.trim().toLowerCase())
              .toSet();
    if (activityPackages.isNotEmpty &&
        selection.activityMode == BackupDataMode.replace &&
        !backupActivitySupportsReplace(payload)) {
      throw const FormatException(
        'This older backup cannot safely replace Activity per profile. Use Merge instead.',
      );
    }
    final insightsPackages = selection.insightsPackages
        .map((package) => package.toLowerCase())
        .toSet();
    final oldApps = _managedApps;
    final oldCategories = _managedCategories;
    final oldAssignments = _appCategories;
    final oldRules = _schedules;
    final oldTemplates = _ruleTemplates;
    final oldGlobalVips = _globalVips;
    final oldOverrides = _overrides;
    final oldUnmanagedAppsUntouched = _unmanagedAppsUntouched;
    final oldVipEmergencyBypass = _vipEmergencyBypass;
    final oldDefaultScheduleMode = _defaultScheduleMode;
    final oldUse24HourFormat = _use24HourFormat;
    final oldOvernightStartMinutes = _overnightStartMinutes;
    final oldOvernightEndMinutes = _overnightEndMinutes;
    final prefs = await SharedPreferences.getInstance();
    Map<String, dynamic> optionalResult = const {};
    try {
      if (selection.importAppCategories) {
        final section = payload['appCategories'];
        if (section is! Map) {
          throw const FormatException(
            'Selected App categories are unavailable.',
          );
        }
        final categories = [..._managedCategories];
        final idMap = <String, String>{};
        for (final raw in section['items'] as List) {
          final incoming = AppCategoryItem.fromJson(
            Map<String, dynamic>.from(raw as Map),
          );
          final existing = categories
              .where(
                (category) =>
                    category.label.toLowerCase() ==
                    incoming.label.toLowerCase(),
              )
              .firstOrNull;
          if (existing != null) {
            idMap[incoming.id] = existing.id;
            continue;
          }
          var id = incoming.id;
          var suffix = 1;
          while (categories.any((category) => category.id == id)) {
            id = '${incoming.id}_import_${suffix++}';
          }
          categories.add(
            incoming.copyWith(
              id: id,
              isBuiltIn: defaultAssignableAppCategories.any(
                (category) => category.id == id,
              ),
            ),
          );
          idMap[incoming.id] = id;
        }
        final assignments = {..._appCategories};
        for (final entry in (section['assignments'] as Map).entries) {
          assignments.putIfAbsent(
            entry.key as String,
            () => idMap[entry.value]!,
          );
        }
        _managedCategories = categories;
        _appCategories = assignments;
      }
      _managedApps = [...plan.apps];
      _schedules = [...plan.rules];
      _ruleTemplates = [...plan.templates];
      if (selection.importGlobalVips) {
        final incoming = (payload['globalVips'] as List)
            .map(
              (item) =>
                  GlobalVip.fromJson(Map<String, dynamic>.from(item as Map)),
            )
            .toList();
        final byId = {
          if (selection.ruleMode == BackupDataMode.merge)
            for (final vip in _globalVips) vip.id: vip,
          for (final vip in incoming) vip.id: vip,
        };
        _globalVips = byId.values.toList();
      }
      if (selection.importSettings && payload['settings'] is Map) {
        final settings = Map<String, dynamic>.from(payload['settings'] as Map);
        _unmanagedAppsUntouched =
            settings['unmanagedAppsUntouched'] as bool? ??
            payload['unmanagedAppsUntouched'] as bool? ??
            _unmanagedAppsUntouched;
        _vipEmergencyBypass =
            settings['vipEmergencyBypass'] as bool? ??
            payload['vipEmergencyBypass'] as bool? ??
            _vipEmergencyBypass;
        final defaultMode =
            settings['defaultScheduleMode'] ?? payload['defaultScheduleMode'];
        if (defaultMode is String &&
            (defaultMode == 'allow' || defaultMode == 'block')) {
          _defaultScheduleMode = defaultMode;
        }
        _use24HourFormat =
            settings['use24HourFormat'] as bool? ??
            payload['use24HourFormat'] as bool? ??
            _use24HourFormat;
        final rawStart =
            settings['overnightStartMinutes'] ??
            payload['overnightStartMinutes'];
        final rawEnd =
            settings['overnightEndMinutes'] ?? payload['overnightEndMinutes'];
        if (rawStart is num && rawEnd is num) {
          final s = rawStart.toInt();
          final e = rawEnd.toInt();
          if (s >= 0 &&
              s < 24 * 60 &&
              e >= 0 &&
              e < 24 * 60 &&
              isValidOvernightGap(s, e)) {
            _overnightStartMinutes = s;
            _overnightEndMinutes = e;
          }
        }
      } else if (selection.importSettings) {
        _unmanagedAppsUntouched =
            payload['unmanagedAppsUntouched'] as bool? ??
            _unmanagedAppsUntouched;
        _vipEmergencyBypass =
            payload['vipEmergencyBypass'] as bool? ?? _vipEmergencyBypass;
        final defaultMode = payload['defaultScheduleMode'];
        if (defaultMode is String &&
            (defaultMode == 'allow' || defaultMode == 'block')) {
          _defaultScheduleMode = defaultMode;
        }
        _use24HourFormat =
            payload['use24HourFormat'] as bool? ?? _use24HourFormat;
        final rawStart = payload['overnightStartMinutes'];
        final rawEnd = payload['overnightEndMinutes'];
        if (rawStart is num && rawEnd is num) {
          final s = rawStart.toInt();
          final e = rawEnd.toInt();
          if (s >= 0 &&
              s < 24 * 60 &&
              e >= 0 &&
              e < 24 * 60 &&
              isValidOvernightGap(s, e)) {
            _overnightStartMinutes = s;
            _overnightEndMinutes = e;
          }
        }
      }
      for (final rule in _schedules) {
        _promoteHistoryApp(rule.appId);
      }
      _ensureDefaultTemplate();

      // Commit optional native Activity/Insights data before persisting or
      // activating rules so a failed optional write never cancels or releases
      // live held notifications.
      if (activityPackages.isNotEmpty || insightsPackages.isNotEmpty) {
        final snapshot = <String, dynamic>{};
        if (activity != null) snapshot['activity'] = activity;
        if (insights != null) snapshot['insights'] = insights;
        optionalResult = await _platformService.applyBackupSnapshot(
          snapshot: snapshot,
          activityPackages: activityPackages,
          categories: selection.activityCategories,
          activityReplace: selection.activityMode == BackupDataMode.replace,
          insightsPackages: insightsPackages,
          insightsReplace: selection.insightsMode == BackupDataMode.replace,
        );
      }

      final previousManagedCategoriesPref = prefs.getString(
        _keyManagedAppCategories,
      );
      final previousAppCategoriesPref = prefs.getString(_keyAppCategories);
      final previousUnmanagedPref = prefs.getBool(_keyUnmanagedUntouched);
      final previousVipBypassPref = prefs.getBool(_keyVipBypass);
      final previousDefaultModePref = prefs.getString(_keyDefaultScheduleMode);
      final previousUse24HourPref = prefs.getBool(_keyUse24HourFormat);
      final previousOvernightStartPref = prefs.getInt(
        prefOvernightStartMinutesKey,
      );
      final previousOvernightEndPref = prefs.getInt(prefOvernightEndMinutesKey);

      var wroteFlutterPrefs = false;
      var attemptedNativeSync = false;
      try {
        await _serializeConfigurationWrite(() async {
          wroteFlutterPrefs = true;
          await _writeConfigurationPrefsUnlocked(prefs);
          if (selection.importAppCategories) {
            if (!await prefs.setString(
                  _keyManagedAppCategories,
                  jsonEncode(
                    _managedCategories
                        .map((category) => category.toJson())
                        .toList(),
                  ),
                ) ||
                !await prefs.setString(
                  _keyAppCategories,
                  jsonEncode(_appCategories),
                )) {
              throw StateError('Could not persist restored App categories.');
            }
          }
          if (selection.importSettings) {
            if (!await prefs.setBool(
                  _keyUnmanagedUntouched,
                  _unmanagedAppsUntouched,
                ) ||
                !await prefs.setBool(_keyVipBypass, _vipEmergencyBypass) ||
                !await prefs.setString(
                  _keyDefaultScheduleMode,
                  _defaultScheduleMode,
                ) ||
                !await prefs.setBool(_keyUse24HourFormat, _use24HourFormat) ||
                !await prefs.setInt(
                  prefOvernightStartMinutesKey,
                  _overnightStartMinutes,
                ) ||
                !await prefs.setInt(
                  prefOvernightEndMinutesKey,
                  _overnightEndMinutes,
                )) {
              throw StateError('Could not persist restored settings.');
            }
          }
          notifyListeners();
          attemptedNativeSync = true;
          await _syncToNativeUnlocked();
        });
      } catch (error) {
        _managedApps = oldApps;
        _managedCategories = oldCategories;
        _appCategories = oldAssignments;
        _schedules = oldRules;
        _ruleTemplates = oldTemplates;
        _globalVips = oldGlobalVips;
        _overrides = oldOverrides;
        _unmanagedAppsUntouched = oldUnmanagedAppsUntouched;
        _vipEmergencyBypass = oldVipEmergencyBypass;
        _defaultScheduleMode = oldDefaultScheduleMode;
        _use24HourFormat = oldUse24HourFormat;
        _overnightStartMinutes = oldOvernightStartMinutes;
        _overnightEndMinutes = oldOvernightEndMinutes;
        if (wroteFlutterPrefs) {
          try {
            await _serializeConfigurationWrite(() async {
              if (selection.importAppCategories) {
                await _restoreOptionalPrefString(
                  prefs,
                  _keyManagedAppCategories,
                  previousManagedCategoriesPref,
                );
                await _restoreOptionalPrefString(
                  prefs,
                  _keyAppCategories,
                  previousAppCategoriesPref,
                );
              }
              if (selection.importSettings) {
                if (previousUnmanagedPref == null) {
                  await prefs.remove(_keyUnmanagedUntouched);
                } else {
                  await prefs.setBool(
                    _keyUnmanagedUntouched,
                    previousUnmanagedPref,
                  );
                }
                if (previousVipBypassPref == null) {
                  await prefs.remove(_keyVipBypass);
                } else {
                  await prefs.setBool(_keyVipBypass, previousVipBypassPref);
                }
                await _restoreOptionalPrefString(
                  prefs,
                  _keyDefaultScheduleMode,
                  previousDefaultModePref,
                );
                if (previousUse24HourPref == null) {
                  await prefs.remove(_keyUse24HourFormat);
                } else {
                  await prefs.setBool(
                    _keyUse24HourFormat,
                    previousUse24HourPref,
                  );
                }
                if (previousOvernightStartPref == null) {
                  await prefs.remove(prefOvernightStartMinutesKey);
                } else {
                  await prefs.setInt(
                    prefOvernightStartMinutesKey,
                    previousOvernightStartPref,
                  );
                }
                if (previousOvernightEndPref == null) {
                  await prefs.remove(prefOvernightEndMinutesKey);
                } else {
                  await prefs.setInt(
                    prefOvernightEndMinutesKey,
                    previousOvernightEndPref,
                  );
                }
              }
              await _writeConfigurationPrefsUnlocked(prefs);
              notifyListeners();
              if (attemptedNativeSync) {
                await _syncToNativeUnlocked();
              }
            });
          } catch (rollbackError) {
            throw BackupRollbackException(
              cause: error,
              rollbackCause: rollbackError,
            );
          }
        }
        rethrow;
      }
    } catch (error) {
      if (error is BackupRollbackException) rethrow;
      _managedApps = oldApps;
      _managedCategories = oldCategories;
      _appCategories = oldAssignments;
      _schedules = oldRules;
      _ruleTemplates = oldTemplates;
      _globalVips = oldGlobalVips;
      _overrides = oldOverrides;
      _unmanagedAppsUntouched = oldUnmanagedAppsUntouched;
      _vipEmergencyBypass = oldVipEmergencyBypass;
      _defaultScheduleMode = oldDefaultScheduleMode;
      _use24HourFormat = oldUse24HourFormat;
      _overnightStartMinutes = oldOvernightStartMinutes;
      _overnightEndMinutes = oldOvernightEndMinutes;
      rethrow;
    }
    return SelectiveBackupResult(
      rulePlan: plan,
      optionalResult: optionalResult,
      skippedUninstalledPackages: List.unmodifiable(skippedUninstalled),
      restoredRuleIds: List.unmodifiable(restoredRuleIds),
      restoredTemplateNames: List.unmodifiable(restoredTemplateNames),
    );
  }

  /// Exports active rules to a user-selected .notiflow file on device storage.
  /// Returns the saved file name/path, or null if the user canceled the save dialog.
  Future<String?> exportRulesToFile() async {
    final jsonContent = exportRulesJson();
    final timestamp = DateTime.now().millisecondsSinceEpoch;
    final fileName = 'notiflow_backup_$timestamp.notiflow';
    return await _platformService.exportBackupFile(
      fileName: fileName,
      content: BackupCodec.encode(
        jsonDecode(jsonContent) as Map<String, dynamic>,
      ),
    );
  }

  /// Checks if any dormant vault apps have now been installed on the device,
  /// and automatically activates them and brings them to the Rules page!
  Future<int> checkAndActivateDormantApps({bool notify = true}) async {
    try {
      final dormant = _managedApps.where((a) => a.isDormantVault).toList();
      if (dormant.isEmpty) return 0;

      final installed = await _platformService.getInstalledApplications();
      if (installed.isEmpty) return 0;
      final installedByKey = {
        for (final a in installed) a.appKey.toLowerCase(): a,
      };

      int activatedCount = 0;
      for (int i = 0; i < _managedApps.length; i++) {
        final app = _managedApps[i];
        final key = app.appKey.toLowerCase();
        if (app.isDormantVault && installedByKey.containsKey(key)) {
          final discovered = installedByKey[key]!;
          _managedApps[i] = app.copyWith(
            packageName: discovered.packageName,
            isDormantVault: false,
            displayName: discovered.displayName.isNotEmpty
                ? discovered.displayName
                : app.displayName,
            iconBytes: discovered.iconBytes ?? app.iconBytes,
          );
          activatedCount++;
        }
      }

      if (activatedCount > 0) {
        await _persist();
        if (notify) notifyListeners();
      }
      return activatedCount;
    } catch (_) {
      return 0;
    }
  }

  /// Reads raw string content from a picked .notiflow backup file.
  Future<String?> pickBackupRawContent() async {
    return await _platformService.pickBackupFile();
  }

  /// Inspects a raw .notiflow JSON payload and returns the list of uninstalled apps
  Future<List<ManagedApp>> detectUninstalledAppsInBackup(String rawJson) async {
    try {
      final sanitized = rawJson.trim().replaceFirst(RegExp(r'^\uFEFF'), '');
      final decoded = jsonDecode(sanitized);
      if (decoded is! Map<String, dynamic>) return [];
      final List<dynamic>? appsList = decoded['managedApps'] as List<dynamic>?;
      if (appsList == null) return [];

      final importedApps = appsList
          .map((e) => ManagedApp.fromJson(Map<String, dynamic>.from(e as Map)))
          .toList();

      final installed = await _platformService.getInstalledApplications();
      final installedPkgs = installed
          .map((a) => a.packageName.toLowerCase())
          .toSet();

      return importedApps
          .where((a) => !installedPkgs.contains(a.packageName.toLowerCase()))
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Prompts user to pick a backup file and imports it.
  /// Returns `true` if imported, `false` if the selected file was invalid,
  /// or `null` if the user canceled the file picker.
  Future<bool?> pickRulesFromFile({
    bool replaceAll = true,
    bool vaultUninstalled = true,
    bool excludeUninstalled = false,
  }) async {
    final fileContent = await _platformService.pickBackupFile();
    if (fileContent == null) {
      return null;
    }
    if (fileContent.trim().isEmpty) {
      return false;
    }
    try {
      final payload = await BackupCodec.decode(fileContent);
      return await importRulesJson(
        jsonEncode(payload),
        replaceAll: replaceAll,
        vaultUninstalled: vaultUninstalled,
        excludeUninstalled: excludeUninstalled,
      );
    } on FormatException catch (error) {
      debugPrint('Could not decode selected backup: $error');
      return false;
    }
  }

  /// Imports and validates a .notiflow JSON string.
  /// Restores apps, schedules, and ruleTemplates seamlessly with backward compatibility.
  Future<bool> importRulesJson(
    String rawJson, {
    bool replaceAll = true,
    bool vaultUninstalled = true,
    bool excludeUninstalled = false,
  }) async {
    final report = await importRulesWithReport(
      rawJson,
      replaceAll: replaceAll,
      vaultUninstalled: vaultUninstalled,
      excludeUninstalled: excludeUninstalled,
    );
    return report != null;
  }

  /// Same as [importRulesJson], but returns what was imported, kept for later
  /// (uninstalled, vaulted) or skipped. Returns null when the backup is invalid.
  Future<ImportReport?> importRulesWithReport(
    String rawJson, {
    bool replaceAll = true,
    bool vaultUninstalled = true,
    bool excludeUninstalled = false,
  }) async {
    try {
      final sanitized = rawJson.trim().replaceFirst(RegExp(r'^\uFEFF'), '');
      final decoded = jsonDecode(sanitized);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }

      final List<dynamic>? appsList = decoded['managedApps'] as List<dynamic>?;
      final List<dynamic>? schedulesList =
          decoded['schedules'] as List<dynamic>?;
      final List<dynamic>? templatesList =
          decoded['ruleTemplates'] as List<dynamic>?;

      if (appsList == null && schedulesList == null && templatesList == null) {
        return null;
      }
      final importedApps = appsList != null
          ? appsList
                .map(
                  (e) =>
                      ManagedApp.fromJson(Map<String, dynamic>.from(e as Map)),
                )
                .toList()
          : <ManagedApp>[];

      final importedSchedules = schedulesList != null
          ? schedulesList
                .map(
                  (e) => ScheduleRule.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList()
          : <ScheduleRule>[];

      final importedTemplates = templatesList != null
          ? templatesList
                .map(
                  (e) => RuleTemplate.fromJson(
                    Map<String, dynamic>.from(e as Map),
                  ),
                )
                .toList()
          : <RuleTemplate>[];

      // Handle uninstalled apps:
      final installed = await _platformService.getInstalledApplications();
      final installedPkgs = installed
          .map((a) => a.packageName.toLowerCase())
          .toSet();

      bool isMissing(ManagedApp a) =>
          installed.isNotEmpty &&
          !installedPkgs.contains(a.packageName.toLowerCase());
      ImportReportApp summarize(ManagedApp a) => ImportReportApp(
        app: a,
        ruleCount: importedSchedules.where((r) => r.appId == a.id).length,
      );
      final report = ImportReport(
        imported: [
          for (final a in importedApps)
            if (!isMissing(a) || (!excludeUninstalled && !vaultUninstalled))
              summarize(a),
        ],
        waiting: [
          if (!excludeUninstalled && vaultUninstalled)
            for (final a in importedApps)
              if (isMissing(a)) summarize(a),
        ],
        skipped: [
          if (excludeUninstalled)
            for (final a in importedApps)
              if (isMissing(a)) summarize(a),
        ],
        savedRules: [for (final t in importedTemplates) t.name],
      );

      if (installed.isNotEmpty) {
        if (excludeUninstalled) {
          // Exclude uninstalled apps and their rules completely
          importedApps.removeWhere(
            (a) => !installedPkgs.contains(a.packageName.toLowerCase()),
          );
          final remainingAppIds = importedApps.map((a) => a.id).toSet();
          importedSchedules.removeWhere(
            (r) => !remainingAppIds.contains(r.appId),
          );
        } else if (vaultUninstalled) {
          // Keep in vault & auto-apply when installed: mark isDormantVault: true so they are not shown on Rules page
          for (int i = 0; i < importedApps.length; i++) {
            final a = importedApps[i];
            if (!installedPkgs.contains(a.packageName.toLowerCase())) {
              importedApps[i] = a.copyWith(isDormantVault: true);
            }
          }
        }
      }

      if (replaceAll) {
        await _changeNativeGlobal(action: 'end');
        _managedApps = importedApps;
        _schedules = importedSchedules;
        if (importedTemplates.isNotEmpty) {
          _ruleTemplates = importedTemplates;
        }
        _overrides.clear();
      } else {
        final appIdRemap = <String, String>{};
        for (final app in importedApps) {
          final existing = _managedApps
              .where(
                (a) =>
                    a.id == app.id ||
                    a.packageName.toLowerCase() ==
                        app.packageName.toLowerCase(),
              )
              .firstOrNull;
          if (existing == null) {
            _managedApps.add(app);
          } else {
            appIdRemap[app.id] = existing.id;
          }
        }
        for (final rule in importedSchedules) {
          if (!_schedules.any((r) => r.id == rule.id)) {
            _schedules.add(
              rule.copyWith(appId: appIdRemap[rule.appId] ?? rule.appId),
            );
          }
        }
        for (final tmpl in importedTemplates) {
          if (!_ruleTemplates.any(
            (t) =>
                t.id == tmpl.id ||
                t.matchesConfiguration(
                  targetMode: tmpl.mode,
                  targetStartTime: tmpl.startTime,
                  targetEndTime: tmpl.endTime,
                  targetDaysOfWeek: tmpl.daysOfWeek,
                ),
          )) {
            _ruleTemplates.add(tmpl);
          }
        }
      }

      for (final rule in _schedules) {
        _promoteHistoryApp(rule.appId);
      }

      // Migrate the legacy default name when it is present.
      _ensureDefaultTemplate();

      if (decoded.containsKey('unmanagedAppsUntouched')) {
        _unmanagedAppsUntouched =
            decoded['unmanagedAppsUntouched'] as bool? ?? true;
      }
      if (decoded.containsKey('vipEmergencyBypass')) {
        _vipEmergencyBypass = decoded['vipEmergencyBypass'] as bool? ?? true;
      }
      if (decoded.containsKey('defaultScheduleMode')) {
        final mode = decoded['defaultScheduleMode'] as String?;
        if (mode == 'allow' || mode == 'block') {
          _defaultScheduleMode = mode!;
        }
      }
      if (decoded.containsKey('use24HourFormat')) {
        _use24HourFormat = decoded['use24HourFormat'] as bool? ?? false;
      }
      final rawOvernightStart = decoded['overnightStartMinutes'];
      final rawOvernightEnd = decoded['overnightEndMinutes'];
      if (rawOvernightStart is num && rawOvernightEnd is num) {
        final s = rawOvernightStart.toInt();
        final e = rawOvernightEnd.toInt();
        if (s >= 0 &&
            s < 24 * 60 &&
            e >= 0 &&
            e < 24 * 60 &&
            isValidOvernightGap(s, e)) {
          _overnightStartMinutes = s;
          _overnightEndMinutes = e;
          final prefs = await SharedPreferences.getInstance();
          await prefs.setInt(prefOvernightStartMinutesKey, s);
          await prefs.setInt(prefOvernightEndMinutesKey, e);
        }
      }

      await _persist();
      return report;
    } catch (e) {
      debugPrint('Failed to parse and import .notiflow JSON: $e');
      return null;
    }
  }

  /// Applies a curated focus preset and hydrates icons/display names from installed apps.
  Future<void> applyPreset(RulePreset preset, {bool replaceAll = false}) async {
    Map<String, DiscoveredAppInfo> installedMap = {};
    try {
      final installed = await _platformService.getInstalledApplications();
      installedMap = {
        for (final a in installed) a.packageName.toLowerCase(): a,
      };
    } catch (_) {}

    ManagedApp hydratePresetApp(ManagedApp app) {
      final discovered = installedMap[app.packageName.toLowerCase()];
      if (discovered == null) return app;
      return app.copyWith(
        packageName: discovered.packageName,
        displayName: discovered.displayName.isNotEmpty
            ? discovered.displayName
            : app.displayName,
        iconBytes: discovered.iconBytes ?? app.iconBytes,
      );
    }

    if (replaceAll) {
      await _changeNativeGlobal(action: 'end');
      _managedApps = preset.apps.map(hydratePresetApp).toList();
      _schedules = List.from(preset.schedules);
      _overrides.clear();
    } else {
      final appIdRemap = <String, String>{};
      for (final rawApp in preset.apps) {
        final app = hydratePresetApp(rawApp);
        final existingIndex = _managedApps.indexWhere(
          (a) => a.packageName.toLowerCase() == app.packageName.toLowerCase(),
        );
        if (existingIndex >= 0) {
          final existing = _managedApps[existingIndex];
          appIdRemap[rawApp.id] = existing.id;
          _managedApps[existingIndex] = existing.copyWith(
            enabled: true,
            isHistoryOnly: false,
            isDormantVault: false,
            iconBytes: existing.iconBytes ?? app.iconBytes,
          );
        } else {
          _managedApps.add(app);
        }
      }
      for (final schedule in preset.schedules) {
        final mappedAppId = appIdRemap[schedule.appId] ?? schedule.appId;
        final mappedSchedule = mappedAppId != schedule.appId
            ? schedule.copyWith(appId: mappedAppId)
            : schedule;
        if (!_schedules.any((s) => s.id == mappedSchedule.id)) {
          _schedules.add(mappedSchedule);
        }
      }
    }
    await _persist();
  }

  Future<void> _persist() => _serializeConfigurationWrite(_persistUnlocked);

  Future<void> _writeConfigurationPrefsUnlocked(SharedPreferences prefs) async {
    await _discardLegacySenderRules(prefs);

    final previousManagedApps = prefs.getString(_keyManagedApps);
    final previousSchedules = prefs.getString(_keySchedules);
    final previousTemplates = prefs.getString(_keyRuleTemplates);
    final previousOverrides = prefs.getString(_keyOverrides);
    final previousVipState = prefs.getString(_keyVipState);

    final appsJson = jsonEncode(_managedApps.map((a) => a.toJson()).toList());
    final rulesJson = jsonEncode(_schedules.map((r) => r.toJson()).toList());
    final templatesJson = jsonEncode(
      _ruleTemplates.map((t) => t.toJson()).toList(),
    );
    final overridesJson = jsonEncode(
      _overrides.values
          .where(
            (o) =>
                _quickMutePlatform == null ||
                !_nativeGlobalsInitialized ||
                !_globalOverrideKeys.contains(o.appId),
          )
          .map((o) => o.toJson())
          .toList(),
    );
    final vipJson = _encodeVipState(_globalVips);

    var stage = 0;
    try {
      if (!await prefs.setString(_keyManagedApps, appsJson)) {
        throw StateError('Could not save managed apps.');
      }
      stage = 1;
      if (!await prefs.setString(_keySchedules, rulesJson)) {
        throw StateError('Could not save schedule rules.');
      }
      stage = 2;
      if (!await prefs.setString(_keyRuleTemplates, templatesJson)) {
        throw StateError('Could not save rule templates.');
      }
      stage = 3;
      if (!await prefs.setString(_keyOverrides, overridesJson)) {
        throw StateError('Could not save temporary overrides.');
      }
      stage = 4;
      if (!await prefs.setString(_keyVipState, vipJson)) {
        throw StateError('Could not save VIP data.');
      }
    } catch (_) {
      try {
        if (stage >= 4) {
          await _restoreOptionalPrefString(
            prefs,
            _keyOverrides,
            previousOverrides,
          );
        }
        if (stage >= 3) {
          await _restoreOptionalPrefString(
            prefs,
            _keyRuleTemplates,
            previousTemplates,
          );
        }
        if (stage >= 2) {
          await _restoreOptionalPrefString(
            prefs,
            _keySchedules,
            previousSchedules,
          );
        }
        if (stage >= 1) {
          await _restoreOptionalPrefString(
            prefs,
            _keyManagedApps,
            previousManagedApps,
          );
        }
        await _restoreOptionalPrefString(prefs, _keyVipState, previousVipState);
      } catch (rollbackError) {
        debugPrint(
          'Could not roll back partial configuration write: $rollbackError',
        );
      }
      rethrow;
    }
  }

  Future<void> _persistUnlocked() async {
    final prefs = await SharedPreferences.getInstance();
    await _writeConfigurationPrefsUnlocked(prefs);

    notifyListeners();
    try {
      await _syncToNativeUnlocked();
    } catch (error) {
      throw NativeSyncException(error);
    }
  }

  Future<void> _syncToNative({List<GlobalVip>? globalVips}) =>
      _serializeConfigurationWrite(
        () => _syncToNativeUnlocked(globalVips: globalVips),
      );

  Future<void> _syncToNativeUnlocked({List<GlobalVip>? globalVips}) async {
    final platform = _platformService;
    if (platform is AndroidNotificationPlatform) {
      await platform.syncSchedules(
        managedApps: _managedApps.where((a) => !a.isDormantVault).toList(),
        schedules: _schedules,
        overrides: _overrides.values.toList(),
        unmanagedAppsUntouched: _unmanagedAppsUntouched,
        vipEmergencyBypass: _vipEmergencyBypass,
        globalVips: globalVips ?? _globalVips,
      );
    } else {
      await platform.syncSchedules(
        managedApps: _managedApps.where((a) => !a.isDormantVault).toList(),
        schedules: _schedules,
        overrides: _overrides.values.toList(),
        unmanagedAppsUntouched: _unmanagedAppsUntouched,
        vipEmergencyBypass: _vipEmergencyBypass,
      );
    }
    await refreshGlobalOverrides();
  }

  @override
  void dispose() {
    _disposed = true;
    ++_globalRequest;
    _quickMutePlatform?.removeGlobalOverridesListener(
      _onGlobalOverridesUpdated,
    );
    super.dispose();
  }
}
