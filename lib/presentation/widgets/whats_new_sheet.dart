import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../theme/app_theme.dart';
import 'bottom_sheet_constraints.dart';
import 'tactile_press.dart';

enum WhatsNewDestination {
  history,
  digest,
  rules,
  dashboard,
  insights,
  settings,
  notificationsSettings,
  appCategories,
  privacySettings,
  backupSettings,
  savedRules,
}

const whatsNewSeenVersionKey = 'pref_whats_new_seen_version';

Future<void> markWhatsNewSeen(String version) async {
  try {
    final prefs = await SharedPreferences.getInstance();
    if (!await prefs.setString(whatsNewSeenVersionKey, version)) {
      debugPrint('Could not save the viewed release version.');
    }
  } on Exception catch (error) {
    debugPrint('Could not save the viewed release version: $error');
  }
}

Future<WhatsNewDestination?> showWhatsNewSheet(
  BuildContext context, {
  required String? version,
}) {
  return showModalBottomSheet<WhatsNewDestination>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    constraints: bottomSheetConstraints(context, maxWidth: 560),
    builder: (_) => _WhatsNewSheet(version: version),
  );
}

class _WhatsNewSheet extends StatefulWidget {
  const _WhatsNewSheet({required this.version});

  final String? version;

  @override
  State<_WhatsNewSheet> createState() => _WhatsNewSheetState();
}

class _WhatsNewSheetState extends State<_WhatsNewSheet> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && ModalRoute.of(context)?.isCurrent == true) {
        final version = widget.version;
        if (version != null) markWhatsNewSeen(version);
      }
    });
  }

  String? get _previousHighlightsVersion {
    final match = RegExp(r'^(\d+)\.(\d+)\.(\d+)$')
        .firstMatch(widget.version ?? '');
    if (match == null) return null;
    final parts = [for (var i = 1; i <= 3; i++) int.tryParse(match.group(i)!)];
    if (parts.any((part) => part == null)) return null;
    final major = parts[0]!;
    final minor = parts[1]!;
    final patch = parts[2]!;
    if (major > 1 ||
        (major == 1 && (minor > 6 || (minor == 6 && patch > 7)))) {
      return '1.6.7';
    }
    if (major == 1 && (minor > 6 || (minor == 6 && patch > 2))) {
      return '1.6.2';
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final bg = dark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow;
    final text = dark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final muted = dark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final accent = dark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final version = widget.version;
    final current1611 = version == '1.6.11';
    final current1610 = version == '1.6.10';
    final current169 = version == '1.6.9';
    final current168 = version == '1.6.8';
    final current167 = version == '1.6.7';
    final current166 = version == '1.6.6';
    final current165 = version == '1.6.5';
    final current164 = version == '1.6.4';
    final current163 = version == '1.6.3';
    final current162 = version == '1.6.2';
    final previousVersion = _previousHighlightsVersion;

    return SafeArea(
      top: false,
      child: Container(
        key: const ValueKey('whats-new-sheet'),
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.85,
        ),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        "What's new",
                        style: GoogleFonts.newsreader(
                          fontSize: 26,
                          fontWeight: FontWeight.w600,
                          color: text,
                        ),
                      ),
                    ),
                    TactilePress(
                      pressedScale: 0.96,
                      enabled: true,
                      child: IconButton(
                        key: const ValueKey('whats-new-close'),
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(context),
                        icon: const Icon(Icons.close_rounded),
                      ),
                    ),
                  ],
                ),
                Text(
                  version == null ? 'Version unavailable' : 'Version $version',
                  style: GoogleFonts.plusJakartaSans(
                    color: muted,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 16),
                if (current1611 || current1610 || current169 || current168) ...[
                  if (current1611) ...[
                    _item(
                      context,
                      Icons.people_outline_rounded,
                      'VIP People',
                      'Choose people or groups whose matching notifications can break through mutes in your Rules apps. Add VIPs in Settings or from Activity.',
                      action: 'Open Notifications & Behavior',
                      destination: WhatsNewDestination.notificationsSettings,
                    ),
                    _item(
                      context,
                      Icons.category_outlined,
                      'Custom app categories',
                      'Create and manage app categories with your choice of icon. Browse them from Add Apps and Apply rules.',
                      action: 'Open App Categories',
                      destination: WhatsNewDestination.appCategories,
                    ),
                    _item(
                      context,
                      Icons.privacy_tip_outlined,
                      'Sensitive content controls',
                      'Choose whether to hide detected sensitive content in newly recorded notifications. Detection may miss content and does not change existing records.',
                      action: 'Open Privacy & Security',
                      destination: WhatsNewDestination.privacySettings,
                    ),
                    _item(
                      context,
                      Icons.backup_outlined,
                      'More flexible backups',
                      'Optionally include app categories and VIPs. Restore supported sections even when others are unavailable.',
                      action: 'Open Backup & Data',
                      destination: WhatsNewDestination.backupSettings,
                    ),
                    _item(
                      context,
                      Icons.navigation_outlined,
                      'Refreshed navigation',
                      'A floating navigation bar and coordinated actions make moving between pages easier on phones.',
                    ),
                    _item(
                      context,
                      Icons.copy_all_rounded,
                      'Dual Apps & exact-open',
                      'Manage cloned apps separately and copy existing rules when adding a clone. Open recent Activity or Digest entries in the original notification when available.',
                      action: 'Open Apps',
                      destination: WhatsNewDestination.rules,
                    ),
                  ],
                  if (current1611 || current1610) ...[
                    _item(
                      context,
                      Icons.all_inclusive_rounded,
                      'Permanent block mode',
                      'Mute an app all day, every day without setting time pickers. Permanently blocked notifications are cancelled immediately and saved in Activity.',
                      action: 'Open Apps',
                      destination: WhatsNewDestination.rules,
                    ),
                    _item(
                      context,
                      Icons.bedtime_outlined,
                      'Overnight Quick Mute',
                      'One tap on Dashboard mutes overnight (default 9 PM – 6 AM) or schedules tonight\'s window. Hold the button to customize your hours.',
                      action: 'Open Dashboard',
                      destination: WhatsNewDestination.dashboard,
                    ),
                    if (current1610)
                      _item(
                        context,
                        Icons.copy_all_rounded,
                        'Dual Apps & exact-open',
                        'Manage cloned apps separately with their own rules, and tap recent Activity or Digest entries to open the original notification directly.',
                        action: 'Open Apps',
                        destination: WhatsNewDestination.rules,
                      ),
                  ],
                  if (current1611 || current1610 || current169)
                    _item(
                      context,
                      Icons.privacy_tip_outlined,
                      'Privacy information in Settings',
                      'Read about sensitive content, Activity retention and backup privacy, and open the Privacy Policy from About & Updates.',
                      action: 'Open Privacy & Security',
                      destination: WhatsNewDestination.privacySettings,
                    ),
                  _item(
                    context,
                    Icons.lock_outline,
                    'Encrypted local database',
                    'Activity, Digest and Insights database records are encrypted on this device. Existing records migrate automatically.',
                  ),
                  _item(
                    context,
                    Icons.apps_rounded,
                    'Separate Rules and History apps',
                    'Manage apps with rules and History-only recording in their own tabs, with a simpler flow for adding apps.',
                    action: 'Open Apps',
                    destination: WhatsNewDestination.rules,
                  ),
                  _item(
                    context,
                    Icons.bar_chart_rounded,
                    'Clearer weekly comparison',
                    'Compare recorded notifications with the previous week using labeled bars and a concise difference.',
                    action: 'Open Weekly Insights',
                    destination: WhatsNewDestination.insights,
                  ),
                ] else if (current167) ...[
                  ..._release167Highlights(context),
                ] else if (current166) ...[
                  _item(
                    context,
                    Icons.privacy_tip_outlined,
                    'Sensitive content protection',
                    'Detected codes, passwords, and financial details are hidden in newly recorded notifications. Detection is not guaranteed. Existing records and imported backups stay unchanged.',
                    action: 'Open Privacy & Security',
                    destination: WhatsNewDestination.privacySettings,
                  ),
                  ..._digestAndSocialHighlights(context),
                ] else if (current165) ...[
                  ..._release165Highlights(context),
                ] else if (current164) ...[
                  ..._release164Highlights(context),
                ] else if (current163) ...[
                  _item(
                    context,
                    Icons.phone_disabled_outlined,
                    'Call-control options removed',
                    'Notiflow does not control call ringing. Recognized call notifications are left untouched.',
                  ),
                  _item(
                    context,
                    Icons.history_rounded,
                    'Clearer History status',
                    'History-only entries now show a History status pill.',
                    action: 'Explore History',
                    destination: WhatsNewDestination.history,
                  ),
                  _item(
                    context,
                    Icons.touch_app_outlined,
                    'App Details polish',
                    'The Done button now matches the Apps page styling.',
                  ),
                ] else if (current162) ...[
                  ..._highlights(context),
                ] else
                  Text(
                    'Release notes are not available for this version.',
                    style: GoogleFonts.plusJakartaSans(color: muted),
                  ),
                if (previousVersion != null)
                  ExpansionTile(
                    key: const ValueKey('whats-new-previous'),
                    tilePadding: EdgeInsets.zero,
                    shape: Border(
                      top: BorderSide(color: Theme.of(context).dividerColor),
                    ),
                    title: Text(
                      'Previous highlights',
                      style: GoogleFonts.plusJakartaSans(
                        color: text,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    children: previousVersion == '1.6.7'
                        ? _release167Highlights(context)
                        : _highlights(context),
                  ),
                const SizedBox(height: 12),
                TactilePress(
                  pressedScale: 0.96,
                  enabled: true,
                  child: FilledButton(
                    key: const ValueKey('whats-new-done'),
                    onPressed: () => Navigator.pop(context),
                    style: FilledButton.styleFrom(
                      backgroundColor: accent,
                      foregroundColor: dark
                          ? AppTheme.darkOnPrimary
                          : AppTheme.lightOnPrimary,
                    ),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _release167Highlights(BuildContext context) => [
    _item(
      context,
      Icons.widgets_outlined,
      'Quick Mute home-screen widget',
      'Start a 15 or 30 minute notification mute from your home screen, extend it by 15 minutes, or end it with the countdown button. Quick Mute does not change your phone’s sound mode.',
      action: 'Open Dashboard',
      destination: WhatsNewDestination.dashboard,
    ),
    _item(
      context,
      Icons.insights_outlined,
      'Weekly Insights',
      'See the recorded notifications Notiflow silenced, discover your busiest apps and compare recent weeks. Your insights stay on your device.',
      action: 'Open Dashboard',
      destination: WhatsNewDestination.dashboard,
    ),
    ..._digestAndSocialHighlights(context),
    ..._release165Highlights(context),
    ..._release164Highlights(context),
  ];

  List<Widget> _release165Highlights(BuildContext context) => [
    _item(
      context,
      Icons.notifications_active_outlined,
      'Customizable Daily Catch-up Summary',
      'Choose morning and evening times for quiet digests when notifications were silenced during completed rule windows.',
      action: 'Open Notifications & Behavior',
      destination: WhatsNewDestination.notificationsSettings,
    ),
    _item(
      context,
      Icons.insights_outlined,
      'Sunday Insights Summary',
      'Enable a weekly Sunday recap when Insights collection is on and activity was recorded.',
      action: 'Open Notifications & Behavior',
      destination: WhatsNewDestination.notificationsSettings,
    ),
    _item(
      context,
      Icons.schedule_rounded,
      'Clearer summary controls',
      'Time cards use Morning, Afternoon, Evening, or Night labels based on the selected time. One reset restores both daily times.',
      action: 'Open Notifications & Behavior',
      destination: WhatsNewDestination.notificationsSettings,
    ),
  ];

  List<Widget> _release164Highlights(BuildContext context) => [
    _item(
      context,
      Icons.tune_rounded,
      'Categorized Settings',
      'Focus Shield stays at the top, with categories on phones and a split view on tablets.',
      action: 'Open Settings',
      destination: WhatsNewDestination.settings,
    ),
    _item(
      context,
      Icons.delete_sweep_outlined,
      'Tab-scoped Clear Log',
      'Clear matching records from your active Activity view. Deleted records also leave other Activity views.',
      action: 'Open Digest',
      destination: WhatsNewDestination.digest,
    ),
    _item(
      context,
      Icons.notifications_paused_outlined,
      'Refreshed Quick Mute card',
      'Track active focus timers with a live progress bar, +15m extension, and End now controls.',
      action: 'Open Dashboard',
      destination: WhatsNewDestination.dashboard,
    ),
    _item(
      context,
      Icons.bookmark_add_outlined,
      'Saved Rules & Rate Notiflow',
      'Create reusable schedule rules directly in Saved Rules, and share a rating anytime from About & Updates.',
      action: 'Open Saved Rules',
      destination: WhatsNewDestination.savedRules,
    ),
  ];

  List<Widget> _digestAndSocialHighlights(BuildContext context) => [
    _item(
      context,
      Icons.mark_email_read_outlined,
      'Digest that keeps up',
      'Review notifications during active rules. Catch-up counts only unread notifications, and new arrivals become unread again.',
      action: 'Open Digest',
      destination: WhatsNewDestination.digest,
    ),
    _item(
      context,
      Icons.delete_sweep_outlined,
      'Clear active Digest entries',
      'Clear matching Digest records from Activity while keeping Insights and held notifications.',
      action: 'Open Digest',
      destination: WhatsNewDestination.digest,
    ),
    _item(
      context,
      Icons.favorite_border_rounded,
      'Follow Notiflow',
      'Find Instagram and Threads links at the bottom of Settings.',
      action: 'Open Settings',
      destination: WhatsNewDestination.settings,
    ),
  ];

  List<Widget> _highlights(BuildContext context) => [
    _item(
      context,
      Icons.history_rounded,
      'History-only recording',
      'Record notifications without app-specific rules. Quick Mute still applies.',
      action: 'Explore History',
      destination: WhatsNewDestination.history,
    ),
    _item(
      context,
      Icons.summarize_outlined,
      'Catch-up Digest',
      'Review notifications silenced during completed rule windows.',
      action: 'Open Digest',
      destination: WhatsNewDestination.digest,
    ),
    _item(
      context,
      Icons.playlist_add_check_rounded,
      'Apply rules to multiple apps',
      'Reuse saved rules across several apps.',
      action: 'Open Apps',
      destination: WhatsNewDestination.rules,
    ),
    _item(
      context,
      Icons.notifications_paused_outlined,
      'Quick Mute',
      'Temporarily mute notifications without changing your schedules.',
      action: 'Open Dashboard',
      destination: WhatsNewDestination.dashboard,
    ),
    _item(
      context,
      Icons.backup_outlined,
      'Backup and restore',
      'Export your configuration. Notification content is not included.',
      action: 'Open Backup & Data',
      destination: WhatsNewDestination.backupSettings,
    ),
  ];

  Widget _item(
    BuildContext context,
    IconData icon,
    String title,
    String description, {
    String? action,
    WhatsNewDestination? destination,
  }) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final text = dark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final muted = dark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final accent = dark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.plusJakartaSans(
                    color: text,
                    fontWeight: FontWeight.w700,
                    fontSize: 14,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  description,
                  style: GoogleFonts.plusJakartaSans(
                    color: muted,
                    fontSize: 12.5,
                    height: 1.4,
                  ),
                ),
                if (action != null && destination != null)
                  TactilePress(
                    pressedScale: 0.96,
                    enabled: true,
                    child: TextButton(
                      key: ValueKey('whats-new-${destination.name}'),
                      onPressed: () => Navigator.pop(context, destination),
                      style: TextButton.styleFrom(
                        foregroundColor: accent,
                        padding: EdgeInsets.zero,
                        alignment: Alignment.centerLeft,
                      ),
                      child: Text(
                        action,
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                        ),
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
}
