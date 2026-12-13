import 'package:flutter/material.dart';

import 'data/store.dart';
import 'screens/shell.dart';
import 'services/files.dart';
import 'ui/scope.dart';
import 'ui/theme.dart';

class PlannerApp extends StatelessWidget {
  const PlannerApp({required this.store, required this.files, super.key});

  final Store store;
  final FileGateway files;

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
          );
        }),
      );
}
