import 'dart:convert';
import 'dart:io';

import 'package:budget_plan/core/money.dart';
import 'package:budget_plan/engine/household.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('first launch: guided setup to a calculated overview',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await pumpApp(tester, store);
    expect(find.text('Step 1 of 8'), findsOneWidget);

    await tapOn(tester, find.text('Name it'));
    await fill(tester, 'name', 'The Testers');
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text('Next'));

    await tapOn(tester, find.widgetWithText(FilledButton, 'Income earner'));
    await fill(tester, 'name', 'Alex');
    await tapOn(tester, find.text('Save'));
    await tapOn(tester, find.text('Next'));

    await tapOn(tester, find.widgetWithText(TextButton, 'Income'));
    await tapOn(tester, find.text('Save'));
    expect(find.text('This is needed.'), findsOneWidget);
    await fill(tester, 'amount_cents', '-4');
    await tapOn(tester, find.text('Save'));
    expect(find.textContaining('Enter a number'), findsOneWidget);
    await fill(tester, 'amount_cents', '90000');
    await tapOn(tester, find.text('Save'));
    expect(find.text('Take-home a year'), findsOneWidget);

    for (var step = 3; step < 8; step++) {
      await tapOn(tester, find.text('Skip'));
      expect(find.text('Step ${step + 1} of 8'), findsOneWidget);
    }
    await tapOn(tester, find.text('See my overview'));
    expect(find.text('The Testers'), findsOneWidget);
    expect(find.text('Finish setting up'), findsOneWidget);
    final net = store.data.cashFlow(store.today).netMonthlyCents;
    expect(net, greaterThan(0));
    expect(find.text(formatMoney(net, showCents: false)), findsWidgets);
    await store.close();
  });

  testWidgets('edit, delete and see every dependent figure change',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    await pumpApp(tester, store);
    String surplus() => formatMoney(
        store.data.cashFlow(store.today).surplusCents,
        showCents: false);
    final before = surplus();
    expect(find.text(before), findsWidgets);

    await goTo(tester, 'Household');
    await tapOn(tester, find.byTooltip('Edit Salary'));
    await fill(tester, 'amount_cents', '120000');
    await tapOn(tester, find.text('Save'));
    expect(store.data.incomes.first.amountCents, 12000000);
    await goTo(tester, 'Overview');
    expect(surplus(), isNot(before));
    expect(find.text(surplus()), findsWidgets);

    await goTo(tester, 'Spending');
    await tapOn(tester, find.widgetWithText(FilledButton, 'Add'));
    await fill(tester, 'name', 'Gym');
    await fill(tester, 'amount_cents', '45.50');
    await tapOn(tester, find.text('Save'));
    expect(store.data.recurring.last.amountCents, 4550);

    await tapOn(tester, find.byTooltip('Edit Gym'));
    await fill(tester, 'amount_cents', '60');
    await tapOn(tester, find.text('Save'));
    expect(store.data.recurring.last.amountCents, 6000);

    await tapOn(tester, find.byTooltip('Delete Gym'));
    await tapOn(tester, find.text('Cancel'));
    expect(store.data.recurring.any((r) => r.name == 'Gym'), isTrue);
    await tapOn(tester, find.byTooltip('Delete Gym'));
    await tapOn(tester, find.widgetWithText(FilledButton, 'Delete'));
    expect(store.data.recurring.any((r) => r.name == 'Gym'), isFalse);

    await goTo(tester, 'Wealth');
    await tapOn(tester, find.text('Add account or debt'));
    await fill(tester, 'name', 'Rainy day');
    await fill(tester, 'opening_cents', '2500');
    await tapOn(tester, find.text('Save'));
    final added = store.data.accounts.last;
    expect(store.data.balanceOf(added), 250000);
    await tapOn(tester, find.byTooltip('Edit Rainy day'));
    await fill(tester, 'balance_now', '3000');
    await tapOn(tester, find.text('Save'));
    expect(store.data.balanceOf(store.data.account(added.id)!), 300000);

    await goTo(tester, 'Goals');
    await tapOn(tester, find.byTooltip('Edit Emergency fund'));
    await fill(tester, 'target_cents', '10000');
    await tapOn(tester, find.text('Save'));
    expect(store.data.goals.first.targetCents, 1000000);
    await tapOn(tester, find.byTooltip('Delete Retirement'));
    await tapOn(tester, find.widgetWithText(FilledButton, 'Delete'));
    expect(store.data.goals, hasLength(1));
    await store.close();
  });

  testWidgets('theme and appearance change at once and survive a restart',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final folder = Directory.systemTemp.createTempSync('fp_ui');
    final path = '${folder.path}/data.sqlite';
    var store = (await tester.runAsync(() => memoryStore(path)))!;
    await tester.runAsync(() => seed(store));
    await pumpApp(tester, store);
    MaterialApp app() => tester.widget(find.byType(MaterialApp));

    await goTo(tester, 'Settings');
    final sage = app().theme!.scaffoldBackgroundColor;
    await tester.runAsync(() async {
      await tester.tap(find.text('Sand'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(app().theme!.scaffoldBackgroundColor, isNot(sage));
    await tester.runAsync(() async {
      await tester.tap(find.text('Dark'));
      await Future<void>.delayed(const Duration(milliseconds: 200));
    });
    await tester.pumpAndSettle();
    expect(app().themeMode, ThemeMode.dark);

    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(store.close);
    store = (await tester.runAsync(() => memoryStore(path)))!;
    await pumpApp(tester, store);
    expect(app().themeMode, ThemeMode.dark);
    expect(store.data.settings['palette'], 'sand');
    expect(store.data.members, hasLength(3));
    await tester.runAsync(store.close);
    folder.deleteSync(recursive: true);
  });

  testWidgets('back up, erase and restore from the settings screen',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    final files = await pumpApp(tester, store);
    final worth = store.data.netWorthCents();

    await goTo(tester, 'Settings');
    await tapOn(tester, find.text('Back up'));
    final backup = files.saved.values.single;
    expect(utf8.decode(backup), contains('Sample household'));

    await store.eraseAll();
    await store.setSetting('onboarded', '1');
    await tester.pumpAndSettle();
    files.next = backup;
    await goTo(tester, 'Settings');
    await tapOn(tester, find.text('Restore'));
    await tapOn(tester, find.widgetWithText(FilledButton, 'Restore'));
    expect(store.data.netWorthCents(), worth);

    await tapOn(tester, find.text('PDF summary'));
    await tapOn(tester, find.text('Transactions CSV'));
    final pdf = files.saved['summary-2026-06-15.pdf']!;
    expect(String.fromCharCodes(pdf.take(5)), '%PDF-');
    expect(utf8.decode(files.saved['transactions-2026-06-15.csv']!),
        contains('"Joint chequing"'));
    await store.close();
  });
}
