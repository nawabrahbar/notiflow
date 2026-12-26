import 'package:flutter/material.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../domain/models/global_vip.dart';
import '../theme/app_theme.dart';
import 'app_dialog.dart';
import 'bottom_sheet_constraints.dart';
import 'sheet_elements.dart';
import 'tactile_press.dart';

enum _VipAction { edit, delete }

Future<void> showGlobalVipSheet(
  BuildContext context, {
  required ScheduleRepository repository,
}) => _showGlobalVipSheet(context, repository: repository);

Future<void> showGlobalVipEditor(
  BuildContext context, {
  required ScheduleRepository repository,
  required String senderName,
  GlobalVip? vip,
}) => _showGlobalVipSheet(
  context,
  repository: repository,
  editorOnly: true,
  initialName: senderName,
  initialVip: vip,
);

Future<void> _showGlobalVipSheet(
  BuildContext context, {
  required ScheduleRepository repository,
  bool editorOnly = false,
  String initialName = '',
  GlobalVip? initialVip,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: false,
  showDragHandle: false,
  constraints: bottomSheetConstraints(context),
  backgroundColor: Theme.of(context).brightness == Brightness.dark
      ? AppTheme.darkSurfaceContainerHigh
      : AppTheme.lightSurfaceContainerLowest,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: (_) => _GlobalVipSheet(
    repository: repository,
    editorOnly: editorOnly,
    initialName: initialName,
    initialVip: initialVip,
  ),
);

class _GlobalVipSheet extends StatefulWidget {
  const _GlobalVipSheet({
    required this.repository,
    this.editorOnly = false,
    this.initialName = '',
    this.initialVip,
  });

  final ScheduleRepository repository;
  final bool editorOnly;
  final String initialName;
  final GlobalVip? initialVip;

  @override
  State<_GlobalVipSheet> createState() => _GlobalVipSheetState();
}

class _GlobalVipSheetState extends State<_GlobalVipSheet> {
  final _name = TextEditingController();
  final _aliases = TextEditingController();
  final _errorKey = GlobalKey();
  GlobalVip? _editing;
  bool _editorOpen = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.editorOnly) {
      _editing = widget.initialVip;
      _name.text = widget.initialVip?.name ?? widget.initialName;
      _aliases.text = widget.initialVip?.aliases.join('\n') ?? '';
      _editorOpen = true;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _aliases.dispose();
    super.dispose();
  }

  void _openEditor([GlobalVip? vip]) {
    _name.text = vip?.name ?? '';
    _aliases.text = vip?.aliases.join('\n') ?? '';
    setState(() {
      _editing = vip;
      _editorOpen = true;
      _error = null;
    });
  }

  void _closeEditor() {
    FocusManager.instance.primaryFocus?.unfocus();
    if (widget.editorOnly) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {
      _editorOpen = false;
      _error = null;
    });
  }

  Future<void> _run(Future<void> Function() action, String error) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (_) {
      if (mounted) {
        setState(() => _error = error);
        WidgetsBinding.instance.addPostFrameCallback((_) {
          final errorContext = _errorKey.currentContext;
          if (mounted && errorContext != null) {
            Scrollable.ensureVisible(errorContext);
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Enter a name.');
      return;
    }
    final aliases = _aliases.text
        .split('\n')
        .map((alias) => alias.trim())
        .where((alias) => alias.isNotEmpty)
        .toList();
    var id = _editing?.id ?? 'vip_${DateTime.now().microsecondsSinceEpoch}';
    while (_editing == null &&
        widget.repository.globalVips.any((vip) => vip.id == id)) {
      id = '${id}_1';
    }
    final vip = GlobalVip(
      id: id,
      name: name,
      aliases: aliases,
      enabled: _editing?.enabled ?? true,
    );
    await _run(() async {
      await widget.repository.saveGlobalVip(vip);
      if (mounted) _closeEditor();
    }, 'Could not save this VIP. Please try again.');
  }

  Future<bool> _confirm({
    required String title,
    required String message,
    required String action,
    bool destructive = false,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (context) => AppConfirmationDialog(
          title: title,
          message: message,
          confirmLabel: action,
          destructive: destructive,
          onCancel: () => Navigator.pop(context, false),
          onConfirm: () => Navigator.pop(context, true),
        ),
      ) ??
      false;

  Future<void> _delete(GlobalVip vip) async {
    final confirmed = await _confirm(
      title: 'Delete VIP?',
      message: 'Remove ${vip.name} from VIP People?',
      action: 'Delete',
      destructive: true,
    );
    if (!confirmed || !mounted) return;
    await _run(
      () => widget.repository.deleteGlobalVip(vip.id),
      'Could not delete this VIP. Please try again.',
    );
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy && (widget.editorOnly || !_editorOpen),
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_busy && _editorOpen) _closeEditor();
    },
    child: SafeArea(
      top: false,
      child: AnimatedBuilder(
        animation: widget.repository,
        builder: (context, _) {
          final vips = widget.repository.globalVips;
          final isDark = Theme.of(context).brightness == Brightness.dark;
          return Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 12),
              KeyedSubtree(
                key: const ValueKey('global-vip-handle'),
                child: sheetResultDragHandle(
                  isDark
                      ? AppTheme.darkOutlineVariant
                      : AppTheme.lightOutlineVariant,
                ),
              ),
              Flexible(
                child: SingleChildScrollView(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    16,
                    20,
                    20 + MediaQuery.viewInsetsOf(context).bottom,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      sheetHeading(
                        context,
                        _editorOpen
                            ? (_editing == null ? 'Add VIP' : 'Edit VIP')
                            : 'VIP People',
                        Icons.star_outline_rounded,
                      ),
                      const SizedBox(height: 16),
                      if (_editorOpen)
                        _editor(context)
                      else ...[
                        sheetPanel(context, [
                          const Text(
                            'Person and group names and aliases match notification names exactly, ignoring case and surrounding spaces. '
                            'Names are not verified identities. Another person using the same name may match. '
                            'Matches apply only to Rules-managed apps and can bypass app rules, Quick Mute and Strict Mode.',
                          ),
                        ]),
                        const SizedBox(height: 16),
                        sheetSectionHeading(
                          context,
                          'VIP People',
                          Icons.people_outline,
                        ),
                        const SizedBox(height: 8),
                        if (vips.isEmpty)
                          sheetPanel(context, [
                            const Text(
                              'No VIP people or groups yet. Add one to get started.',
                            ),
                          ])
                        else
                          sheetPanel(context, [
                            for (
                              var index = 0;
                              index < vips.length;
                              index++
                            ) ...[
                              if (index > 0) const Divider(height: 1),
                              _vipRow(context, vips[index]),
                            ],
                          ]),
                      ],
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Semantics(
                          key: _errorKey,
                          liveRegion: true,
                          child: Text(
                            _error!,
                            key: const ValueKey('global-vip-error'),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.error,
                            ),
                          ),
                        ),
                      ],
                      if (_busy) ...[
                        const SizedBox(height: 12),
                        const Center(child: CircularProgressIndicator()),
                      ],
                      const SizedBox(height: 16),
                      Wrap(
                        alignment: WrapAlignment.end,
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          TactilePress(
                            pressedScale: 0.96,
                            enabled: !_busy,
                            child: OutlinedButton(
                              onPressed: _busy
                                  ? null
                                  : _editorOpen
                                  ? _closeEditor
                                  : () => Navigator.of(context).pop(),
                              style: sheetSecondaryStyle(context),
                              child: Text(_editorOpen ? 'Cancel' : 'Close'),
                            ),
                          ),
                          if (_editorOpen)
                            TactilePress(
                              pressedScale: 0.96,
                              enabled: !_busy,
                              child: FilledButton(
                                key: const ValueKey('global-vip-save'),
                                onPressed: _busy ? null : _save,
                                style: _primaryStyle(context),
                                child: const Text('Save'),
                              ),
                            )
                          else
                            TactilePress(
                              pressedScale: 0.96,
                              enabled: !_busy,
                              child: FilledButton.icon(
                                key: const ValueKey('global-vip-add'),
                                onPressed: _busy ? null : () => _openEditor(),
                                style: _primaryStyle(context),
                                icon: const Icon(Icons.add),
                                label: const Text('Add VIP'),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    ),
  );

  ButtonStyle _primaryStyle(BuildContext context) => sheetPrimaryStyle(context)
      .copyWith(
        backgroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? null
              : AppTheme.lightPrimary,
        ),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.disabled) ? null : Colors.white,
        ),
      );

  Widget _editor(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SheetTextField(
        fieldKey: const ValueKey('global-vip-name'),
        controller: _name,
        label: 'Person or group name',
        hint: 'Name shown in notifications',
        enabled: !_busy,
        textCapitalization: TextCapitalization.words,
      ),
      const SizedBox(height: 12),
      SheetTextField(
        fieldKey: const ValueKey('global-vip-aliases'),
        controller: _aliases,
        label: 'Aliases (optional)',
        hint: 'One exact name per line',
        enabled: !_busy,
        minLines: 2,
        maxLines: 5,
        textCapitalization: TextCapitalization.words,
      ),
      const SizedBox(height: 8),
      Text(
        'Use names as they appear in notifications. One alias per line.',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );

  Widget _vipRow(BuildContext context, GlobalVip vip) => Padding(
    key: ValueKey('global-vip-row-${vip.id}'),
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth <
            120 + MediaQuery.textScalerOf(context).scale(15) * 8;
        final details = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Tooltip(
              message: vip.name,
              excludeFromSemantics: true,
              child: Text(
                vip.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
            if (vip.aliases.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '${vip.aliases.length == 1 ? 'Alias' : 'Aliases'}: ${vip.aliases.join(', ')}',
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        );
        final controls = [
          SheetCompactSwitch(
            key: ValueKey('global-vip-toggle-${vip.id}'),
            value: vip.enabled,
            semanticLabel: 'Enable ${vip.name} as a VIP',
            onChanged: _busy
                ? null
                : (enabled) => _run(
                    () => widget.repository.saveGlobalVip(
                      GlobalVip(
                        id: vip.id,
                        name: vip.name,
                        aliases: vip.aliases,
                        enabled: enabled,
                      ),
                    ),
                    'Could not change this VIP. Please try again.',
                  ),
          ),
          TactilePress(
            pressedScale: 0.96,
            enabled: !_busy,
            child: PopupMenuButton<_VipAction>(
              key: ValueKey('global-vip-actions-${vip.id}'),
              tooltip: 'Actions for ${vip.name}',
              enabled: !_busy,
              onSelected: (action) {
                switch (action) {
                  case _VipAction.edit:
                    _openEditor(vip);
                  case _VipAction.delete:
                    _delete(vip);
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  key: ValueKey('global-vip-edit-${vip.id}'),
                  value: _VipAction.edit,
                  child: const Text('Edit'),
                ),
                PopupMenuItem(
                  key: ValueKey('global-vip-delete-${vip.id}'),
                  value: _VipAction.delete,
                  child: const Text('Delete'),
                ),
              ],
            ),
          ),
        ];
        return stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  details,
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: controls,
                  ),
                ],
              )
            : Row(
                children: [
                  Expanded(child: details),
                  ...controls,
                ],
              );
      },
    ),
  );
}
