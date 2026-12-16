/// Runs before every test file in this directory.
///
/// Headings are set in a serif (see `AppPalette.ivory`), and a font the test
/// environment cannot find is measured with placeholder metrics that are far
/// wider than any real face. Layout tests would then fail over text that fits
/// perfectly well on a device. So a real serif is registered here under the
/// family the theme asks for, and the layout tests measure something close to
/// what Android and Windows will draw.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Serifs that Linux build machines usually carry, best match first.
const _candidates = [
  '/usr/share/fonts/truetype/liberation/LiberationSerif-Regular.ttf',
  '/usr/share/fonts/truetype/dejavu/DejaVuSerif.ttf',
  '/usr/share/fonts/truetype/freefont/FreeSerif.ttf',
  '/usr/share/fonts/truetype/noto/NotoSerif-Regular.ttf',
  '/usr/share/fonts/truetype/crosextra/Caladea-Regular.ttf',
];

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  TestWidgetsFlutterBinding.ensureInitialized();
  for (final path in _candidates) {
    final file = File(path);
    if (!file.existsSync()) continue;
    final bytes = ByteData.sublistView(file.readAsBytesSync());
    // Every name the theme may ask for, so whichever one it picks is found.
    for (final family in const [
      'Georgia',
      'Noto Serif',
      'Liberation Serif',
      'Times New Roman',
      'serif',
    ]) {
      await (FontLoader(family)..addFont(Future.value(bytes))).load();
    }
    break;
  }
  await testMain();
}
