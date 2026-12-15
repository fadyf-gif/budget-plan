import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app.dart';
import 'data/store.dart';
import 'services/files.dart';
import 'services/passcode.dart';

/// Keys used by the first release.
const _legacyHousehold = 'financial_planner_household_v1';

Future<Store> openDeviceStore() async {
  final DatabaseFactory factory;
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    factory = databaseFactoryFfi;
  } else {
    factory = sqflite.databaseFactory;
  }
  final directory = await getApplicationDocumentsDirectory();
  final store = await Store.open(
      factory: factory,
      path: p.join(directory.path, 'budget_planner.sqlite'));

  final prefs = await SharedPreferences.getInstance();
  if (store.data.settings['legacy_imported'] != '1') {
    try {
      final palette = prefs.getString('palette');
      final mode = prefs.getString('themeMode');
      if (palette != null) {
        await store.setSetting(
            'palette', palette == 'midnight' || palette == 'sand' ? palette : 'sage');
      }
      if (mode != null) await store.setSetting('theme_mode', mode);
      await store.importLegacyHousehold(prefs.getString(_legacyHousehold));
    } catch (e) {
      // The original preferences are left in place for a later attempt.
      debugPrint('Legacy import failed: $e');
    }
  }
  return store;
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  try {
    final store = await openDeviceStore();
    final passcode = Passcode();
    await passcode.load();
    runApp(PlannerApp(store: store, files: DeviceFiles(), passcode: passcode));
  } catch (e) {
    runApp(MaterialApp(
      home: Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: SelectableText(
                'Your data could not be opened, and nothing was changed.\n\n$e'),
          ),
        ),
      ),
    ));
  }
}
