import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

Color appDialogSurface(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? AppTheme.darkSurfaceContainerLow
    : AppTheme.lightSurfaceContainerLow;

ShapeBorder appDialogShape() =>
    RoundedRectangleBorder(borderRadius: BorderRadius.circular(20));

ButtonStyle appDialogSecondaryStyle(BuildContext context) =>
    OutlinedButton.styleFrom(
      foregroundColor: Theme.of(context).colorScheme.onSurface,
      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: Theme.of(context).textTheme.labelLarge,
    );

ButtonStyle appDialogPrimaryStyle(
  BuildContext context, {
  bool destructive = false,
}) {
  final colors = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    backgroundColor: destructive ? colors.error : colors.primary,
    foregroundColor: destructive ? colors.onError : colors.onPrimary,
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    textStyle: Theme.of(context).textTheme.labelLarge,
  );
}

class AppConfirmationDialog extends StatelessWidget {
  const AppConfirmationDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmLabel,
    required this.onCancel,
    required this.onConfirm,
    this.cancelLabel = 'Cancel',
    this.destructive = false,
    this.confirmKey,
    this.icon,
  });

  final String title;
  final String message;
  final String confirmLabel;
  final VoidCallback onCancel;
  final VoidCallback onConfirm;
  final String cancelLabel;
  final bool destructive;
  final Key? confirmKey;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final titleText = Text(title, style: theme.textTheme.headlineSmall);
    return AlertDialog(
      backgroundColor: appDialogSurface(context),
      shape: appDialogShape(),
      scrollable: true,
      title: icon == null
          ? titleText
          : Row(
              children: [
                Icon(
                  icon,
                  color: destructive
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
                const SizedBox(width: 10),
                Expanded(child: titleText),
              ],
            ),
      content: Text(message, style: theme.textTheme.bodySmall),
      actions: [
        OutlinedButton(
          onPressed: onCancel,
          style: appDialogSecondaryStyle(context),
          child: Text(cancelLabel, textAlign: TextAlign.center),
        ),
        FilledButton(
          key: confirmKey,
          onPressed: onConfirm,
          style: appDialogPrimaryStyle(context, destructive: destructive),
          child: Text(confirmLabel, textAlign: TextAlign.center),
        ),
      ],
    );
  }
}
