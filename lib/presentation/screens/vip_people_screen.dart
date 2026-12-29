import 'package:flutter/material.dart';

import '../../data/repositories/schedule_repository.dart';
import '../../domain/models/global_vip.dart';
import '../theme/app_theme.dart';
import '../widgets/animated_search_header.dart';
import '../widgets/app_dialog.dart';
import '../widgets/app_overflow_menu.dart';
import '../widgets/app_toast.dart';
import '../widgets/global_vip_sheet.dart';
import '../widgets/sheet_elements.dart';
import '../widgets/stitch_header.dart';

class VipPeopleScreen extends StatefulWidget {
  const VipPeopleScreen({super.key, required this.repository});

  final ScheduleRepository repository;

  @override
  State<VipPeopleScreen> createState() => _VipPeopleScreenState();
}

class _VipPeopleScreenState extends State<VipPeopleScreen> {
  static const _searchThreshold = 5;
  final _search = HeaderSearchController();
  bool _busy = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _edit([GlobalVip? vip]) {
    _search.focus.unfocus();
    showGlobalVipEditor(context, repository: widget.repository, vip: vip);
  }

  Future<void> _run(Future<void> Function() action, String failure) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on StateError catch (_) {
      _showFailure(failure);
    } on ArgumentError catch (_) {
      _showFailure(failure);
    } on Exception catch (_) {
      _showFailure(failure);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showFailure(String message) {
    if (mounted) {
      AppToast.show(context, message: message, type: AppToastType.error);
    }
  }

  Future<void> _delete(GlobalVip vip) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AppConfirmationDialog(
        title: 'Delete VIP?',
        message: 'Remove ${vip.name} from VIP People?',
        confirmLabel: 'Delete',
        destructive: true,
        onCancel: () => Navigator.pop(dialog, false),
        onConfirm: () => Navigator.pop(dialog, true),
      ),
    );
    if (!mounted || confirmed != true) return;
    await _run(
      () => widget.repository.deleteGlobalVip(vip.id),
      'Could not delete this VIP. Please try again.',
    );
  }

  void _showInfo() {
    _search.focus.unfocus();
    showVipInfoSheet(context);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([widget.repository, _search]),
    builder: (context, _) {
      final vips = widget.repository.globalVips;
      final query = _search.text.text.trim().toLowerCase();
      bool matches(String value) => value.toLowerCase().contains(query);
      final visible = query.isEmpty
          ? vips
          : vips
                .where((vip) => matches(vip.name) || vip.aliases.any(matches))
                .toList();
      final info = IconButton(
        key: const ValueKey('global-vip-info'),
        tooltip: 'How VIPs work',
        icon: const Icon(Icons.info_outline_rounded),
        onPressed: _showInfo,
      );
      return PopScope(
        canPop: !_busy && !_search.expanded,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && !_busy) _search.reset();
        },
        child: Scaffold(
          appBar: SettingsPageHeader(
            title: 'VIP People',
            backKey: const ValueKey('global-vip-back'),
            contentBuilder: (title) =>
                vips.length >= _searchThreshold || _search.expanded
                ? AnimatedSearchHeader(
                    title: title,
                    controller: _search,
                    trailing:
                        _search.expanded &&
                            MediaQuery.sizeOf(context).width < 320
                        ? const SizedBox.shrink()
                        : info,
                    keyPrefix: 'vip',
                    hint: 'Search VIPs',
                    tooltip: 'Search VIPs by name or alias',
                  )
                : Row(
                    children: [
                      Expanded(child: title),
                      info,
                    ],
                  ),
          ),
          body: SafeArea(
            top: false,
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: HeaderScrollTransition(
                  child: _list(context, visible, vips.length, query.isNotEmpty),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  Widget _list(
    BuildContext context,
    List<GlobalVip> visible,
    int total,
    bool filtering,
  ) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final tablet = MediaQuery.sizeOf(context).width >= 600;
    final dark = theme.brightness == Brightness.dark;
    final horizontal = tablet ? 32.0 : 20.0;
    if (total == 0) {
      return SingleChildScrollView(
        padding: EdgeInsets.symmetric(horizontal: horizontal, vertical: 32),
        child: Column(
          children: [
            CircleAvatar(
              radius: 40,
              backgroundColor: colors.secondaryContainer,
              child: Icon(
                Icons.star_outline_rounded,
                size: 42,
                color: colors.onSecondaryContainer,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              'No VIPs yet',
              style: theme.textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Add people or groups whose notifications can come through during quiet time in your Rules apps.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onSurfaceVariant,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const ValueKey('global-vip-add'),
              onPressed: _busy ? null : () => _edit(),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add VIP'),
            ),
          ],
        ),
      );
    }

    return CustomScrollView(
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            horizontal,
            tablet ? 16 : 12,
            horizontal,
            32,
          ),
          sliver: SliverMainAxisGroup(
            slivers: [
              SliverList.list(
                children: [
                  Text(
                    'Let selected people and groups reach you during quiet time in your Rules apps.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 20),
                  SettingsSectionLabel(
                    title: 'VIP People',
                    color: colors.onSurfaceVariant,
                    countKey: const ValueKey('global-vip-count'),
                    count: filtering ? '${visible.length} of $total' : '$total',
                    countBackground: dark
                        ? AppTheme.darkSurfaceContainerHigh
                        : AppTheme.lightSurfaceContainerHigh,
                  ),
                  if (_busy) const LinearProgressIndicator(),
                ],
              ),
              DecoratedSliver(
                decoration: BoxDecoration(
                  color: dark
                      ? AppTheme.darkSurfaceContainer
                      : AppTheme.lightSurfaceContainer,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: colors.outlineVariant.withValues(alpha: 0.35),
                  ),
                ),
                sliver: SliverList.builder(
                  itemCount: visible.length + 1,
                  itemBuilder: (context, index) {
                    if (index == 0) {
                      return Material(
                        color: Colors.transparent,
                        child: ListTile(
                          key: const ValueKey('global-vip-add'),
                          leading: CircleAvatar(
                            backgroundColor: colors.secondaryContainer,
                            foregroundColor: colors.onSecondaryContainer,
                            child: const Icon(Icons.add_rounded),
                          ),
                          title: Text(
                            'Add VIP',
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: const Icon(Icons.chevron_right_rounded),
                          onTap: _busy ? null : () => _edit(),
                        ),
                      );
                    }
                    return _vipRow(context, visible[index - 1]);
                  },
                ),
              ),
              if (visible.isEmpty)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      'No matching VIPs',
                      textAlign: TextAlign.center,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _vipRow(BuildContext context, GlobalVip vip) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final parts = vip.name.trim().split(RegExp(r'\s+'));
    final initials = [
      if (parts.first.isNotEmpty) parts.first.characters.first,
      if (parts.length > 1) parts.last.characters.first,
    ].join().toUpperCase();
    final details = Row(
      children: [
        ExcludeSemantics(
          child: CircleAvatar(
            radius: 20,
            backgroundColor: colors.secondaryContainer,
            foregroundColor: colors.onSecondaryContainer,
            child: Padding(
              padding: const EdgeInsets.all(5),
              child: FittedBox(
                child: initials.isEmpty
                    ? const Icon(Icons.star_outline_rounded)
                    : Text(
                        initials,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: colors.onSecondaryContainer,
                        ),
                      ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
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
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (vip.aliases.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  '${vip.aliases.length == 1 ? 'Alias' : 'Aliases'}: ${vip.aliases.join(', ')}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SheetCompactSwitch(
          key: ValueKey('global-vip-toggle-${vip.id}'),
          value: vip.enabled,
          semanticLabel: 'Enable ${vip.name} as a VIP',
          onChanged: _busy
              ? null
              : (enabled) => _run(
                  () => widget.repository.saveGlobalVip(
                    vip.copyWith(enabled: enabled),
                  ),
                  'Could not change this VIP. Please try again.',
                ),
        ),
        AppOverflowMenu(
          key: ValueKey('global-vip-actions-${vip.id}'),
          itemName: vip.name,
          enabled: !_busy,
          editKey: ValueKey('global-vip-edit-${vip.id}'),
          deleteKey: ValueKey('global-vip-delete-${vip.id}'),
          onEdit: () => _edit(vip),
          onDelete: () => _delete(vip),
        ),
      ],
    );
    return Column(
      children: [
        const Divider(height: 1, indent: 16, endIndent: 16),
        Padding(
          key: ValueKey('global-vip-row-${vip.id}'),
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final stacked =
                  constraints.maxWidth <
                  160 + MediaQuery.textScalerOf(context).scale(15) * 8;
              return stacked
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [details, controls],
                    )
                  : Row(
                      children: [
                        Expanded(child: details),
                        controls,
                      ],
                    );
            },
          ),
        ),
      ],
    );
  }
}
