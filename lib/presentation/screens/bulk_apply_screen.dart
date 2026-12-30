import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../data/services/installed_apps_cache.dart';
import '../../domain/engine/app_category.dart';
import '../../domain/models/bulk_apply.dart';
import '../../domain/models/dual_app_detection.dart';
import '../../domain/models/managed_app.dart';
import '../../domain/models/rule_template.dart';
import '../../domain/models/schedule_rule.dart';
import '../../platform/android_notification_platform.dart';
import '../../platform/notification_platform_interface.dart';
import '../theme/app_page_route.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import 'schedule_editor_screen.dart';
import 'settings_screen.dart';
import '../widgets/stitch_header.dart';
import '../widgets/app_category_chips.dart';
import '../widgets/frosted_search_bar.dart';
import '../widgets/frosted_search_list_fade.dart';
import '../widgets/tactile_press.dart';

/// Short "Block · 9:00 AM - 5:00 PM · Mon-Fri" line for a saved rule.
String savedRuleSummary(ScheduleRepository repo, RuleTemplate t) {
  final days = switch (t.daysOfWeek) {
    final d when d.length == 7 => 'Everyday',
    final d when d.length == 5 && d.containsAll(const {1, 2, 3, 4, 5}) =>
      'Mon-Fri',
    final d when d.length == 2 && d.containsAll(const {6, 7}) => 'Weekends',
    final d => '${d.length} days/wk',
  };
  return switch (t.mode) {
    ScheduleMode.allDayBlock =>
      t.daysOfWeek.length == 7
          ? 'Permanent · All day, every day'
          : 'Block all day · $days',
    ScheduleMode.allDayAllow => 'Allow all day · $days',
    ScheduleMode.blockDuring =>
      'Block · ${repo.formatTime(t.startTime)} - ${repo.formatTime(t.endTime)} · $days',
    ScheduleMode.allowDuring =>
      'Allow · ${repo.formatTime(t.startTime)} - ${repo.formatTime(t.endTime)} · $days',
  };
}

/// Apply Rules wizard: pick saved rules, pick apps, review, apply.
///
/// Phone runs the three steps one at a time. Tablet shows rules and apps side
/// by side with the review as a bottom bar. Pops with a [BulkApplyResult] after
/// applying, or null when cancelled.
class BulkApplyScreen extends StatefulWidget {
  final ScheduleRepository repository;

  const BulkApplyScreen({super.key, required this.repository});

  @override
  State<BulkApplyScreen> createState() => _BulkApplyScreenState();
}

class _Candidate {
  final String packageName;
  final int userId;
  final String displayName;
  final ManagedApp? managed;
  final String category;

  const _Candidate({
    required this.packageName,
    this.userId = 0,
    required this.displayName,
    required this.managed,
    required this.category,
  });

  String get appKey => userId == 0 ? packageName : '$packageName#$userId';
  String get selectionKey => appKey.toLowerCase();
}

class _BulkApplyScreenState extends State<BulkApplyScreen> {
  final InstalledAppsCache _cache = InstalledAppsCache.instance;
  final TextEditingController _search = TextEditingController();
  final Set<String> _ruleIds = {};
  final Set<String> _selectedKeys = {};
  final Set<String> _pendingIcons = {};
  List<DetectedDualApp> _detectedClones = const [];
  String _category = 'all';
  int _step = 0;
  bool _applying = false;

  @override
  void initState() {
    super.initState();
    _cache.addListener(_onChanged);
    widget.repository.addListener(_onChanged);
    _search.addListener(_onChanged);
    _cache.ensureLoaded();
    _loadDetectedClones();
  }

  Future<void> _loadDetectedClones() async {
    try {
      final clones = await AndroidNotificationPlatform.getDetectedDualApps(
        includeDismissed: true,
      );
      if (!mounted) return;
      setState(() {
        _detectedClones = clones;
      });
    } catch (error) {
      debugPrint('Could not load detected dual apps for Bulk Apply: $error');
    }
  }

  @override
  void dispose() {
    _cache.removeListener(_onChanged);
    widget.repository.removeListener(_onChanged);
    _search.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (!mounted) return;
    setState(() {
      if (!widget.repository.isAssignableCategory(_category)) {
        _category = 'all';
      }
    });
  }

  List<RuleTemplate> get _selectedTemplates => [
    for (final t in widget.repository.ruleTemplates)
      if (_ruleIds.contains(t.id)) t,
  ];

  /// Managed apps first, then detected unmanaged Dual clones, then primary
  /// installed apps.
  List<_Candidate> _candidates() {
    final managed =
        [
          ...widget.repository.managedApps,
          ...widget.repository.historyApps.where((a) => !a.isDormantVault),
        ]..sort(
          (a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ),
        );
    final managedKeys = {for (final a in managed) a.appKey.toLowerCase()};
    final seenClones = <String>{};
    String categoryOf(String pkg) {
      final info = _cache.appFor(pkg);
      return widget.repository.assignedCategoryForPackage(pkg) ??
          (info == null ? 'other' : appCategoryFor(info));
    }

    return [
      for (final a in managed)
        _Candidate(
          packageName: a.packageName,
          userId: a.userId,
          displayName: a.displayName,
          managed: a,
          category: categoryOf(a.packageName),
        ),
      for (final clone in _detectedClones)
        if (!managedKeys.contains(clone.appKey.toLowerCase()) &&
            seenClones.add(clone.appKey.toLowerCase()))
          _Candidate(
            packageName: clone.packageName,
            userId: clone.userId,
            displayName: clone.displayName,
            managed: null,
            category: categoryOf(clone.packageName),
          ),
      for (final DiscoveredAppInfo a in _cache.apps)
        if (!managedKeys.contains(a.packageName.toLowerCase()))
          _Candidate(
            packageName: a.packageName,
            displayName: a.displayName,
            managed: null,
            category: widget.repository.categoryForApp(a),
          ),
    ];
  }

  List<_Candidate> _filtered(List<_Candidate> all) {
    final q = _search.text.trim().toLowerCase();
    return [
      for (final c in all)
        if ((_category == 'all' || c.category == _category) &&
            (q.isEmpty ||
                c.displayName.toLowerCase().contains(q) ||
                c.packageName.toLowerCase().contains(q)))
          c,
    ];
  }

  void _requestIcon(String pkg) {
    if (_pendingIcons.isEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final batch = _pendingIcons.toList();
        _pendingIcons.clear();
        _cache.loadIcons(batch);
      });
    }
    _pendingIcons.add(pkg);
  }

  Future<void> _apply(List<_Candidate> all) async {
    final templates = _selectedTemplates;
    final targets = [
      for (final c in all)
        if (_selectedKeys.contains(c.selectionKey))
          BulkApplyTarget(
            packageName: c.packageName,
            userId: c.userId,
            displayName: c.displayName,
            iconBytes: c.managed?.iconBytes ?? _cache.iconFor(c.packageName),
          ),
    ];
    if (templates.isEmpty || targets.isEmpty) return;
    setState(() => _applying = true);
    final result = await widget.repository.applyTemplatesToApps(
      templates: templates,
      targets: targets,
    );
    if (!mounted) return;
    Navigator.of(context).pop(result);
  }

  String _plural(int n, String word) => '$n $word${n == 1 ? '' : 's'}';

  @override
  Widget build(BuildContext context) {
    final p = _Palette.of(context);
    final all = _candidates();
    final shown = _filtered(all);
    final preview = widget.repository.previewBulkApply(
      _selectedTemplates,
      _selectedKeys,
    );

    return Scaffold(
      backgroundColor: p.bg,
      appBar: const StitchHeader(title: 'Apply Rules', showEmblem: false),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isTablet = constraints.maxWidth >= 600;
            if (isTablet) {
              return Column(
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(24, 8, 24, 12),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Expanded(
                            flex: 2,
                            child: _panel(p, _buildRulesStep(p, step: 1)),
                          ),
                          const SizedBox(width: 16),
                          Expanded(
                            flex: 3,
                            child: _panel(
                              p,
                              _buildAppsStep(p, all, shown, step: 2),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  _buildTabletReviewBar(p, all, preview),
                ],
              );
            }
            return Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
                  child: _StepIndicator(palette: p, step: _step),
                ),
                Expanded(
                  child: switch (_step) {
                    0 => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: _buildRulesStep(p, step: 1),
                    ),
                    1 => Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: _buildAppsStep(p, all, shown, step: 2),
                    ),
                    _ => _buildReview(p, all, preview),
                  },
                ),
                _buildPhoneBottomBar(p, all, preview),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _panel(_Palette p, Widget child) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      decoration: BoxDecoration(
        color: p.containerLow,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.border),
      ),
      child: child,
    );
  }

  Widget _stepHeading(
    _Palette p,
    int step,
    String title,
    String subtitle, {
    Widget? trailing,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'STEP $step',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 1.0,
                    color: p.primary,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  title,
                  style: GoogleFonts.newsreader(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: p.textMain,
                  ),
                ),
                AnimatedSwitcher(
                  duration: PresentationMotion.reduce(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...previousChildren, ?currentChild],
                  ),
                  child: Text(
                    subtitle,
                    key: ValueKey(subtitle),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12.5,
                      color: p.textMuted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Step 1: saved rules
  // ---------------------------------------------------------------------------
  Future<void> _createRule() async {
    final created = await Navigator.of(context).push<RuleTemplate>(
      AppPageRoute(
        builder: (_) => ScheduleEditorScreen(
          repository: widget.repository,
          createTemplate: true,
        ),
      ),
    );
    if (created == null || !mounted) return;
    setState(() => _ruleIds.add(created.id));
  }

  Widget _newRuleTile(_Palette p) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        key: const ValueKey('bulk-new-rule'),
        onTap: _createRule,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.primary.withValues(alpha: 0.5)),
          ),
          child: Row(
            children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  color: p.primary.withValues(alpha: p.isDark ? 0.18 : 0.1),
                  shape: BoxShape.circle,
                ),
                child: Icon(Icons.add_rounded, size: 22, color: p.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'New rule',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w700,
                        color: p.primary,
                      ),
                    ),
                    Text(
                      'Create a rule and select it',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: p.textMuted,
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
  }

  Widget _buildRulesStep(_Palette p, {required int step}) {
    final templates = widget.repository.ruleTemplates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _stepHeading(
          p,
          step,
          'Choose rules',
          _ruleIds.isEmpty
              ? 'Pick saved rules or create a new one.'
              : '${_plural(_ruleIds.length, 'rule')} selected',
        ),
        Expanded(
          child: HeaderScrollTransition(
            backgroundColor: MediaQuery.sizeOf(context).width >= 600
                ? p.containerLow
                : p.bg,
            child: ListView.separated(
              padding: const EdgeInsets.only(bottom: 16),
              itemCount: templates.length + 2,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                if (i == 0) return _newRuleTile(p);
                i--;
                if (i == templates.length) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'New rules are also saved to Settings → Saved Rules.',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 11.5,
                        color: p.textMuted,
                      ),
                    ),
                  );
                }
                final t = templates[i];
                final selected = _ruleIds.contains(t.id);
                final isBlock =
                    t.mode == ScheduleMode.blockDuring ||
                    t.mode == ScheduleMode.allDayBlock;
                return _SelectableTile(
                  key: ValueKey('bulk-rule-${t.id}'),
                  palette: p,
                  selected: selected,
                  onTap: () => setState(() {
                    if (!_ruleIds.remove(t.id)) _ruleIds.add(t.id);
                  }),
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: p.primary.withValues(alpha: p.isDark ? 0.18 : 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      isBlock
                          ? Icons.do_not_disturb_on_outlined
                          : Icons.notifications_active_outlined,
                      size: 20,
                      color: p.primary,
                    ),
                  ),
                  title: t.name,
                  subtitle: savedRuleSummary(widget.repository, t),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Step 2: apps
  // ---------------------------------------------------------------------------
  Widget _buildAppsStep(
    _Palette p,
    List<_Candidate> all,
    List<_Candidate> shown, {
    required int step,
  }) {
    final allShownSelected =
        shown.isNotEmpty &&
        shown.every((c) => _selectedKeys.contains(c.selectionKey));
    final compactKeyboard =
        MediaQuery.sizeOf(context).width < 600 &&
        MediaQuery.viewInsetsOf(context).bottom > 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (!compactKeyboard) ...[
          _stepHeading(
            p,
            step,
            'Choose apps',
            _selectedKeys.isEmpty
                ? 'Apps you don\'t manage yet are added.'
                : '${_plural(_selectedKeys.length, 'app')} selected',
            trailing: shown.isEmpty
                ? null
                : TactilePress(
                    pressedScale: 0.96,
                    enabled: true,
                    child: TextButton(
                      key: const ValueKey('bulk-select-all'),
                      onPressed: () => setState(() {
                        if (allShownSelected) {
                          _selectedKeys.removeAll(
                            shown.map((c) => c.selectionKey),
                          );
                        } else {
                          _selectedKeys.addAll(
                            shown.map((c) => c.selectionKey),
                          );
                        }
                      }),
                      style: TextButton.styleFrom(
                        foregroundColor: p.primary,
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        allShownSelected ? 'Clear' : 'Select all',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
          ),
          Builder(
            builder: (context) {
              final allCats = widget.repository.allAppCategories;
              final counts = <String, int>{'all': all.length};
              for (final item in all) {
                counts[item.category] = (counts[item.category] ?? 0) + 1;
              }
              return AppCategoryChips(
                selected: _category,
                categories: allCats,
                counts: counts,
                onSelected: (key) => setState(() => _category = key),
                onManageCategories: () => Navigator.of(context).push(
                  AppPageRoute<void>(
                    builder: (_) => SettingsScreen(
                      repository: widget.repository,
                      showBackButton: true,
                      initialCategory: SettingsCategory.appCategories,
                      openInitialCategory: true,
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
        ],
        Expanded(
          key: const ValueKey('bulk-apps-content'),
          child: Stack(
            children: [
              Positioned.fill(
                child: HeaderScrollTransition(
                  backgroundColor: MediaQuery.sizeOf(context).width >= 600
                      ? p.containerLow
                      : p.bg,
                  child: FrostedSearchListFade(
                    startFromBottom: 104,
                    child: !_cache.isLoaded && all.isEmpty
                        ? Center(
                            child: CircularProgressIndicator(color: p.primary),
                          )
                        : shown.isEmpty
                        ? Center(
                            child: Text(
                              'No matching apps',
                              style: GoogleFonts.plusJakartaSans(
                                fontWeight: FontWeight.w600,
                                color: p.textMuted,
                              ),
                            ),
                          )
                        : ListView.separated(
                            key: const ValueKey('bulk-apps-list'),
                            padding: const EdgeInsets.only(bottom: 96),
                            itemCount: shown.length,
                            separatorBuilder: (_, _) =>
                                const SizedBox(height: 8),
                            itemBuilder: (context, i) {
                              final c = shown[i];
                              final selected = _selectedKeys.contains(
                                c.selectionKey,
                              );
                              final icon =
                                  c.managed?.iconBytes ??
                                  _cache.iconFor(c.packageName);
                              if (icon == null) _requestIcon(c.packageName);
                              final ruleCount = c.managed == null
                                  ? 0
                                  : widget.repository
                                        .getRulesForApp(c.managed!.id)
                                        .length;
                              final statusText = c.managed == null
                                  ? 'Not managed yet'
                                  : ruleCount == 0
                                  ? 'Managed · no rules'
                                  : 'Managed · ${_plural(ruleCount, 'rule')}';
                              return _SelectableTile(
                                key: ValueKey('bulk-app-${c.appKey}'),
                                palette: p,
                                selected: selected,
                                dense: true,
                                onTap: () => setState(() {
                                  if (!_selectedKeys.remove(c.selectionKey)) {
                                    _selectedKeys.add(c.selectionKey);
                                  }
                                }),
                                leading: _AppIcon(
                                  palette: p,
                                  icon: icon,
                                  name: c.displayName,
                                  size: 38,
                                ),
                                title: c.displayName,
                                subtitle: c.userId != 0
                                    ? 'Profile ${c.userId} · $statusText'
                                    : statusText,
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
                  fieldKey: const ValueKey('bulk-search'),
                  controller: _search,
                  hint: 'Search apps',
                  textColor: p.textMain,
                  hintColor: p.textMuted,
                  backgroundColor: p.containerLow,
                  borderColor: p.border,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Step 3: review (phone) / review bar (tablet)
  // ---------------------------------------------------------------------------
  String _reviewHeadline() =>
      '${_plural(_ruleIds.length, 'rule')} → ${_plural(_selectedKeys.length, 'app')}';

  String _reviewDetail(({int toAdd, int skipped}) preview) {
    final parts = [_plural(preview.toAdd, 'new schedule')];
    if (preview.skipped > 0) parts.add('${preview.skipped} already applied');
    return parts.join(' · ');
  }

  Widget _buildReview(
    _Palette p,
    List<_Candidate> all,
    ({int toAdd, int skipped}) preview,
  ) {
    final templates = _selectedTemplates;
    final apps = [
      for (final c in all)
        if (_selectedKeys.contains(c.selectionKey)) c,
    ];
    final newApps = apps.where((c) => c.managed == null).length;

    Widget section(String title, List<Widget> children) {
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: p.containerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: p.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              title,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: p.textMuted,
              ),
            ),
            const SizedBox(height: 8),
            ...children,
          ],
        ),
      );
    }

    return HeaderScrollTransition(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
        children: [
          _stepHeading(p, 3, 'Review', 'Check everything before applying.'),
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: p.primary.withValues(alpha: p.isDark ? 0.14 : 0.08),
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: p.primary.withValues(alpha: 0.4)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _reviewHeadline(),
                  style: GoogleFonts.newsreader(
                    fontSize: 22,
                    fontWeight: FontWeight.w600,
                    color: p.textMain,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _reviewDetail(preview),
                  key: const ValueKey('bulk-review-line'),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: p.primary,
                  ),
                ),
                if (preview.skipped > 0 || newApps > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    [
                      if (preview.skipped > 0)
                        'Apps that already have a rule are skipped for it.',
                      if (newApps > 0)
                        '${_plural(newApps, 'app')} will be added to Notiflow.',
                    ].join(' '),
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 12,
                      height: 1.4,
                      color: p.textMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
          section('RULES', [
            for (final t in templates)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      t.name,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: p.textMain,
                      ),
                    ),
                    Text(
                      savedRuleSummary(widget.repository, t),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
          ]),
          const SizedBox(height: 12),
          section('APPS', [
            for (final c in apps)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    _AppIcon(
                      palette: p,
                      icon:
                          c.managed?.iconBytes ?? _cache.iconFor(c.packageName),
                      name: c.displayName,
                      size: 30,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        c.userId != 0
                            ? '${c.displayName} (Profile ${c.userId})'
                            : c.displayName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w600,
                          color: p.textMain,
                        ),
                      ),
                    ),
                    if (c.managed == null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: p.secContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          'NEW',
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: p.onSecContainer,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
          ]),
        ],
      ),
    );
  }

  Widget _applyButton(
    _Palette p,
    List<_Candidate> all,
    ({int toAdd, int skipped}) preview,
  ) {
    final ready = _ruleIds.isNotEmpty && _selectedKeys.isNotEmpty;
    final enabled = ready && preview.toAdd > 0 && !_applying;
    return TactilePress(
      pressedScale: 0.96,
      enabled: enabled,
      child: FilledButton(
        key: const ValueKey('bulk-apply'),
        onPressed: enabled ? () => _apply(all) : null,
        style: _filledStyle(p),
        child: _applying
            ? SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: p.onPrimary,
                ),
              )
            : Text(
                ready && preview.toAdd == 0 ? 'Already applied' : 'Apply',
                style: GoogleFonts.plusJakartaSans(fontWeight: FontWeight.w700),
              ),
      ),
    );
  }

  ButtonStyle _filledStyle(_Palette p) => FilledButton.styleFrom(
    backgroundColor: p.primary,
    foregroundColor: p.onPrimary,
    padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 24),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );

  Widget _buildPhoneBottomBar(
    _Palette p,
    List<_Candidate> all,
    ({int toAdd, int skipped}) preview,
  ) {
    final canNext = switch (_step) {
      0 => _ruleIds.isNotEmpty,
      1 => _selectedKeys.isNotEmpty,
      _ => false,
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: p.bg,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          if (_step > 0) ...[
            Expanded(
              child: TactilePress(
                pressedScale: 0.96,
                enabled: !_applying,
                child: OutlinedButton(
                  key: const ValueKey('bulk-back'),
                  onPressed: _applying ? null : () => setState(() => _step--),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: p.textMain,
                    side: BorderSide(color: p.border),
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  child: Text(
                    'Back',
                    style: GoogleFonts.plusJakartaSans(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
          ],
          Expanded(
            child: _step == 2
                ? _applyButton(p, all, preview)
                : TactilePress(
                    pressedScale: 0.96,
                    enabled: canNext,
                    child: FilledButton(
                      key: const ValueKey('bulk-next'),
                      onPressed: canNext ? () => setState(() => _step++) : null,
                      style: _filledStyle(p),
                      child: Text(
                        'Next',
                        style: GoogleFonts.plusJakartaSans(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabletReviewBar(
    _Palette p,
    List<_Candidate> all,
    ({int toAdd, int skipped}) preview,
  ) {
    final ready = _ruleIds.isNotEmpty && _selectedKeys.isNotEmpty;
    return Container(
      padding: const EdgeInsets.fromLTRB(24, 14, 24, 16),
      decoration: BoxDecoration(
        color: p.containerLow,
        border: Border(top: BorderSide(color: p.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedSwitcher(
                  duration: PresentationMotion.reduce(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...previousChildren, ?currentChild],
                  ),
                  child: Text(
                    ready ? _reviewHeadline() : 'Choose rules and apps',
                    key: ValueKey(
                      ready ? _reviewHeadline() : 'Choose rules and apps',
                    ),
                    style: GoogleFonts.newsreader(
                      fontSize: 20,
                      fontWeight: FontWeight.w600,
                      color: p.textMain,
                    ),
                  ),
                ),
                AnimatedSwitcher(
                  duration: PresentationMotion.reduce(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 180),
                  switchInCurve: Curves.easeOut,
                  switchOutCurve: Curves.easeIn,
                  layoutBuilder: (currentChild, previousChildren) => Stack(
                    alignment: Alignment.centerLeft,
                    children: [...previousChildren, ?currentChild],
                  ),
                  child: KeyedSubtree(
                    key: ValueKey(
                      ready
                          ? _reviewDetail(preview)
                          : 'Pick at least one rule and one app to continue.',
                    ),
                    child: Text(
                      ready
                          ? _reviewDetail(preview)
                          : 'Pick at least one rule and one app to continue.',
                      key: const ValueKey('bulk-review-line'),
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12.5,
                        fontWeight: ready ? FontWeight.w600 : FontWeight.w400,
                        color: ready ? p.primary : p.textMuted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          _applyButton(p, all, preview),
        ],
      ),
    );
  }
}

class _Palette {
  final bool isDark;
  final Color bg;
  final Color container;
  final Color containerLow;
  final Color containerHigh;
  final Color border;
  final Color textMain;
  final Color textMuted;
  final Color primary;
  final Color onPrimary;
  final Color secContainer;
  final Color onSecContainer;

  const _Palette({
    required this.isDark,
    required this.bg,
    required this.container,
    required this.containerLow,
    required this.containerHigh,
    required this.border,
    required this.textMain,
    required this.textMuted,
    required this.primary,
    required this.onPrimary,
    required this.secContainer,
    required this.onSecContainer,
  });

  factory _Palette.of(BuildContext context) {
    final d = Theme.of(context).brightness == Brightness.dark;
    return _Palette(
      isDark: d,
      bg: d ? AppTheme.darkBackground : AppTheme.lightBackground,
      container: d
          ? AppTheme.darkSurfaceContainer
          : AppTheme.lightSurfaceContainer,
      containerLow: d
          ? AppTheme.darkSurfaceContainerLow
          : AppTheme.lightSurfaceContainerLow,
      containerHigh: d
          ? AppTheme.darkSurfaceContainerHigh
          : AppTheme.lightSurfaceContainerHigh,
      border: d
          ? AppTheme.darkOutlineVariant.withValues(alpha: 0.3)
          : AppTheme.lightOutlineVariant.withValues(alpha: 0.35),
      textMain: d ? AppTheme.darkOnSurface : AppTheme.lightOnSurface,
      textMuted: d
          ? AppTheme.darkOnSurfaceVariant
          : AppTheme.lightOnSurfaceVariant,
      primary: d ? AppTheme.darkPrimary : AppTheme.lightPrimary,
      onPrimary: d ? AppTheme.darkOnPrimary : AppTheme.lightOnPrimary,
      secContainer: d
          ? AppTheme.darkSecondaryContainer
          : AppTheme.lightSecondaryContainer,
      onSecContainer: d
          ? AppTheme.darkOnSecondaryContainer
          : AppTheme.lightOnSecondaryContainer,
    );
  }
}

class _StepIndicator extends StatelessWidget {
  final _Palette palette;
  final int step;

  const _StepIndicator({required this.palette, required this.step});

  @override
  Widget build(BuildContext context) {
    final p = palette;
    const labels = ['Rules', 'Apps', 'Review'];
    return Row(
      children: [
        for (var i = 0; i < labels.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AnimatedContainer(
                  duration: PresentationMotion.reduce(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 200),
                  height: 4,
                  decoration: BoxDecoration(
                    color: i <= step ? p.primary : p.containerHigh,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${i + 1}. ${labels[i]}',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: i == step ? FontWeight.w700 : FontWeight.w500,
                    color: i == step ? p.textMain : p.textMuted,
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _SelectableTile extends StatelessWidget {
  final _Palette palette;
  final bool selected;
  final bool dense;
  final VoidCallback onTap;
  final Widget leading;
  final String title;
  final String subtitle;

  const _SelectableTile({
    super.key,
    required this.palette,
    required this.selected,
    required this.onTap,
    required this.leading,
    required this.title,
    required this.subtitle,
    this.dense = false,
  });

  @override
  Widget build(BuildContext context) {
    final p = palette;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: PresentationMotion.reduce(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          padding: EdgeInsets.symmetric(
            horizontal: 12,
            vertical: dense ? 10 : 12,
          ),
          decoration: BoxDecoration(
            color: selected
                ? p.primary.withValues(alpha: p.isDark ? 0.14 : 0.08)
                : p.container,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected ? p.primary.withValues(alpha: 0.6) : p.border,
            ),
          ),
          child: Row(
            children: [
              leading,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: p.textMain,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: p.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              AnimatedScale(
                scale: selected ? 1.0 : 0.85,
                duration: PresentationMotion.reduce(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 180),
                curve: Curves.easeOutBack,
                child: Icon(
                  selected
                      ? Icons.check_circle_rounded
                      : Icons.radio_button_unchecked_rounded,
                  size: 22,
                  color: selected ? p.primary : p.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AppIcon extends StatelessWidget {
  final _Palette palette;
  final Uint8List? icon;
  final String name;
  final double size;

  const _AppIcon({
    required this.palette,
    required this.icon,
    required this.name,
    required this.size,
  });

  @override
  Widget build(BuildContext context) {
    final bytes = icon;
    return ClipRRect(
      borderRadius: BorderRadius.circular(size * 0.25),
      child: SizedBox(
        width: size,
        height: size,
        child: bytes != null
            ? Image.memory(bytes, fit: BoxFit.cover, gaplessPlayback: true)
            : Container(
                color: palette.containerHigh,
                alignment: Alignment.center,
                child: Text(
                  name.isEmpty ? '?' : name[0].toUpperCase(),
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: size * 0.4,
                    fontWeight: FontWeight.w700,
                    color: palette.textMuted,
                  ),
                ),
              ),
      ),
    );
  }
}
