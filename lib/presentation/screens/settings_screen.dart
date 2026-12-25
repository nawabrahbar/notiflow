import 'package:flutter/material.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/app_rating_controller.dart';
import '../../data/services/app_update_controller.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../domain/engine/app_category.dart';
import '../../domain/engine/overnight_schedule.dart';
import '../../domain/models/rule_template.dart';
import '../../domain/models/activity_filters.dart';
import '../../domain/models/schedule_rule.dart';
import '../../domain/models/sender_rule.dart';
import '../../main.dart' show themeModeNotifier, updateAppThemeMode;
import '../../platform/android_notification_platform.dart';
import '../../platform/notification_platform_interface.dart';
import '../../platform/platform_factory.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/stitch_header.dart';
import '../widgets/stitch_switch.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_category_editor_sheet.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_update_notice.dart';
import '../widgets/bottom_sheet_constraints.dart';
import '../widgets/import_summary_sheet.dart';
import '../widgets/selective_backup_dialogs.dart';
import '../widgets/sheet_elements.dart';
import '../widgets/whats_new_sheet.dart';
import 'import_rules_screen.dart';
import 'main_navigation_shell.dart';
import 'schedule_editor_screen.dart';

/// Top-level categories shown on [SettingsScreen].
enum SettingsCategory {
  savedRules,
  appCategories,
  notifications,
  appearance,
  backupAndData,
  privacy,
  about,
}

/// Settings screen matching Botanical Sanctuary & Botanical Nocturne specifications.
/// Responsive across Phone & Portrait Tablet (<900dp, Hub -> Sub-Pages) and
/// Wide Tablet (>=900dp, Master-Detail Split View).
/// Features:
/// - Engine & Background Services (Focus Shield & notification access)
/// - Saved Rules (reusable schedule templates)
/// - App Categories (add, edit, delete custom and built-in categories)
/// - Notifications & Behavior (Triage preferences, 12h/24h toggle, Catch-up Digest, Overnight Quick Mute, Weekly Insights)
/// - Backup & Data (.notiflow export/import, Dormant Vault, Danger Zone reset)
/// - Privacy & Security (On-device storage, zero telemetry, security audit)
/// - About & Updates (What's new, Rate Notiflow, privacy policy, updates, licenses)
class SettingsScreen extends StatefulWidget {
  final ScheduleRepository repository;
  final bool showBackButton;
  final ValueChanged<WhatsNewDestination>? onWhatsNewDestination;
  final AppUpdateController? updateController;
  final AppRatingController? ratingController;
  final SettingsCategory initialCategory;
  final bool openInitialCategory;
  final ValueNotifier<int>? scrollToOvernightTrigger;

  const SettingsScreen({
    super.key,
    required this.repository,
    this.showBackButton = false,
    this.onWhatsNewDestination,
    this.updateController,
    this.ratingController,
    this.initialCategory = SettingsCategory.savedRules,
    this.openInitialCategory = false,
    this.scrollToOvernightTrigger,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsStateNotifier extends ChangeNotifier {
  void notify() => notifyListeners();
}

class _SettingsScreenState extends State<SettingsScreen>
    with WidgetsBindingObserver {
  late final NotificationPlatformInterface _platform;
  bool _isAccessGranted = false;
  late final AppUpdateController _updates;
  late final AppRatingController _rating;
  late SettingsCategory _selectedCategory;
  final _SettingsStateNotifier _stateNotifier = _SettingsStateNotifier();
  bool get _isCheckingUpdate =>
      _updates.busy ||
      (_updates.error == null &&
          (_updates.status == AppUpdateStatus.downloading ||
              _updates.status == AppUpdateStatus.installing));
  bool _isWhatsNewOpen = false;
  bool _isOpeningStore = false;
  bool _isResetting = false;
  bool _isSavingTheme = false;
  Future<void>? _themeUpdate;
  String? _themeError;
  ThemeMode? _failedTheme;
  bool _isSavingAnimations = false;
  Future<void>? _animationsUpdate;
  String? _animationsError;
  bool? _failedAnimationsValue;
  late final Future<void> _versionLoading;
  DigestNotificationSettings? _digestSettings;
  int _overnightStartMinutes = defaultOvernightStartMinutes;
  int _overnightEndMinutes = defaultOvernightEndMinutes;
  final GlobalKey _overnightCardSplitKey = GlobalKey();
  final GlobalKey _overnightCardSubPageKey = GlobalKey();
  bool _notificationsSubPageOpen = false;
  bool _lastLayoutWasSplit = false;
  bool? _insightsEnabled;
  bool _insightsBusy = false;
  bool _insightsLoadFailed = false;
  int _insightsRevision = 0;
  bool? _sensitiveContentProtectionEnabled;
  bool _sensitiveContentProtectionBusy = false;
  bool _sensitiveContentProtectionLoadFailed = false;
  int _sensitiveContentProtectionRevision = 0;
  ({String version, String buildNumber})? _installedVersion;
  String? _versionError;

  @override
  void initState() {
    super.initState();
    _selectedCategory = widget.initialCategory;
    _updates = widget.updateController ?? AppUpdateController();
    _updates.addListener(_onUpdateChanged);
    _rating = widget.ratingController ?? AppRatingController();
    widget.scrollToOvernightTrigger?.addListener(_onScrollToOvernightTriggered);
    WidgetsBinding.instance.addObserver(this);
    _platform = PlatformFactory.createPlatformService();
    _checkStatus();
    _loadOvernightTimes();
    _loadInsightsSettings();
    _loadSensitiveContentProtection();
    _versionLoading = _loadAppVersion();
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scrollToOvernightTrigger != widget.scrollToOvernightTrigger) {
      oldWidget.scrollToOvernightTrigger?.removeListener(
        _onScrollToOvernightTriggered,
      );
      widget.scrollToOvernightTrigger?.addListener(
        _onScrollToOvernightTriggered,
      );
    }
  }

  @override
  void dispose() {
    widget.scrollToOvernightTrigger?.removeListener(
      _onScrollToOvernightTriggered,
    );
    _updates.removeListener(_onUpdateChanged);
    if (widget.updateController == null) _updates.dispose();
    _stateNotifier.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _mutateState(VoidCallback fn) {
    setState(fn);
    _stateNotifier.notify();
  }

  void _onUpdateChanged() {
    if (mounted) _mutateState(() {});
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _checkStatus();
      _loadOvernightTimes();
      _loadInsightsSettings();
      _loadSensitiveContentProtection();
    }
  }

  Future<void> _checkStatus() async {
    final granted = await _platform.isNotificationAccessGranted();
    final digest = await AndroidNotificationPlatform.fetchDigestSettings();
    if (mounted) {
      _mutateState(() {
        _isAccessGranted = granted;
        _digestSettings = digest;
      });
    }
  }

  Future<void> _loadAppVersion() async {
    try {
      final version = await AndroidNotificationPlatform.fetchAppVersion();
      if (!mounted) return;
      _mutateState(() {
        _installedVersion = version;
        _versionError = null;
      });
    } on Exception catch (error) {
      debugPrint('Could not load installed app version: $error');
      if (mounted) _mutateState(() => _versionError = 'Version unavailable');
    }
  }

  String get _versionLabel {
    final installed = _installedVersion;
    return installed == null
        ? _versionError ?? 'Loading version...'
        : 'v${installed.version}';
  }

  void _openActivity(BuildContext ctx, {required bool popSubPage}) {
    final shell = MainNavigationShell.of(context);
    if (popSubPage && Navigator.of(ctx).canPop()) {
      Navigator.of(ctx).pop();
    }
    if (shell != null) {
      shell.openAllActivity();
    } else {
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => MainNavigationShell(
            repository: widget.repository,
            initialIndex: MainNavigationShell.activityTab,
          ),
        ),
      );
    }
  }

  Future<void> _openWhatsNew(
    BuildContext ctx, {
    bool popSubPage = false,
  }) async {
    if (_isWhatsNewOpen) return;
    _isWhatsNewOpen = true;
    WhatsNewDestination? destination;
    try {
      await _versionLoading;
      if (!ctx.mounted) return;
      destination = await showWhatsNewSheet(
        ctx,
        version: _installedVersion?.version,
      );
    } finally {
      _isWhatsNewOpen = false;
    }
    if (!ctx.mounted || destination == null) return;
    final navigate = widget.onWhatsNewDestination;
    if (navigate != null) {
      if (popSubPage && Navigator.of(ctx).canPop()) {
        Navigator.of(ctx).pop();
      }
      navigate(destination);
      return;
    }
    final tab = switch (destination) {
      WhatsNewDestination.history ||
      WhatsNewDestination.digest => MainNavigationShell.activityTab,
      WhatsNewDestination.rules => MainNavigationShell.rulesTab,
      WhatsNewDestination.dashboard => MainNavigationShell.dashboardTab,
    };
    if (popSubPage && Navigator.of(ctx).canPop()) {
      Navigator.of(ctx).pop();
    }
    if (!mounted) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MainNavigationShell(
          repository: widget.repository,
          initialIndex: tab,
          initialWhatsNewDestination: destination,
        ),
      ),
    );
  }

  Future<void> _rateApp(BuildContext ctx) async {
    if (_isOpeningStore) return;
    _isOpeningStore = true;
    try {
      await _rating.openStoreForRating();
    } on Exception catch (error) {
      debugPrint('Could not open Google Play: $error');
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Could not open Google Play.',
          type: AppToastType.warning,
        );
      }
    } finally {
      _isOpeningStore = false;
    }
  }

  Future<void> _setDigestEnabled(bool enabled) async {
    final current = _digestSettings;
    if (current == null) return;
    _mutateState(() {
      _digestSettings = current.copyWith(enabled: enabled);
    });
    await AndroidNotificationPlatform.setDigestEnabled(enabled);
    if (enabled && !current.permissionGranted) {
      await AndroidNotificationPlatform.requestNotificationPermission();
    }
    await _checkStatus();
  }

  Future<void> _setWeeklyInsightsEnabled(bool enabled) async {
    final current = _digestSettings;
    if (current == null) return;
    _mutateState(() {
      _digestSettings = current.copyWith(weeklyInsightsEnabled: enabled);
    });
    await AndroidNotificationPlatform.setWeeklyInsightsEnabled(enabled);
    if (enabled && !current.permissionGranted) {
      await AndroidNotificationPlatform.requestNotificationPermission();
    }
    await _checkStatus();
  }

  Future<void> _setDigestOnlyIfImportant(bool onlyIfImportant) async {
    final current = _digestSettings;
    if (current == null) return;
    _mutateState(() {
      _digestSettings = current.copyWith(onlyIfImportant: onlyIfImportant);
    });
    await AndroidNotificationPlatform.saveDigestSettings(
      onlyIfImportant: onlyIfImportant,
    );
    await _checkStatus();
  }

  bool _areDigestTimesValid(int morningMinutes, int eveningMinutes) {
    final diff = (morningMinutes - eveningMinutes).abs();
    final circular = diff < 1440 - diff ? diff : 1440 - diff;
    return circular >= 60;
  }

  Future<void> _resetDigestTimes() async {
    final current = _digestSettings;
    if (current == null) return;
    const nextMorning = DigestNotificationSettings.defaultMorningMinutes;
    const nextEvening = DigestNotificationSettings.defaultEveningMinutes;
    if (current.morningMinutes == nextMorning &&
        current.eveningMinutes == nextEvening) {
      return;
    }
    _mutateState(() {
      _digestSettings = current.copyWith(
        morningMinutes: nextMorning,
        eveningMinutes: nextEvening,
      );
    });
    await AndroidNotificationPlatform.setDigestTimes(
      morningMinutes: nextMorning,
      eveningMinutes: nextEvening,
    );
    await _checkStatus();
  }

  Future<void> _pickDigestTime(
    BuildContext ctx, {
    required bool isMorning,
  }) async {
    final current = _digestSettings;
    if (current == null) return;
    final currentMinutes = isMorning
        ? current.morningMinutes
        : current.eveningMinutes;
    final picked = await showTimePicker(
      context: ctx,
      initialTime: TimeOfDay(
        hour: currentMinutes ~/ 60,
        minute: currentMinutes % 60,
      ),
      builder: (pickerContext, child) => MediaQuery(
        data: MediaQuery.of(pickerContext)
            .copyWith(alwaysUse24HourFormat: widget.repository.use24HourFormat),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    final pickedMinutes = picked.hour * 60 + picked.minute;
    final nextMorning = isMorning ? pickedMinutes : current.morningMinutes;
    final nextEvening = isMorning ? current.eveningMinutes : pickedMinutes;
    if (!_areDigestTimesValid(nextMorning, nextEvening)) {
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Choose times at least 1 hour apart.',
          type: AppToastType.warning,
        );
      }
      return;
    }
    _mutateState(() {
      _digestSettings = current.copyWith(
        morningMinutes: nextMorning,
        eveningMinutes: nextEvening,
      );
    });
    await AndroidNotificationPlatform.setDigestTimes(
      morningMinutes: nextMorning,
      eveningMinutes: nextEvening,
    );
    await _checkStatus();
  }

  String _formatMinutes(int minutes) {
    final normalized = ((minutes % 1440) + 1440) % 1440;
    return widget.repository.formatTime(
      TimeOfDayValue(hour: normalized ~/ 60, minute: normalized % 60),
    );
  }

  String _digestSummaryLabel(int minutes) {
    final hour = (((minutes % 1440) + 1440) % 1440) ~/ 60;
    if (hour >= 5 && hour < 12) return 'Morning';
    if (hour >= 12 && hour < 17) return 'Afternoon';
    if (hour >= 17 && hour < 22) return 'Evening';
    return 'Night';
  }

  IconData _digestSummaryIcon(int minutes) {
    final hour = (((minutes % 1440) + 1440) % 1440) ~/ 60;
    return hour >= 5 && hour < 17
        ? Icons.wb_sunny_outlined
        : Icons.nights_stay_outlined;
  }

  Future<void> _allowDigestNotifications() async {
    await AndroidNotificationPlatform.requestNotificationPermission();
    await _checkStatus();
  }

  Future<void> _loadOvernightTimes() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final start =
          prefs.getInt(prefOvernightStartMinutesKey) ??
          defaultOvernightStartMinutes;
      final end =
          prefs.getInt(prefOvernightEndMinutesKey) ??
          defaultOvernightEndMinutes;
      if (!mounted) return;
      _mutateState(() {
        _overnightStartMinutes = start;
        _overnightEndMinutes = end;
      });
    } catch (error) {
      debugPrint('Could not load overnight Quick Mute times: $error');
    }
  }

  Future<void> _saveOvernightTimes(int startMinutes, int endMinutes) async {
    _mutateState(() {
      _overnightStartMinutes = startMinutes;
      _overnightEndMinutes = endMinutes;
    });
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(prefOvernightStartMinutesKey, startMinutes);
      await prefs.setInt(prefOvernightEndMinutesKey, endMinutes);
    } catch (error) {
      debugPrint('Could not save overnight Quick Mute times: $error');
    }
  }

  Future<void> _resetOvernightTimes() async {
    if (_overnightStartMinutes == defaultOvernightStartMinutes &&
        _overnightEndMinutes == defaultOvernightEndMinutes) {
      return;
    }
    await _saveOvernightTimes(
      defaultOvernightStartMinutes,
      defaultOvernightEndMinutes,
    );
  }

  Future<void> _pickOvernightTime(
    BuildContext ctx, {
    required bool isStart,
  }) async {
    final currentMinutes = isStart
        ? _overnightStartMinutes
        : _overnightEndMinutes;
    final picked = await showTimePicker(
      context: ctx,
      initialTime: TimeOfDay(
        hour: currentMinutes ~/ 60,
        minute: currentMinutes % 60,
      ),
      builder: (pickerContext, child) => MediaQuery(
        data: MediaQuery.of(pickerContext)
            .copyWith(alwaysUse24HourFormat: widget.repository.use24HourFormat),
        child: child!,
      ),
    );
    if (picked == null || !mounted) return;
    final pickedMinutes = picked.hour * 60 + picked.minute;
    final nextStart = isStart ? pickedMinutes : _overnightStartMinutes;
    final nextEnd = isStart ? _overnightEndMinutes : pickedMinutes;
    if (!isValidOvernightGap(nextStart, nextEnd)) {
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Choose times at least 1 hour apart.',
          type: AppToastType.warning,
        );
      }
      return;
    }
    await _saveOvernightTimes(nextStart, nextEnd);
  }

  void _onScrollToOvernightTriggered() {
    if (!mounted) return;
    final isSplit = _lastLayoutWasSplit;
    if (isSplit) {
      if (_selectedCategory != SettingsCategory.notifications) {
        _mutateState(() => _selectedCategory = SettingsCategory.notifications);
      }
      _scrollToOvernightCard(isSplit: true);
    } else {
      if (!_notificationsSubPageOpen) {
        _openCategoryPage(context, SettingsCategory.notifications);
      }
      _scrollToOvernightCard(isSplit: false);
    }
  }

  void _scrollToOvernightCard({required bool isSplit}) {
    final targetKey = isSplit
        ? _overnightCardSplitKey
        : _overnightCardSubPageKey;

    void tryEnsureVisible({required bool retryOnce}) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        final targetContext = targetKey.currentContext;
        if (targetContext != null && targetContext.mounted) {
          Scrollable.ensureVisible(
            targetContext,
            duration: const Duration(milliseconds: 300),
            curve: Curves.easeOutCubic,
            alignment: 0.2,
          );
        } else if (retryOnce) {
          tryEnsureVisible(retryOnce: false);
        }
      });
    }

    tryEnsureVisible(retryOnce: true);
  }

  Future<void> _loadInsightsSettings() async {
    if (_insightsBusy) return;
    final revision = ++_insightsRevision;
    try {
      final insights = await AndroidNotificationPlatform.fetchInsights();
      if (!mounted || revision != _insightsRevision) return;
      _mutateState(() {
        _insightsEnabled = insights.enabled;
        _insightsLoadFailed = false;
      });
    } catch (error) {
      debugPrint('Could not load Insights settings: $error');
      if (mounted && revision == _insightsRevision) {
        _mutateState(() {
          _insightsEnabled = null;
          _insightsLoadFailed = true;
        });
      }
    }
  }

  Future<void> _setInsightsEnabled(BuildContext ctx, bool enabled) async {
    if (_insightsBusy) return;
    _insightsRevision++;
    _mutateState(() => _insightsBusy = true);
    try {
      await AndroidNotificationPlatform.setInsightsEnabled(enabled);
      if (mounted) _mutateState(() => _insightsEnabled = enabled);
    } catch (error) {
      debugPrint('Could not change Insights collection: $error');
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Could not change Insights collection.',
          type: AppToastType.warning,
        );
      }
    } finally {
      if (mounted) _mutateState(() => _insightsBusy = false);
    }
  }

  Future<void> _loadSensitiveContentProtection() async {
    if (_sensitiveContentProtectionBusy) return;
    final revision = ++_sensitiveContentProtectionRevision;
    try {
      final enabled =
          await AndroidNotificationPlatform
              .getSensitiveContentProtectionEnabled();
      if (!mounted || revision != _sensitiveContentProtectionRevision) return;
      _mutateState(() {
        _sensitiveContentProtectionEnabled = enabled;
        _sensitiveContentProtectionLoadFailed = false;
      });
    } catch (error) {
      debugPrint('Could not load sensitive-content protection: $error');
      if (mounted && revision == _sensitiveContentProtectionRevision) {
        _mutateState(() {
          _sensitiveContentProtectionEnabled = null;
          _sensitiveContentProtectionLoadFailed = true;
        });
      }
    }
  }

  Future<void> _onSensitiveContentProtectionChanged(
    BuildContext ctx,
    bool enabled,
  ) async {
    if (_sensitiveContentProtectionBusy) return;
    if (!enabled) {
      final confirmed = await showDialog<bool>(
        context: ctx,
        builder: (dialogCtx) => AppConfirmationDialog(
          title: 'Turn off sensitive-content protection?',
          message:
              'Future OTPs, passwords, and payment details will be saved as plain text in Activity and backups. Previously hidden records cannot be restored.',
          icon: Icons.warning_amber_rounded,
          destructive: true,
          confirmLabel: 'Turn Off',
          onCancel: () => Navigator.pop(dialogCtx, false),
          onConfirm: () => Navigator.pop(dialogCtx, true),
        ),
      );
      if (confirmed != true || !mounted || _sensitiveContentProtectionBusy) {
        return;
      }
    }
    _sensitiveContentProtectionRevision++;
    _mutateState(() => _sensitiveContentProtectionBusy = true);
    try {
      await AndroidNotificationPlatform.setSensitiveContentProtectionEnabled(
        enabled,
      );
      if (mounted) {
        _mutateState(() {
          _sensitiveContentProtectionEnabled = enabled;
          _sensitiveContentProtectionLoadFailed = false;
        });
      }
    } catch (error) {
      debugPrint('Could not update sensitive-content protection: $error');
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Could not update sensitive-content protection.',
          type: AppToastType.warning,
        );
      }
    } finally {
      if (mounted) {
        _mutateState(() => _sensitiveContentProtectionBusy = false);
      }
    }
  }

  Future<void> _clearInsights(BuildContext ctx) async {
    final confirmed = await showDialog<bool>(
      context: ctx,
      builder: (dialogCtx) => AppConfirmationDialog(
        title: 'Clear Insights data?',
        message: 'This removes saved Insights counts. Activity details and settings will remain.',
        confirmLabel: 'Clear counts',
        destructive: true,
        onCancel: () => Navigator.pop(dialogCtx, false),
        onConfirm: () => Navigator.pop(dialogCtx, true),
      ),
    );
    if (confirmed != true || !mounted || _insightsBusy) return;
    _mutateState(() => _insightsBusy = true);
    try {
      await AndroidNotificationPlatform.clearInsights();
    } catch (error) {
      debugPrint('Could not clear Insights: $error');
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Could not clear Insights data.',
          type: AppToastType.warning,
        );
      }
    } finally {
      if (mounted) _mutateState(() => _insightsBusy = false);
    }
  }

  Future<void> _openSettings() async {
    await _platform.openNotificationAccessSettings();
  }

  Future<void> _exportBackup(BuildContext ctx) async {
    try {
      final selection = await showBackupExportDialog(ctx);
      if (!mounted || selection == null) return;
      final savedFile = await widget.repository.exportSelectiveBackupToFile(
        selection,
      );
      if (!ctx.mounted || savedFile == null || savedFile.isEmpty) return;
      AppToast.show(ctx, message: 'Backup saved to: $savedFile');
    } catch (e) {
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Failed to export backup file: $e',
          type: AppToastType.error,
        );
      }
    }
  }

  bool _isImporting = false;

  Future<void> _importBackupFile(BuildContext ctx) async {
    if (_isImporting) return;
    _isImporting = true;
    try {
      final restored = await restoreBackupFromFile(ctx, widget.repository);
      if (restored && mounted) _mutateState(() {});
    } finally {
      _isImporting = false;
    }
  }

  Future<void> _handleCheckForUpdate(BuildContext ctx) async {
    if (_isCheckingUpdate) return;
    if (_updates.status == AppUpdateStatus.available ||
        _updates.status == AppUpdateStatus.downloaded) {
      await _updates.act();
      return;
    }
    await _updates.check(force: true);
    if (!ctx.mounted) return;
    if (_updates.status == AppUpdateStatus.upToDate) {
      final installed = _installedVersion;
      AppToast.show(
        ctx,
        message: installed == null
            ? 'Notiflow is up to date.'
            : 'Notiflow is up to date (v${installed.version}).',
      );
    } else if (_updates.status == AppUpdateStatus.unavailable) {
      AppToast.show(
        ctx,
        message: 'Unable to check for updates. Please try again later.',
        type: AppToastType.warning,
      );
    }
  }

  void _showResetDialog(BuildContext ctx, {bool popOnSuccess = false}) {
    showDialog<void>(
      context: ctx,
      builder: (dialogCtx) => AppConfirmationDialog(
        title: 'Reset All?',
        message:
            'This permanently deletes:\n\n'
            '\u2022 APPS\n'
            '\u2022 SCHEDULES\n'
            '\u2022 SAVED RULES\n'
            '\u2022 CUSTOM APP CATEGORIES AND MANUAL ASSIGNMENTS\n'
            '\u2022 OVERRIDES\n'
            '\u2022 ACTIVITY\n'
            '\u2022 DIGEST\n'
            '\u2022 INSIGHTS\n\n'
            'Built-in app categories and settings return to their defaults. Android permissions and exported backups are not affected.',
        icon: Icons.warning_amber_rounded,
        destructive: true,
        confirmLabel: 'Reset All',
        onCancel: () => Navigator.of(dialogCtx).pop(),
        onConfirm: () async {
          Navigator.of(dialogCtx).pop();
          if (!mounted) return;
          _mutateState(() => _isResetting = true);
          _insightsRevision++;
          _sensitiveContentProtectionRevision++;
          var succeeded = false;
          try {
            await _themeUpdate;
            await _animationsUpdate;
            await AndroidNotificationPlatform.resetAllData();
            themeModeNotifier.value = ThemeMode.system;
            activityFilters.value = ActivityFilters();
            await widget.repository.resetAllData();
            loadPresentationAnimations(await SharedPreferences.getInstance());
            _themeError = null;
            _failedTheme = null;
            _animationsError = null;
            _failedAnimationsValue = null;
            _updates.resetReminder();
            succeeded = true;
          } catch (error, stackTrace) {
            debugPrint('Could not reset all data: $error\n$stackTrace');
            try {
              final preferences = await SharedPreferences.getInstance();
              await preferences.reload();
              loadPresentationAnimations(preferences);
            } catch (refreshError, refreshStack) {
              debugPrint(
                'Could not refresh animation preference after reset: '
                '$refreshError\n$refreshStack',
              );
            }
            if (ctx.mounted) {
              AppToast.show(
                ctx,
                message: 'Reset could not finish. Some data may already be cleared. Please try again.',
                type: AppToastType.warning,
              );
            }
          } finally {
            if (mounted) {
              await _checkStatus();
              await _loadOvernightTimes();
              await _loadInsightsSettings();
              await _loadSensitiveContentProtection();
              if (mounted) _mutateState(() => _isResetting = false);
            }
          }
          if (!succeeded || !ctx.mounted) return;
          AppToast.show(
            ctx,
            message: 'App data cleared and settings reset.',
            type: AppToastType.warning,
          );
          if (popOnSuccess && Navigator.of(ctx).canPop()) {
            Navigator.of(ctx).pop();
          }
        },
      ),
    );
  }

  void _showPrivacyAuditDialog(BuildContext ctx, bool isDark) {
    final bg = isDark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow;
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final primary = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final onPrimary = isDark ? AppTheme.darkOnPrimary : AppTheme.lightOnPrimary;

    showModalBottomSheet(
      context: ctx,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: bottomSheetConstraints(ctx),
      backgroundColor: bg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.verified_user_rounded, color: primary, size: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Local Privacy & Security Audit',
                      style: GoogleFonts.newsreader(
                        fontSize: 20,
                        fontWeight: FontWeight.w600,
                        color: textMain,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Text(
                '• 0 external network packets transmitted (ZERO INTERNET permission).\n'
                '• New recorded notifications are checked locally for likely sensitive content and hidden when detected. Detection cannot catch everything.\n'
                '• Existing Activity and imported backups are not changed; they may contain sensitive content.\n'
                '• 100% on-device SQLite database stored locally in private storage.\n'
                '• Zero tracking SDKs, zero telemetry, zero analytics beacons.\n'
                '• In-App updates handled strictly via official Google Play Core IPC.',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 13,
                  height: 1.6,
                  color: textMuted,
                ),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: primary,
                    foregroundColor: onPrimary,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                  onPressed: () => Navigator.of(sheetCtx).pop(),
                  child: Text(
                    'Close Audit',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  ({
    ValueKey<String> key,
    IconData icon,
    String title,
    String subtitle,
    Color iconBg,
    Color iconFg,
    bool showAttentionDot,
  })
  _categoryMeta(SettingsCategory category, _SettingsPalette p) {
    switch (category) {
      case SettingsCategory.savedRules:
        final count = widget.repository.ruleTemplates.length;
        return (
          key: const ValueKey('settings-category-saved-rules'),
          icon: Icons.bookmark_outline_rounded,
          title: 'Saved Rules',
          subtitle:
              '$count saved ${count == 1 ? 'rule' : 'rules'} · Reusable templates',
          iconBg: p.primaryFixed,
          iconFg: p.isDark ? p.primaryContainer : p.primary,
          showAttentionDot: false,
        );
      case SettingsCategory.appCategories:
        final count = widget.repository.editableAppCategories.length;
        return (
          key: const ValueKey('settings-category-app-categories'),
          icon: Icons.category_outlined,
          title: 'App Categories',
          subtitle:
              '$count ${count == 1 ? 'category' : 'categories'} · Add, edit or delete',
          iconBg: p.secContainer,
          iconFg: p.onSecContainer,
          showAttentionDot: false,
        );
      case SettingsCategory.notifications:
        final digest = _digestSettings;
        final needsPermission =
            digest != null &&
            !digest.permissionGranted &&
            (digest.enabled ||
                (digest.weeklyInsightsEnabled && (_insightsEnabled ?? true)));
        final subtitle = digest == null
            ? 'Unmanaged apps, Catch-up Digest, Weekly Insights, time format'
            : digest.enabled
            ? 'Summaries at ${_formatMinutes(digest.morningMinutes)} & ${_formatMinutes(digest.eveningMinutes)} · Weekly Insights · Triage'
            : 'Daily summaries off · Weekly Insights · Triage';
        return (
          key: const ValueKey('settings-category-notifications'),
          icon: Icons.notifications_outlined,
          title: 'Notifications & Behavior',
          subtitle: subtitle,
          iconBg: p.secContainer,
          iconFg: p.onSecContainer,
          showAttentionDot: needsPermission,
        );
      case SettingsCategory.appearance:
        return (
          key: const ValueKey('settings-category-appearance'),
          icon: Icons.palette_outlined,
          title: 'Appearance',
          subtitle: 'Theme and animations',
          iconBg: p.primaryFixed,
          iconFg: p.isDark ? p.primaryContainer : p.primary,
          showAttentionDot: false,
        );
      case SettingsCategory.backupAndData:
        final dormantCount = widget.repository.dormantVaultApps.length;
        return (
          key: const ValueKey('settings-category-backup-data'),
          icon: Icons.backup_outlined,
          title: 'Backup & Data',
          subtitle: dormantCount > 0
              ? 'Export, import, Dormant Vault ($dormantCount), Insights data, reset'
              : 'Export, import, Dormant Vault, Insights data, reset',
          iconBg: p.primaryFixed,
          iconFg: p.isDark ? p.primaryContainer : p.primary,
          showAttentionDot: false,
        );
      case SettingsCategory.privacy:
        return (
          key: const ValueKey('settings-category-privacy'),
          icon: Icons.lock_outline_rounded,
          title: 'Privacy & Security',
          subtitle: 'On-device storage, zero telemetry, audit report',
          iconBg: p.tertiaryFixed,
          iconFg: p.tertiary,
          showAttentionDot: false,
        );
      case SettingsCategory.about:
        return (
          key: const ValueKey('settings-category-about'),
          icon: Icons.info_outline_rounded,
          title: 'About & Updates',
          subtitle: "What's new, Rate Notiflow, app version & licenses",
          iconBg: p.secContainer,
          iconFg: p.onSecContainer,
          showAttentionDot: false,
        );
    }
  }

  List<Widget> _buildCategoryDetailWidgets(
    BuildContext ctx,
    _SettingsPalette p,
    SettingsCategory category, {
    required bool popSubPage,
  }) {
    switch (category) {
      case SettingsCategory.savedRules:
        return [_buildSavedRulesSection(p, ctx)];
      case SettingsCategory.appCategories:
        return [_buildAppCategoriesSection(p, ctx)];
      case SettingsCategory.notifications:
        return [
          _buildTriageSection(p),
          const SizedBox(height: 24),
          _buildSignalImportanceSection(p, ctx),
          if (_digestSettings != null) ...[
            const SizedBox(height: 24),
            _buildDigestSection(p, _digestSettings!, ctx),
          ],
          const SizedBox(height: 24),
          _buildOvernightQuickMuteSection(p, ctx, popSubPage: popSubPage),
          const SizedBox(height: 24),
          _buildInsightsSection(p, ctx),
        ];
      case SettingsCategory.appearance:
        return [_buildAppearanceSection(p)];
      case SettingsCategory.backupAndData:
        return [
          _buildBackupSection(p, ctx),
          const SizedBox(height: 24),
          _buildInsightsDataSection(p, ctx),
          const SizedBox(height: 24),
          _buildDangerZoneSection(p, ctx, popOnResetSuccess: popSubPage),
        ];
      case SettingsCategory.privacy:
        return [
          _buildIntegritySection(p, ctx),
          const SizedBox(height: 24),
          _buildPrivacyCards(p, ctx, popSubPage: popSubPage),
        ];
      case SettingsCategory.about:
        return [
          _buildWhatsNewEntry(p, ctx, popSubPage: popSubPage),
          SizedBox(height: p.isTablet ? 16 : 12),
          _buildRateAppEntry(p, ctx),
          SizedBox(height: p.isTablet ? 16 : 12),
          _buildPrivacyPolicyEntry(p, ctx),
          if (p.isTablet) ...[
            const SizedBox(height: 24),
            _buildDiagnosticsSection(p),
            const SizedBox(height: 24),
            _buildVersionCard(p, ctx),
          ] else ...[
            const SizedBox(height: 12),
            _buildLicensesEntry(p, ctx),
            const SizedBox(height: 12),
            _buildPhoneFooter(p, ctx),
          ],
        ];
    }
  }

  void _openCategoryPage(BuildContext ctx, SettingsCategory category) {
    final title = _categoryMeta(
      category,
      _SettingsPalette.of(
        isDark: Theme.of(ctx).brightness == Brightness.dark,
        isTablet: MediaQuery.sizeOf(ctx).width >= 600,
      ),
    ).title;

    if (category == SettingsCategory.notifications) {
      _notificationsSubPageOpen = true;
    }

    Navigator.of(ctx)
        .push(
          MaterialPageRoute<void>(
            builder: (_) => _SettingsCategoryPage(
              title: title,
              listenable: Listenable.merge([
                widget.repository,
                _updates,
                _stateNotifier,
              ]),
              bodyBuilder: (pageContext, p) => _buildCategoryDetailWidgets(
                pageContext,
                p,
                category,
                popSubPage: true,
              ),
            ),
          ),
        )
        .whenComplete(() {
          if (category == SettingsCategory.notifications) {
            _notificationsSubPageOpen = false;
          }
        });
  }

  Widget _buildCategoryCard(
    BuildContext ctx,
    _SettingsPalette p, {
    required bool isSplit,
  }) {
    const categories = SettingsCategory.values;
    return Container(
      decoration: _cardDecoration(p),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          for (var i = 0; i < categories.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: _divider(p),
              ),
            _buildCategoryRow(
              ctx,
              p,
              categories[i],
              isSplit: isSplit,
              selected: isSplit && _selectedCategory == categories[i],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCategoryRow(
    BuildContext ctx,
    _SettingsPalette p,
    SettingsCategory category, {
    required bool isSplit,
    required bool selected,
  }) {
    final meta = _categoryMeta(category, p);
    final rowBg = selected
        ? p.secContainer.withValues(alpha: p.isDark ? 0.45 : 0.7)
        : Colors.transparent;
    final iconBg = selected ? p.secContainer : meta.iconBg;
    final iconFg = selected ? p.onSecContainer : meta.iconFg;
    final iconBorder = selected
        ? p.onSecContainer.withValues(alpha: p.isDark ? 0.35 : 0.2)
        : null;
    final titleColor = selected
        ? (p.isDark ? p.onSecContainer : p.textMain)
        : p.textMain;

    return Material(
      color: rowBg,
      child: InkWell(
        key: meta.key,
        onTap: isSplit
            ? () => _mutateState(() => _selectedCategory = category)
            : () => _openCategoryPage(ctx, category),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              _iconBox(
                meta.icon,
                bg: iconBg,
                fg: iconFg,
                size: 40,
                iconSize: 20,
                circle: p.isTablet,
                border: iconBorder,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      meta.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: _titleStyle(p, size: 15, color: titleColor),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      meta.subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: _bodyStyle(p),
                    ),
                  ],
                ),
              ),
              if (meta.showAttentionDot) ...[
                const SizedBox(width: 8),
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: p.error,
                    shape: BoxShape.circle,
                  ),
                ),
              ],
              const SizedBox(width: 6),
              Icon(
                Icons.chevron_right_rounded,
                color: selected ? p.onSecContainer : p.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppTheme.darkBackground : AppTheme.lightBackground;

    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        return LayoutBuilder(
          builder: (context, constraints) {
            final isTablet = constraints.maxWidth >= 600;
            final twoColumns = constraints.maxWidth >= 900;
            _lastLayoutWasSplit = twoColumns;
            final p = _SettingsPalette.of(
              isDark: isDark,
              isTablet: isTablet,
            );
            final directCategory = !twoColumns && widget.openInitialCategory;
            final selectedMeta = _categoryMeta(_selectedCategory, p);
            if (directCategory) {
              return _SettingsCategoryPage(
                title: _categoryMeta(widget.initialCategory, p).title,
                listenable: Listenable.merge([
                  widget.repository,
                  _updates,
                  _stateNotifier,
                ]),
                bodyBuilder: (pageContext, palette) =>
                    _buildCategoryDetailWidgets(
                      pageContext,
                      palette,
                      widget.initialCategory,
                      popSubPage: true,
                    ),
              );
            }

            return Scaffold(
              backgroundColor: bg,
              appBar: widget.showBackButton
                  ? const StitchHeader(title: 'Settings')
                  : null,
              body: HeaderScrollTransition(
                child: !twoColumns
                    ? ListView(
                        padding: isTablet
                            ? const EdgeInsets.fromLTRB(32, 16, 32, 40)
                            : EdgeInsets.fromLTRB(
                                20,
                                12,
                                20,
                                12 + MediaQuery.paddingOf(context).bottom,
                              ),
                        children: [
                          if (widget.updateController == null)
                            AppUpdateNotice(controller: _updates),
                          _buildEngineSection(p),
                          SizedBox(height: isTablet ? 24 : 20),
                          _buildCategoryCard(context, p, isSplit: false),
                          SizedBox(height: isTablet ? 24 : 20),
                          _buildSocialLinks(p, context),
                        ],
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                              width: 340,
                              child: HeaderScrollTransition(
                                child: ListView(
                                  padding: const EdgeInsets.fromLTRB(
                                    24,
                                    16,
                                    16,
                                    32,
                                  ),
                                  children: [
                                    if (widget.updateController == null)
                                      AppUpdateNotice(controller: _updates),
                                    _buildEngineSection(p, compact: true),
                                    const SizedBox(height: 16),
                                    _buildCategoryCard(
                                      context,
                                      p,
                                      isSplit: true,
                                    ),
                                    const SizedBox(height: 16),
                                    _buildSocialLinks(p, context),
                                  ],
                                ),
                              ),
                            ),
                            Container(width: 1, color: p.divider),
                            Expanded(
                              child: HeaderScrollTransition(
                                child: ListView(
                                  key: ValueKey(
                                    'settings-detail-${_selectedCategory.name}',
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    28,
                                    16,
                                    32,
                                    40,
                                  ),
                                  children: [
                                    Text(
                              selectedMeta.title,
                              style: GoogleFonts.newsreader(
                                fontSize: 26,
                                fontWeight: FontWeight.w600,
                                color: p.textMain,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(selectedMeta.subtitle, style: _bodyStyle(p)),
                            const SizedBox(height: 20),
                            ..._buildCategoryDetailWidgets(
                              context,
                              p,
                              _selectedCategory,
                              popSubPage: false,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Shared building blocks
  // ---------------------------------------------------------------------------
  Widget _buildSocialLinks(_SettingsPalette p, BuildContext ctx) {
    const profiles = [
      (
        key: 'settings-social-instagram',
        name: 'Instagram',
        profile: 'instagram',
        icon: FontAwesomeIcons.instagram,
      ),
      (
        key: 'settings-social-threads',
        name: 'Threads',
        profile: 'threads',
        icon: FontAwesomeIcons.threads,
      ),
    ];

    return Padding(
      key: const ValueKey('settings-social-links'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < profiles.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                _buildSocialProfileButton(ctx, profiles[i]),
              ],
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Follow for updates!',
            textAlign: TextAlign.center,
            style: _bodyStyle(p),
          ),
        ],
      ),
    );
  }

  Widget _buildSocialProfileButton(
    BuildContext ctx,
    ({String key, String name, String profile, FaIconData icon}) profile,
  ) {
    final isInstagram = profile.profile == 'instagram';
    return Semantics(
      button: true,
      label: profile.name,
      child: Tooltip(
        message: profile.name,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            key: ValueKey(profile.key),
            borderRadius: BorderRadius.circular(14),
            onTap: () => _openSocialProfile(
              ctx,
              name: profile.name,
              profile: profile.profile,
            ),
            child: SizedBox(
              width: 48,
              height: 48,
              child: Center(
                child: Ink(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    gradient: isInstagram
                        ? const LinearGradient(
                            begin: Alignment.bottomLeft,
                            end: Alignment.topRight,
                            colors: [
                              Color(0xFF833AB4),
                              Color(0xFFE1306C),
                              Color(0xFFFCAF45),
                            ],
                          )
                        : null,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Center(
                    child: FaIcon(
                      profile.icon,
                      size: 22,
                      color: isInstagram ? Colors.white : Colors.black,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openSocialProfile(
    BuildContext ctx, {
    required String name,
    required String profile,
  }) async {
    try {
      await AndroidNotificationPlatform.openSocialProfile(profile);
    } on Exception catch (error) {
      debugPrint('Could not open $name profile: $error');
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Could not open $name.',
          type: AppToastType.warning,
        );
      }
    }
  }

  Future<void> _openPrivacyPolicy(BuildContext ctx) async {
    try {
      await AndroidNotificationPlatform.openPrivacyPolicy();
    } on Exception catch (error) {
      debugPrint('Could not open privacy policy: $error');
      if (ctx.mounted) {
        AppToast.show(
          ctx,
          message: 'Could not open Privacy Policy.',
          type: AppToastType.warning,
        );
      }
    }
  }

  Widget _buildWhatsNewEntry(
    _SettingsPalette p,
    BuildContext ctx, {
    bool popSubPage = false,
  }) {
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const ValueKey('settings-whats-new'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openWhatsNew(ctx, popSubPage: popSubPage),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              _iconBox(
                Icons.auto_awesome_outlined,
                bg: p.secContainer,
                fg: p.onSecContainer,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text("What's new", style: _titleStyle(p)),
                    const SizedBox(height: 2),
                    Text(_versionLabel, style: _bodyStyle(p)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRateAppEntry(_SettingsPalette p, BuildContext ctx) {
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const ValueKey('settings-rate-app'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _rateApp(ctx),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              _iconBox(
                Icons.star_outline_rounded,
                bg: p.secContainer,
                fg: p.onSecContainer,
                circle: p.isTablet,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Rate Notiflow', style: _titleStyle(p)),
                    const SizedBox(height: 2),
                    Text('Share a rating on Google Play', style: _bodyStyle(p)),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPrivacyPolicyEntry(_SettingsPalette p, BuildContext ctx) {
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const ValueKey('settings-privacy-policy'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _openPrivacyPolicy(ctx),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              _iconBox(
                Icons.privacy_tip_outlined,
                bg: p.secContainer,
                fg: p.onSecContainer,
                circle: p.isTablet,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Privacy Policy', style: _titleStyle(p)),
                    const SizedBox(height: 2),
                    Text('Read our privacy policy online', style: _bodyStyle(p)),
                  ],
                ),
              ),
              Icon(Icons.open_in_new_rounded, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLicensesEntry(_SettingsPalette p, BuildContext ctx) {
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        key: const ValueKey('settings-licenses'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => showLicensePage(
          context: ctx,
          applicationName: 'Notiflow',
          applicationVersion: _installedVersion == null
              ? null
              : 'v${_installedVersion!.version}',
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              _iconBox(
                Icons.description_outlined,
                bg: p.secContainer,
                fg: p.onSecContainer,
                size: 40,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Open-source Licenses', style: _titleStyle(p)),
                    const SizedBox(height: 2),
                    Text(
                      'Third-party packages & notices',
                      style: _bodyStyle(p),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  TextStyle _titleStyle(_SettingsPalette p, {Color? color, double? size}) =>
      GoogleFonts.plusJakartaSans(
        fontSize: size ?? (p.isTablet ? 15 : 15),
        fontWeight: FontWeight.w600,
        color: color ?? p.textMain,
        height: 1.3,
      );

  TextStyle _bodyStyle(_SettingsPalette p, {Color? color}) =>
      GoogleFonts.plusJakartaSans(
        fontSize: 12.5,
        color: color ?? p.textMuted,
        height: 1.4,
      );

  Widget _sectionLabel(
    _SettingsPalette p,
    String text, {
    Color? color,
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 10),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: color ?? p.textMuted,
              ),
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing],
        ],
      ),
    );
  }

  BoxDecoration _cardDecoration(
    _SettingsPalette p, {
    Color? color,
    Color? border,
  }) {
    final borderColor = border ?? p.cardBorder;
    return BoxDecoration(
      color: color ?? p.card,
      borderRadius: BorderRadius.circular(16),
      border: borderColor != null ? Border.all(color: borderColor) : null,
      boxShadow: p.isDark
          ? null
          : [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 3,
                offset: const Offset(0, 1),
              ),
            ],
    );
  }

  Widget _iconBox(
    IconData icon, {
    required Color bg,
    required Color fg,
    double size = 40,
    double iconSize = 20,
    bool circle = false,
    Color? border,
  }) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle
            ? null
            : BorderRadius.circular(size >= 56 ? 16 : 12),
        border: border != null ? Border.all(color: border) : null,
      ),
      child: Icon(icon, size: iconSize, color: fg),
    );
  }

  Widget _pill(
    String text, {
    required Color bg,
    required Color fg,
    Color? border,
    Color? dot,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: border != null ? Border.all(color: border) : null,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dot != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
          ],
          Text(
            text,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.3,
              color: fg,
            ),
          ),
        ],
      ),
    );
  }

  Widget _divider(_SettingsPalette p) => Container(height: 1, color: p.divider);

  void _selectTheme(ThemeMode mode) {
    if (_isSavingTheme || _isResetting) return;
    _mutateState(() {
      _isSavingTheme = true;
      _themeError = null;
      _failedTheme = null;
    });
    final update = _saveTheme(mode);
    _themeUpdate = update;
  }

  Future<void> _saveTheme(ThemeMode mode) async {
    try {
      await updateAppThemeMode(mode);
    } catch (error, stackTrace) {
      debugPrint('Could not update appearance: $error\n$stackTrace');
      if (mounted) {
        _mutateState(() {
          _themeError = 'Could not fully update appearance. Please try again.';
          _failedTheme = mode;
        });
      }
    } finally {
      if (mounted) _mutateState(() => _isSavingTheme = false);
    }
  }

  void _selectAnimations(bool enabled) {
    if (_isSavingAnimations || _isResetting) return;
    _mutateState(() {
      _isSavingAnimations = true;
      _animationsError = null;
      _failedAnimationsValue = null;
    });
    _animationsUpdate = _saveAnimations(enabled);
  }

  Future<void> _saveAnimations(bool enabled) async {
    try {
      await updatePresentationAnimations(enabled);
    } catch (error, stackTrace) {
      debugPrint('Could not update animations: $error\n$stackTrace');
      if (mounted) {
        _mutateState(() {
          _animationsError = 'Could not save animation setting. Please try again.';
          _failedAnimationsValue = enabled;
        });
      }
    } finally {
      if (mounted) _mutateState(() => _isSavingAnimations = false);
    }
  }

  Widget _buildAppearanceSection(_SettingsPalette p) {
    const options = [
      (
        ThemeMode.system,
        'System',
        'Follow device settings',
        Icons.brightness_auto_outlined,
      ),
      (
        ThemeMode.light,
        'Light',
        'Always use light theme',
        Icons.light_mode_outlined,
      ),
      (
        ThemeMode.dark,
        'Dark',
        'Always use dark theme',
        Icons.dark_mode_outlined,
      ),
    ];
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: themeModeNotifier,
      builder: (context, mode, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionLabel(p, 'Theme'),
          Container(
            padding: EdgeInsets.all(p.isTablet ? 20 : 16),
            decoration: _cardDecoration(p),
            child: Material(
              color: Colors.transparent,
              child: ListTileTheme(
                data: const ListTileThemeData(
                  horizontalTitleGap: 14,
                  minLeadingWidth: 40,
                  minVerticalPadding: 0,
                  minTileHeight: 48,
                ),
                child: RadioGroup<ThemeMode>(
                  groupValue: mode,
                  onChanged: (value) {
                    if (value != null) _selectTheme(value);
                  },
                  child: Column(
                    children: [
                      for (var i = 0; i < options.length; i++) ...[
                        if (i > 0) ...[
                          const SizedBox(height: 16),
                          _divider(p),
                          const SizedBox(height: 16),
                        ],
                        ConstrainedBox(
                          constraints: const BoxConstraints(minHeight: 48),
                          child: RadioListTile<ThemeMode>(
                            key: ValueKey(
                              'appearance-theme-${options[i].$1.name}',
                            ),
                            value: options[i].$1,
                            enabled: !_isSavingTheme && !_isResetting,
                            contentPadding: EdgeInsets.zero,
                            controlAffinity: ListTileControlAffinity.trailing,
                            secondary: _iconBox(
                              options[i].$4,
                              bg: p.isTablet ? p.inner : p.lowest,
                              fg: p.isTablet
                                  ? p.textMain
                                  : (p.isDark ? p.primaryContainer : p.primary),
                              circle: p.isTablet,
                            ),
                            title: Text(options[i].$2, style: _titleStyle(p)),
                            subtitle: Text(options[i].$3, style: _bodyStyle(p)),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
          if (_themeError != null) ...[
            const SizedBox(height: 12),
            Text(_themeError!, style: _bodyStyle(p, color: p.error)),
            TextButton(
              key: const ValueKey('appearance-theme-retry'),
              onPressed: _isSavingTheme || _isResetting
                  ? null
                  : () => _selectTheme(_failedTheme!),
              child: const Text('Retry'),
            ),
          ],
          const SizedBox(height: 24),
          _sectionLabel(p, 'Animations'),
          Container(
            padding: EdgeInsets.all(p.isTablet ? 20 : 16),
            decoration: _cardDecoration(p),
            child: ValueListenableBuilder<bool>(
              valueListenable: presentationAnimationsEnabled,
              builder: (context, enabled, _) => AbsorbPointer(
                absorbing: _isSavingAnimations || _isResetting,
                child: Opacity(
                  opacity: _isSavingAnimations || _isResetting ? 0.6 : 1,
                  child: _buildToggleRow(
                    p,
                    key: const ValueKey('settings-presentation-animations'),
                    icon: Icons.animation_outlined,
                    iconBg: p.isTablet ? p.inner : p.lowest,
                    iconFg: p.isTablet
                        ? p.textMain
                        : (p.isDark ? p.primaryContainer : p.primary),
                    title: 'Animations',
                    description: 'Animate counts, charts and visual transitions.',
                    value: enabled,
                    onChanged: _selectAnimations,
                  ),
                ),
              ),
            ),
          ),
          if (_animationsError != null) ...[
            const SizedBox(height: 12),
            Text(_animationsError!, style: _bodyStyle(p, color: p.error)),
            TextButton(
              key: const ValueKey('animations-retry'),
              onPressed: _isSavingAnimations || _isResetting
                  ? null
                  : () => _selectAnimations(_failedAnimationsValue!),
              child: const Text('Retry'),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section: Engine & Background Services
  // ---------------------------------------------------------------------------
  Widget _buildEngineSection(_SettingsPalette p, {bool compact = false}) {
    final granted = _isAccessGranted;
    final title = granted ? 'Focus Shield Active' : 'Focus Shield Paused';
    final body = granted
        ? 'Filtering your notifications. You can turn this off anytime from Manage Access.'
        : 'Notification access is off. Grant access to start filtering.';
    final statusPill = _pill(
      granted ? 'ACTIVE' : 'NEEDS ACCESS',
      bg: granted ? p.secContainer : p.errorContainer,
      fg: granted ? p.onSecContainer : p.error,
    );

    if (compact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionLabel(p, 'Engine & Background Services'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _cardDecoration(p),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _iconBox(
                      granted
                          ? Icons.shield_outlined
                          : Icons.gpp_maybe_outlined,
                      bg: granted ? p.secContainer : p.errorContainer,
                      fg: granted ? p.onSecContainer : p.error,
                      size: 40,
                      iconSize: 22,
                      circle: true,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: _titleStyle(p, size: 15.5),
                          ),
                          const SizedBox(height: 5),
                          statusPill,
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(body, style: _bodyStyle(p)),
                const SizedBox(height: 12),
                Material(
                  color: p.inner,
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    key: const ValueKey('settings-manage-access'),
                    borderRadius: BorderRadius.circular(10),
                    onTap: _openSettings,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'Manage Notification Access',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _titleStyle(p, size: 13),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Icon(
                            Icons.arrow_forward_rounded,
                            size: 16,
                            color: p.textMain,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (!p.isTablet) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: _cardDecoration(p),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _iconBox(
                  granted
                      ? Icons.verified_user_outlined
                      : Icons.gpp_maybe_outlined,
                  bg: granted ? p.secContainer : p.errorContainer,
                  fg: granted ? p.secondary : p.error,
                  iconSize: 22,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: _titleStyle(p, size: 16),
                            ),
                          ),
                          const SizedBox(width: 8),
                          statusPill,
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(body, style: _bodyStyle(p)),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Material(
              color: p.lowest,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                key: const ValueKey('settings-manage-access'),
                borderRadius: BorderRadius.circular(12),
                onTap: _openSettings,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 11,
                  ),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: p.isDark
                        ? Border.all(color: p.outlineVariant)
                        : null,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.settings_suggest_outlined,
                        size: 19,
                        color: p.isDark ? p.primaryContainer : p.primary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Manage Notification Access',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _titleStyle(p),
                        ),
                      ),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: p.outline,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(p, 'Engine & Background Services'),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: _cardDecoration(p),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  _iconBox(
                    granted ? Icons.shield_outlined : Icons.gpp_maybe_outlined,
                    bg: granted ? p.secContainer : p.errorContainer,
                    fg: granted ? p.onSecContainer : p.error,
                    size: 48,
                    iconSize: 26,
                    circle: true,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 8,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(title, style: _titleStyle(p, size: 17)),
                            statusPill,
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(body, style: _bodyStyle(p)),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 12,
                runSpacing: 10,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 8,
                        height: 8,
                        decoration: BoxDecoration(
                          color: granted ? p.secondary : p.error,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        granted
                            ? 'System IPC connection nominal'
                            : 'System IPC connection offline',
                        style: _bodyStyle(p),
                      ),
                    ],
                  ),
                  Material(
                    color: p.inner,
                    borderRadius: BorderRadius.circular(10),
                    child: InkWell(
                      key: const ValueKey('settings-manage-access'),
                      borderRadius: BorderRadius.circular(10),
                      onTap: _openSettings,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 9,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              'Manage Notification Access',
                              style: _titleStyle(p, size: 13),
                            ),
                            const SizedBox(width: 6),
                            Icon(
                              Icons.arrow_forward_rounded,
                              size: 16,
                              color: p.textMain,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section: Saved Rules (auto-saved schedule templates)
  // ---------------------------------------------------------------------------
  Widget _buildSavedRulesSection(_SettingsPalette p, BuildContext ctx) {
    final templates = widget.repository.ruleTemplates;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(
          p,
          'Saved Rules',
          trailing: _pill('${templates.length}', bg: p.high, fg: p.textMuted),
        ),
        Container(
          decoration: _cardDecoration(p),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < templates.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _divider(p),
                  ),
                _buildSavedRuleTile(templates[i], p, ctx),
              ],
              if (templates.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _divider(p),
                ),
              _buildAddSavedRuleTile(p, ctx),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Add reusable rules here, or save them automatically from the Schedule Rule Editor.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              color: p.outline,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAddSavedRuleTile(_SettingsPalette p, BuildContext ctx) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('settings-add-saved-rule'),
        onTap: () => Navigator.of(ctx).push(
          MaterialPageRoute<RuleTemplate?>(
            builder: (_) => ScheduleEditorScreen(
              repository: widget.repository,
              createTemplate: true,
            ),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              _iconBox(
                Icons.add_rounded,
                bg: p.secContainer,
                fg: p.onSecContainer,
                circle: p.isTablet,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Add rule', style: _titleStyle(p, size: 14.5)),
                    const SizedBox(height: 2),
                    Text(
                      'Create a reusable schedule rule',
                      style: _bodyStyle(p),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSavedRuleTile(
    RuleTemplate template,
    _SettingsPalette p,
    BuildContext ctx,
  ) {
    final repo = widget.repository;
    final isDefault = template.id == RuleTemplate.defaultWorkFocus.id;
    final isPermanent =
        template.mode == ScheduleMode.allDayBlock &&
        template.daysOfWeek.length == 7;
    final isBlock =
        template.mode == ScheduleMode.blockDuring ||
        template.mode == ScheduleMode.allDayBlock;
    final subtitle = isPermanent
        ? 'Permanent · All day, every day'
        : template.mode == ScheduleMode.allDayBlock
        ? 'Block · All day · ${_formatTemplateDays(template.daysOfWeek)}'
        : '${isBlock ? 'Block' : 'Allow'} · ${repo.formatTime(template.startTime)} - ${repo.formatTime(template.endTime)} · ${_formatTemplateDays(template.daysOfWeek)}';
    const iconButtonStyle = ButtonStyle(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );

    return Padding(
      key: ValueKey('saved-rule-${template.id}'),
      padding: const EdgeInsets.fromLTRB(16, 12, 8, 12),
      child: Row(
        children: [
          _iconBox(
            isBlock
                ? Icons.do_not_disturb_on_outlined
                : Icons.notifications_active_outlined,
            bg: p.isTablet ? p.inner : p.lowest,
            fg: p.isDark ? p.primaryContainer : p.primary,
            circle: p.isTablet,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        template.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _titleStyle(p, size: 14.5),
                      ),
                    ),
                    if (isDefault) ...[
                      const SizedBox(width: 6),
                      _pill(
                        'DEFAULT',
                        bg: p.secContainer,
                        fg: p.onSecContainer,
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _bodyStyle(p),
                ),
              ],
            ),
          ),
          if (!isDefault) ...[
            IconButton(
              tooltip: 'Edit',
              style: iconButtonStyle,
              icon: Icon(Icons.edit_outlined, size: 20, color: p.textMuted),
              onPressed: () => Navigator.of(ctx).push(
                MaterialPageRoute<void>(
                  builder: (_) => ScheduleEditorScreen(
                    repository: repo,
                    editingTemplate: template,
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Delete',
              style: iconButtonStyle,
              icon: Icon(
                Icons.delete_outline_rounded,
                size: 20,
                color: p.error,
              ),
              onPressed: () => _showDeleteTemplateDialog(ctx, template),
            ),
          ],
        ],
      ),
    );
  }

  String _formatTemplateDays(Set<int> days) {
    if (days.length == 7) return 'Everyday';
    if (days.length == 5 && days.containsAll(const {1, 2, 3, 4, 5})) {
      return 'Mon-Fri';
    }
    if (days.length == 2 && days.containsAll(const {6, 7})) {
      return 'Weekends';
    }
    return '${days.length} days/wk';
  }

  void _showDeleteTemplateDialog(BuildContext ctx, RuleTemplate template) {
    showDialog<void>(
      context: ctx,
      builder: (dialogCtx) => AppConfirmationDialog(
        title: 'Delete Saved Rule?',
        message:
            '"${template.name}" will be removed from the Quick Load list. Schedules already applied to apps are not affected.',
        confirmLabel: 'Delete',
        destructive: true,
        onCancel: () => Navigator.of(dialogCtx).pop(),
        onConfirm: () async {
          Navigator.of(dialogCtx).pop();
          await widget.repository.deleteRuleTemplate(template.id);
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section: App Categories (custom & built-in management)
  // ---------------------------------------------------------------------------
  Widget _buildAppCategoriesSection(_SettingsPalette p, BuildContext ctx) {
    final categories = widget.repository.editableAppCategories;
    final hasModified = widget.repository.hasModifiedDefaultCategories;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(
          p,
          'App Categories',
          trailing: _pill('${categories.length}', bg: p.high, fg: p.textMuted),
        ),
        Container(
          decoration: _cardDecoration(p),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              for (var i = 0; i < categories.length; i++) ...[
                if (i > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: _divider(p),
                  ),
                _buildAppCategoryTile(categories[i], p, ctx),
              ],
              if (categories.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  child: _divider(p),
                ),
              _buildAddAppCategoryTile(p, ctx),
            ],
          ),
        ),
        if (hasModified) ...[
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              key: const ValueKey('settings-restore-categories-btn'),
              onPressed: () => _confirmRestoreDefaultCategories(ctx),
              icon: const Icon(Icons.restart_alt_rounded, size: 18),
              label: const Text('Restore default categories'),
            ),
          ),
        ],
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Text(
            'Create custom categories or edit and remove existing ones. All apps stays available as the main filter.',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 11.5,
              color: p.outline,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildAddAppCategoryTile(_SettingsPalette p, BuildContext ctx) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('settings-add-app-category'),
        onTap: () => showAppCategoryEditorSheet(
          ctx,
          repository: widget.repository,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            children: [
              _iconBox(
                Icons.add_rounded,
                bg: p.secContainer,
                fg: p.onSecContainer,
                circle: p.isTablet,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Add category', style: _titleStyle(p, size: 14.5)),
                    const SizedBox(height: 2),
                    Text(
                      'Create a custom category with an icon',
                      style: _bodyStyle(p),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 20, color: p.textMuted),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildAppCategoryTile(
    AppCategoryItem category,
    _SettingsPalette p,
    BuildContext ctx,
  ) {
    const iconButtonStyle = ButtonStyle(
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.compact,
    );

    return Padding(
      key: ValueKey('settings-app-category-${category.id}'),
      padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
      child: Row(
        children: [
          _iconBox(
            appCategoryIconForId(category.iconId),
            bg: p.isTablet ? p.inner : p.lowest,
            fg: p.isDark ? p.primaryContainer : p.primary,
            circle: p.isTablet,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  category.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: _titleStyle(p, size: 14.5),
                ),
                const SizedBox(height: 2),
                Text(
                  category.isBuiltIn ? 'Built-in category' : 'Custom category',
                  style: _bodyStyle(p),
                ),
              ],
            ),
          ),
          IconButton(
            key: ValueKey('edit-app-category-${category.id}'),
            tooltip: 'Edit',
            style: iconButtonStyle,
            icon: Icon(Icons.edit_outlined, size: 20, color: p.textMuted),
            onPressed: () => showAppCategoryEditorSheet(
              ctx,
              repository: widget.repository,
              existing: category,
            ),
          ),
          IconButton(
            key: ValueKey('delete-app-category-${category.id}'),
            tooltip: 'Delete',
            style: iconButtonStyle,
            icon: Icon(
              Icons.delete_outline_rounded,
              size: 20,
              color: p.error,
            ),
            onPressed: () => _showDeleteCategoryDialog(ctx, category),
          ),
        ],
      ),
    );
  }

  void _showDeleteCategoryDialog(BuildContext ctx, AppCategoryItem category) {
    showDialog<void>(
      context: ctx,
      builder: (dialogCtx) => AppConfirmationDialog(
        title: 'Delete Category?',
        message:
            '"${category.label}" will be removed. Any apps assigned to it will return to automatic or Uncategorized.',
        confirmLabel: 'Delete',
        destructive: true,
        onCancel: () => Navigator.of(dialogCtx).pop(),
        onConfirm: () async {
          Navigator.of(dialogCtx).pop();
          await widget.repository.deleteAppCategory(category.id);
        },
      ),
    );
  }

  void _confirmRestoreDefaultCategories(BuildContext ctx) {
    showDialog<void>(
      context: ctx,
      builder: (dialogCtx) => AppConfirmationDialog(
        title: 'Restore Default Categories?',
        message:
            'Built-in categories will be restored and custom categories will be removed.',
        confirmLabel: 'Restore',
        destructive: true,
        onCancel: () => Navigator.of(dialogCtx).pop(),
        onConfirm: () async {
          Navigator.of(dialogCtx).pop();
          await widget.repository.restoreDefaultAppCategories();
        },
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section: Rules Backup & Portability
  // ---------------------------------------------------------------------------
  Widget _buildBackupSection(_SettingsPalette p, BuildContext ctx) {
    final dormantCount = widget.repository.dormantVaultApps.length;
    final exportCard = p.isTablet
        ? _buildTabletBackupCard(
            p,
            key: const ValueKey('settings-export'),
            icon: Icons.cloud_download_outlined,
            iconBg: p.primaryContainer.withValues(alpha: 0.2),
            iconFg: p.isDark ? p.primaryContainer : p.onPrimaryContainer,
            chip: _pill('READY', bg: p.secContainer, fg: p.onSecContainer),
            title: 'Export Rules Backup',
            subtitle: 'Save .notiflow JSON file',
            link: 'Download schema bundle',
            linkIcon: Icons.download_rounded,
            linkColor: p.primary,
            onTap: () => _exportBackup(ctx),
          )
        : _buildPhoneBackupCard(
            p,
            key: const ValueKey('settings-export'),
            icon: Icons.file_download_outlined,
            iconBg: p.isDark
                ? p.primaryContainer.withValues(alpha: 0.15)
                : p.primaryContainer.withValues(alpha: 0.2),
            iconBorder: p.isDark
                ? p.primaryContainer.withValues(alpha: 0.3)
                : p.primary.withValues(alpha: 0.2),
            iconFg: p.isDark ? p.primaryContainer : p.primary,
            title: 'Export Rules',
            chip: _pill(
              'Save JSON',
              bg: p.high,
              fg: p.textMuted,
              border: p.outlineVariant.withValues(alpha: 0.5),
              dot: p.isDark ? p.primaryContainer : p.primary,
            ),
            onTap: () => _exportBackup(ctx),
          );
    final importCard = p.isTablet
        ? _buildTabletBackupCard(
            p,
            key: const ValueKey('settings-import'),
            icon: Icons.cloud_upload_outlined,
            iconBg: p.secContainer,
            iconFg: p.onSecContainer,
            chip: _pill('RESTORE', bg: p.highest, fg: p.textMuted),
            title: 'Import Rules Backup',
            subtitle: 'Restore from a .notiflow backup file',
            link: 'Load existing archive',
            linkIcon: Icons.upload_rounded,
            linkColor: p.secondary,
            onTap: () => _importBackupFile(ctx),
          )
        : _buildPhoneBackupCard(
            p,
            key: const ValueKey('settings-import'),
            icon: Icons.file_upload_outlined,
            iconBg: p.secContainer.withValues(alpha: p.isDark ? 1 : 0.6),
            iconBorder: p.secondary.withValues(alpha: 0.2),
            iconFg: p.secondary,
            title: 'Import Rules',
            chip: _pill(
              'Restore',
              bg: p.secContainer,
              fg: p.onSecContainer,
              border: p.secondary.withValues(alpha: 0.2),
              dot: p.secondary,
            ),
            onTap: () => _importBackupFile(ctx),
          );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(p, 'Rules Backup & Portability'),
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: exportCard),
              SizedBox(width: p.isTablet ? 16 : 12),
              Expanded(child: importCard),
            ],
          ),
        ),
        SizedBox(height: p.isTablet ? 16 : 12),
        Material(
          color: Colors.transparent,
          child: InkWell(
            key: const ValueKey('settings-dormant-vault'),
            onTap: () =>
                showDormantVaultSheet(ctx, repository: widget.repository),
            borderRadius: BorderRadius.circular(16),
            child: Ink(
              padding: EdgeInsets.all(p.isTablet ? 20 : 14),
              decoration: _cardDecoration(p),
              child: Row(
                children: [
                  _iconBox(
                    Icons.inventory_2_outlined,
                    bg: p.isTablet ? p.inner : p.lowest,
                    fg: p.isDark ? p.primaryContainer : p.primary,
                    circle: p.isTablet,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                'Dormant Vault',
                                style: _titleStyle(p, size: 14),
                              ),
                            ),
                            const SizedBox(width: 6),
                            _pill(
                              '$dormantCount ${dormantCount == 1 ? 'APP' : 'APPS'}',
                              bg: p.high,
                              fg: p.textMuted,
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          dormantCount == 0
                              ? 'No uninstalled apps. Rules you keep for apps that aren\'t installed will be parked here.'
                              : 'Rules for $dormantCount uninstalled ${dormantCount == 1 ? 'app is' : 'apps are'} parked and will auto-apply when installed.',
                          style: _bodyStyle(p),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(Icons.chevron_right_rounded, color: p.textMuted),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPhoneBackupCard(
    _SettingsPalette p, {
    required Key key,
    required IconData icon,
    required Color iconBg,
    required Color iconBorder,
    required Color iconFg,
    required String title,
    required Widget chip,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 18),
          decoration: _cardDecoration(
            p,
            color: p.isDark ? p.card : p.lowest,
            border: p.isDark ? p.outlineVariant : const Color(0xFFE8DFD8),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              _iconBox(
                icon,
                bg: iconBg,
                fg: iconFg,
                size: 64,
                iconSize: 30,
                border: iconBorder,
              ),
              const SizedBox(height: 12),
              Text(
                title,
                textAlign: TextAlign.center,
                style: _titleStyle(p, size: 15.5),
              ),
              const SizedBox(height: 6),
              chip,
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTabletBackupCard(
    _SettingsPalette p, {
    required Key key,
    required IconData icon,
    required Color iconBg,
    required Color iconFg,
    required Widget chip,
    required String title,
    required String subtitle,
    required String link,
    required IconData linkIcon,
    required Color linkColor,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Ink(
          padding: const EdgeInsets.all(20),
          decoration: _cardDecoration(p),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 150),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _iconBox(
                      icon,
                      bg: iconBg,
                      fg: iconFg,
                      size: 48,
                      iconSize: 28,
                      circle: true,
                    ),
                    const Spacer(),
                    chip,
                  ],
                ),
                const SizedBox(height: 16),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: _titleStyle(p, size: 16)),
                    const SizedBox(height: 4),
                    Text(subtitle, style: _bodyStyle(p)),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            link,
                            style: _titleStyle(p, size: 13, color: linkColor),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Icon(linkIcon, size: 16, color: linkColor),
                      ],
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Section: Triage & Automation Preferences
  // ---------------------------------------------------------------------------
  Widget _buildTriageSection(_SettingsPalette p) {
    final repo = widget.repository;
    final rows = <Widget>[
      _buildToggleRow(
        p,
        key: const ValueKey('toggle-unmanaged'),
        icon: p.isTablet ? Icons.layers_outlined : Icons.tune_rounded,
        iconBg: p.isTablet ? p.inner : p.lowest,
        iconFg: p.isTablet
            ? p.textMain
            : (p.isDark ? p.primaryContainer : p.primary),
        title: 'Keep Unmanaged Apps Untouched',
        description: p.isTablet
            ? 'Incoming notifications from applications without an explicit filter pass through directly to Android system trays with pristine original timestamps and sounds.'
            : 'Notifications from non-configured apps pass through standard ringer channels seamlessly.',
        value: repo.unmanagedAppsUntouched,
        onChanged: repo.setUnmanagedAppsUntouched,
      ),
      _buildToggleRow(
        p,
        key: const ValueKey('toggle-24h'),
        icon: Icons.schedule_rounded,
        iconBg: p.isTablet ? p.inner : p.lowest,
        iconFg: p.isTablet
            ? p.textMain
            : (p.isDark ? p.primaryContainer : p.primary),
        title: '24-Hour Time Format',
        description: repo.use24HourFormat
            ? 'Displaying rules in 24h format (e.g. 14:30).'
            : 'Displaying rules in 12h AM/PM format (e.g. 2:30 PM).',
        value: repo.use24HourFormat,
        onChanged: repo.setUse24HourFormat,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(
          p,
          'Triage & Automation Preferences',
          trailing: p.isTablet
              ? Text(
                  'Standard Rule Profile',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: p.secondary,
                  ),
                )
              : null,
        ),
        Container(
          padding: EdgeInsets.all(p.isTablet ? 20 : 16),
          decoration: _cardDecoration(p),
          child: Column(
            children: [
              for (var i = 0; i < rows.length; i++) ...[
                if (i > 0) ...[
                  const SizedBox(height: 16),
                  _divider(p),
                  const SizedBox(height: 16),
                ],
                rows[i],
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section: Catch-up Digest
  // ---------------------------------------------------------------------------
  Widget _needsPermissionPill(_SettingsPalette p) =>
      _pill('NEEDS PERMISSION', bg: p.errorContainer, fg: p.error);

  Widget _buildAllowNotificationsRow(_SettingsPalette p) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('settings-digest-allow'),
        borderRadius: BorderRadius.circular(8),
        onTap: _allowDigestNotifications,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(
                Icons.notifications_none_rounded,
                size: 19,
                color: p.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Allow Notiflow Notifications',
                  style: _titleStyle(p, size: 14, color: p.primary),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: p.primary),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDigestTimeCard(
    _SettingsPalette p, {
    required Key key,
    required IconData icon,
    required String label,
    required int minutes,
    required String rangeHint,
    required VoidCallback onTap,
  }) {
    final accentColor = p.isDark ? p.primaryContainer : p.primary;
    final cardColor = p.isTablet ? p.inner : p.lowest;
    final borderColor =
        p.cardBorder ?? p.outlineVariant.withValues(alpha: 0.45);
    return Material(
      color: cardColor,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        key: key,
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: borderColor),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(icon, size: 16, color: accentColor),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: p.textMuted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  _formatMinutes(minutes),
                  style: GoogleFonts.newsreader(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: p.textMain,
                    letterSpacing: -0.3,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(rangeHint, style: _bodyStyle(p).copyWith(fontSize: 11.5)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildDigestSection(
    _SettingsPalette p,
    DigestNotificationSettings digest,
    BuildContext ctx,
  ) {
    final needsPermission = digest.enabled && !digest.permissionGranted;
    final morningStr = _formatMinutes(digest.morningMinutes);
    final eveningStr = _formatMinutes(digest.eveningMinutes);

    final morningCard = _buildDigestTimeCard(
      p,
      key: const ValueKey('settings-digest-morning-time'),
      icon: _digestSummaryIcon(digest.morningMinutes),
      label: _digestSummaryLabel(digest.morningMinutes),
      minutes: digest.morningMinutes,
      rangeHint: '$eveningStr – $morningStr',
      onTap: () => _pickDigestTime(ctx, isMorning: true),
    );
    final eveningCard = _buildDigestTimeCard(
      p,
      key: const ValueKey('settings-digest-evening-time'),
      icon: _digestSummaryIcon(digest.eveningMinutes),
      label: _digestSummaryLabel(digest.eveningMinutes),
      minutes: digest.eveningMinutes,
      rangeHint: '$morningStr – $eveningStr',
      onTap: () => _pickDigestTime(ctx, isMorning: false),
    );
    final canResetTimes =
        digest.morningMinutes !=
            DigestNotificationSettings.defaultMorningMinutes ||
        digest.eveningMinutes !=
            DigestNotificationSettings.defaultEveningMinutes;
    final resetButton = IconButton(
      key: const ValueKey('settings-digest-reset'),
      tooltip: 'Reset both summary times',
      onPressed: canResetTimes ? _resetDigestTimes : null,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      padding: EdgeInsets.zero,
      icon: Icon(
        Icons.restart_alt_rounded,
        size: 18,
        color: canResetTimes ? p.primary : p.textMuted,
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(p, 'Catch-up Digest'),
        Container(
          key: const ValueKey('settings-digest-card'),
          padding: EdgeInsets.all(p.isTablet ? 20 : 16),
          decoration: _cardDecoration(p),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildToggleRow(
                p,
                key: const ValueKey('toggle-digest'),
                icon: Icons.notifications_active_outlined,
                iconBg: p.isTablet ? p.inner : p.lowest,
                iconFg: p.isTablet
                    ? p.textMain
                    : (p.isDark ? p.primaryContainer : p.primary),
                title: 'Daily Catch-up Summary',
                badge: digest.enabled && !digest.permissionGranted
                    ? _needsPermissionPill(p)
                    : null,
                description: 'Get a quiet summary twice a day if notifications were silenced. Stays silent when nothing was caught.',
                value: digest.enabled,
                onChanged: _setDigestEnabled,
                switchTopAction: resetButton,
              ),
              if (digest.enabled) ...[
                const SizedBox(height: 16),
                _divider(p),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 280) {
                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: morningCard),
                            const SizedBox(width: 12),
                            Expanded(child: eveningCard),
                          ],
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        morningCard,
                        const SizedBox(height: 12),
                        eveningCard,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 16),
                _divider(p),
                const SizedBox(height: 14),
                _buildToggleRow(
                  p,
                  key: const ValueKey('settings-digest-only-important'),
                  icon: Icons.bolt_rounded,
                  iconBg: p.isTablet ? p.inner : p.lowest,
                  iconFg: p.isTablet
                      ? p.textMain
                      : (p.isDark ? p.primaryContainer : p.primary),
                  title: 'Only notify if important',
                  description:
                      'Skip catch-up notifications when no important signals were silenced.',
                  value: digest.onlyIfImportant,
                  onChanged: _setDigestOnlyIfImportant,
                ),
              ],
              if (needsPermission) ...[
                const SizedBox(height: 16),
                _divider(p),
                const SizedBox(height: 12),
                _buildAllowNotificationsRow(p),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSignalImportanceSection(_SettingsPalette p, BuildContext ctx) {
    final config = widget.repository.signalImportanceConfig;
    final senderCount =
        config.importantSenders.values.fold<int>(0, (s, l) => s + l.length) +
        config.ignoredSenders.values.fold<int>(0, (s, l) => s + l.length);
    final keywordCount =
        config.importantKeywords.length + config.ignoredKeywords.length;
    final subtitleParts = <String>[
      if (keywordCount > 0)
        '$keywordCount keyword${keywordCount == 1 ? '' : 's'}',
      if (senderCount > 0) '$senderCount sender${senderCount == 1 ? '' : 's'}',
      if (config.gentleAlertForImportant) 'Gentle alerts on',
    ];
    final summary = subtitleParts.isEmpty
        ? 'Customize important & ignored keywords, senders, and gentle alerts.'
        : subtitleParts.join(' · ');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(p, 'Signal Importance'),
        InkWell(
          key: const ValueKey('settings-signal-importance-card'),
          onTap: () => _showSignalImportanceSheet(ctx),
          borderRadius: BorderRadius.circular(16),
          child: Container(
            padding: EdgeInsets.all(p.isTablet ? 20 : 16),
            decoration: _cardDecoration(p),
            child: Row(
              children: [
                _iconBox(
                  Icons.bolt_rounded,
                  bg: p.isTablet ? p.inner : p.lowest,
                  fg: p.isTablet
                      ? p.textMain
                      : (p.isDark ? p.primaryContainer : p.primary),
                  circle: p.isTablet,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Important Keywords & Senders', style: _titleStyle(p)),
                      const SizedBox(height: 2),
                      Text(summary, style: _bodyStyle(p)),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(Icons.chevron_right_rounded, color: p.textMuted, size: 20),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Future<void> _showSignalImportanceSheet(BuildContext ctx) async {
    await showModalBottomSheet<void>(
      context: ctx,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      constraints: bottomSheetConstraints(ctx),
      backgroundColor: Theme.of(ctx).brightness == Brightness.dark
          ? AppTheme.darkSurfaceContainerLow
          : AppTheme.lightSurfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _SignalImportanceSheet(repository: widget.repository),
    );
  }

  // ---------------------------------------------------------------------------
  // Section: Overnight Quick Mute
  // ---------------------------------------------------------------------------
  Widget _buildOvernightQuickMuteSection(
    _SettingsPalette p,
    BuildContext ctx, {
    required bool popSubPage,
  }) {
    final startStr = _formatMinutes(_overnightStartMinutes);
    final endStr = _formatMinutes(_overnightEndMinutes);

    final startCard = _buildDigestTimeCard(
      p,
      key: const ValueKey('settings-overnight-start-time'),
      icon: Icons.nights_stay_outlined,
      label: 'Start',
      minutes: _overnightStartMinutes,
      rangeHint: 'Starts at $startStr',
      onTap: () => _pickOvernightTime(ctx, isStart: true),
    );
    final endCard = _buildDigestTimeCard(
      p,
      key: const ValueKey('settings-overnight-end-time'),
      icon: Icons.wb_sunny_outlined,
      label: 'End',
      minutes: _overnightEndMinutes,
      rangeHint: 'Ends at $endStr',
      onTap: () => _pickOvernightTime(ctx, isStart: false),
    );
    final canResetTimes =
        _overnightStartMinutes != defaultOvernightStartMinutes ||
        _overnightEndMinutes != defaultOvernightEndMinutes;
    final resetButton = IconButton(
      key: const ValueKey('settings-overnight-reset'),
      tooltip: 'Reset overnight times',
      onPressed: canResetTimes ? _resetOvernightTimes : null,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints.tightFor(width: 32, height: 32),
      padding: EdgeInsets.zero,
      icon: Icon(
        Icons.restart_alt_rounded,
        size: 18,
        color: canResetTimes ? p.primary : p.textMuted,
      ),
    );

    return KeyedSubtree(
      key: popSubPage ? _overnightCardSubPageKey : _overnightCardSplitKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionLabel(p, 'Overnight Quick Mute'),
          Container(
            key: const ValueKey('settings-overnight-card'),
            padding: EdgeInsets.all(p.isTablet ? 20 : 16),
            decoration: _cardDecoration(p),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _iconBox(
                      Icons.nights_stay_outlined,
                      bg: p.isTablet ? p.inner : p.lowest,
                      fg: p.isTablet
                          ? p.textMain
                          : (p.isDark ? p.primaryContainer : p.primary),
                      circle: p.isTablet,
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Overnight Window', style: _titleStyle(p)),
                          const SizedBox(height: 3),
                          Text(
                            'Silence all apps overnight with one tap. Hold Overnight on the Dashboard to customize these times.',
                            style: _bodyStyle(p),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    resetButton,
                  ],
                ),
                const SizedBox(height: 16),
                _divider(p),
                const SizedBox(height: 14),
                LayoutBuilder(
                  builder: (context, constraints) {
                    if (constraints.maxWidth >= 280) {
                      return IntrinsicHeight(
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Expanded(child: startCard),
                            const SizedBox(width: 12),
                            Expanded(child: endCard),
                          ],
                        ),
                      );
                    }
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        startCard,
                        const SizedBox(height: 12),
                        endCard,
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildInsightsSection(_SettingsPalette p, BuildContext ctx) {
    final digest = _digestSettings;
    final insightsEnabled = _insightsEnabled;
    final showWeeklyNotifyRow = digest != null && insightsEnabled != null;
    final showWeeklyPermissionWarning =
        showWeeklyNotifyRow &&
        !digest.enabled &&
        insightsEnabled &&
        digest.weeklyInsightsEnabled &&
        !digest.permissionGranted;
    final showAllowButton = showWeeklyPermissionWarning;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(p, 'Weekly Insights'),
        Container(
          padding: EdgeInsets.all(p.isTablet ? 20 : 16),
          decoration: _cardDecoration(p),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (insightsEnabled != null)
                AbsorbPointer(
                  absorbing: _insightsBusy,
                  child: Opacity(
                    opacity: _insightsBusy ? 0.6 : 1,
                    child: _buildToggleRow(
                      p,
                      key: const ValueKey('insights-collection'),
                      icon: Icons.insights_rounded,
                      iconBg: p.isTablet ? p.inner : p.lowest,
                      iconFg: p.isTablet ? p.textMain : p.primary,
                      title: 'Collect Insights',
                      description: 'Keep on-device app counts. Paused periods are incomplete.',
                      value: insightsEnabled,
                      onChanged: (enabled) => _setInsightsEnabled(ctx, enabled),
                    ),
                  ),
                )
              else if (_insightsLoadFailed)
                TextButton(
                  onPressed: _loadInsightsSettings,
                  child: const Text(
                    'Unable to load Insights settings. Try again',
                  ),
                )
              else
                Text('Loading Insights settings…', style: _bodyStyle(p)),
              if (showWeeklyNotifyRow) ...[
                const SizedBox(height: 16),
                _divider(p),
                const SizedBox(height: 16),
                AbsorbPointer(
                  absorbing: !insightsEnabled,
                  child: Opacity(
                    opacity: insightsEnabled ? 1 : 0.5,
                    child: _buildToggleRow(
                      p,
                      key: const ValueKey('toggle-weekly-insights-notify'),
                      icon: Icons.calendar_today_outlined,
                      iconBg: p.isTablet ? p.inner : p.lowest,
                      iconFg: p.isTablet
                          ? p.textMain
                          : (p.isDark ? p.primaryContainer : p.primary),
                      title: 'Sunday Insights Summary',
                      badge: showWeeklyPermissionWarning
                          ? _needsPermissionPill(p)
                          : null,
                      description: insightsEnabled
                          ? 'One weekly recap on Sunday at ${_formatMinutes(9 * 60)} when activity was recorded.'
                          : 'Turn on Collect Insights to receive weekly summaries.',
                      value: insightsEnabled && digest.weeklyInsightsEnabled,
                      onChanged: _setWeeklyInsightsEnabled,
                    ),
                  ),
                ),
                if (showAllowButton) ...[
                  const SizedBox(height: 16),
                  _divider(p),
                  const SizedBox(height: 12),
                  _buildAllowNotificationsRow(p),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildInsightsDataSection(_SettingsPalette p, BuildContext ctx) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(p, 'Insights Data'),
        Container(
          padding: EdgeInsets.all(p.isTablet ? 20 : 16),
          decoration: _cardDecoration(p),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: p.isTablet
                    ? CrossAxisAlignment.start
                    : CrossAxisAlignment.center,
                children: [
                  _iconBox(
                    Icons.insights_rounded,
                    bg: p.isTablet ? p.inner : p.lowest,
                    fg: p.isTablet ? p.textMain : p.primary,
                    circle: p.isTablet,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Weekly Insights Data', style: _titleStyle(p)),
                        const SizedBox(height: 3),
                        Text(
                          'Counts stay on this device for 30 days and are included in backups only if selected. Clearing Activity does not remove them.',
                          style: _bodyStyle(p),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _divider(p),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  key: const ValueKey('clear-insights'),
                  onPressed: _insightsBusy ? null : () => _clearInsights(ctx),
                  style: TextButton.styleFrom(foregroundColor: p.error),
                  icon: const Icon(Icons.delete_outline),
                  label: const Text('Clear Insights data'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildToggleRow(
    _SettingsPalette p, {
    required Key key,
    required IconData icon,
    required Color iconBg,
    required Color iconFg,
    required String title,
    required String description,
    required bool value,
    required ValueChanged<bool> onChanged,
    Widget? badge,
    Widget? switchTopAction,
  }) {
    final toggleSwitch = StitchSwitch(
      value: value,
      onChanged: onChanged,
      activeTrackColor: p.isTablet ? p.primary : p.primaryContainer,
      inactiveTrackColor: p.highest,
    );
    return Row(
      key: key,
      crossAxisAlignment: switchTopAction != null || p.isTablet
          ? CrossAxisAlignment.start
          : CrossAxisAlignment.center,
      children: [
        _iconBox(icon, bg: iconBg, fg: iconFg, circle: p.isTablet),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (badge == null)
                Text(title, style: _titleStyle(p))
              else
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(title, style: _titleStyle(p)),
                    badge,
                  ],
                ),
              const SizedBox(height: 3),
              Text(description, style: _bodyStyle(p)),
            ],
          ),
        ),
        const SizedBox(width: 10),
        if (switchTopAction == null)
          toggleSwitch
        else
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              switchTopAction,
              const SizedBox(height: 8),
              toggleSwitch,
            ],
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section: On-Device Integrity & Storage
  // ---------------------------------------------------------------------------
  Widget _buildIntegritySection(_SettingsPalette p, BuildContext ctx) {
    final auditLink = Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('settings-audit-report'),
        borderRadius: BorderRadius.circular(8),
        onTap: () => _showPrivacyAuditDialog(ctx, p.isDark),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(
            children: [
              Icon(Icons.shield_outlined, size: 19, color: p.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'View Security & Privacy Audit Report',
                  style: _titleStyle(p, size: 14, color: p.primary),
                ),
              ),
              Icon(Icons.chevron_right_rounded, size: 18, color: p.primary),
            ],
          ),
        ),
      ),
    );

    Widget item({
      required IconData icon,
      required Color iconBg,
      required Color iconFg,
      required String title,
      Widget? pill,
      required String body,
    }) {
      return Row(
        crossAxisAlignment: p.isTablet
            ? CrossAxisAlignment.center
            : CrossAxisAlignment.start,
        children: [
          _iconBox(icon, bg: iconBg, fg: iconFg, circle: p.isTablet),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _titleStyle(p),
                      ),
                    ),
                    if (pill != null) ...[const SizedBox(width: 8), pill],
                  ],
                ),
                const SizedBox(height: 3),
                Text(body, style: _bodyStyle(p)),
              ],
            ),
          ),
          if (p.isTablet) ...[
            const SizedBox(width: 12),
            Icon(
              Icons.check_circle_outline_rounded,
              size: 22,
              color: p.secondary,
            ),
          ],
        ],
      );
    }

    final storage = item(
      icon: p.isTablet
          ? Icons.enhanced_encryption_outlined
          : Icons.lock_outline_rounded,
      iconBg: p.isTablet ? p.tertiaryFixed : p.primaryFixed,
      iconFg: p.isTablet ? p.tertiary : p.primary,
      title: p.isTablet ? 'Encrypted Local Storage' : 'Encrypted Locally',
      pill: _pill(
        'AES-256',
        bg: p.isTablet ? p.inner : p.high,
        fg: p.textMuted,
      ),
      body: 'Activity, Digest and Insights use an encrypted local database.',
    );
    final telemetry = item(
      icon: p.isTablet
          ? Icons.signal_wifi_off_outlined
          : Icons.wifi_off_rounded,
      iconBg: p.isTablet ? p.secContainer : p.tertiaryFixed,
      iconFg: p.isTablet ? p.onSecContainer : p.tertiary,
      title: 'Zero Telemetry Guarantee',
      body: 'No internet permission or telemetry in Notiflow.',
    );

    if (!p.isTablet) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _sectionLabel(p, 'On-Device Integrity & Storage'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: _cardDecoration(p),
            child: Column(
              children: [
                storage,
                const SizedBox(height: 16),
                _divider(p),
                const SizedBox(height: 16),
                telemetry,
                const SizedBox(height: 16),
                _divider(p),
                const SizedBox(height: 12),
                auditLink,
              ],
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(
          p,
          'On-Device Integrity & Storage',
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.lock_outline_rounded, size: 14, color: p.secondary),
              const SizedBox(width: 4),
              Text(
                'Android Keystore',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.secondary,
                ),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: _cardDecoration(p),
          child: storage,
        ),
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: _cardDecoration(p),
          child: telemetry,
        ),
        const SizedBox(height: 8),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: auditLink,
        ),
      ],
    );
  }

  Widget _buildPrivacyCards(
    _SettingsPalette p,
    BuildContext ctx, {
    required bool popSubPage,
  }) {
    Widget card({
      required Key key,
      required IconData icon,
      required String title,
      required String body,
      Widget? trailing,
      Widget? action,
    }) {
      return Container(
        key: key,
        padding: EdgeInsets.all(p.isTablet ? 20 : 16),
        decoration: _cardDecoration(p),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _iconBox(
              icon,
              bg: p.secContainer,
              fg: p.onSecContainer,
              circle: p.isTablet,
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(child: Text(title, style: _titleStyle(p))),
                      if (trailing != null) ...[
                        const SizedBox(width: 12),
                        trailing,
                      ],
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text(body, style: _bodyStyle(p)),
                  if (action != null) ...[
                    const SizedBox(height: 8),
                    action,
                  ],
                ],
              ),
            ),
          ],
        ),
      );
    }

    final sensitiveEnabled = _sensitiveContentProtectionEnabled;
    final sensitiveTrailing = sensitiveEnabled == null
        ? null
        : AbsorbPointer(
            absorbing: _sensitiveContentProtectionBusy,
            child: Opacity(
              opacity: _sensitiveContentProtectionBusy ? 0.6 : 1,
              child: StitchSwitch(
                key: const ValueKey('settings-sensitive-content-toggle'),
                value: sensitiveEnabled,
                onChanged: (enabled) =>
                    _onSensitiveContentProtectionChanged(ctx, enabled),
              ),
            ),
          );
    final sensitiveAction = sensitiveEnabled != null
        ? null
        : (_sensitiveContentProtectionLoadFailed
              ? TextButton(
                  key: const ValueKey('settings-sensitive-content-retry'),
                  onPressed: _loadSensitiveContentProtection,
                  child: const Text('Unable to load setting. Try again'),
                )
              : Text('Loading setting…', style: _bodyStyle(p)));
    final sensitiveBody = sensitiveEnabled == false
        ? 'Sensitive-content protection is off. Future OTPs, passwords, and payment details will be saved as plain text in Activity and backups; previously hidden records cannot be restored.'
        : 'Detected sensitive content is hidden in newly recorded notifications. Detection can miss some content; older records and imports are not changed.';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        card(
          key: const ValueKey('settings-sensitive-content-card'),
          icon: Icons.visibility_off_outlined,
          title: 'Sensitive content',
          body: sensitiveBody,
          trailing: sensitiveTrailing,
          action: sensitiveAction,
        ),
        const SizedBox(height: 12),
        card(
          key: const ValueKey('settings-activity-retention-card'),
          icon: Icons.history_rounded,
          title: 'Activity retention',
          body:
              'Activity older than 30 days is removed during cleanup. Clear Log removes selected details; Insights and backups are separate.',
          action: TextButton.icon(
            key: const ValueKey('settings-open-activity'),
            onPressed: () => _openActivity(ctx, popSubPage: popSubPage),
            icon: const Icon(Icons.open_in_new_rounded),
            label: const Text('Open Activity'),
          ),
        ),
        const SizedBox(height: 12),
        card(
          key: const ValueKey('settings-backup-privacy-card'),
          icon: Icons.backup_outlined,
          title: 'Backup privacy',
          body:
              'Backups can include notification details if selected. Backup files are not encrypted, and a chosen cloud provider may upload them.',
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section: Diagnostics & System Metrics (tablet only)
  // ---------------------------------------------------------------------------
  Widget _buildDiagnosticsSection(_SettingsPalette p) {
    final ruleCount = widget.repository.schedules.length;
    final metrics = [
      (
        Icons.speed_rounded,
        'Interception',
        '< 0.1 ms',
        'Real-time kernel hook',
      ),
      (Icons.memory_rounded, 'Memory', '14.2 MB', 'Zero background leak'),
      (
        Icons.notifications_paused_outlined,
        'Active Rules',
        '$ruleCount ${ruleCount == 1 ? 'rule' : 'rules'}',
        'Enforced on-device',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(p, 'Diagnostics & System Metrics'),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: _cardDecoration(p),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (var i = 0; i < metrics.length; i++) ...[
                if (i > 0) const SizedBox(width: 10),
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: p.inner,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Icon(metrics[i].$1, size: 16, color: p.secondary),
                            const SizedBox(width: 4),
                            Flexible(
                              child: Text(
                                metrics[i].$2,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: p.secondary,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          metrics[i].$3,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: _titleStyle(p, size: 17),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          metrics[i].$4,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Section: Danger Zone
  // ---------------------------------------------------------------------------
  Widget _buildDangerZoneSection(
    _SettingsPalette p,
    BuildContext ctx, {
    bool popOnResetSuccess = false,
  }) {
    final resetButton = Material(
      color: p.lowest,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        key: const ValueKey('settings-reset'),
        borderRadius: BorderRadius.circular(12),
        onTap: _isResetting
            ? null
            : () => _showResetDialog(ctx, popOnSuccess: popOnResetSuccess),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: 16,
            vertical: p.isTablet ? 10 : 12,
          ),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: p.isDark
                ? Border.all(color: p.error.withValues(alpha: 0.3))
                : null,
          ),
          child: Row(
            mainAxisSize: p.isTablet ? MainAxisSize.min : MainAxisSize.max,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(
                p.isTablet
                    ? Icons.warning_amber_rounded
                    : Icons.delete_sweep_outlined,
                size: p.isTablet ? 18 : 20,
                color: p.error,
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Reset All',
                  style: _titleStyle(p, size: 14, color: p.error),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final header = Row(
      crossAxisAlignment: p.isTablet
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        _iconBox(
          Icons.delete_forever_outlined,
          bg: p.errorContainer,
          fg: p.error,
          size: p.isTablet ? 44 : 40,
          iconSize: p.isTablet ? 22 : 20,
          circle: p.isTablet,
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Reset All',
                style: _titleStyle(p, color: p.isTablet ? p.textMain : p.error),
              ),
              const SizedBox(height: 3),
              Text(
                'Delete all app data and restore settings to their defaults.',
                style: _bodyStyle(p),
              ),
            ],
          ),
        ),
      ],
    );

    final card = Container(
      padding: EdgeInsets.all(p.isTablet ? 20 : 16),
      decoration: _cardDecoration(
        p,
        color: p.dangerCard,
        border: p.isDark ? p.error.withValues(alpha: 0.2) : null,
      ),
      child: Column(
        crossAxisAlignment: p.isTablet
            ? CrossAxisAlignment.start
            : CrossAxisAlignment.stretch,
        children: [
          header,
          const SizedBox(height: 14),
          if (p.isTablet)
            Align(alignment: Alignment.centerRight, child: resetButton)
          else
            resetButton,
        ],
      ),
    );

    if (!p.isTablet) return card;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _sectionLabel(p, 'Danger Zone', color: p.error),
        card,
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Compact phone version and update actions within About & Updates.
  // ---------------------------------------------------------------------------
  Widget _buildPhoneFooter(_SettingsPalette p, BuildContext ctx) {
    final showUpdateStatus =
        _updates.status == AppUpdateStatus.checking ||
        _updates.status == AppUpdateStatus.available ||
        _updates.status == AppUpdateStatus.downloading ||
        _updates.status == AppUpdateStatus.downloaded ||
        _updates.status == AppUpdateStatus.installing;
    return Center(
      child: InkWell(
        key: const ValueKey('settings-version-footer'),
        borderRadius: BorderRadius.circular(12),
        onTap: _isCheckingUpdate ? null : () => _handleCheckForUpdate(ctx),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Wrap(
                alignment: WrapAlignment.center,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 2,
                children: [
                  Text(
                    'Notiflow',
                    style: GoogleFonts.newsreader(
                      fontSize: 16,
                      fontStyle: FontStyle.italic,
                      color: p.textMain,
                    ),
                  ),
                  Text(
                    _versionLabel,
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ),
              if (showUpdateStatus)
                Text(
                  _updates.actionLabel,
                  style: Theme.of(ctx).textTheme.labelLarge,
                ),
              if (_updates.needsStore &&
                  _updates.status == AppUpdateStatus.unavailable)
                TextButton(
                  onPressed: _isCheckingUpdate ? null : _updates.act,
                  child: const Text('Open Google Play'),
                ),
              const SizedBox(height: 4),
              Text(
                '100% On-Device · Zero Telemetry · Offline Engine',
                textAlign: TextAlign.center,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.3,
                  color: p.outline,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Footer: tablet version card
  // ---------------------------------------------------------------------------
  Widget _buildVersionCard(_SettingsPalette p, BuildContext ctx) {
    Widget action(
      String label,
      IconData icon,
      VoidCallback? onTap, {
      bool filled = false,
      Key? key,
    }) {
      return Material(
        color: filled ? p.primary : p.inner,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          key: key,
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 16, color: filled ? p.onPrimary : p.textMain),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: _titleStyle(
                    p,
                    size: 13,
                    color: filled ? p.onPrimary : p.textMain,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final badges = [
      (
        Icons.cloud_off_rounded,
        'Zero Telemetry',
        '0.00 KB Egress',
        'Guaranteed offline runtime',
      ),
      (
        Icons.key_rounded,
        'AES-256 Vault',
        'Hardware Keystore',
        'Secure enclave sealed',
      ),
      (
        Icons.storage_rounded,
        'Private Store',
        'Isolated Sandbox',
        'On-device app storage',
      ),
      (
        Icons.android_rounded,
        'Android 14+',
        'API 34 Compatible',
        'Target SDK 34 validated',
      ),
    ];

    return Container(
      padding: const EdgeInsets.all(24),
      decoration: _cardDecoration(
        p,
        color: p.card.withValues(alpha: 0.9),
        border: p.outlineVariant.withValues(alpha: 0.4),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 16,
            runSpacing: 16,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _iconBox(
                    Icons.verified_user_outlined,
                    bg: p.secContainer,
                    fg: p.onSecContainer,
                    size: 48,
                    iconSize: 24,
                    circle: true,
                  ),
                  const SizedBox(width: 14),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Notiflow $_versionLabel',
                          style: GoogleFonts.newsreader(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: p.textMain,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'STABLE RELEASE · OFFLINE ENGINE',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10.5,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: p.secondary,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _installedVersion == null
                              ? _versionError ?? 'Loading build information...'
                              : 'Build ${_installedVersion!.buildNumber} (Release Channel) · 100% On-Device Protocol · Privacy First',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 11.5,
                            color: p.textMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  action(
                    _updates.status == AppUpdateStatus.unavailable
                        ? 'Check for updates'
                        : _updates.actionLabel,
                    Icons.sync_rounded,
                    _isCheckingUpdate ? null : () => _handleCheckForUpdate(ctx),
                    filled: true,
                    key: const ValueKey('settings-check-updates'),
                  ),
                  if (_updates.needsStore &&
                      _updates.status == AppUpdateStatus.unavailable)
                    action(
                      'Open Google Play',
                      Icons.shop_outlined,
                      _isCheckingUpdate ? null : _updates.act,
                    ),
                  action(
                    'Licenses',
                    Icons.description_outlined,
                    () => showLicensePage(
                      context: ctx,
                      applicationName: 'Notiflow',
                      applicationVersion: _installedVersion == null
                          ? null
                          : 'v${_installedVersion!.version}',
                    ),
                    key: const ValueKey('settings-licenses'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          _divider(p),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 720 ? 4 : 2;
              final itemWidth =
                  (constraints.maxWidth - 12 * (columns - 1)) / columns;
              return Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  for (final b in badges)
                    Container(
                      width: itemWidth,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: p.inner,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            b.$1,
                            size: 18,
                            color: p.isDark ? p.primaryContainer : p.primary,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(b.$2, style: _titleStyle(p, size: 13)),
                                Text(
                                  b.$3,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: p.secondary,
                                  ),
                                ),
                                Text(
                                  b.$4,
                                  style: GoogleFonts.plusJakartaSans(
                                    fontSize: 10.5,
                                    color: p.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            spacing: 12,
            runSpacing: 6,
            children: [
              Text(
                'Crafted for Mindful Focus · Zero Cloud Tracking · All rights reserved © 2026',
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 11,
                  color: p.outline,
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.lock_outline_rounded, size: 13, color: p.outline),
                  const SizedBox(width: 4),
                  Text(
                    'End-to-End Local',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11,
                      color: p.outline,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SettingsCategoryPage extends StatelessWidget {
  const _SettingsCategoryPage({
    required this.title,
    required this.listenable,
    required this.bodyBuilder,
  });

  final String title;
  final Listenable listenable;
  final List<Widget> Function(BuildContext context, _SettingsPalette p)
  bodyBuilder;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (pageContext, _) {
        final isDark = Theme.of(pageContext).brightness == Brightness.dark;
        final bg = isDark ? AppTheme.darkBackground : AppTheme.lightBackground;

        return LayoutBuilder(
          builder: (layoutContext, constraints) {
            final isTablet = constraints.maxWidth >= 600;
            final p = _SettingsPalette.of(isDark: isDark, isTablet: isTablet);
            final topPadding = MediaQuery.of(layoutContext).padding.top;

            return Scaffold(
              backgroundColor: bg,
              appBar: PreferredSize(
                preferredSize: const Size.fromHeight(60),
                child: Container(
                  height: 60 + topPadding,
                  padding: EdgeInsets.only(top: topPadding, left: 8, right: 16),
                  color: bg,
                  child: Row(
                    children: [
                      IconButton(
                        key: const ValueKey('settings-subpage-back'),
                        icon: Icon(Icons.arrow_back_rounded, color: p.textMain),
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(layoutContext).pop(),
                      ),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.newsreader(
                            fontSize: 22,
                            fontWeight: FontWeight.w600,
                            color: p.textMain,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              body: HeaderScrollTransition(
                child: ListView(
                  padding: isTablet
                      ? const EdgeInsets.fromLTRB(32, 16, 32, 40)
                      : const EdgeInsets.fromLTRB(20, 12, 20, 32),
                  children: bodyBuilder(layoutContext, p),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Colour roles for the Settings page. Phone uses the phone design palette
/// (docs/design-reference/phone); tablet uses the tablet palette.
class _SettingsPalette {
  final bool isDark;
  final bool isTablet;
  final Color card;
  final Color inner;
  final Color lowest;
  final Color high;
  final Color highest;
  final Color divider;
  final Color? cardBorder;
  final Color textMain;
  final Color textMuted;
  final Color outline;
  final Color outlineVariant;
  final Color primary;
  final Color onPrimary;
  final Color primaryContainer;
  final Color onPrimaryContainer;
  final Color primaryFixed;
  final Color secondary;
  final Color secContainer;
  final Color onSecContainer;
  final Color tertiary;
  final Color tertiaryFixed;
  final Color error;
  final Color errorContainer;
  final Color dangerCard;

  const _SettingsPalette({
    required this.isDark,
    required this.isTablet,
    required this.card,
    required this.inner,
    required this.lowest,
    required this.high,
    required this.highest,
    required this.divider,
    required this.cardBorder,
    required this.textMain,
    required this.textMuted,
    required this.outline,
    required this.outlineVariant,
    required this.primary,
    required this.onPrimary,
    required this.primaryContainer,
    required this.onPrimaryContainer,
    required this.primaryFixed,
    required this.secondary,
    required this.secContainer,
    required this.onSecContainer,
    required this.tertiary,
    required this.tertiaryFixed,
    required this.error,
    required this.errorContainer,
    required this.dangerCard,
  });

  factory _SettingsPalette.of({required bool isDark, required bool isTablet}) {
    if (!isDark) {
      return _SettingsPalette(
        isDark: false,
        isTablet: isTablet,
        card: isTablet
            ? AppTheme.lightSurfaceContainerLow
            : AppTheme.lightSurfaceContainer,
        inner: AppTheme.lightSurfaceContainer,
        lowest: AppTheme.lightSurfaceContainerLowest,
        high: AppTheme.lightSurfaceContainerHigh,
        highest: AppTheme.lightSurfaceContainerHighest,
        divider: isTablet
            ? AppTheme.lightSurfaceContainer
            : AppTheme.lightSurfaceContainerHighest,
        cardBorder: null,
        textMain: AppTheme.lightOnSurface,
        textMuted: AppTheme.lightOnSurfaceVariant,
        outline: AppTheme.lightOutline,
        outlineVariant: AppTheme.lightOutlineVariant,
        primary: AppTheme.lightPrimary,
        onPrimary: AppTheme.lightOnPrimary,
        primaryContainer: AppTheme.lightPrimaryContainer,
        onPrimaryContainer: AppTheme.lightOnPrimaryContainer,
        primaryFixed: const Color(0xFFFFDCBD),
        secondary: AppTheme.lightSecondary,
        secContainer: AppTheme.lightSecondaryContainer,
        onSecContainer: AppTheme.lightOnSecondaryContainer,
        tertiary: AppTheme.lightTertiary,
        tertiaryFixed: const Color(0xFFE1E6C2),
        error: AppTheme.lightError,
        errorContainer: const Color(0xFFFFDAD6),
        dangerCard: const Color(0xFFFFDAD6)
            .withValues(alpha: isTablet ? 0.3 : 0.4),
      );
    }
    if (isTablet) {
      return _SettingsPalette(
        isDark: true,
        isTablet: true,
        card: AppTheme.darkSurfaceContainer,
        inner: AppTheme.darkSurfaceContainerHigh,
        lowest: AppTheme.darkSurfaceContainerLowest,
        high: AppTheme.darkSurfaceContainerHigh,
        highest: AppTheme.darkSurfaceContainerHighest,
        divider: AppTheme.darkSurfaceContainerHigh,
        cardBorder: AppTheme.darkOutlineVariant.withValues(alpha: 0.4),
        textMain: AppTheme.darkOnSurface,
        textMuted: AppTheme.darkOnSurfaceVariant,
        outline: AppTheme.darkOutline,
        outlineVariant: AppTheme.darkOutlineVariant,
        primary: AppTheme.darkPrimary,
        onPrimary: AppTheme.darkOnPrimary,
        primaryContainer: AppTheme.darkPrimaryContainer,
        onPrimaryContainer: AppTheme.darkOnPrimaryContainer,
        primaryFixed: AppTheme.darkPrimaryContainer.withValues(alpha: 0.2),
        secondary: AppTheme.darkSecondary,
        secContainer: AppTheme.darkSecondaryContainer,
        onSecContainer: AppTheme.darkOnSecondaryContainer,
        tertiary: AppTheme.darkTertiary,
        tertiaryFixed: AppTheme.darkSecondaryContainer,
        error: AppTheme.darkError,
        errorContainer: const Color(0xFF93000A),
        dangerCard: const Color(0xFF2A1415),
      );
    }
    return const _SettingsPalette(
      isDark: true,
      isTablet: false,
      card: Color(0xFF1A211D),
      inner: Color(0xFF222B25),
      lowest: Color(0xFF0B0F0D),
      high: Color(0xFF222B25),
      highest: Color(0xFF28342C),
      divider: Color(0xFF28342C),
      cardBorder: Color(0xFF2A362F),
      textMain: Color(0xFFF3F4F1),
      textMuted: Color(0xFFA7B2A9),
      outline: Color(0xFF4A584E),
      outlineVariant: Color(0xFF2A362F),
      primary: Color(0xFFFCBC76),
      onPrimary: Color(0xFF482900),
      primaryContainer: Color(0xFFDDA15E),
      onPrimaryContainer: Color(0xFF5F3800),
      primaryFixed: Color(0x26DDA15E),
      secondary: Color(0xFFA7D4A3),
      secContainer: Color(0xFF243224),
      onSecContainer: Color(0xFFBECCA3),
      tertiary: Color(0xFFA7D4A3),
      tertiaryFixed: Color(0xFF243224),
      error: Color(0xFFFFB4AB),
      errorContainer: Color(0xFF93000A),
      dangerCard: Color(0xFF2A1415),
    );
  }
}

class _SignalImportanceSheet extends StatefulWidget {
  final ScheduleRepository repository;

  const _SignalImportanceSheet({required this.repository});

  @override
  State<_SignalImportanceSheet> createState() => _SignalImportanceSheetState();
}

class _SignalImportanceSheetState extends State<_SignalImportanceSheet> {
  final TextEditingController _importantKeywordController =
      TextEditingController();
  final TextEditingController _ignoredKeywordController =
      TextEditingController();

  @override
  void dispose() {
    _importantKeywordController.dispose();
    _ignoredKeywordController.dispose();
    super.dispose();
  }

  String _appDisplayNameForKey(String appKey) {
    for (final app in widget.repository.allManagedApps) {
      if (app.appKey == appKey &&
          app.displayName.trim().isNotEmpty &&
          app.displayName != app.packageName) {
        return app.displayName;
      }
    }
    final pkg = appKey.split('#').first;
    final discovered = InstalledAppsCache.instance.appFor(pkg);
    if (discovered != null &&
        discovered.displayName.trim().isNotEmpty &&
        discovered.displayName != pkg) {
      return discovered.displayName;
    }
    return 'App name unavailable';
  }

  Future<void> _addKeyword({required bool important}) async {
    final controller = important
        ? _importantKeywordController
        : _ignoredKeywordController;
    final trimmed = controller.text.trim();
    if (trimmed.isEmpty) return;
    controller.clear();
    await widget.repository.markKeywordImportant(trimmed, important);
  }

  Future<void> _removeKeyword(String keyword, {required bool important}) async {
    final config = widget.repository.signalImportanceConfig;
    final lower = keyword.trim().toLowerCase();
    if (important) {
      final next = config.importantKeywords
          .where((k) => k.trim().toLowerCase() != lower)
          .toList();
      await widget.repository.updateSignalImportanceConfig(
        config.copyWith(importantKeywords: next),
      );
    } else {
      final next = config.ignoredKeywords
          .where((k) => k.trim().toLowerCase() != lower)
          .toList();
      await widget.repository.updateSignalImportanceConfig(
        config.copyWith(ignoredKeywords: next),
      );
    }
  }

  Future<void> _removeSender(
    String appKey,
    String sender, {
    required bool important,
  }) async {
    final config = widget.repository.signalImportanceConfig;
    final lower = sender.trim().toLowerCase();
    final source = important ? config.importantSenders : config.ignoredSenders;
    final next = {
      for (final e in source.entries) e.key: List<String>.of(e.value),
    };
    final list = next[appKey];
    if (list == null) return;
    list.removeWhere((s) => s.trim().toLowerCase() == lower);
    if (list.isEmpty) next.remove(appKey);

    await widget.repository.updateSignalImportanceConfig(
      important
          ? config.copyWith(importantSenders: next)
          : config.copyWith(ignoredSenders: next),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return ListenableBuilder(
      listenable: widget.repository,
      builder: (context, _) {
        final config = widget.repository.signalImportanceConfig;
        return SafeArea(
          top: false,
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  sheetHeading(
                    context,
                    'Important Keywords & Senders',
                    Icons.bolt_rounded,
                  ),
                  const SizedBox(height: 16),
                  sheetPanel(context, [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Gentle alert for important signals',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Send a quiet notification when an important silenced message arrives.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        StitchSwitch(
                          key: const ValueKey('signal-gentle-alert-switch'),
                          value: config.gentleAlertForImportant,
                          onChanged: (val) =>
                              widget.repository.updateSignalImportanceConfig(
                                config.copyWith(gentleAlertForImportant: val),
                              ),
                        ),
                      ],
                    ),
                  ]),
                  const SizedBox(height: 16),
                  sheetSectionHeading(
                    context,
                    'IMPORTANT KEYWORDS',
                    Icons.label_important_outline_rounded,
                    compact: true,
                  ),
                  const SizedBox(height: 8),
                  sheetPanel(context, [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey(
                              'signal-important-keyword-input',
                            ),
                            controller: _importantKeywordController,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _addKeyword(important: true),
                            decoration: const InputDecoration(
                              hintText: 'Add important keyword (e.g. flight)',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          key: const ValueKey('signal-important-keyword-add'),
                          onPressed: () => _addKeyword(important: true),
                          child: const Text('Add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (config.importantKeywords.isEmpty)
                      Text(
                        'No custom important keywords yet.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: config.importantKeywords
                            .map(
                              (kw) => InputChip(
                                label: Text(kw),
                                onDeleted: () =>
                                    _removeKeyword(kw, important: true),
                              ),
                            )
                            .toList(),
                      ),
                  ]),
                  const SizedBox(height: 16),
                  sheetSectionHeading(
                    context,
                    'IGNORED KEYWORDS',
                    Icons.notifications_off_outlined,
                    compact: true,
                  ),
                  const SizedBox(height: 8),
                  sheetPanel(context, [
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            key: const ValueKey(
                              'signal-ignored-keyword-input',
                            ),
                            controller: _ignoredKeywordController,
                            textInputAction: TextInputAction.done,
                            onSubmitted: (_) => _addKeyword(important: false),
                            decoration: const InputDecoration(
                              hintText: 'Add ignored keyword (e.g. promo)',
                              isDense: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.tonal(
                          key: const ValueKey('signal-ignored-keyword-add'),
                          onPressed: () => _addKeyword(important: false),
                          child: const Text('Add'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (config.ignoredKeywords.isEmpty)
                      Text(
                        'No ignored keywords yet.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: config.ignoredKeywords
                            .map(
                              (kw) => InputChip(
                                label: Text(kw),
                                onDeleted: () =>
                                    _removeKeyword(kw, important: false),
                              ),
                            )
                            .toList(),
                      ),
                  ]),
                  const SizedBox(height: 16),
                  sheetSectionHeading(
                    context,
                    'LEARNED SENDERS',
                    Icons.person_outline_rounded,
                    compact: true,
                  ),
                  const SizedBox(height: 8),
                  sheetPanel(context, [
                    if (config.importantSenders.isEmpty &&
                        config.ignoredSenders.isEmpty)
                      Text(
                        'Corrections you make in Activity & Digest ("This was important" / "Not important") appear here.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      )
                    else ...[
                      if (config.importantSenders.isNotEmpty) ...[
                        Text(
                          'Important senders',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final entry in config.importantSenders.entries)
                              for (final sender in entry.value)
                                InputChip(
                                  label: Text(
                                    '$sender · ${_appDisplayNameForKey(entry.key)}',
                                  ),
                                  onDeleted: () => _removeSender(
                                    entry.key,
                                    sender,
                                    important: true,
                                  ),
                                ),
                          ],
                        ),
                      ],
                      if (config.importantSenders.isNotEmpty &&
                          config.ignoredSenders.isNotEmpty)
                        const SizedBox(height: 12),
                      if (config.ignoredSenders.isNotEmpty) ...[
                        Text(
                          'Ignored senders',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: colors.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 6,
                          children: [
                            for (final entry in config.ignoredSenders.entries)
                              for (final sender in entry.value)
                                InputChip(
                                  label: Text(
                                    '$sender · ${_appDisplayNameForKey(entry.key)}',
                                  ),
                                  onDeleted: () => _removeSender(
                                    entry.key,
                                    sender,
                                    important: false,
                                  ),
                                ),
                          ],
                        ),
                      ],
                    ],
                  ]),
                  const SizedBox(height: 20),
                  Align(
                    alignment: Alignment.centerRight,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(),
                      style: sheetPrimaryStyle(context).copyWith(
                        backgroundColor: const WidgetStatePropertyAll(
                          AppTheme.lightPrimary,
                        ),
                        foregroundColor: const WidgetStatePropertyAll(
                          Colors.white,
                        ),
                      ),
                      child: const Text('Done'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

