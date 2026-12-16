/// Runs on a real Android device and on Windows with the real database. It
/// erases the app's data, so only run it on a test machine.
library;

import 'dart:io';

import 'package:budget_plan/app.dart';
import 'package:budget_plan/data/encryption.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/main.dart';
import 'package:budget_plan/services/files.dart';
import 'package:budget_plan/services/secrets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

Future<void> fill(WidgetTester tester, String field, String text) async {
  final finder = find.byKey(Key('field-$field'));
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

String onScreen() => find
    .byType(Text)
    .evaluate()
    .map((e) => (e.widget as Text).data)
    .whereType<String>()
    .join(' | ');

/// Database writes finish outside Flutter's frame schedule, so wait for the
/// store to announce the change before checking anything.
Future<void> changes(WidgetTester tester, Listenable store,
    Future<void> Function() action) async {
  var changed = false;
  void listener() => changed = true;
  store.addListener(listener);
  await action();
  for (var i = 0; i < 100 && !changed; i++) {
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await tester.pump();
  }
  store.removeListener(listener);
  expect(changed, isTrue, reason: 'Nothing was saved. On screen: ${onScreen()}');
  await tester.pumpAndSettle();
}

/// Closes the on-screen keyboard, which animates outside Flutter's control,
/// then saves and checks the form really closed.
Future<void> save(WidgetTester tester, Listenable store) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await Future<void>.delayed(const Duration(milliseconds: 1200));
  await tester.pumpAndSettle();
  await changes(tester, store,
      () => tapOn(tester, find.widgetWithText(FilledButton, 'Save')));
  expect(find.text('Cancel'), findsNothing,
      reason: 'The form stayed open. On screen: ${onScreen()}');
}

Future<void> goTo(WidgetTester tester, String section) async {
  if (find.byType(NavigationRail).evaluate().isNotEmpty) {
    await tapOn(
        tester,
        find.descendant(
            of: find.byType(NavigationRail), matching: find.text(section)));
  } else if (section == 'Settings') {
    await tapOn(tester, find.byTooltip(section));
  } else {
    await tapOn(
        tester,
        find.descendant(
            of: find.byType(NavigationBar), matching: find.text(section)));
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  /// Checks the real file this device keeps the household's records in, on
  /// Android and on Windows, not a copy made for the test.
  testWidgets('the database on this device is encrypted', (tester) async {
    final store = await openDeviceStore();
    await store.setSetting('household_name', 'Encryption evidence');
    await store.close();

    final directory = await getApplicationDocumentsDirectory();
    final path = p.join(directory.path, 'budget_planner.sqlite');
    final bytes = await File(path).readAsBytes();
    expect(bytes.length, greaterThan(0), reason: 'the database exists');
    expect(String.fromCharCodes(bytes.take(16)),
        isNot('SQLite format 3\u0000'),
        reason: 'the file must not start with the plain SQLite header');
    expect(String.fromCharCodes(bytes).contains('Encryption evidence'), isFalse,
        reason: 'the household name must not be readable in the file');
    expect(await databaseState(path), DatabaseState.encrypted);

    // And the key really is in this device's secure storage, not in a file.
    final stored = await const DeviceSecrets().read(databaseKeyName);
    expect(isValidDatabaseKey(stored), isTrue);
    for (final entry in await directory.list().toList()) {
      if (entry is! File) continue;
      final text = String.fromCharCodes(await entry.readAsBytes());
      expect(text.contains(stored!), isFalse,
          reason: '${entry.path} must not hold the key');
    }
  });

  /// The conversion of an older unencrypted database, run on this device
  /// with this device's own SQLCipher library and file system.
  testWidgets('an unencrypted database is converted on this device',
      (tester) async {
    final directory = await getApplicationDocumentsDirectory();
    final path = p.join(directory.path, 'conversion_check.sqlite');
    for (final extra in ['', '-wal', '-shm', '-journal', '.pre-encryption']) {
      final file = File('$path$extra');
      if (await file.exists()) await file.delete();
    }

    sqfliteFfiInit();
    final factory = databaseFactoryFfi;
    var store = await Store.open(factory: factory, path: path);
    await store.setSetting('household_name', 'Conversion evidence');
    await store.close();
    expect(await databaseState(path), DatabaseState.plain,
        reason: 'starts as an ordinary unencrypted database');

    final secrets = MemorySecrets();
    final keyHex = await DatabaseEncryption(factory: factory, secrets: secrets)
        .prepare(path);
    expect(await databaseState(path), DatabaseState.encrypted);
    final bytes = await File(path).readAsBytes();
    expect(String.fromCharCodes(bytes).contains('Conversion evidence'), isFalse,
        reason: 'nothing readable may be left in the converted file');

    store = await Store.open(factory: factory, path: path, keyHex: keyHex);
    expect(store.data.name, 'Conversion evidence',
        reason: 'the records survived the conversion');
    await store.close();
    await File(path).delete();
  });

  testWidgets('set up, edit, restart and keep everything', (tester) async {
    var store = await openDeviceStore();
    await store.eraseAll();
    await tester.pumpWidget(PlannerApp(store: store, files: DeviceFiles()));
    await tester.pumpAndSettle();
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    debugPrint('Logical screen size: $size');

    await tapOn(tester, find.text('Name it'));
    await fill(tester, 'name', 'Device test');
    await save(tester, store);
    await tapOn(tester, find.text('Next'));
    await tapOn(tester, find.widgetWithText(FilledButton, 'Income earner'));
    await fill(tester, 'name', 'Alex');
    await save(tester, store);
    await tapOn(tester, find.text('Next'));
    await tapOn(tester, find.widgetWithText(TextButton, 'Income'));
    await fill(tester, 'amount_cents', '90000');
    await save(tester, store);
    expect(store.data.incomes, hasLength(1));
    expect(find.text('Take-home a year'), findsOneWidget,
        reason: 'Stored amount: ${store.data.incomes.single.amountCents}');
    await changes(
        tester, store, () => tapOn(tester, find.text('Finish later')));
    expect(find.text('Device test'), findsOneWidget);

    await goTo(tester, 'Household');
    await tapOn(tester, find.byTooltip('Edit Employment'));
    await fill(tester, 'amount_cents', '95000');
    await save(tester, store);

    await goTo(tester, 'Spending');
    await tapOn(tester, find.widgetWithText(FilledButton, 'Payment'));
    await fill(tester, 'name', 'Rent');
    await fill(tester, 'amount_cents', '2000');
    await save(tester, store);

    await goTo(tester, 'Financial Advisor');
    expect(find.text('What to do, in order'), findsOneWidget);
    for (final view in ['Monthly plan', 'Retirement', 'Sources', 'Summary']) {
      await tapOn(tester, find.widgetWithText(ChoiceChip, view));
      expect(tester.takeException(), isNull, reason: view);
    }

    await goTo(tester, 'Settings');
    await changes(
        tester, store, () => tapOn(tester, find.text('Midnight')));
    await changes(
        tester, store, () => tapOn(tester, find.text('Dark')));
    final net = store.data.cashFlow(store.today).netMonthlyCents;

    await tester.pumpWidget(const SizedBox());
    await store.close();
    store = await openDeviceStore();
    await tester.pumpWidget(PlannerApp(store: store, files: DeviceFiles()));
    await tester.pumpAndSettle();

    expect(find.text('Device test'), findsOneWidget);
    expect(store.data.incomes.single.amountCents, 9500000);
    expect(store.data.recurring.single.amountCents, 200000);
    expect(store.data.settings['palette'], 'midnight');
    expect(store.data.cashFlow(store.today).netMonthlyCents, net);
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);
    await store.close();
  });
}
