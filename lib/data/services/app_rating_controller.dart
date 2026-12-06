import 'package:shared_preferences/shared_preferences.dart';

import '../../platform/android_notification_platform.dart';

/// SharedPreferences key storing the timestamp (epoch ms) of the first active session.
const String prefRateFirstActiveMs = 'pref_rate_first_active_ms';

/// SharedPreferences key storing the timestamp (epoch ms) of the last rating prompt or opt-out.
const String prefRateLastPromptMs = 'pref_rate_last_prompt_ms';

/// SharedPreferences key storing how many automatic rating prompts have been shown.
const String prefRatePromptCount = 'pref_rate_prompt_count';

/// SharedPreferences key storing whether the user rated or opted out permanently.
const String prefRateOptedOut = 'pref_rate_opted_out';

/// Coordinates eligibility, cooldowns, and Google Play launch for app rating prompts.
class AppRatingController {
  AppRatingController({
    DateTime Function()? now,
    Future<void> Function()? openPlayStore,
  }) : _now = now ?? DateTime.now,
       _openPlayStore =
           openPlayStore ?? AndroidNotificationPlatform.openPlayStore;

  static const Duration minTenure = Duration(days: 7);
  static const Duration cooldown = Duration(days: 90);
  static const int maxAutomaticPrompts = 3;

  final DateTime Function() _now;
  final Future<void> Function() _openPlayStore;

  /// Records the first active session timestamp if it has not been stored yet.
  Future<void> recordActiveSession() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getInt(prefRateFirstActiveMs) != null) return;
    await prefs.setInt(prefRateFirstActiveMs, _now().millisecondsSinceEpoch);
  }

  /// Returns whether an automatic rating prompt is eligible right now.
  Future<bool> shouldPrompt({
    required bool hasNotificationAccess,
    required bool hasActiveEngagement,
  }) async {
    if (!hasNotificationAccess || !hasActiveEngagement) return false;

    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(prefRateOptedOut) ?? false) return false;

    final promptCount = prefs.getInt(prefRatePromptCount) ?? 0;
    if (promptCount >= maxAutomaticPrompts) return false;

    final firstActiveMs = prefs.getInt(prefRateFirstActiveMs);
    if (firstActiveMs == null) return false;

    final nowMs = _now().millisecondsSinceEpoch;
    if (nowMs - firstActiveMs < minTenure.inMilliseconds) return false;

    final lastPromptMs = prefs.getInt(prefRateLastPromptMs);
    if (lastPromptMs != null &&
        nowMs - lastPromptMs < cooldown.inMilliseconds) {
      return false;
    }

    return true;
  }

  /// Increments the automatic prompt counter and records when it was shown.
  Future<void> markPromptShown() async {
    final prefs = await SharedPreferences.getInstance();
    final promptCount = prefs.getInt(prefRatePromptCount) ?? 0;
    await prefs.setInt(prefRatePromptCount, promptCount + 1);
    await prefs.setInt(prefRateLastPromptMs, _now().millisecondsSinceEpoch);
  }

  /// Permanently suppresses future automatic rating prompts.
  Future<void> markRatedOrOptedOut() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(prefRateOptedOut, true);
    await prefs.setInt(prefRateLastPromptMs, _now().millisecondsSinceEpoch);
  }

  /// Launches Google Play and only marks opted out after the launch succeeds.
  Future<void> openStoreForRating() async {
    await _openPlayStore();
    await markRatedOrOptedOut();
  }
}
