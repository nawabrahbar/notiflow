import 'package:flutter/material.dart';

BoxConstraints bottomSheetConstraints(BuildContext context, {double? maxWidth}) {
  return BoxConstraints(
    maxHeight: MediaQuery.sizeOf(context).height * 0.85,
    maxWidth: maxWidth ?? 640,
  );
}
