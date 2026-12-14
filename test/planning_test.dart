// Accuracy and behaviour of the adviser engines. Expected values come from the
// published rules or from tool/finance_reference.py, which was written
// independently of the Dart code.
import 'dart:convert';
import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/models.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/advisor.dart';
import 'package:budget_plan/engine/allocation.dart';
import 'package:budget_plan/engine/mortgage.dart';
import 'package:budget_plan/engine/planning.dart';
import 'package:budget_plan/engine/registered_room.dart';
import 'package:budget_plan/engine/resp.dart';
import 'package:budget_plan/engine/retirement.dart';
import 'package:budget_plan/engine/rules.dart';
import 'package:budget_plan/engine/scenario.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

final _report = <String>[];

void verify(String name, num expected, num actual, String source,
    {num tolerance = 0}) {
  final difference = actual - expected;
  final pass = difference.abs() <= tolerance;
  _report.add(
      '| $name | $expected | $actual | $difference | ${pass ? 'Pass' : 'FAIL'} | $source |');
  expect(actual, closeTo(expected, tolerance), reason: name);
}

RespYear respYear(int year, int contribution) => RespYear({
      'id': year,
      'member_id': 1,
      'year': year,
      'contribution_cents': contribution,
    });

void main() {
  setUpAll(sqfliteFfiInit);

  tearDownAll(() {
    // ignore: avoid_print
    print([
      'ACCURACY REPORT (amounts in cents unless stated)',
      '| Case | Expected | Actual | Difference | Result | Source or method |',
      '|---|---|---|---|---|---|',
      ..._report,
    ].join('\n'));
  });

  test('mortgage matches the independent schedule', () {
    const source = 'finance_reference.py, Interest Act semi-annual compounding';
    MortgageResult run(
            {int extra = 0,
            PaymentFrequency frequency = PaymentFrequency.monthly}) =>
        amortize(
            balanceCents: 40000000,
            rateBps: 489,
            remainingMonths: 300,
            frequency: frequency,
            extraCents: extra);
    final base = run();
    verify('Monthly payment, \$400k at 4.89% over 25 years', 230144,
        base.paymentCents, source);
    verify('First month interest', 161364, base.firstInterestCents, source);
    verify('Total interest', 29042941, base.totalInterestCents, source,
        tolerance: 2);
    verify('Number of payments', 300, base.payments, source);
    final extra = run(extra: 30000);
    verify('Total interest with \$300 extra a month', 22570587,
        extra.totalInterestCents, source,
        tolerance: 2);
    verify('Payments with \$300 extra', 241, extra.payments, source);
    final fast = run(frequency: PaymentFrequency.acceleratedBiweekly);
    verify('Accelerated bi-weekly payment', 115072, fast.paymentCents, source);
    verify('Accelerated bi-weekly total interest', 24398977,
        fast.totalInterestCents, source,
        tolerance: 2);
    verify('Accelerated bi-weekly payments', 560, fast.payments, source);
  });

  test('education grant room, catch-up and age rules', () {
    const source = 'canada.ca CESG rules';
    final status = respStatus(
        birthYear: 2018,
        year: 2026,
        records: [for (var y = 2018; y <= 2025; y++) respYear(y, 100000)]);
    verify('Basic grant received', 160000, status.basicCents, source);
    verify('Unused grant room', 290000, status.unusedRoomCents, source);
    verify('Contribution to collect this year', 500000,
        status.recommendedCents, source);
    verify('Grant from that contribution', 100000, status.potentialBasicCents,
        source);
    expect(status.missingYears, isEmpty);
    expect(status.shortYears, hasLength(8));

    final unknown =
        respStatus(birthYear: 2010, year: 2026, records: const []);
    expect(unknown.eligibility, GrantEligibility.unknown);
    expect(unknown.missingYears, isNotEmpty);
    final none = respStatus(
        birthYear: 2010,
        year: 2026,
        records: [for (var y = 2010; y <= 2025; y++) respYear(y, 0)]);
    expect(none.eligibility, GrantEligibility.ineligible);
    expect(none.recommendedCents, 0);

    final adult = respStatus(birthYear: 2008, year: 2026, records: const []);
    expect(adult.eligibility, GrantEligibility.ineligible);

    final low = respStatus(
        birthYear: 2020,
        year: 2026,
        records: const [],
        familyNetIncomeCents: 5000000);
    verify('Additional grant rate, income \$50,000 (bps)', 2000,
        low.additionalRateBps!, source);
    verify('Additional grant this year', 10000, low.potentialAdditionalCents,
        source);
    expect(low.clbMayApply, isTrue);
  });

  test('TFSA and RRSP room keep their separate meanings', () {
    final position = TaxPosition({
      'id': 1,
      'member_id': 1,
      'year': 2026,
      'rrsp_limit_cents': 3000000,
      'rrsp_contributed_cents': 1000000,
      'rrsp_undeducted_cents': 500000,
      'tfsa_history_complete': 1,
    });
    final room = tfsaRoom(
        year: 2026, moves: const [], positions: [position], birthYear: 1990);
    verify('TFSA room, adult since 2009, never contributed', 10900000,
        room.roomCents!, 'canada.ca annual limits 2009 to 2026');
    final rrsp = rrspPosition(position)!;
    verify('RRSP room left', 1500000, rrsp.roomCents,
        'limit − undeducted − contributed');
    final over = rrspPosition(TaxPosition({
      'id': 2,
      'member_id': 1,
      'year': 2026,
      'rrsp_limit_cents': 1000000,
      'rrsp_contributed_cents': 1350000,
    }))!;
    verify('RRSP excess above the \$2,000 allowance', 150000,
        over.penalizedExcessCents, 'canada.ca excess contributions');

    final cra = TaxPosition({
      'id': 3,
      'member_id': 1,
      'year': 2025,
      'tfsa_room_cents': 1000000,
    });
    final moved = tfsaRoom(year: 2026, positions: [
      cra
    ], moves: [
      TfsaMove({
        'id': 1,
        'member_id': 1,
        'occurred_on': '2025-03-01',
        'kind': 'contribution',
        'amount_cents': 400000,
      }),
      TfsaMove({
        'id': 2,
        'member_id': 1,
        'occurred_on': '2025-08-01',
        'kind': 'withdrawal',
        'amount_cents': 100000,
      }),
    ]);
    verify('TFSA room after a withdrawal returns next year', 1400000,
        moved.roomCents!, '10,000 − 4,000 + 7,000 + 1,000');
  });

  test('pension start ages', () {
    const source = 'canada.ca CPP and OAS adjustment rates';
    verify('CPP \$1,000 started at 60', 64000,
        cppAdjustedMonthly(100000, 60), source);
    verify('CPP \$1,000 started at 70', 142000,
        cppAdjustedMonthly(100000, 70), source);
    verify('OAS deferred to 70, full residence', 103700, oasMonthly(40, 70),
        source);
    verify('OAS with 20 years of residence', 38125, oasMonthly(20, 65), source);
  });

  test('retirement matches the closed-form annuity', () {
    const source = 'finance_reference.py annuity formulas';
    const input = RetirementInput(
      year: 2026,
      people: [
        Retiree(
            name: 'A', age: 35, retireAge: 65, monthlySavingCents: 100000),
      ],
      rrspCents: 0,
      otherSavingsCents: 0,
      spendingMonthlyCents: 200000,
      nominalReturnBps: 500,
      savingRrspShare: 0,
    );
    final result = projectRetirement(input);
    verify('Savings at 65, today\'s dollars', 56426762,
        result.atRetirementCents, source,
        tolerance: 2);
    verify('Sustainable monthly spending to 95', 228490,
        result.sustainableMonthlyCents, source,
        tolerance: 200);
    expect(result.depletedYear, isNull);
    expect(requiredExtraMonthly(input), 0);
    final ambitious = input.copyWith(spendingMonthlyCents: 400000);
    expect(projectRetirement(ambitious).depletedYear, isNotNull);
    final extra = requiredExtraMonthly(ambitious)!;
    expect(extra, greaterThan(0));
    for (final (_, stressed) in stressTests(input)) {
      expect(stressed.sustainableMonthlyCents,
          lessThanOrEqualTo(result.sustainableMonthlyCents + 200));
    }
  });

  group('household plan', () {
    late Store store;
    setUp(() async {
      store = await memoryStore();
      await seed(store);
    });
    tearDown(() => store.close());

    test('gives every dollar exactly one job', () {
      final p = Planning(store.data, store.today);
      final plan = buildAllocation(p)!;
      verify('Allocation lines add up to take-home pay', p.netMonthly,
          plan.totalCents, 'reconciliation');
      expect(plan.lines.every((l) => l.amountCents >= 0), isTrue);
      expect(plan.amountOf(LineKind.essentials), p.spending.essentialCents);
    });

    test('leaves the mortgage-or-invest choice to the household', () async {
      await store.save('mortgages', {
        'account_id':
            store.data.accounts.firstWhere((a) => a.name == 'Mortgage').id,
        'remaining_months': 276,
        'rate_bps': 459,
      });
      // Enough income that money is left after every commitment.
      final income = store.data.incomes.first;
      await store.save('incomes', {
        'id': income.id,
        'member_id': income.memberId,
        'amount_cents': 25000000,
      });
      var plan = buildAllocation(Planning(store.data, store.today))!;
      expect(plan.amountOf(LineKind.prepayment), 0);
      expect(plan.amountOf(LineKind.invest), 0);
      final free = plan.amountOf(LineKind.unallocated);
      expect(free, greaterThan(0));

      await store.setSetting('surplus_preference', 'split');
      plan = buildAllocation(Planning(store.data, store.today))!;
      verify('Half of free money to the mortgage', (free / 2).round(),
          plan.amountOf(LineKind.prepayment), 'household preference');
      expect(plan.totalCents, plan.incomeCents);
    });

    test('reports a shortfall instead of inventing money', () async {
      await store.setBudget('Groceries', 2000000);
      final p = Planning(store.data, store.today);
      final plan = buildAllocation(p)!;
      expect(plan.shortfallCents, greaterThan(0));
      expect(plan.totalCents, p.netMonthly);
      expect(plan.amountOf(LineKind.invest), 0);
      expect(recommendations(p, plan).first.id, 'shortfall');
    });

    test('repays expensive debt before investing', () async {
      await store.save('accounts', {
        'name': 'Visa',
        'kind': 'creditCard',
        'opening_cents': 800000,
        'as_of': '2026-01-01',
        'rate_bps': 1999,
      });
      final p = Planning(store.data, store.today);
      final plan = buildAllocation(p)!;
      expect(plan.amountOf(LineKind.highDebt), greaterThan(0));
      final first = nextDollars(p, 100000);
      expect(first.map((n) => n.title), contains('Pay down Visa'));
    });

    test('recommendations say how sure they are and what is missing', () {
      final p = Planning(store.data, store.today);
      final list = recommendations(p);
      final resp = list.firstWhere((r) => r.id.startsWith('resp-'));
      expect(resp.confidence, Confidence.low);
      expect(resp.missing.single, contains('2021'));
      for (final r in list) {
        expect(r.why, isNotEmpty);
        expect(r.principle, isNotEmpty);
        expect(r.impact, isNotEmpty);
        expect(r.ifNot, isNotEmpty);
      }
      expect(healthMetrics(p).map((m) => m.label),
          containsAll(['Net worth', 'Emergency cover', 'Savings rate']));
      warnings(p);
      refundPlans(p);
    });

    test('next dollar uses the whole amount once', () {
      final p = Planning(store.data, store.today);
      for (final amount in [100000, 5000000]) {
        final ranked = nextDollars(p, amount);
        verify('Next-dollar split of $amount', amount,
            ranked.fold(0, (s, n) => s + n.amountCents), 'reconciliation');
      }
    });

    test('scenarios move the right way', () async {
      await store.save('mortgages', {
        'account_id':
            store.data.accounts.firstWhere((a) => a.name == 'Mortgage').id,
        'remaining_months': 276,
        'rate_bps': 459,
      });
      final p = Planning(store.data, store.today);
      final base = simulate(p, const Change());
      final extra = simulate(p, const Change(mortgageMonthlyCents: 30000));
      expect(extra.mortgagePayoffMonths,
          lessThan(base.mortgagePayoffMonths!));
      expect(extra.mortgageInterestCents,
          lessThan(base.mortgageInterestCents!));
      final poor = simulate(p, const Change(returnDeltaBps: -200));
      expect(poor.retirementMonthlyCents,
          lessThan(base.retirementMonthlyCents!));
      final lost = simulate(
          p, Change(loseIncomeOfMember: store.data.members.first.id));
      expect(lost.netMonthlyCents, lessThan(base.netMonthlyCents));
      for (final (_, change) in presetChanges(p)) {
        simulate(p, change);
      }
    });

    test('backs up and restores the new records', () async {
      final kid = store.data.children.single.id;
      await store.save('resp_years',
          {'member_id': kid, 'year': 2025, 'contribution_cents': 250000});
      await store.save('policies', {
        'member_id': store.data.members.first.id,
        'kind': 'life',
        'coverage_cents': 50000000,
      });
      final backup = await store.exportBackup();
      await store.eraseAll();
      await store.restoreBackup(backup);
      expect(store.data.respYears.single.contributionCents, 250000);
      expect(store.data.policies.single.coverageCents, 50000000);

      final old = jsonDecode(backup) as Map<String, dynamic>;
      old['version'] = 2;
      for (final t in [
        'mortgages', 'tax_positions', 'tfsa_moves', 'resp_years', 'policies'
      ]) {
        (old['tables'] as Map).remove(t);
      }
      await store.restoreBackup(jsonEncode(old));
      expect(store.data.members, hasLength(3));
      expect(store.data.respYears, isEmpty);
    });
  });

  test('upgrades a second-release database and keeps a copy', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v2');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 2, onCreate: (db, _) => createSchemaVersion2(db)));
    final member =
        await old.insert('members', {'name': 'Alex', 'role': 'earner'});
    await old.insert('goals', {
      'name': 'Trip',
      'kind': 'short',
      'target_cents': 500000,
      'saved_cents': 100000,
    });
    await old.close();

    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(store.data.members.single.name, 'Alex');
    expect(store.data.goals.single.savedCents, 100000);
    expect(store.data.goals.single.priority, 3);
    await store.save('tax_positions',
        {'member_id': member, 'year': 2026, 'rrsp_limit_cents': 100});
    expect(store.data.position(member, 2026)!.rrspLimitCents, 100);
    expect(File('$path.v2-backup').existsSync(), isTrue);
    await store.close();
    await folder.delete(recursive: true);
  });
}
