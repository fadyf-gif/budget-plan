/// Asks the platform to hide the app from screenshots and the app switcher
/// while a passcode is on. Android does this with a window flag. Windows has
/// no equivalent here, so the app only covers its own content.
library;

import 'dart:io';

import 'package:flutter/services.dart';

const _channel = MethodChannel('ca.fadyf.budget_plan/privacy');

Future<void> hideFromPreviews(bool hide) async {
  if (!Platform.isAndroid) return;
  try {
    await _channel.invokeMethod<void>('setSecure', hide);
  } on MissingPluginException {
    // Running without the Android runner, as in tests.
  } on PlatformException {
    // The passcode still works without it.
  }
}
