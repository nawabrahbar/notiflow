import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

const presentationAnimationsPreferenceKey = 'pref_presentation_animations';

final ValueNotifier<bool> presentationAnimationsEnabled = ValueNotifier(true);

void loadPresentationAnimations(SharedPreferences preferences) {
  presentationAnimationsEnabled.value =
      preferences.getBool(presentationAnimationsPreferenceKey) ?? true;
}

Future<void> updatePresentationAnimations(bool enabled) async {
  final previous = presentationAnimationsEnabled.value;
  presentationAnimationsEnabled.value = enabled;
  SharedPreferences? preferences;
  try {
    preferences = await SharedPreferences.getInstance();
    if (!await preferences.setBool(
      presentationAnimationsPreferenceKey,
      enabled,
    )) {
      throw StateError('Could not save animation preference');
    }
  } catch (error, stackTrace) {
    presentationAnimationsEnabled.value = previous;
    if (preferences != null) {
      try {
        await preferences.reload();
        loadPresentationAnimations(preferences);
      } catch (refreshError, refreshStack) {
        debugPrint(
          'Could not refresh animation preference after save failure: '
          '$refreshError\n$refreshStack',
        );
      }
    }
    Error.throwWithStackTrace(error, stackTrace);
  }
}

class PresentationMotion extends InheritedNotifier<ValueNotifier<bool>> {
  const PresentationMotion({
    super.key,
    required super.notifier,
    required super.child,
  });

  static bool reduce(BuildContext context) {
    final platformReduced = MediaQuery.disableAnimationsOf(context);
    final scope = context
        .dependOnInheritedWidgetOfExactType<PresentationMotion>();
    return platformReduced || !(scope?.notifier?.value ?? true);
  }
}
