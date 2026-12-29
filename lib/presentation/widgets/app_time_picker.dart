import 'package:flutter/material.dart';

/// Shows Material's time picker using Notiflow's configured 12h/24h format.
Future<TimeOfDay?> showAppTimePicker({
  required BuildContext context,
  required TimeOfDay initialTime,
  required bool use24HourFormat,
  TimePickerEntryMode initialEntryMode = TimePickerEntryMode.dial,
  String? helpText,
  String? cancelText,
  String? confirmText,
  TransitionBuilder? builder,
}) {
  return showTimePicker(
    context: context,
    initialTime: initialTime,
    initialEntryMode: initialEntryMode,
    helpText: helpText,
    cancelText: cancelText,
    confirmText: confirmText,
    builder: (pickerContext, child) {
      return MediaQuery(
        data: MediaQuery.of(pickerContext).copyWith(
          alwaysUse24HourFormat: use24HourFormat,
        ),
        child: builder == null
            ? child!
            : Builder(
                builder: (mediaContext) => builder(mediaContext, child),
              ),
      );
    },
  );
}
