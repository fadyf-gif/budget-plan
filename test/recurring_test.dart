/// Recurring schedules: nothing moves until confirmed, every missed date is
/// kept once, and corrections change balances by the difference only.
library;

import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/occurrences.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

class Rig {
  Rig(this.s, this.bank, this.other, this.debt, this.now);
  final Store s;
  final int bank;
  final int other;
  final int debt;
  DateTime Function() now;
}

DateTime _now = DateTime(2026, 6, 15);

Future<Rig> rig() async {
  _now = DateTime(2026, 6, 15);
  sqfliteFfiInit();
  final s = await Store.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
      clock: () => _now);
  final bank = await s.save('accounts', {
    'name': 'Chequing',
    'kind': 'chequing',
    'opening_cents': 1000000,
    'as_of': '2026-01-01',
  });
  final other = await s.save('accounts', {
    'name': 'Joint',
    'kind': 'chequing',
    'opening_cents': 0,
    'as_of': '2026-01-01',
  });
  final debt = await s.save('accounts', {
    'name': 'Mortgage',
    'kind': 'mortgage',
    'opening_cents': 30000000,
    'as_of': '2026-01-01',
  });
  return Rig(s, bank, other, debt, () => _now);
}

int bal(Rig r, int id) => r.s.data.balanceOf(r.s.data.account(id)!);

Future<int> schedule(Rig r,
    {String name = 'Rent',
    int cents = 240000,
    String frequency = 'monthly',
    String start = '2026-06-01',
    String direction = 'expense',
    int? account,
    int? debt}) {
  return r.s.save('recurring', {
    'name': name,
    'category': direction == 'income' ? 'Salary' : 'Rent',
    'amount_cents': cents,
    'frequency': frequency,
    'payment_date': start,
    'start_date': start,
    'account_id': account ?? r.bank,
    'direction': direction,
    'track_from': start,
    if (debt != null) 'debt_account_id': debt,
  });
}

void main() {
  test('nothing moves until confirmed, then the actual amount is used', () async {
    final r = await rig();
    await schedule(r);
    final before = bal(r, r.bank);
    expect(await r.s.generateDue(), 1);
    expect(bal(r, r.bank), before);
    final o = r.s.pendingOccurrences().single;
    expect(o.expectedCents, 240000);
    await r.s.confirmOccurrence(o.id,
        actualCents: 245000, on: DateTime.utc(2026, 6, 1), accountId: r.bank);
    expect(bal(r, r.bank), before - 245000);
    expect(r.s.pendingOccurrences(), isEmpty);
    await r.s.close();
  });

  test('income is credited only when confirmed', () async {
    final r = await rig();
    await schedule(r,
        name: 'Salary', cents: 300000, direction: 'income', frequency: 'biweekly',
        start: '2026-06-12');
    await r.s.generateDue();
    final o = r.s.pendingOccurrences().single;
    final before = bal(r, r.bank);
    await r.s.confirmOccurrence(o.id,
        actualCents: 295000, on: DateTime.utc(2026, 6, 12), accountId: r.bank);
    expect(bal(r, r.bank), before + 295000);
    await r.s.close();
  });

  test('long inactivity keeps every missed date once', () async {
    final r = await rig();
    await schedule(r, name: 'Gym', cents: 2000, frequency: 'weekly', start: '2026-01-05');
    expect(await r.s.generateDue(), 24);
    expect(await r.s.generateDue(), 0);
    expect(r.s.data.occurrences.length, 24);
    _now = DateTime(2026, 7, 6);
    expect(await r.s.generateDue(), 3);
    expect(r.s.data.occurrences.length, 27);
    final due = r.s.data.occurrences.map((o) => o.due).toSet();
    expect(due.length, 27);
    final groups = groupDue(r.s.data, r.s.today);
    expect(groups.overdueExpenses.length, 26);
    expect(groups.dueToday.length, 1);
    expect(bal(r, r.bank), 1000000);
    await r.s.close();
  });

  test('groups separate income, expenses and today', () async {
    final r = await rig();
    await schedule(r, name: 'Hydro', cents: 9000, start: '2026-05-20');
    await schedule(r,
        name: 'Pension', cents: 150000, direction: 'income', start: '2026-05-25');
    await schedule(r, name: 'Phone', cents: 7000, start: '2026-06-15');
    await r.s.generateDue();
    final g = groupDue(r.s.data, r.s.today);
    expect(g.overdueExpenses.length, 1);
    expect(g.overdueIncome.length, 1);
    expect(g.dueToday.length, 1);
    await r.s.close();
  });

  test('skip changes nothing; postpone hides until its day; both reversible',
      () async {
    final r = await rig();
    await schedule(r, name: 'A', start: '2026-06-01');
    await schedule(r, name: 'B', start: '2026-06-02');
    await r.s.generateDue();
    final a = r.s.pendingOccurrences().first;
    final b = r.s.pendingOccurrences().last;
    await r.s.skipOccurrence(a.id);
    expect(bal(r, r.bank), 1000000);
    await r.s.postponeOccurrence(b.id, DateTime.utc(2026, 6, 20));
    expect(r.s.pendingOccurrences(), isEmpty);
    expect(groupDue(r.s.data, r.s.today).postponed.length, 1);
    _now = DateTime(2026, 6, 20);
    expect(r.s.pendingOccurrences().length, 1);
    await r.s.reopenOccurrence(a.id);
    expect(r.s.pendingOccurrences().length, 2);
    await r.s.close();
  });

  test('editing a confirmed transaction changes balances by the difference',
      () async {
    final r = await rig();
    await schedule(r);
    await schedule(r, name: 'Pay', cents: 300000, direction: 'income', start: '2026-06-05');
    await r.s.generateDue();
    for (final o in r.s.pendingOccurrences()) {
      await r.s.confirmOccurrence(o.id,
          actualCents: o.expectedCents, on: o.due, accountId: r.bank);
    }
    expect(bal(r, r.bank), 1000000 - 240000 + 300000);
    final rent = r.s.data.entries.firstWhere((e) => e.description == 'Rent');
    final pay = r.s.data.entries.firstWhere((e) => e.description == 'Pay');
    await r.s.save('entries', {'id': rent.id, 'amount_cents': 245000});
    expect(bal(r, r.bank), 1000000 - 245000 + 300000);
    await r.s.save('entries', {'id': pay.id, 'amount_cents': 295000});
    expect(bal(r, r.bank), 1000000 - 245000 + 295000);
    // Changing the account reverses on the old one and applies to the new.
    await r.s.save('entries', {'id': rent.id, 'account_id': r.other});
    expect(bal(r, r.other), -245000);
    expect(bal(r, r.bank), 1000000 + 295000);
    await r.s.close();
  });

  test('reversing keeps the history, and cannot be applied twice', () async {
    final r = await rig();
    await schedule(r);
    await r.s.generateDue();
    final o = r.s.pendingOccurrences().single;
    await r.s.confirmOccurrence(o.id,
        actualCents: 240000, on: o.due, accountId: r.bank);
    await expectLater(
        r.s.confirmOccurrence(o.id,
            actualCents: 240000, on: o.due, accountId: r.bank),
        throwsA(isA<StateError>()));
    expect(bal(r, r.bank), 760000);
    final entry = r.s.data.entries.single;
    await r.s.reverseEntry(entry.id);
    expect(bal(r, r.bank), 1000000);
    expect(r.s.data.entries, isEmpty);
    expect(r.s.data.voidedEntries.single.id, entry.id);
    expect(r.s.pendingOccurrences().single.id, o.id);
    await expectLater(r.s.reverseEntry(entry.id), throwsA(isA<StateError>()));
    await r.s.confirmOccurrence(o.id,
        actualCents: 241000, on: o.due, accountId: r.bank);
    expect(bal(r, r.bank), 759000);
    expect(r.s.data.entries.length, 1);
    expect(r.s.data.voidedEntries.length, 1);
    expect(r.s.deleteBlocker('entries', r.s.data.entries.single.id), isNotNull);
    await r.s.close();
  });

  test('a schedule change never rewrites history or other occurrences', () async {
    final r = await rig();
    final id = await schedule(r, start: '2026-05-01');
    await r.s.generateDue();
    final first = r.s.pendingOccurrences().first;
    await r.s.confirmOccurrence(first.id,
        actualCents: 250000, on: first.due, accountId: r.bank);
    await r.s.save('recurring', {'id': id, 'amount_cents': 260000});
    expect(r.s.data.entries.single.amountCents, 250000);
    expect(r.s.pendingOccurrences().single.expectedCents, 240000);
    // One-off actual amount does not change the schedule.
    expect(r.s.data.recurring.single.amountCents, 260000);
    _now = DateTime(2026, 7, 2);
    await r.s.generateDue();
    expect(r.s.pendingOccurrences().last.expectedCents, 260000);
    await r.s.close();
  });

  test('pause, resume, cancel', () async {
    final r = await rig();
    final id = await schedule(r, frequency: 'weekly', start: '2026-06-01');
    await r.s.generateDue();
    final seen = r.s.data.occurrences.length;
    await r.s.setSchedulePaused(id, true);
    _now = DateTime(2026, 7, 15);
    await r.s.generateDue();
    expect(r.s.data.occurrences.length, seen);
    await r.s.setSchedulePaused(id, false);
    _now = DateTime(2026, 7, 22);
    await r.s.generateDue();
    expect(r.s.data.occurrences.length, seen + 1);
    await r.s.setScheduleCancelled(id, true);
    expect(r.s.pendingOccurrences(), isEmpty);
    _now = DateTime(2026, 9, 1);
    await r.s.generateDue();
    expect(r.s.pendingOccurrences(), isEmpty);
    await r.s.close();
  });

  test('a payment towards a debt is a transfer, not spending', () async {
    final r = await rig();
    await schedule(r, name: 'Mortgage payment', cents: 200000, debt: r.debt);
    await r.s.generateDue();
    final o = r.s.pendingOccurrences().single;
    await r.s.confirmOccurrence(o.id,
        actualCents: 200000, on: o.due, accountId: r.bank);
    expect(r.s.data.entries.single.type, 'transfer');
    expect(bal(r, r.bank), 800000);
    await r.s.close();
  });

  test('upgrades the tenth schema and keeps a backup', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v10');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 10, onCreate: (db, _) => createSchemaVersion10(db)));
    await old.insert('recurring', {
      'id': 1,
      'name': 'Old bill',
      'category': 'Utilities',
      'amount_cents': 5000,
      'frequency': 'monthly',
    });
    await old.close();
    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v10-backup').existsSync(), isTrue);
    expect(store.data.recurring.single.amountCents, 5000);
    expect(store.data.recurring.single.trackFrom, isNull);
    expect(await store.generateDue(), 0);
    await store.close();
    await folder.delete(recursive: true);
  });
}
