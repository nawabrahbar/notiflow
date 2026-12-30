import 'package:flutter/material.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../domain/models/global_vip.dart';
import '../theme/app_theme.dart';
import 'bottom_sheet_constraints.dart';
import 'sheet_elements.dart';
import 'tactile_press.dart';

Future<void> showGlobalVipEditor(
  BuildContext context, {
  required ScheduleRepository repository,
  String senderName = '',
  GlobalVip? vip,
}) => _showVipSheet(
  context,
  enableDrag: false,
  builder: (_) => _GlobalVipEditor(
    repository: repository,
    initialName: senderName,
    vip: vip,
  ),
);

Future<void> showVipInfoSheet(BuildContext context) => _showVipSheet(
  context,
  enableDrag: true,
  builder: (context) {
    final body = Theme.of(context).textTheme.bodySmall;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            sheetHeading(context, 'How VIPs work', Icons.star_outline_rounded),
            const SizedBox(height: 16),
            sheetPanel(context, [
              sheetSectionHeading(
                context,
                'What gets through',
                Icons.notifications_active_outlined,
              ),
              const SizedBox(height: 6),
              Text(
                'VIP notifications can bypass app rules, Quick Mute and Strict Mode in enabled Rules apps. '
                'This does not affect History-only apps or calls.',
                style: body,
              ),
              const Divider(height: 28),
              sheetSectionHeading(
                context,
                'How names are matched',
                Icons.person_outline_rounded,
              ),
              const SizedBox(height: 6),
              Text(
                'Names and aliases must match the name in the notification exactly. '
                'Capitalization and spaces at the beginning or end do not matter.',
                style: body,
              ),
              const Divider(height: 28),
              sheetSectionHeading(
                context,
                'Things to remember',
                Icons.warning_amber_rounded,
              ),
              const SizedBox(height: 6),
              Text(
                'Names are not verified identities. Someone else with the same name may get through. '
                'Some apps do not show a matching name.',
                style: body,
              ),
            ]),
            const SizedBox(height: 16),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TactilePress(
                pressedScale: 0.96,
                child: FilledButton(
                  style: _vipPrimaryStyle(context),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Got it'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  },
);

Future<void> _showVipSheet(
  BuildContext context, {
  required bool enableDrag,
  required WidgetBuilder builder,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  enableDrag: enableDrag,
  showDragHandle: enableDrag,
  constraints: bottomSheetConstraints(context),
  backgroundColor: Theme.of(context).brightness == Brightness.dark
      ? AppTheme.darkSurfaceContainerHigh
      : AppTheme.lightSurfaceContainerLowest,
  shape: const RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
  ),
  builder: builder,
);

ButtonStyle _vipPrimaryStyle(BuildContext context) => sheetPrimaryStyle(context)
    .copyWith(
      backgroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled)
            ? null
            : AppTheme.lightPrimary,
      ),
      foregroundColor: WidgetStateProperty.resolveWith(
        (states) => states.contains(WidgetState.disabled) ? null : Colors.white,
      ),
    );

class _GlobalVipEditor extends StatefulWidget {
  const _GlobalVipEditor({
    required this.repository,
    required this.initialName,
    required this.vip,
  });

  final ScheduleRepository repository;
  final String initialName;
  final GlobalVip? vip;

  @override
  State<_GlobalVipEditor> createState() => _GlobalVipEditorState();
}

class _GlobalVipEditorState extends State<_GlobalVipEditor> {
  late final _name = TextEditingController(
    text: widget.vip?.name ?? widget.initialName,
  );
  late final _aliases = TextEditingController(
    text: widget.vip?.aliases.join('\n') ?? '',
  );
  final _errorKey = GlobalKey();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _aliases.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy) return;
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
    var id = widget.vip?.id ?? 'vip_${DateTime.now().microsecondsSinceEpoch}';
    while (widget.vip == null &&
        widget.repository.globalVips.any((vip) => vip.id == id)) {
      id = '${id}_1';
    }
    final vip = GlobalVip(
      id: id,
      name: name,
      aliases: aliases,
      enabled: widget.vip?.enabled ?? true,
    );
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.repository.saveGlobalVip(vip);
      if (mounted) Navigator.of(context).pop();
    } on StateError catch (_) {
      _saveFailed();
    } on ArgumentError catch (_) {
      _saveFailed();
    } on Exception catch (_) {
      _saveFailed();
    }
  }

  void _saveFailed() {
    if (!mounted) return;
    setState(() {
      _busy = false;
      _error = 'Could not save this VIP. Please try again.';
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final errorContext = _errorKey.currentContext;
      if (mounted && errorContext != null) {
        Scrollable.ensureVisible(errorContext);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: !_busy,
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 12),
            KeyedSubtree(
              key: const ValueKey('global-vip-handle'),
              child: sheetResultDragHandle(theme.colorScheme.outlineVariant),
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
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    sheetHeading(
                      context,
                      widget.vip == null ? 'Add VIP' : 'Edit VIP',
                      Icons.star_outline_rounded,
                    ),
                    const SizedBox(height: 16),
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
                      style: theme.textTheme.bodySmall,
                    ),
                    ListenableBuilder(
                      listenable: Listenable.merge([_name, _aliases]),
                      builder: (context, _) {
                        final overlaps = findOverlappingVips(
                          existing: widget.repository.globalVips,
                          name: _name.text,
                          aliases: _aliases.text.split('\n'),
                          excludingId: widget.vip?.id,
                        );
                        if (overlaps.isEmpty) return const SizedBox.shrink();
                        final names = overlaps
                            .map(
                              (vip) => vip.enabled
                                  ? vip.name
                                  : '${vip.name} (disabled)',
                            )
                            .join(', ');
                        final prefix = overlaps.length == 1
                            ? 'Matches existing VIP: $names.'
                            : 'Matches existing VIPs: $names.';
                        return Padding(
                          padding: const EdgeInsets.only(top: 12),
                          child: Semantics(
                            liveRegion: true,
                            child: Container(
                              key: const ValueKey('global-vip-overlap-warning'),
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(12),
                              ),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Icon(
                                    Icons.info_outline_rounded,
                                    size: 18,
                                    color:
                                        theme.colorScheme.onSecondaryContainer,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      '$prefix Saving keeps both entries separate. Disabling one will not stop the other from breaking through.',
                                      style: theme.textTheme.bodySmall
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onSecondaryContainer,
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
                    if (_error != null) ...[
                      const SizedBox(height: 12),
                      Semantics(
                        key: _errorKey,
                        liveRegion: true,
                        child: Text(
                          _error!,
                          key: const ValueKey('global-vip-error'),
                          style: TextStyle(color: theme.colorScheme.error),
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
                                : () => Navigator.pop(context),
                            style: sheetSecondaryStyle(context),
                            child: const Text('Cancel'),
                          ),
                        ),
                        TactilePress(
                          pressedScale: 0.96,
                          enabled: !_busy,
                          child: FilledButton(
                            key: const ValueKey('global-vip-save'),
                            onPressed: _busy ? null : _save,
                            style: _vipPrimaryStyle(context),
                            child: const Text('Save'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
