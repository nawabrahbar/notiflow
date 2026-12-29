import 'package:flutter/material.dart';

import 'tactile_press.dart';

class AppOverflowMenu extends StatelessWidget {
  const AppOverflowMenu({
    super.key,
    required this.itemName,
    required this.onEdit,
    required this.onDelete,
    this.onMoveIn,
    this.enabled = true,
    this.moveInEnabled = true,
    this.editKey,
    this.deleteKey,
    this.moveInKey,
  });

  final String itemName;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback? onMoveIn;
  final bool enabled;
  final bool moveInEnabled;
  final Key? editKey;
  final Key? deleteKey;
  final Key? moveInKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    PopupMenuItem<VoidCallback> item(
      Key? key,
      String label,
      IconData icon,
      VoidCallback action, {
      bool available = true,
      bool destructive = false,
    }) {
      final color = !available
          ? theme.disabledColor
          : destructive
          ? colors.error
          : colors.onSurface;
      return PopupMenuItem(
        key: key,
        value: action,
        enabled: available,
        child: Row(
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(width: 12),
            Flexible(
              child: Text(label, style: TextStyle(color: color)),
            ),
          ],
        ),
      );
    }

    return TactilePress(
      pressedScale: 0.96,
      enabled: enabled,
      child: SizedBox.square(
        dimension: 48,
        child: PopupMenuButton<VoidCallback>(
          tooltip: 'Actions for $itemName',
          enabled: enabled,
          icon: Icon(
            Icons.more_vert_rounded,
            color: enabled ? colors.onSurfaceVariant : theme.disabledColor,
          ),
          onSelected: (action) => action(),
          itemBuilder: (_) => [
            if (onMoveIn case final move?)
              item(
                moveInKey,
                'Move In',
                Icons.drive_file_move_outline,
                move,
                available: moveInEnabled,
              ),
            item(editKey, 'Edit', Icons.edit_outlined, onEdit),
            item(
              deleteKey,
              'Delete',
              Icons.delete_outline_rounded,
              onDelete,
              destructive: true,
            ),
          ],
        ),
      ),
    );
  }
}
