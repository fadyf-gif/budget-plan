import 'package:flutter/material.dart';

import 'data/store.dart';
import 'screens/shell.dart';
import 'services/files.dart';
import 'services/passcode.dart';
import 'ui/lock_screen.dart';
import 'ui/scope.dart';
import 'ui/theme.dart';

class PlannerApp extends StatelessWidget {
  const PlannerApp(
      {required this.store, required this.files, this.passcode, super.key});

  final Store store;
  final FileGateway files;

  /// The optional passcode lock. Null where it is not offered.
  final Passcode? passcode;

  @override
  Widget build(BuildContext context) => AppScope(
        store: store,
        files: files,
        child: Builder(builder: (context) {
          final settings = AppScope.store(context).data.settings;
          final palette = AppPalette.parse(settings['palette']);
          return MaterialApp(
            title: 'Financial Planner',
            debugShowCheckedModeBanner: false,
            theme: buildTheme(palette, Brightness.light),
            darkTheme: buildTheme(palette, Brightness.dark),
            themeMode: parseThemeMode(settings['theme_mode']),
            home: const Home(),
            builder: (context, child) {
              final lock = passcode;
              return PasscodeScope(
                passcode: lock,
                child: lock == null
                    ? child!
                    : LockGate(passcode: lock, child: child!),
              );
            },
          );
        }),
      );
}
