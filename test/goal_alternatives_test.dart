/// The comparison offered when a short-term goal is created.
library;

import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/alternatives.dart';
import 'package:budget_plan/engine/investments.dart';
import 'package:budget_plan/engine/mortgage.dart';
import 'package:budget_plan/engine/portfolio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

Future<void> mortgage(Store s, int owed, {int? privilegeBps}) async {
  final id = await s.save('accounts', {
    'name': 'Home loan',
    'kind': 'mortgage',
    'opening_cents': owed,
    'as_of': '2026-01-01',
  });
  await s.save('mortgages', {
    'account_id': id,
    'original_cents': 45000000,
    'remaining_months': 276,
    'rate_bps': 459,
    'lump_privilege_bps': privilegeBps,
  });
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('missing information is explained, not guessed', () async {
    final s = await memoryStore();
    final result = compareAlternatives(s.data, 1000000, s.today);
    expect(result.mortgage, isNull);
    expect(result.mortgageMissing, contains('No mortgage'));
    expect(result.retirement, isNull);
    expect(result.retirementMissing, contains('birth year'));
    await s.close();
  });

  test('the same payment pays the mortgage off sooner', () async {
    final s = await memoryStore();
    await mortgage(s, 40000000, privilegeBps: 1500);
    final found = compareAlternatives(s.data, 1000000, s.today).mortgage!;
    final now = mortgageResult(s.data.mortgages.single, 40000000);
    final less = amortize(
        balanceCents: 39000000,
        rateBps: 459,
        remainingMonths: 276,
        frequency: PaymentFrequency.monthly,
        paymentCents: now.paymentCents);
    expect(found.interestSavedCents,
        now.totalInterestCents - less.totalInterestCents);
    expect(found.interestSavedCents, greaterThan(1000000 ~/ 2));
    expect(found.monthsSooner, now.months - less.months);
    expect(found.monthsSooner, greaterThan(6));
    expect(found.privilegeNote, contains('Within'));

    final all = compareAlternatives(s.data, 50000000, s.today).mortgage!;
    expect(all.appliedCents, 40000000);
    expect(all.privilegeNote, contains('penalty'));
    await s.close();
  });

  test('retirement uses the soonest retirement and the assumed return',
      () async {
    final s = await memoryStore();
    await s.save('members', {'name': 'Young', 'role': 'earner', 'birth_year': 2000});
    await s.save('members', {
      'name': 'Older',
      'role': 'earner',
      'birth_year': 1976,
      'retirement_age': 60,
    });
    await s.save('members', {'name': 'Kid', 'role': 'dependant', 'birth_year': 2020});
    final found = compareAlternatives(s.data, 1000000, s.today).retirement!;
    expect((found.years, found.whose), (10, 'Older'));
    expect(found.returnBps, Holding.xeqt.netBps());
    final expected = project(
        startCents: 1000000,
        contributionCents: 0,
        contributionsPerYear: 12,
        returnBps: found.returnBps,
        years: 10,
        inflationBps: inflationBps);
    expect(found.futureCents, expected.futureValueCents);
    expect(found.todayCents, lessThan(found.futureCents));
    await s.close();
  });

  testWidgets('appears once after creating a short-term goal', (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    await pumpApp(tester, store);
    await goTo(tester, 'Goals');
    await tapOn(tester, find.widgetWithText(FilledButton, 'Add'));
    await fill(tester, 'name', 'Family vacation');
    await fill(tester, 'target_cents', '10000');
    await tapOn(tester, find.text('Save'));
    expect(find.text('Other uses of \$10,000'), findsOneWidget);
    expect(find.text('Paid once onto the mortgage'), findsOneWidget);
    expect(find.textContaining('not advice to change your goal'),
        findsOneWidget);
    await tapOn(tester, find.text('Close'));
    expect(store.data.goals.map((g) => g.name), contains('Family vacation'));

    await tapOn(tester, find.byTooltip('More for Family vacation'));
    await tapOn(tester, find.text('Other uses of this amount'));
    expect(find.text('Invested once for retirement'), findsOneWidget);
    await tapOn(tester, find.text('Close'));
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
