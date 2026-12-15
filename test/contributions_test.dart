/// Confirming planned contributions: real transfers, no double deductions,
/// and corrections that keep the history.
library;

import 'dart:io';

import 'package:budget_plan/core/dates.dart';
import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/contribution_plan.dart';
import 'package:budget_plan/engine/schedule.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

class Setup {
  Setup(this.s, this.bank, this.savings, this.goal, this.owner);
  final Store s;
  final int bank;
  final int savings;
  final int goal;
  final int owner;
}

Future<Setup> setup({String kind = 'savings'}) async {
  final s = await memoryStore();
  final owner =
      await s.save('members', {'name': 'Pat', 'role': 'earner', 'birth_year': 1991});
  final bank = await s.save('accounts', {
    'name': 'Chequing',
    'kind': 'chequing',
    'opening_cents': 500000,
    'as_of': '2026-01-01',
  });
  final savings = await s.save('accounts', {
    'name': 'Savings pot',
    'kind': kind,
    'owner_id': owner,
    'opening_cents': 0,
    'as_of': '2026-01-01',
  });
  final goal = await s.save('goals', {
    'name': 'Trip',
    'kind': 'short',
    'target_cents': 300000,
    'target_date': '2027-12-01',
    'frequency': 'monthly',
    'planned_cents': 20000,
    'funding_account_id': bank,
    'saving_account_id': savings,
  });
  return Setup(s, bank, savings, goal, owner);
}

Future<void> confirm(Setup x, {int cents = 20000, int? entry}) =>
    x.s.confirmContribution(
      goalId: x.goal,
      toId: x.savings,
      fromId: x.bank,
      periodStart: x.s.data.allGoals.first.planStart!,
      periodEnd: addMonths(x.s.data.allGoals.first.planStart!, 1)
          .subtract(const Duration(days: 1)),
      plannedCents: 20000,
      actualCents: cents,
      on: x.s.today,
      existingEntryId: entry,
    );

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('a confirmed contribution is a transfer, not spending', () async {
    final x = await setup();
    final d = x.s.data;
    final before = d.netWorthCents();
    expect(d.allGoals.first.planStart, isNotNull);
    await confirm(x);
    final after = x.s.data;
    expect(after.balanceOf(after.account(x.bank)!), 480000);
    expect(after.balanceOf(after.account(x.savings)!), 20000);
    expect(after.netWorthCents(), before);
    expect(after.allGoals.first.savedCents, 20000);
    expect(after.entries.single.type, 'transfer');
    expect(after.contributions.single.actualCents, 20000);
    await x.s.close();
  });

  test('an interval cannot be confirmed twice', () async {
    final x = await setup();
    await confirm(x);
    await expectLater(confirm(x), throwsStateError);
    expect(x.s.data.entries, hasLength(1));
    expect(x.s.data.allGoals.first.savedCents, 20000);
    await x.s.close();
  });

  test('a different actual amount is recorded as adjusted', () async {
    final x = await setup();
    await confirm(x, cents: 15000);
    final plan = trackContributions(x.s.data,
        goalId: x.goal,
        start: x.s.data.allGoals.first.planStart,
        frequency: Frequency.monthly,
        plannedCents: 20000,
        today: x.s.today);
    expect(plan.intervals.first.status, IntervalStatus.adjusted);
    expect(plan.completedCents, 15000);
    expect(plan.adjusted, 1);
    expect(x.s.data.allGoals.first.savedCents, 15000);
    await x.s.close();
  });

  test('undoing keeps the history and restores balances', () async {
    final x = await setup();
    await confirm(x);
    final id = x.s.data.contributions.single.id;
    await x.s.reverseContribution(id);
    final d = x.s.data;
    expect(d.balanceOf(d.account(x.bank)!), 500000);
    expect(d.balanceOf(d.account(x.savings)!), 0);
    expect(d.allGoals.first.savedCents, 0);
    // The original and its reversal both stay on record.
    expect(d.entries, hasLength(2));
    expect(d.contributions.single.done, isFalse);
    await expectLater(x.s.reverseContribution(id), throwsStateError);
    // The interval can be confirmed again, once.
    await confirm(x);
    final again = x.s.data;
    expect(again.balanceOf(again.account(x.bank)!), 480000);
    expect(again.contributions.where((c) => c.done), hasLength(1));
    await x.s.close();
  });

  test('a transaction behind a confirmation is protected', () async {
    final x = await setup();
    await confirm(x);
    final entry = x.s.data.entries.single;
    expect(x.s.deleteBlocker('entries', entry.id), isNotNull);
    await expectLater(x.s.delete('entries', entry.id), throwsA(anything));
    await expectLater(
        x.s.save('entries', {'id': entry.id, 'amount_cents': 1}),
        throwsA(anything));
    expect(x.s.deleteBlocker('goals', x.goal), isNotNull);
    await x.s.close();
  });

  test('an existing transfer is used instead of deducting again', () async {
    final x = await setup();
    final day = x.s.data.allGoals.first.planStart!;
    final transfer = await x.s.save('entries', {
      'account_id': x.bank,
      'destination_account_id': x.savings,
      'entry_type': 'transfer',
      'amount_cents': 20000,
      'description': 'Moved already',
      'category': 'Savings',
      'occurred_on': isoDate(day),
    });
    await confirm(x, entry: transfer);
    final d = x.s.data;
    expect(d.entries, hasLength(1));
    expect(d.balanceOf(d.account(x.bank)!), 480000);
    expect(d.allGoals.first.savedCents, 20000);
    // Undoing leaves the user's own transaction alone.
    await x.s.reverseContribution(d.contributions.single.id);
    expect(x.s.data.entries, hasLength(1));
    expect(x.s.data.allGoals.first.savedCents, 0);
    await x.s.close();
  });

  test('a TFSA contribution adds one record and removes it on undo', () async {
    final x = await setup(kind: 'tfsa');
    await confirm(x);
    expect(x.s.data.tfsaMoves, hasLength(1));
    expect(x.s.data.tfsaMoves.single.amountCents, 20000);
    await x.s.reverseContribution(x.s.data.contributions.single.id);
    expect(x.s.data.tfsaMoves, isEmpty);
    await x.s.close();
  });

  test('upgrades the eighth schema without touching records', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v8');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 8, onCreate: (db, _) => createSchemaVersion8(db)));
    await old.insert('goals', {
      'id': 1,
      'name': 'Old goal',
      'kind': 'short',
      'target_cents': 1000,
      'saved_cents': 400,
    });
    await old.close();
    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v8-backup').existsSync(), isTrue);
    expect(store.data.allGoals.single.savedCents, 400);
    expect(store.data.contributions, isEmpty);
    await store.close();
    await folder.delete(recursive: true);
  });

  testWidgets('tick an interval, then undo it', (tester) async {
    useSize(tester, const Size(1280, 1000));
    final x = await setup();
    await seed(x.s);
    for (final g in [...x.s.data.allGoals]) {
      if (g.id != x.goal) await x.s.delete('goals', g.id);
    }
    await pumpApp(tester, x.s);
    await goTo(tester, 'Goals');
    await tester.scrollUntilVisible(
        find.text('Contribution completed').first, 200,
        scrollable: find.byType(Scrollable).first);
    await tapOn(tester, find.byType(CheckboxListTile).first);
    expect(find.byType(AlertDialog), findsOneWidget,
        reason:
            'tiles: ${tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile)).map((t) => '${t.onChanged != null}/${t.value}/${(t.subtitle as Text).data}').toList()}');
    await tapOn(tester, find.widgetWithText(FilledButton, 'Confirm'));
    expect(x.s.data.contributions.single.done, isTrue);
    expect(x.s.data.allGoals.first.savedCents, 20000);
    await tapOn(tester, find.byType(CheckboxListTile).first);
    await tapOn(tester, find.text('Undo'));
    expect(x.s.data.allGoals.first.savedCents, 0);
    expect(tester.takeException(), isNull);
    await x.s.close();
  });
}
