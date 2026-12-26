import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../theme/app_theme.dart';

class SheetTextField extends StatelessWidget {
  const SheetTextField({
    super.key,
    required this.fieldKey,
    required this.controller,
    required this.label,
    required this.hint,
    this.error,
    this.enabled = true,
    this.maxLength,
    this.minLines,
    this.maxLines = 1,
    this.textCapitalization = TextCapitalization.none,
    this.textInputAction,
    this.onChanged,
    this.onSubmitted,
  });

  final Key fieldKey;
  final TextEditingController controller;
  final String label;
  final String hint;
  final String? error;
  final bool enabled;
  final int? maxLength;
  final int? minLines;
  final int? maxLines;
  final TextCapitalization textCapitalization;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final textStyle = theme.textTheme.bodyMedium;
    return LayoutBuilder(
      builder: (context, constraints) {
        final labelPainter = TextPainter(
          text: TextSpan(text: label, style: textStyle),
          textScaler: MediaQuery.textScalerOf(context),
          textDirection: Directionality.of(context),
          maxLines: 1,
        )..layout();
        final externalLabel = labelPainter.width + 28 > constraints.maxWidth;
        labelPainter.dispose();
        final field = TextField(
          key: fieldKey,
          controller: controller,
          enabled: enabled,
          maxLength: maxLength,
          minLines: minLines,
          maxLines: maxLines,
          textCapitalization: textCapitalization,
          textInputAction: textInputAction,
          onChanged: onChanged,
          onSubmitted: onSubmitted,
          style: textStyle,
          decoration: InputDecoration(
            labelText: externalLabel ? null : label,
            hintText: hint,
            errorText: error,
            labelStyle: textStyle,
            hintStyle: textStyle?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
            filled: true,
            fillColor: isDark
                ? AppTheme.darkSurfaceContainer
                : AppTheme.lightSurfaceContainerLow,
            isDense: true,
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 14,
              vertical: 12,
            ),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
          ),
        );
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (externalLabel) ...[
              ExcludeSemantics(child: Text(label, style: textStyle)),
              const SizedBox(height: 6),
            ],
            Semantics(
              key: ObjectKey(controller),
              label: externalLabel ? label : null,
              child: field,
            ),
          ],
        );
      },
    );
  }
}

class SheetCompactSwitch extends StatelessWidget {
  const SheetCompactSwitch({
    super.key,
    required this.value,
    required this.onChanged,
    required this.semanticLabel,
  });

  final bool value;
  final ValueChanged<bool>? onChanged;
  final String semanticLabel;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 48,
    child: MergeSemantics(
      child: Semantics(
        label: semanticLabel,
        child: Center(
          child: Transform.scale(
            scale: 0.75,
            transformHitTests: false,
            child: Switch(value: value, onChanged: onChanged),
          ),
        ),
      ),
    ),
  );
}

BoxDecoration sheetResultFrameDecoration({
  required Color background,
  required Color border,
}) => BoxDecoration(
  color: background,
  borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
  border: Border.all(color: border),
);

Widget sheetResultDragHandle(Color color) => Center(
  child: Container(
    width: 36,
    height: 4,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(2),
    ),
  ),
);

Widget sheetHeading(BuildContext context, String title, IconData icon) {
  final colors = Theme.of(context).colorScheme;
  return Row(
    crossAxisAlignment: CrossAxisAlignment.center,
    children: [
      Container(
        width: 40,
        height: 40,
        decoration: BoxDecoration(
          color: colors.secondaryContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, size: 22, color: colors.onSecondaryContainer),
      ),
      const SizedBox(width: 12),
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.headlineSmall),
      ),
    ],
  );
}

Widget sheetResultHeading({
  required String title,
  required String summary,
  required Key summaryKey,
  required Color iconBackground,
  required Color iconColor,
  required Color textColor,
  required Color mutedColor,
}) => Row(
  children: [
    Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: iconBackground,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Icon(Icons.check_rounded, color: iconColor, size: 24),
    ),
    const SizedBox(width: 12),
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: GoogleFonts.newsreader(
              fontSize: 22,
              fontWeight: FontWeight.w600,
              color: textColor,
            ),
          ),
          Text(
            summary,
            key: summaryKey,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 12.5,
              color: mutedColor,
            ),
          ),
        ],
      ),
    ),
  ],
);

Widget sheetSectionHeading(
  BuildContext context,
  String title,
  IconData icon, {
  bool compact = false,
}) => Row(
  children: [
    Icon(icon, size: 20, color: Theme.of(context).colorScheme.primary),
    const SizedBox(width: 8),
    Expanded(
      child: Text(
        title,
        style:
            (compact
                    ? Theme.of(context).textTheme.bodySmall
                    : Theme.of(context).textTheme.bodyMedium)
                ?.copyWith(
                  color: Theme.of(context).textTheme.bodyMedium?.color,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.4,
                ),
      ),
    ),
  ],
);

BoxDecoration sheetPanelDecoration(
  BuildContext context, {
  Color? backgroundColor,
  Color? borderColor,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  final border =
      borderColor ??
      (isDark ? AppTheme.darkOutlineVariant : AppTheme.lightOutlineVariant);
  return BoxDecoration(
    color:
        backgroundColor ??
        (isDark
            ? AppTheme.darkSurfaceContainer
            : AppTheme.lightSurfaceContainer),
    borderRadius: BorderRadius.circular(14),
    border: Border.all(color: border.withValues(alpha: isDark ? 0.3 : 0.35)),
  );
}

Widget sheetPanel(
  BuildContext context,
  List<Widget> children, {
  Color? backgroundColor,
  Color? borderColor,
}) => Container(
  padding: const EdgeInsets.all(14),
  decoration: sheetPanelDecoration(
    context,
    backgroundColor: backgroundColor,
    borderColor: borderColor,
  ),
  child: Material(
    color: Colors.transparent,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: children,
    ),
  ),
);

Widget activitySheetPanel(BuildContext context, List<Widget> children) {
  final colors = Theme.of(context).colorScheme;
  return sheetPanel(
    context,
    children,
    backgroundColor: colors.surfaceContainer,
    borderColor: colors.outlineVariant,
  );
}

Widget sheetAppIcon(
  BuildContext context, {
  Key? key,
  Widget? image,
  required IconData fallbackIcon,
}) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  return Container(
    key: key,
    width: 32,
    height: 32,
    decoration: BoxDecoration(
      color: isDark
          ? AppTheme.darkSurfaceContainerHigh
          : AppTheme.lightSurfaceContainerHigh,
      borderRadius: BorderRadius.circular(9),
    ),
    clipBehavior: Clip.antiAlias,
    child:
        image ??
        Icon(
          fallbackIcon,
          size: 18,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
  );
}

Widget sheetAppSelectionTile(
  BuildContext context, {
  Key? key,
  required Widget icon,
  required String name,
  Widget? subtitle,
  required bool selected,
  required ValueChanged<bool?> onChanged,
}) => CheckboxListTile(
  key: key,
  contentPadding: EdgeInsets.zero,
  secondary: icon,
  title: Text(
    name,
    style: Theme.of(context).textTheme.bodyMedium
        ?.copyWith(fontWeight: FontWeight.w400),
  ),
  subtitle: subtitle,
  value: selected,
  onChanged: onChanged,
);

ButtonStyle activitySheetSecondaryStyle() => OutlinedButton.styleFrom(
  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
);

ButtonStyle activitySheetPrimaryStyle(
  BuildContext context, {
  bool destructive = false,
}) {
  final colors = Theme.of(context).colorScheme;
  return FilledButton.styleFrom(
    backgroundColor: destructive ? colors.error : null,
    foregroundColor: destructive ? colors.onError : null,
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
  );
}

ButtonStyle sheetPrimaryStyle(BuildContext context, {Size? minimumSize}) =>
    FilledButton.styleFrom(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      minimumSize: minimumSize,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      textStyle: Theme.of(context).textTheme.labelLarge
          ?.copyWith(fontWeight: FontWeight.w700),
    );

ButtonStyle sheetSecondaryStyle(BuildContext context, {Size? minimumSize}) {
  final colors = Theme.of(context).colorScheme;
  return OutlinedButton.styleFrom(
    foregroundColor: colors.onSurface,
    side: BorderSide(color: colors.outlineVariant.withValues(alpha: 0.4)),
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
    minimumSize: minimumSize,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
    textStyle: Theme.of(context).textTheme.labelLarge
        ?.copyWith(fontWeight: FontWeight.w700),
  );
}
