/// Home Buyers' Plan: repayment maths, designation rules and shortfalls.
library;

import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/hbp.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

DateTime _now = DateTime(2026, 6, 15);

class Rig {
  Rig(this.s, this.member, this.plan);
  final Store s;
  final int member;
  final int plan;
}

Future<Rig> rig({int year = 2022, int cents = 3000000}) async {
  _now = DateTime(2026, 6, 15);
  sqfliteFfiInit();
  final s = await Store.open(
      factory: databaseFactoryFfiNoIsolate,
      path: inMemoryDatabasePath,
      clock: () => _now);
  final m = await s.save(
      'members', {'name': 'Pat', 'role': 'earner', 'birth_year': 1991});
  final plan = await s.save('hbp_plans',
      {'member_id': m, 'withdrawal_year': year, 'withdrawal_cents': cents});
  return Rig(s, m, plan);
}

Future<int> contribute(Rig r, int cents, String on) =>
    r.s.save('rrsp_moves',
        {'member_id': r.member, 'occurred_on': on, 'amount_cents': cents});

HbpSummary summary(Rig r) =>
    computeHbp(r.s.data.hbpPlans.single, r.s.data.hbpRepayments, r.s.today);

void main() {
  test('first repayment year follows the normal and deferral rules', () {
    expect(hbpFirstRepaymentYear(2020), 2022);
    expect(hbpFirstRepaymentYear(2021), 2023);
    expect(hbpFirstRepaymentYear(2022), 2027);
    expect(hbpFirstRepaymentYear(2025), 2030);
  });

  test('annual minimum is the balance over the years left', () async {
    final r = await rig(year: 2020, cents: 3000000);
    // First repayment year 2022 → 15 years to 2036. 2026 is year five.
    final s = summary(r);
    expect(s.firstYear, 2022);
    expect(s.lastYear, 2036);
    expect(s.yearOf(2022)!.minimumCents, 200000);
    expect(s.yearOf(2022)!.shortfallCents, 200000);
    await r.s.close();
  });

  test('a deferred withdrawal owes nothing yet', () async {
    final r = await rig(year: 2022);
    final s = summary(r);
    expect(s.firstYear, 2027);
    expect(s.years, isEmpty);
    expect(s.outstandingCents, 3000000);
    expect(s.nextMinimumCents, 200000);
    await r.s.close();
  });

  test('partial and excess repayments recalculate what is owed', () async {
    final r = await rig(year: 2020);
    final move = await contribute(r, 1000000, '2026-03-01');
    // Pay 200k for 2022..2025 on time is not recorded: they become shortfalls.
    await r.s.designateHbpRepayment(
        planId: r.plan, moveId: move, year: 2026, cents: 100000);
    var s = summary(r);
    final y = s.yearOf(2026)!;
    expect(y.repaidCents, 100000);
    expect(y.remainingRequiredCents, y.minimumCents - 100000);
    expect(y.shortfallCents, 0); // 2026 is still open
    // An excess repayment lowers future minimums.
    await r.s.designateHbpRepayment(
        planId: r.plan, moveId: move, year: 2026, cents: 900000);
    s = summary(r);
    expect(s.yearOf(2026)!.remainingRequiredCents, 0);
    expect(s.outstandingCents, y.openingCents - 1000000);
    final yearsLeft = s.lastYear - 2026;
    expect(s.nextMinimumCents, (s.outstandingCents + yearsLeft - 1) ~/ yearsLeft);
    await r.s.close();
  });

  test('missed repayments become income inclusion, not a cash expense',
      () async {
    final r = await rig(year: 2020, cents: 3000000);
    final move = await contribute(r, 150000, '2023-02-01');
    await r.s.designateHbpRepayment(
        planId: r.plan, moveId: move, year: 2022, cents: 150000);
    final s = summary(r);
    final first = s.yearOf(2022)!;
    expect(first.shortfallCents, 50000);
    expect(first.closed, isTrue);
    expect(first.closingCents, 3000000 - 200000);
    // 2023, 2024, 2025 unpaid in full against a shrinking balance.
    expect(s.incomeInclusionCents,
        s.years.where((y) => y.closed).fold(0, (a, y) => a + y.shortfallCents));
    expect(s.yearOf(2026)!.closed, isFalse);
    // The shortfall is tax, so no entry or account changed.
    expect(r.s.data.entries, isEmpty);
    await r.s.close();
  });

  test('the 60 day window keeps last year open until the deadline', () async {
    final r = await rig(year: 2020);
    expect(hbpDeadline(2025), DateTime.utc(2026, 3, 1));
    expect(hbpDeadline(2023), DateTime.utc(2024, 2, 29));
    await r.s.close();
  });

  test('CRA figures override the estimate and later years follow them',
      () async {
    final r = await rig(year: 2020, cents: 3000000);
    await r.s.save('hbp_plans', {
      'id': r.plan,
      'cra_year': 2026,
      'cra_balance_cents': 2000000,
      'cra_minimum_cents': 190000,
    });
    final s = summary(r);
    final y = s.yearOf(2026)!;
    expect(y.fromCra, isTrue);
    expect(y.openingCents, 2000000);
    expect(y.minimumCents, 190000);
    await r.s.close();
  });

  test('a designated part is not a deductible RRSP contribution', () async {
    final r = await rig(year: 2020);
    final move = await contribute(r, 500000, '2026-02-10');
    expect(r.s.data.rrspRecorded(r.member, 2026), 500000);
    await r.s.designateHbpRepayment(
        planId: r.plan, moveId: move, year: 2026, cents: 200000);
    expect(r.s.data.rrspRecorded(r.member, 2026), 300000);
    // Nothing designates itself: a second ordinary contribution is untouched.
    await contribute(r, 100000, '2026-03-10');
    expect(r.s.data.rrspRecorded(r.member, 2026), 400000);
    expect(r.s.data.hbpRepayments.length, 1);
    await r.s.removeHbpDesignation(r.s.data.hbpRepayments.single.id);
    expect(r.s.data.rrspRecorded(r.member, 2026), 600000);
    await r.s.close();
  });

  test('the same dollars cannot be designated twice', () async {
    final r = await rig(year: 2020);
    final move = await contribute(r, 500000, '2026-02-10');
    await r.s.designateHbpRepayment(
        planId: r.plan, moveId: move, year: 2026, cents: 300000);
    await expectLater(
        r.s.designateHbpRepayment(
            planId: r.plan, moveId: move, year: 2026, cents: 300000),
        throwsA(isA<StateError>()));
    // Even straight into the database, the limit holds.
    await expectLater(
        r.s.save('hbp_repayments', {
          'plan_id': r.plan,
          'rrsp_move_id': move,
          'repayment_year': 2026,
          'amount_cents': 300000,
        }),
        throwsA(anything));
    // Multiple repayments in one year are fine within the limit.
    await r.s.designateHbpRepayment(
        planId: r.plan, moveId: move, year: 2026, cents: 200000);
    expect(summary(r).yearOf(2026)!.repaidCents, 500000);
    await r.s.close();
  });

  test('a designated contribution cannot be deleted or shrunk silently',
      () async {
    final r = await rig(year: 2020);
    final move = await contribute(r, 500000, '2026-02-10');
    await r.s.designateHbpRepayment(
        planId: r.plan, moveId: move, year: 2026, cents: 300000);
    await expectLater(r.s.delete('rrsp_moves', move), throwsA(anything));
    await expectLater(
        r.s.save('rrsp_moves', {'id': move, 'amount_cents': 100000}),
        throwsA(anything));
    await r.s.close();
  });

  test('monthly savings target is planning only', () async {
    final r = await rig(year: 2020);
    final y = summary(r).yearOf(2026)!;
    final target = hbpMonthlySavingsTarget(y, DateTime(2026, 6, 15));
    expect(target * 9 >= y.remainingRequiredCents, isTrue);
    expect(r.s.data.entries, isEmpty);
    await r.s.close();
  });

  test('upgrades the eleventh schema without touching records', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v11');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 11, onCreate: (db, _) => createSchemaVersion11(db)));
    await old.insert('members',
        {'id': 1, 'name': 'Pat', 'role': 'earner', 'birth_year': 1990});
    await old.insert('rrsp_moves', {
      'id': 1,
      'member_id': 1,
      'occurred_on': '2025-01-01',
      'amount_cents': 1000
    });
    await old.close();
    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v11-backup').existsSync(), isTrue);
    expect(store.data.rrspMoves.single.amountCents, 1000);
    expect(store.data.hbpPlans, isEmpty);
    await store.close();
    await folder.delete(recursive: true);
  });

  test('withdrawal limit is 35,000 before 2024 and 60,000 after', () {
    expect(hbpWithdrawalLimitCents(2023), 3500000);
    expect(hbpWithdrawalLimitCents(2024), 6000000);
    expect(hbpWithdrawalLimitCents(2026), 6000000);
  });
}
