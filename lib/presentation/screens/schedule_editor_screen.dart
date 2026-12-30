import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../domain/models/managed_app.dart';
import '../../domain/models/rule_template.dart';
import '../../domain/models/schedule_rule.dart';
import '../theme/app_theme.dart';
import '../theme/presentation_motion.dart';
import '../widgets/sliding_floating_action.dart';
import '../widgets/stitch_header.dart';
import '../widgets/stitch_switch.dart';
import '../widgets/app_toast.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_time_picker.dart';
import '../widgets/tactile_press.dart';

/// Schedule Rule Editor matching Botanical Sanctuary & Nocturne specifications:
/// - Seamless header (no bottom border, integrated canvas)
/// - "QUICK LOAD TEMPLATE / SAVED RULE" dropdown with placeholder "Choose a rule"
/// - Autofills entire rule form upon template selection
/// - Block vs Allow radio cards with organic botanical accents
/// - Starts / Ends At time cards with duration math & overnight badge
/// - Recurrence day presets & 7 individual day toggle buttons
/// - Deduplicates and cycles newly saved custom rules into localDB templates
class ScheduleEditorScreen extends StatefulWidget {
  final ScheduleRepository repository;
  final ManagedApp? app;
  final ManagedApp? targetApp;
  final ManagedApp? newApp;
  final ScheduleRule? existingRule;

  /// When set, the screen edits this saved rule instead of an app's schedule.
  final RuleTemplate? editingTemplate;

  /// When true, the screen creates a new saved rule and pops with it.
  final bool createTemplate;

  const ScheduleEditorScreen({
    super.key,
    required this.repository,
    this.app,
    this.targetApp,
    this.newApp,
    this.existingRule,
    this.editingTemplate,
    this.createTemplate = false,
  });

  @override
  State<ScheduleEditorScreen> createState() => _ScheduleEditorScreenState();
}

class _ScheduleEditorScreenState extends State<ScheduleEditorScreen> {
  late final TextEditingController _nameController;
  late ScheduleMode _mode;
  late int _startHour;
  late int _startMinute;
  late int _endHour;
  late int _endMinute;
  late Set<int> _daysOfWeek;
  late bool _allowUrgent;
  int _savedStartHour = 9;
  int _savedStartMinute = 0;
  int _savedEndHour = 17;
  int _savedEndMinute = 0;
  Set<int> _savedDaysOfWeek = {1, 2, 3, 4, 5};
  String? _selectedTemplateId;
  bool _isSaving = false;

  bool get _isEditingTemplate =>
      widget.editingTemplate != null || widget.createTemplate;

  bool get _isBlockMode =>
      _mode == ScheduleMode.blockDuring || _mode == ScheduleMode.allDayBlock;

  bool get _isAllowMode =>
      _mode == ScheduleMode.allowDuring || _mode == ScheduleMode.allDayAllow;

  bool get _isPermanentBlock => _mode == ScheduleMode.allDayBlock;

  bool get _isMidnightToMidnight =>
      _mode == ScheduleMode.blockDuring &&
      _startHour == 0 &&
      _startMinute == 0 &&
      _endHour == 0 &&
      _endMinute == 0;

  ManagedApp get _effectiveApp {
    final explicit = widget.app ?? widget.targetApp ?? widget.newApp;
    if (explicit != null) return explicit;
    final apps = widget.repository.managedApps;
    if (apps.isNotEmpty) return apps.first;
    final now = DateTime.now();
    return ManagedApp(
      id: 'app_default',
      packageName: 'com.android.settings',
      displayName: 'Selected App',
      createdAt: now,
      updatedAt: now,
    );
  }

  @override
  void initState() {
    super.initState();
    final rule = widget.existingRule;
    final template = widget.editingTemplate;
    if (template != null) {
      _nameController = TextEditingController(text: template.name);
      _mode = template.mode;
      _startHour = template.startTime.hour;
      _startMinute = template.startTime.minute;
      _endHour = template.endTime.hour;
      _endMinute = template.endTime.minute;
      _daysOfWeek = Set<int>.from(template.daysOfWeek);
      _allowUrgent = template.allowVipContacts;
    } else if (rule != null) {
      _nameController = TextEditingController(
        text: (rule.name != null && rule.name!.trim().isNotEmpty)
            ? rule.name!
            : 'Focus Schedule',
      );
      _mode = rule.mode;
      _startHour = rule.startTime.hour;
      _startMinute = rule.startTime.minute;
      _endHour = rule.endTime.hour;
      _endMinute = rule.endTime.minute;
      _daysOfWeek = Set<int>.from(rule.daysOfWeek);
      _allowUrgent = rule.allowVipContacts;
    } else {
      _nameController = TextEditingController(
        text: widget.createTemplate ? '' : RuleTemplate.defaultWorkFocus.name,
      );
      _mode = ScheduleMode.blockDuring;
      _startHour = 9;
      _startMinute = 0;
      _endHour = 17;
      _endMinute = 0;
      _daysOfWeek = {1, 2, 3, 4, 5};
      _allowUrgent = true;
    }
    if (_mode != ScheduleMode.allDayBlock &&
        !(_startHour == 0 &&
            _startMinute == 0 &&
            _endHour == 0 &&
            _endMinute == 0)) {
      _savedStartHour = _startHour;
      _savedStartMinute = _startMinute;
      _savedEndHour = _endHour;
      _savedEndMinute = _endMinute;
      _savedDaysOfWeek = Set<int>.from(_daysOfWeek);
    }
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  void _restoreSavedSchedule() {
    _startHour = _savedStartHour;
    _startMinute = _savedStartMinute;
    _endHour = _savedEndHour;
    _endMinute = _savedEndMinute;
    _daysOfWeek = Set<int>.from(_savedDaysOfWeek);
  }

  void _setPermanentBlock(bool enabled) {
    setState(() {
      _selectedTemplateId = null;
      if (enabled) {
        if (_mode != ScheduleMode.allDayBlock &&
            !(_startHour == 0 &&
                _startMinute == 0 &&
                _endHour == 0 &&
                _endMinute == 0)) {
          _savedStartHour = _startHour;
          _savedStartMinute = _startMinute;
          _savedEndHour = _endHour;
          _savedEndMinute = _endMinute;
          _savedDaysOfWeek = Set<int>.from(_daysOfWeek);
        }
        _mode = ScheduleMode.allDayBlock;
        _startHour = 0;
        _startMinute = 0;
        _endHour = 0;
        _endMinute = 0;
        _daysOfWeek = {1, 2, 3, 4, 5, 6, 7};
      } else {
        _mode = ScheduleMode.blockDuring;
        _restoreSavedSchedule();
      }
    });
  }

  void _onTemplateSelected(RuleTemplate template) {
    setState(() {
      _selectedTemplateId = template.id;
      _nameController.text = template.name;
      _mode = template.mode;
      _startHour = template.startTime.hour;
      _startMinute = template.startTime.minute;
      _endHour = template.endTime.hour;
      _endMinute = template.endTime.minute;
      _daysOfWeek = Set<int>.from(template.daysOfWeek);
      _allowUrgent = template.allowVipContacts;
      if (template.mode != ScheduleMode.allDayBlock &&
          !(_startHour == 0 &&
              _startMinute == 0 &&
              _endHour == 0 &&
              _endMinute == 0)) {
        _savedStartHour = _startHour;
        _savedStartMinute = _startMinute;
        _savedEndHour = _endHour;
        _savedEndMinute = _endMinute;
        _savedDaysOfWeek = Set<int>.from(_daysOfWeek);
      }
    });
  }

  int _calculateSpanHours() {
    int startM = _startHour * 60 + _startMinute;
    int endM = _endHour * 60 + _endMinute;
    if (endM <= startM) {
      endM += 24 * 60;
    }
    return ((endM - startM) / 60).round();
  }

  bool get _isOvernight {
    final startM = _startHour * 60 + _startMinute;
    final endM = _endHour * 60 + _endMinute;
    return endM < startM;
  }

  Future<void> _pickTime({required bool isStart}) async {
    final initialTime = TimeOfDay(
      hour: isStart ? _startHour : _endHour,
      minute: isStart ? _startMinute : _endMinute,
    );

    final time = await showAppTimePicker(
      context: context,
      initialTime: initialTime,
      use24HourFormat: widget.repository.use24HourFormat,
    );

    if (time != null) {
      setState(() {
        _selectedTemplateId = null; // custom adjustment
        if (isStart) {
          _startHour = time.hour;
          _startMinute = time.minute;
        } else {
          _endHour = time.hour;
          _endMinute = time.minute;
        }
      });
    }
  }

  void _applyDayPreset(String preset) {
    setState(() {
      _selectedTemplateId = null;
      if (preset == 'everyday') {
        _daysOfWeek = {1, 2, 3, 4, 5, 6, 7};
      } else if (preset == 'weekdays') {
        _daysOfWeek = {1, 2, 3, 4, 5};
      } else if (preset == 'weekends') {
        _daysOfWeek = {6, 7};
      }
    });
  }

  void _toggleDay(int day) {
    setState(() {
      _selectedTemplateId = null;
      if (_daysOfWeek.contains(day)) {
        if (_daysOfWeek.length > 1) {
          _daysOfWeek.remove(day);
        }
      } else {
        _daysOfWeek.add(day);
      }
    });
  }

  String? _draftRuleId;

  Future<void> _handleSave() async {
    if (_isEditingTemplate) return _handleSaveTemplate();
    setState(() => _isSaving = true);
    final now = DateTime.now();
    final trimmedName = _nameController.text.trim();
    final ruleId =
        widget.existingRule?.id ??
        (_draftRuleId ??=
            'rule_${_effectiveApp.id}_${now.millisecondsSinceEpoch}');

    final rule = ScheduleRule(
      id: ruleId,
      appId: widget.existingRule?.appId ?? _effectiveApp.id,
      name: trimmedName.isNotEmpty ? trimmedName : 'Focus Schedule',
      enabled: widget.existingRule?.enabled ?? true,
      mode: _mode,
      startTime: TimeOfDayValue(hour: _startHour, minute: _startMinute),
      endTime: TimeOfDayValue(hour: _endHour, minute: _endMinute),
      daysOfWeek: _daysOfWeek,
      allowVipContacts: _allowUrgent,
      createdAt: widget.existingRule?.createdAt ?? now,
      updatedAt: now,
    );

    try {
      await widget.repository.saveRule(
        rule,
        autoSaveTemplate: true,
        newApp: widget.newApp,
        ensureApp: widget.newApp == null ? (widget.app ?? widget.targetApp) : null,
      );
    } on NativeSyncException catch (error, stack) {
      debugPrint('Schedule saved locally but native sync failed: $error\n$stack');
      if (mounted) {
        setState(() => _isSaving = false);
        AppToast.show(
          context,
          message:
              'Saved locally, but could not sync to the notification service. Tap Save to retry.',
          type: AppToastType.warning,
        );
      }
      return;
    } catch (error, stack) {
      debugPrint('Could not save schedule: $error\n$stack');
      if (mounted) {
        setState(() => _isSaving = false);
        AppToast.show(
          context,
          message: 'Could not save the schedule. Please try again.',
          type: AppToastType.error,
        );
      }
      return;
    }
    if (mounted) {
      setState(() => _isSaving = false);
      AppToast.show(context, message: 'Schedule rule saved successfully!');
      Navigator.pop(context, true);
    }
  }

  void _showToast(String message, {bool error = false}) {
    AppToast.show(
      context,
      message: message,
      type: error ? AppToastType.error : AppToastType.success,
    );
  }

  Future<void> _handleSaveTemplate() async {
    if (widget.createTemplate) return _handleCreateTemplate();
    final original = widget.editingTemplate!;
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showToast('Please enter a rule name.', error: true);
      return;
    }
    if (_daysOfWeek.isEmpty) {
      _showToast('Please choose at least one day.', error: true);
      return;
    }

    final updated = original.copyWith(
      name: name,
      mode: _mode,
      startTime: TimeOfDayValue(hour: _startHour, minute: _startMinute),
      endTime: TimeOfDayValue(hour: _endHour, minute: _endMinute),
      daysOfWeek: Set<int>.from(_daysOfWeek),
      allowVipContacts: _allowUrgent,
    );

    final duplicate = widget.repository.findDuplicateTemplate(updated);
    if (duplicate != null) {
      final saveAnyway = await _confirmDuplicate(duplicate.name);
      if (saveAnyway != true || !mounted) return;
    }

    setState(() => _isSaving = true);
    final saved = await widget.repository.updateRuleTemplate(updated);
    if (!mounted) return;
    setState(() => _isSaving = false);
    if (!saved) {
      _showToast('Could not save this rule.', error: true);
      return;
    }
    _showToast('Saved rule updated.');
    Navigator.pop(context);
  }

  Future<void> _handleCreateTemplate() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      _showToast('Please enter a rule name.', error: true);
      return;
    }
    if (_daysOfWeek.isEmpty) {
      _showToast('Please choose at least one day.', error: true);
      return;
    }
    final created = RuleTemplate(
      id: 'template_${DateTime.now().millisecondsSinceEpoch}',
      name: name,
      mode: _mode,
      startTime: TimeOfDayValue(hour: _startHour, minute: _startMinute),
      endTime: TimeOfDayValue(hour: _endHour, minute: _endMinute),
      daysOfWeek: Set<int>.from(_daysOfWeek),
      allowVipContacts: _allowUrgent,
      createdAt: DateTime.now(),
    );

    // Saved rules can't share the same schedule, so offer the existing one.
    final duplicate = widget.repository.findDuplicateTemplate(created);
    if (duplicate != null) {
      final useExisting = await _confirmDuplicate(
        duplicate.name,
        message:
            '"${duplicate.name}" already has the same behaviour, times and days. Use it instead?',
        confirmLabel: 'Use ${duplicate.name}',
      );
      if (useExisting == true && mounted) Navigator.pop(context, duplicate);
      return;
    }

    setState(() => _isSaving = true);
    final saved = await widget.repository.saveRuleTemplate(created);
    if (!mounted) return;
    setState(() => _isSaving = false);
    _showToast('Saved rule created.');
    Navigator.pop(context, saved);
  }

  Future<bool?> _confirmDuplicate(
    String otherName, {
    String? message,
    String confirmLabel = 'Save anyway',
  }) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AppConfirmationDialog(
        title: 'Same as another rule',
        message:
            message ??
            '"$otherName" already has the same behaviour, times and days. Save anyway?',
        confirmLabel: confirmLabel,
        onCancel: () => Navigator.of(ctx).pop(false),
        onConfirm: () => Navigator.of(ctx).pop(true),
      ),
    );
  }

  String _formatTimeDisplay(int hour, int minute) {
    return widget.repository.formatTimeOfDay(hour, minute);
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? AppTheme.darkBackground : AppTheme.lightBackground;
    final cardBg = isDark
        ? AppTheme.darkSurfaceContainerLow
        : AppTheme.lightSurfaceContainerLow;
    final cardBgHighest = isDark
        ? AppTheme.darkSurfaceContainerHighest
        : AppTheme.lightSurfaceContainer;
    final borderCol = isDark
        ? AppTheme.darkOutlineVariant
        : AppTheme.lightOutlineVariant;
    final textMain = isDark ? AppTheme.darkOnSurface : AppTheme.lightOnSurface;
    final textMuted = isDark
        ? AppTheme.darkOnSurfaceVariant
        : AppTheme.lightOnSurfaceVariant;
    final primaryCol = isDark ? AppTheme.darkPrimary : AppTheme.lightPrimary;
    final primaryContainerCol = isDark
        ? AppTheme.darkPrimaryContainer
        : AppTheme.lightPrimaryContainer;

    final spanHours = _calculateSpanHours();
    final templates = widget.repository.savedTemplates;
    final reducedMotion = PresentationMotion.reduce(context);
    final animDuration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 220);
    final shortAnimDuration = reducedMotion
        ? Duration.zero
        : const Duration(milliseconds: 160);

    return Scaffold(
      backgroundColor: bg,
      floatingActionButton: SlidingFloatingAction(
        isVisible: true,
        exitWithRoute: true,
        child: FloatingActionButton.extended(
          key: const ValueKey('schedule-save-fab'),
          heroTag: 'schedule-save-fab',
          onPressed: _isSaving ? null : _handleSave,
          backgroundColor: primaryCol,
          foregroundColor: isDark ? const Color(0xFF482900) : Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          icon: _isSaving
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: isDark ? const Color(0xFF482900) : Colors.white,
                  ),
                )
              : const Icon(Icons.check_rounded, size: 20),
          label: Text(
            'Save',
            style: GoogleFonts.plusJakartaSans(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
        ),
      ),
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: Container(
          color: bg,
          padding: EdgeInsets.only(
            top: MediaQuery.of(context).padding.top,
            left: 20,
            right: 16,
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  widget.createTemplate
                      ? 'New Rule'
                      : _isEditingTemplate
                      ? 'Edit Saved Rule'
                      : 'Schedule Rule Editor',
                  style: AppTheme.headerTitleStyle(context, textMain),
                ),
              ),
            ],
          ),
        ),
      ),
      body: HeaderScrollTransition(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final useTwoColumns = constraints.maxWidth >= 760;

            final templateAndNameColumn = Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!_isEditingTemplate) ...[
                  // QUICK LOAD TEMPLATE / SAVED RULE Dropdown
                  Text(
                    'QUICK LOAD TEMPLATE / SAVED RULE',
                    style: GoogleFonts.plusJakartaSans(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.8,
                      color: textMuted,
                    ),
                  ),
                  const SizedBox(height: 8),
                  LayoutBuilder(
                    builder: (context, box) {
                      final menuWidth = box.maxWidth;
                      RuleTemplate? selectedTemplate;
                      for (final t in templates) {
                        if (t.id == _selectedTemplateId) selectedTemplate = t;
                      }
                      return MenuAnchor(
                        alignmentOffset: const Offset(0, 6),
                        style: MenuStyle(
                          backgroundColor: WidgetStatePropertyAll(cardBg),
                          surfaceTintColor: const WidgetStatePropertyAll(
                            Colors.transparent,
                          ),
                          elevation: const WidgetStatePropertyAll(6),
                          minimumSize: WidgetStatePropertyAll(
                            Size(menuWidth, 0),
                          ),
                          maximumSize: WidgetStatePropertyAll(
                            Size(menuWidth, 320),
                          ),
                          padding: const WidgetStatePropertyAll(
                            EdgeInsets.symmetric(vertical: 6),
                          ),
                          shape: WidgetStatePropertyAll(
                            RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: borderCol),
                            ),
                          ),
                        ),
                        menuChildren: templates.map((tmpl) {
                          final isSelected = tmpl.id == _selectedTemplateId;
                          return MenuItemButton(
                            key: ValueKey('template-menu-item-${tmpl.id}'),
                            onPressed: () => _onTemplateSelected(tmpl),
                            style: ButtonStyle(
                              minimumSize: WidgetStatePropertyAll(
                                Size(menuWidth, 52),
                              ),
                              padding: const WidgetStatePropertyAll(
                                EdgeInsets.symmetric(horizontal: 16),
                              ),
                              backgroundColor: WidgetStatePropertyAll(
                                isSelected
                                    ? primaryCol.withValues(alpha: 0.12)
                                    : Colors.transparent,
                              ),
                            ),
                            child: SizedBox(
                              width: menuWidth - 32,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      tmpl.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w600,
                                        color: textMain,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Text(
                                    tmpl.mode == ScheduleMode.allDayBlock
                                        ? (tmpl.daysOfWeek.length == 7
                                              ? 'Permanent'
                                              : 'All day')
                                        : tmpl.mode == ScheduleMode.allDayAllow
                                        ? 'All day'
                                        : '${widget.repository.formatTime(tmpl.startTime)} - ${widget.repository.formatTime(tmpl.endTime)}',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 12,
                                      color: textMuted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                        builder: (context, controller, _) {
                          return GestureDetector(
                            key: const ValueKey('template-dropdown'),
                            behavior: HitTestBehavior.opaque,
                            onTap: templates.isEmpty
                                ? null
                                : () => controller.isOpen
                                      ? controller.close()
                                      : controller.open(),
                            child: Container(
                              height: 52,
                              decoration: BoxDecoration(
                                color: cardBg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: _selectedTemplateId != null
                                      ? primaryCol
                                      : borderCol,
                                  width: _selectedTemplateId != null
                                      ? 1.5
                                      : 1.0,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(
                                      alpha: isDark ? 0.2 : 0.03,
                                    ),
                                    blurRadius: 4,
                                    offset: const Offset(0, 1),
                                  ),
                                ],
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 14,
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.bookmark_border_rounded,
                                    color: primaryCol,
                                    size: 20,
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      selectedTemplate?.name ?? 'Choose a rule',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: selectedTemplate != null
                                            ? 14.5
                                            : 15,
                                        fontWeight: selectedTemplate != null
                                            ? FontWeight.w600
                                            : FontWeight.w500,
                                        color: selectedTemplate != null
                                            ? textMain
                                            : textMuted,
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    controller.isOpen
                                        ? Icons.expand_less_rounded
                                        : Icons.expand_more_rounded,
                                    color: textMuted,
                                    size: 22,
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                  const SizedBox(height: 5),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      'Hint: Select a saved rule to auto-fill',
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: textMuted.withValues(alpha: 0.8),
                      ),
                    ),
                  ),

                  const SizedBox(height: 22),
                ],

                // Rule Name Input
                Text(
                  'RULE NAME',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: textMuted,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  decoration: BoxDecoration(
                    color: cardBg,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: borderCol),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(
                          alpha: isDark ? 0.2 : 0.03,
                        ),
                        blurRadius: 4,
                        offset: const Offset(0, 1),
                      ),
                    ],
                  ),
                  height: 52,
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _nameController,
                          style: GoogleFonts.plusJakartaSans(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            color: textMain,
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isCollapsed: true,
                            hintText: 'Enter rule moniker...',
                            hintStyle: GoogleFonts.plusJakartaSans(
                              color: textMuted.withValues(alpha: 0.6),
                              fontSize: 14,
                            ),
                          ),
                          onChanged: (_) {
                            if (_selectedTemplateId != null) {
                              setState(() => _selectedTemplateId = null);
                            }
                          },
                        ),
                      ),
                      const SizedBox(width: 10),
                      Icon(Icons.edit_note_rounded, color: textMuted, size: 20),
                    ],
                  ),
                ),

                const SizedBox(height: 22),

                // Interception Behavior (BLOCK vs ALLOW)
                Text(
                  'INTERCEPTION BEHAVIOR',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                    color: textMuted,
                  ),
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    // BLOCK Option Card
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          if (_isBlockMode) return;
                          setState(() {
                            _mode = ScheduleMode.blockDuring;
                            _selectedTemplateId = null;
                          });
                        },
                        behavior: HitTestBehavior.opaque,
                        child: AnimatedContainer(
                          duration: reducedMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: _isBlockMode
                                ? (isDark
                                      ? primaryContainerCol.withValues(
                                          alpha: 0.25,
                                        )
                                      : primaryContainerCol.withValues(
                                          alpha: 0.2,
                                        ))
                                : cardBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _isBlockMode ? primaryCol : borderCol,
                              width: _isBlockMode ? 1.8 : 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.2 : 0.03,
                                ),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color: primaryCol.withValues(alpha: 0.15),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.do_not_disturb_on_rounded,
                                      color: primaryCol,
                                      size: 18,
                                    ),
                                  ),
                                  if (_isBlockMode)
                                    Icon(
                                      Icons.check_circle_rounded,
                                      color: primaryCol,
                                      size: 20,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'BLOCK',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: textMain,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Silence alerts',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),

                    const SizedBox(width: 12),

                    // ALLOW Option Card
                    Expanded(
                      child: GestureDetector(
                        onTap: () {
                          setState(() {
                            if (_mode == ScheduleMode.allDayBlock) {
                              _restoreSavedSchedule();
                            }
                            _mode = ScheduleMode.allowDuring;
                            _selectedTemplateId = null;
                          });
                        },
                        behavior: HitTestBehavior.opaque,
                        child: AnimatedContainer(
                          duration: reducedMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 200),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: _isAllowMode
                                ? (isDark
                                      ? primaryContainerCol.withValues(
                                          alpha: 0.25,
                                        )
                                      : primaryContainerCol.withValues(
                                          alpha: 0.2,
                                        ))
                                : cardBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: _isAllowMode ? primaryCol : borderCol,
                              width: _isAllowMode ? 1.8 : 1.0,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(
                                  alpha: isDark ? 0.2 : 0.03,
                                ),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ],
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Container(
                                    width: 32,
                                    height: 32,
                                    decoration: BoxDecoration(
                                      color:
                                          (isDark
                                                  ? AppTheme.darkSecondary
                                                  : AppTheme.lightSecondary)
                                              .withValues(alpha: 0.15),
                                      shape: BoxShape.circle,
                                    ),
                                    child: Icon(
                                      Icons.notifications_active_rounded,
                                      color: isDark
                                          ? AppTheme.darkSecondary
                                          : AppTheme.lightSecondary,
                                      size: 18,
                                    ),
                                  ),
                                  if (_isAllowMode)
                                    Icon(
                                      Icons.check_circle_rounded,
                                      color: primaryCol,
                                      size: 20,
                                    ),
                                ],
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'ALLOW',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: textMain,
                                  letterSpacing: 0.3,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Pass through',
                                style: GoogleFonts.plusJakartaSans(
                                  fontSize: 12,
                                  color: textMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),

                AnimatedSize(
                  duration: animDuration,
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: AnimatedSwitcher(
                    duration: shortAnimDuration,
                    switchInCurve: Curves.easeOut,
                    switchOutCurve: Curves.easeIn,
                    child: _isBlockMode
                        ? Padding(
                            key: const ValueKey(
                              'schedule-permanent-toggle-visible',
                            ),
                            padding: const EdgeInsets.only(top: 14),
                            child: GestureDetector(
                              key: const ValueKey(
                                'schedule-permanent-toggle-card',
                              ),
                              onTap: () =>
                                  _setPermanentBlock(!_isPermanentBlock),
                              behavior: HitTestBehavior.opaque,
                              child: AnimatedContainer(
                                duration: reducedMotion
                                    ? Duration.zero
                                    : const Duration(milliseconds: 200),
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: _isPermanentBlock
                                      ? (isDark
                                            ? primaryContainerCol.withValues(
                                                alpha: 0.2,
                                              )
                                            : primaryContainerCol.withValues(
                                                alpha: 0.16,
                                              ))
                                      : cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: _isPermanentBlock
                                        ? primaryCol
                                        : borderCol,
                                    width: _isPermanentBlock ? 1.5 : 1.0,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.2 : 0.03,
                                      ),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: Row(
                                  children: [
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: primaryCol.withValues(
                                          alpha: 0.15,
                                        ),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        Icons.all_inclusive_rounded,
                                        color: primaryCol,
                                        size: 18,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'All day, every day (Permanent)',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 13.5,
                                              fontWeight: FontWeight.w700,
                                              color: textMain,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            'Block notifications continuously without a daily window',
                                            style: GoogleFonts.plusJakartaSans(
                                              fontSize: 12,
                                              color: textMuted,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    StitchSwitch(
                                      key: const ValueKey(
                                        'schedule-permanent-switch',
                                      ),
                                      value: _isPermanentBlock,
                                      onChanged: _setPermanentBlock,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        : const SizedBox.shrink(
                            key: ValueKey('schedule-permanent-toggle-empty'),
                          ),
                  ),
                ),

                const SizedBox(height: 18),
                Text(
                  'Call ringing is not controlled by notification rules.',
                  style: GoogleFonts.plusJakartaSans(
                    fontSize: 12,
                    color: textMuted,
                  ),
                ),
              ],
            );

            final timingAndRecurrenceColumn = AnimatedSize(
              duration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: AnimatedSwitcher(
                duration: reducedMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 200),
                switchInCurve: Curves.easeOut,
                switchOutCurve: Curves.easeIn,
                layoutBuilder: (currentChild, previousChildren) {
                  return Stack(
                    alignment: Alignment.topCenter,
                    children: [...previousChildren, ?currentChild],
                  );
                },
                child: _isPermanentBlock
                    ? Column(
                        key: const ValueKey('schedule-mode-permanent'),
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'PERMANENT BLOCK',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: textMuted,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Container(
                        key: const ValueKey('schedule-permanent-info-note'),
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: isDark
                              ? AppTheme.darkSurfaceContainerHigh
                              : AppTheme.lightSurfaceContainerHigh,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: primaryCol.withValues(alpha: 0.4),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 32,
                                  height: 32,
                                  decoration: BoxDecoration(
                                    color: primaryCol.withValues(alpha: 0.15),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    Icons.info_outline_rounded,
                                    color: primaryCol,
                                    size: 18,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    'All day, every day (24/7)',
                                    style: GoogleFonts.plusJakartaSans(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w700,
                                      color: textMain,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Notifications are cancelled immediately and still recorded in Activity (All & Silenced), rather than held for Catch-up Digest.',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 13,
                                height: 1.45,
                                color: textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  )
                : Column(
                    key: const ValueKey('schedule-mode-timed'),
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Time Window · Daily Schedule
                      Text(
                        'TIME WINDOW · DAILY SCHEDULE',
                        style: GoogleFonts.plusJakartaSans(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                          color: textMuted,
                        ),
                      ),
                      const SizedBox(height: 8),
                      // Duration & Overnight Indicators
                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: cardBgHighest,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              'Duration: $spanHours hrs',
                              style: GoogleFonts.plusJakartaSans(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: textMuted,
                              ),
                            ),
                          ),
                          AnimatedSize(
                            duration: shortAnimDuration,
                            curve: Curves.easeOutCubic,
                            alignment: Alignment.centerLeft,
                            child: AnimatedSwitcher(
                              duration: shortAnimDuration,
                              child: _isOvernight
                                  ? Padding(
                                      key: const ValueKey(
                                        'schedule-overnight-visible',
                                      ),
                                      padding: const EdgeInsets.only(left: 8),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: primaryCol.withValues(
                                            alpha: 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            6,
                                          ),
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Icon(
                                              Icons.bedtime_rounded,
                                              size: 12,
                                              color: primaryCol,
                                            ),
                                            const SizedBox(width: 4),
                                            Text(
                                              '+1 DAY OVERNIGHT',
                                              style:
                                                  GoogleFonts.plusJakartaSans(
                                                    fontSize: 10.5,
                                                    fontWeight: FontWeight.w700,
                                                    letterSpacing: 0.5,
                                                    color: primaryCol,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    )
                                  : const SizedBox.shrink(
                                      key: ValueKey('schedule-overnight-empty'),
                                    ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          // Starts At Card
                          Expanded(
                            child: GestureDetector(
                              onTap: () => _pickTime(isStart: true),
                              behavior: HitTestBehavior.opaque,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: borderCol),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.2 : 0.03,
                                      ),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'STARTS AT',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.5,
                                        color: textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _formatTimeDisplay(
                                        _startHour,
                                        _startMinute,
                                      ),
                                      style: GoogleFonts.newsreader(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w600,
                                        color: textMain,
                                        letterSpacing: -0.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),

                          // Center Arrow Indicator
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            child: Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: cardBgHighest,
                                shape: BoxShape.circle,
                              ),
                              child: Icon(
                                Icons.arrow_forward_rounded,
                                size: 16,
                                color: primaryCol,
                              ),
                            ),
                          ),

                          // Ends At Card
                          Expanded(
                            child: GestureDetector(
                              onTap: () => _pickTime(isStart: false),
                              behavior: HitTestBehavior.opaque,
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                decoration: BoxDecoration(
                                  color: cardBg,
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(color: borderCol),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: isDark ? 0.2 : 0.03,
                                      ),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ],
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'ENDS AT',
                                      style: GoogleFonts.plusJakartaSans(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        letterSpacing: 0.5,
                                        color: textMuted,
                                      ),
                                    ),
                                    const SizedBox(height: 4),
                                    Text(
                                      _formatTimeDisplay(_endHour, _endMinute),
                                      style: GoogleFonts.newsreader(
                                        fontSize: 28,
                                        fontWeight: FontWeight.w600,
                                        color: textMain,
                                        letterSpacing: -0.5,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      _DayWindowPreviewBar(
                        key: const ValueKey('schedule-window-preview-bar'),
                        startHour: _startHour,
                        startMinute: _startMinute,
                        endHour: _endHour,
                        endMinute: _endMinute,
                        use24HourFormat: widget.repository.use24HourFormat,
                        reducedMotion: reducedMotion,
                        activeColor: _isAllowMode
                            ? (isDark
                                  ? AppTheme.darkSecondary
                                  : AppTheme.lightSecondary)
                            : primaryCol,
                        trackColor: cardBgHighest,
                        borderColor: borderCol.withValues(alpha: 0.6),
                        labelColor: textMuted.withValues(alpha: 0.75),
                      ),

                      AnimatedSize(
                        duration: animDuration,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.topCenter,
                        child: AnimatedSwitcher(
                          duration: shortAnimDuration,
                          switchInCurve: Curves.easeOut,
                          switchOutCurve: Curves.easeIn,
                          child: _isMidnightToMidnight
                              ? Padding(
                                  key: const ValueKey(
                                    'schedule-midnight-hint-visible',
                                  ),
                                  padding: const EdgeInsets.only(top: 12),
                                  child: Container(
                                    key: const ValueKey(
                                      'schedule-midnight-permanent-hint',
                                    ),
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 10,
                                    ),
                                    decoration: BoxDecoration(
                                      color: isDark
                                          ? AppTheme.darkSurfaceContainerHigh
                                          : AppTheme.lightSurfaceContainerHigh,
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: primaryCol.withValues(
                                          alpha: 0.4,
                                        ),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Padding(
                                              padding: const EdgeInsets.only(
                                                top: 2,
                                              ),
                                              child: Icon(
                                                Icons.all_inclusive_rounded,
                                                size: 18,
                                                color: primaryCol,
                                              ),
                                            ),
                                            const SizedBox(width: 10),
                                            Expanded(
                                              child: Text(
                                                'Want to block all day, every day? Switch to Permanent.',
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                      fontSize: 12.5,
                                                      color: textMain,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Align(
                                          alignment:
                                              AlignmentDirectional.centerEnd,
                                          child: TactilePress(
                                            pressedScale: 0.96,
                                            child: TextButton(
                                              key: const ValueKey(
                                                'schedule-switch-to-permanent-btn',
                                              ),
                                              onPressed: () =>
                                                  _setPermanentBlock(true),
                                              style: TextButton.styleFrom(
                                                foregroundColor: primaryCol,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                      horizontal: 10,
                                                      vertical: 6,
                                                    ),
                                                minimumSize: Size.zero,
                                                tapTargetSize:
                                                    MaterialTapTargetSize
                                                        .shrinkWrap,
                                              ),
                                              child: Text(
                                                'Use Permanent',
                                                style:
                                                    GoogleFonts.plusJakartaSans(
                                                      fontSize: 12.5,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                )
                              : const SizedBox.shrink(
                                  key: ValueKey('schedule-midnight-hint-empty'),
                                ),
                        ),
                      ),

                      const SizedBox(height: 24),

                      // Recurrence Days
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'RECURRENCE DAYS',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.8,
                              color: textMuted,
                            ),
                          ),
                          Text(
                            '${_daysOfWeek.length} days / week',
                            style: GoogleFonts.plusJakartaSans(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: primaryCol,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Day Presets
                      Row(
                        children: [
                          _buildPresetButton(
                            label: 'Everyday',
                            isActive: _daysOfWeek.length == 7,
                            onTap: () => _applyDayPreset('everyday'),
                            primaryCol: primaryCol,
                            cardBg: cardBg,
                            borderCol: borderCol,
                            textMain: textMain,
                            textMuted: textMuted,
                          ),
                          const SizedBox(width: 8),
                          _buildPresetButton(
                            label: 'Weekdays',
                            isActive:
                                _daysOfWeek.length == 5 &&
                                _daysOfWeek.contains(1) &&
                                _daysOfWeek.contains(2) &&
                                _daysOfWeek.contains(3) &&
                                _daysOfWeek.contains(4) &&
                                _daysOfWeek.contains(5),
                            onTap: () => _applyDayPreset('weekdays'),
                            primaryCol: primaryCol,
                            cardBg: cardBg,
                            borderCol: borderCol,
                            textMain: textMain,
                            textMuted: textMuted,
                          ),
                          const SizedBox(width: 8),
                          _buildPresetButton(
                            label: 'Weekends',
                            isActive:
                                _daysOfWeek.length == 2 &&
                                _daysOfWeek.contains(6) &&
                                _daysOfWeek.contains(7),
                            onTap: () => _applyDayPreset('weekends'),
                            primaryCol: primaryCol,
                            cardBg: cardBg,
                            borderCol: borderCol,
                            textMain: textMain,
                            textMuted: textMuted,
                          ),
                        ],
                      ),

                      const SizedBox(height: 12),

                      // 7 Day Toggle Squircle Buttons
                      LayoutBuilder(
                        builder: (context, dayConstraints) {
                          final dayButtons = [
                            _buildDayButton(
                              1,
                              'M',
                              'Monday',
                              primaryCol,
                              cardBg,
                              borderCol,
                              textMain,
                              textMuted,
                            ),
                            _buildDayButton(
                              2,
                              'T',
                              'Tuesday',
                              primaryCol,
                              cardBg,
                              borderCol,
                              textMain,
                              textMuted,
                            ),
                            _buildDayButton(
                              3,
                              'W',
                              'Wednesday',
                              primaryCol,
                              cardBg,
                              borderCol,
                              textMain,
                              textMuted,
                            ),
                            _buildDayButton(
                              4,
                              'T',
                              'Thursday',
                              primaryCol,
                              cardBg,
                              borderCol,
                              textMain,
                              textMuted,
                            ),
                            _buildDayButton(
                              5,
                              'F',
                              'Friday',
                              primaryCol,
                              cardBg,
                              borderCol,
                              textMain,
                              textMuted,
                            ),
                            _buildDayButton(
                              6,
                              'S',
                              'Saturday',
                              primaryCol,
                              cardBg,
                              borderCol,
                              textMain,
                              textMuted,
                            ),
                            _buildDayButton(
                              7,
                              'S',
                              'Sunday',
                              primaryCol,
                              cardBg,
                              borderCol,
                              textMain,
                              textMuted,
                            ),
                          ];
                          final scaledButtonWidth = math.max(
                            42.0,
                            MediaQuery.textScalerOf(context).scale(14) + 28.0,
                          );
                          final fitsSingleRow =
                              dayConstraints.maxWidth >=
                              scaledButtonWidth * 7 + 6.0 * 6;
                          if (fitsSingleRow) {
                            return Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: dayButtons,
                            );
                          }
                          return Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: dayButtons,
                          );
                        },
                      ),
                    ],
                  ),
              ),
            );

            final savedRuleNote = _isEditingTemplate
                ? Padding(
                    padding: const EdgeInsets.only(top: 32),
                    child: Text(
                      widget.createTemplate
                          ? 'Saved to your rules, so you can use it again later.'
                          : 'Apps already using this rule keep their current schedule.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.plusJakartaSans(
                        fontSize: 12,
                        color: textMuted,
                      ),
                    ),
                  )
                : null;

            if (useTwoColumns) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(28, 16, 28, 96),
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(flex: 7, child: templateAndNameColumn),
                      const SizedBox(width: 24),
                      Expanded(flex: 5, child: timingAndRecurrenceColumn),
                    ],
                  ),
                  ?savedRuleNote,
                ],
              );
            }

            return ListView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 96),
              children: [
                templateAndNameColumn,
                const SizedBox(height: 24),
                timingAndRecurrenceColumn,
                ?savedRuleNote,
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildPresetButton({
    required String label,
    required bool isActive,
    required VoidCallback onTap,
    required Color primaryCol,
    required Color cardBg,
    required Color borderCol,
    required Color textMain,
    required Color textMuted,
  }) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: PresentationMotion.reduce(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: isActive ? primaryCol : cardBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: isActive ? primaryCol : borderCol),
        ),
        child: Text(
          label,
          style: GoogleFonts.plusJakartaSans(
            fontSize: 12,
            fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
            color: isActive
                ? (Theme.of(context).brightness == Brightness.dark
                      ? const Color(0xFF482900)
                      : Colors.white)
                : textMuted,
          ),
        ),
      ),
    );
  }

  Widget _buildDayButton(
    int day,
    String label,
    String fullDayName,
    Color primaryCol,
    Color cardBg,
    Color borderCol,
    Color textMain,
    Color textMuted,
  ) {
    final bool active = _daysOfWeek.contains(day);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Semantics(
      button: true,
      selected: active,
      label: fullDayName,
      child: GestureDetector(
        onTap: () => _toggleDay(day),
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: PresentationMotion.reduce(context)
              ? Duration.zero
              : const Duration(milliseconds: 150),
          constraints: const BoxConstraints(minWidth: 42, minHeight: 42),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: active ? primaryCol : cardBg,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? primaryCol : borderCol),
          ),
          alignment: Alignment.center,
          child: ExcludeSemantics(
            child: Text(
              label,
              style: GoogleFonts.plusJakartaSans(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: active
                    ? (isDark ? const Color(0xFF482900) : Colors.white)
                    : textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DayWindowPreviewBar extends StatelessWidget {
  const _DayWindowPreviewBar({
    super.key,
    required this.startHour,
    required this.startMinute,
    required this.endHour,
    required this.endMinute,
    required this.use24HourFormat,
    required this.reducedMotion,
    required this.activeColor,
    required this.trackColor,
    required this.borderColor,
    required this.labelColor,
  });

  final int startHour;
  final int startMinute;
  final int endHour;
  final int endMinute;
  final bool use24HourFormat;
  final bool reducedMotion;
  final Color activeColor;
  final Color trackColor;
  final Color borderColor;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    final startMinutes = startHour * 60 + startMinute;
    final endMinutes = endHour * 60 + endMinute;
    final startFraction = startMinutes / 1440.0;
    final durationFraction = endMinutes > startMinutes
        ? (endMinutes - startMinutes) / 1440.0
        : (1440 - startMinutes + endMinutes) / 1440.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TweenAnimationBuilder<Offset>(
          tween: Tween<Offset>(end: Offset(startFraction, durationFraction)),
          duration: reducedMotion
              ? Duration.zero
              : const Duration(milliseconds: 280),
          curve: Curves.easeOutCubic,
          builder: (context, window, _) {
            return Container(
              height: 8,
              decoration: BoxDecoration(
                color: trackColor,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: borderColor, width: 0.75),
              ),
              clipBehavior: Clip.antiAlias,
              child: CustomPaint(
                painter: _DayWindowBarPainter(
                  startFraction: window.dx,
                  durationFraction: window.dy,
                  activeColor: activeColor,
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 5),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final tick
                in use24HourFormat
                    ? const ['00:00', '06:00', '12:00', '18:00', '24:00']
                    : const ['12 AM', '6 AM', '12 PM', '6 PM', '12 AM'])
              Text(
                tick,
                style: GoogleFonts.plusJakartaSans(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: labelColor,
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _DayWindowBarPainter extends CustomPainter {
  const _DayWindowBarPainter({
    required this.startFraction,
    required this.durationFraction,
    required this.activeColor,
  });

  final double startFraction;
  final double durationFraction;
  final Color activeColor;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || durationFraction <= 0) return;
    final paint = Paint()
      ..color = activeColor
      ..style = PaintingStyle.fill;
    final radius = Radius.circular(size.height / 2);

    if (durationFraction >= 0.999) {
      canvas.drawRRect(
        RRect.fromRectAndRadius(Offset.zero & size, radius),
        paint,
      );
      return;
    }

    final start = startFraction % 1.0;
    final end = start + durationFraction;

    if (end <= 1.0) {
      final rect = Rect.fromLTWH(
        start * size.width,
        0,
        durationFraction * size.width,
        size.height,
      );
      canvas.drawRRect(RRect.fromRectAndRadius(rect, radius), paint);
    } else {
      final firstRect = Rect.fromLTWH(
        start * size.width,
        0,
        (1.0 - start) * size.width,
        size.height,
      );
      final secondRect = Rect.fromLTWH(
        0,
        0,
        (end - 1.0) * size.width,
        size.height,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          firstRect,
          topLeft: radius,
          bottomLeft: radius,
        ),
        paint,
      );
      canvas.drawRRect(
        RRect.fromRectAndCorners(
          secondRect,
          topRight: radius,
          bottomRight: radius,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _DayWindowBarPainter oldDelegate) {
    return oldDelegate.startFraction != startFraction ||
        oldDelegate.durationFraction != durationFraction ||
        oldDelegate.activeColor != activeColor;
  }
}
