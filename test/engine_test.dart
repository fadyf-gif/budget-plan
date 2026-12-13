import 'dart:math' as math;

import 'package:budget_plan/core/money.dart';
import 'package:budget_plan/engine/investments.dart';
import 'package:budget_plan/engine/registered.dart';
import 'package:budget_plan/engine/schedule.dart';
import 'package:flutter_test/flutter_test.dart';

DateTime d(int y, int m, int day) => DateTime.utc(y, m, day);

void main() {
  test('money parsing and formatting keep exact cents', () {
    expect(parseCents('1,234.5'), 123450);
    expect(parseCents(r'$ 80 000'), 8000000);
    expect(parseCents('0.29'), 29);
    expect(parseCents('-5'), isNull);
    expect(parseCents('1.234'), isNull);
    expect(parseCents('abc'), isNull);
    expect(parseCents(''), isNull);
    expect(formatMoney(-123456789), r'-$1,234,567.89');
    expect(formatMoney(150, showCents: false), r'$2');
    expect(centsToText(5), '0.05');
  });

  test('frequencies normalise to annual amounts', () {
    expect(annualCents(10000, Frequency.weekly), 520000);
    expect(annualCents(10000, Frequency.biweekly), 260000);
    expect(annualCents(10000, Frequency.semimonthly), 240000);
    expect(annualCents(10000, Frequency.monthly), 120000);
    expect(annualCents(10000, Frequency.quarterly), 40000);
    expect(annualCents(10000, Frequency.semiannual), 20000);
    expect(annualCents(10000, Frequency.annual), 10000);
    expect(
        annualCents(10000, Frequency.custom, every: 6), 20000);
    expect(
        annualCents(10000, Frequency.custom,
            every: 4, unit: IntervalUnit.weeks),
        130000);
    expect(monthlyFromAnnual(100000), 8333);
    expect(weeklyFromAnnual(520000), 10000);
  });

  test('month-end payments clamp and recover across months and years', () {
    expect(
      occurrences(
          anchor: d(2026, 1, 31),
          frequency: Frequency.monthly,
          from: d(2026, 1, 1),
          to: d(2026, 4, 30)),
      [d(2026, 1, 31), d(2026, 2, 28), d(2026, 3, 31), d(2026, 4, 30)],
    );
    expect(
      occurrences(
          anchor: d(2026, 12, 25),
          frequency: Frequency.biweekly,
          from: d(2026, 12, 20),
          to: d(2027, 1, 25)),
      [d(2026, 12, 25), d(2027, 1, 8), d(2027, 1, 22)],
    );
    expect(
      occurrences(
          anchor: d(2028, 2, 29),
          frequency: Frequency.annual,
          from: d(2028, 1, 1),
          to: d(2030, 12, 31)),
      [d(2028, 2, 29), d(2029, 2, 28), d(2030, 2, 28)],
    );
    expect(
      occurrences(
          anchor: d(2026, 3, 1),
          frequency: Frequency.semimonthly,
          from: d(2026, 3, 1),
          to: d(2026, 3, 31),
          end: d(2026, 3, 10)),
      [d(2026, 3, 1)],
    );
  });

  test('compound growth matches the closed-form annuity formula', () {
    final p = project(
        startCents: 1000000,
        contributionCents: 50000,
        contributionsPerYear: 12,
        returnBps: 600,
        years: 20);
    const r = 0.005;
    final g = math.pow(1 + r, 240);
    expect(p.futureValueCents,
        closeTo(1000000 * g + 50000 * (g - 1) / r, 2));
    expect(p.contributedCents, 13000000);
    expect(p.points.length, 21);
  });

  test('contribution and compounding frequencies may differ', () {
    // Annual compounding, monthly deposits.
    final p = project(
        startCents: 0,
        contributionCents: 10000,
        contributionsPerYear: 12,
        returnBps: 500,
        compoundsPerYear: 1,
        years: 10);
    final i = math.pow(1.05, 1 / 12) - 1;
    expect(p.futureValueCents,
        closeTo(10000 * (math.pow(1 + i, 120) - 1) / i, 2));
  });

  test('zero and negative returns, fees, timing and inflation', () {
    Projection run(
            {int rate = 0,
            int fee = 0,
            int inflation = 0,
            bool start = false}) =>
        project(
            startCents: 100000,
            contributionCents: 10000,
            contributionsPerYear: 12,
            returnBps: rate,
            feeBps: fee,
            inflationBps: inflation,
            contributeAtStart: start,
            years: 5);
    expect(run().futureValueCents, 700000);
    expect(run().growthCents, 0);
    expect(run(rate: -300).futureValueCents, lessThan(700000));
    expect(run(rate: 600, fee: 100).futureValueCents,
        run(rate: 500).futureValueCents);
    expect(run(rate: 500, start: true).futureValueCents,
        greaterThan(run(rate: 500).futureValueCents));
    expect(run(inflation: 200).realValueCents,
        closeTo(700000 / math.pow(1.02, 5), 1));
    expect(() => run(fee: -1), throwsArgumentError);
  });

  test('savings plan rounds up so the target is covered', () {
    final plan = savingsPlan(
        targetCents: 100000,
        savedCents: 0,
        today: d(2026, 1, 15),
        targetDate: d(2026, 8, 15));
    expect(plan.periods, 7);
    expect(plan.monthlyCents, 14286);
    expect(plan.monthlyCents * plan.periods, greaterThanOrEqualTo(100000));
    expect(plan.weeklyCents, 3334);
    expect(plan.biweeklyCents, 6667);
    expect(plan.percentDone, 0);
  });

  test('funded goals need nothing; planned amounts give a completion date', () {
    final done = savingsPlan(
        targetCents: 5000,
        savedCents: 6000,
        today: d(2026, 1, 1),
        targetDate: d(2026, 2, 1));
    expect([done.requiredCents, done.remainingCents, done.percentDone],
        [0, 0, 100]);
    final slow = savingsPlan(
        targetCents: 100000,
        savedCents: 40000,
        today: d(2026, 1, 1),
        targetDate: d(2026, 4, 1),
        plannedCents: 10000);
    expect(slow.expectedDate, d(2026, 7, 1));
    final never = savingsPlan(
        targetCents: 100000,
        savedCents: 0,
        today: d(2026, 1, 1),
        targetDate: d(2026, 4, 1),
        plannedCents: 0);
    expect(never.expectedDate, isNull);
  });

  test('interest lowers the required amount only when enabled', () {
    SavingsPlan run(int bps) => savingsPlan(
        targetCents: 1200000,
        savedCents: 0,
        today: d(2026, 1, 1),
        targetDate: d(2027, 1, 1),
        interestBps: bps);
    expect(run(0).requiredCents, 100000);
    expect(run(400).requiredCents, lessThan(100000));
  });

  test('RESP basic grant is capped and never assumed', () {
    int? grant(int contribution, {int? born, int? received}) => basicCesg(
            annualContributionCents: contribution,
            year: 2026,
            beneficiaryBirthYear: born,
            grantReceivedCents: received)
        .cents;
    expect(grant(250000, born: 2020), 50000);
    expect(grant(500000, born: 2020), 50000);
    expect(grant(100000, born: 2020), 20000);
    expect(grant(0, born: 2020), 0);
    expect(grant(250000), isNull);
    expect(grant(250000, born: 2010), isNull);
    expect(grant(250000, born: 2008), 0);
    expect(grant(250000, born: 2020, received: 700000), 20000);
  });
}
