import 'package:flutter/material.dart';

import 'app_dialog.dart';
import 'tactile_press.dart';

/// User selection returned by [showRateAppDialog].
enum RateAppChoice { rate, later, never }

/// Shows a neutral, Play-policy-compliant dialog inviting the user to rate Notiflow.
Future<RateAppChoice?> showRateAppDialog(BuildContext context) {
  return showDialog<RateAppChoice>(
    context: context,
    builder: (dialogContext) => const _RateAppDialog(),
  );
}

class _RateAppDialog extends StatelessWidget {
  const _RateAppDialog();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AppDialogEntrance(
      child: AlertDialog(
        backgroundColor: appDialogSurface(context),
        shape: appDialogShape(),
        scrollable: true,
        actionsOverflowAlignment: OverflowBarAlignment.end,
        actionsOverflowDirection: VerticalDirection.down,
        actionsOverflowButtonSpacing: 8,
        title: Row(
          children: [
            Icon(
              Icons.star_outline_rounded,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                'Rate Notiflow',
                style: theme.textTheme.headlineSmall,
              ),
            ),
          ],
        ),
        content: Text(
          'If Notiflow helps keep your notifications calm, a quick rating on Google Play helps others discover it.',
          style: theme.textTheme.bodySmall,
        ),
        actions: [
          TactilePress(
            pressedScale: 0.96,
            child: TextButton(
              key: const ValueKey('rate-app-never'),
              onPressed: () => Navigator.pop(context, RateAppChoice.never),
              style: TextButton.styleFrom(
                foregroundColor: theme.colorScheme.onSurfaceVariant,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 14,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                textStyle: theme.textTheme.labelLarge,
              ),
              child: const Text(
                "Don't ask again",
                textAlign: TextAlign.center,
              ),
            ),
          ),
          TactilePress(
            pressedScale: 0.96,
            child: OutlinedButton(
              key: const ValueKey('rate-app-later'),
              onPressed: () => Navigator.pop(context, RateAppChoice.later),
              style: appDialogSecondaryStyle(context),
              child: const Text('Not now', textAlign: TextAlign.center),
            ),
          ),
          TactilePress(
            pressedScale: 0.96,
            child: FilledButton(
              key: const ValueKey('rate-app-confirm'),
              onPressed: () => Navigator.pop(context, RateAppChoice.rate),
              style: appDialogPrimaryStyle(context),
              child: const Text(
                'Rate on Google Play',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
