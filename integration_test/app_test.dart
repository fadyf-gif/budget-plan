/// Runs on a real Android device and on Windows with the real database. It
/// erases the app's data, so only run it on a test machine.
library;

import 'package:budget_plan/app.dart';
import 'package:budget_plan/main.dart';
import 'package:budget_plan/services/files.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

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
