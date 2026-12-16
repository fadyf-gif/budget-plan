/// The Canada Child Benefit estimate, against tool/ccb_reference.py, which
/// applies the published CRA formula independently of the Dart code.
library;

import 'package:budget_plan/engine/benefits.dart';
import 'package:flutter_test/flutter_test.dart';

/// [child ages], family net income in cents, expected annual benefit in
/// cents — from tool/ccb_reference.py, July 2026 to June 2027.
const cases = [
  ([3], 3000000, 815700),
  ([3], 5000000, 733359),
  ([3], 10000000, 448510),
  ([3], 25000000, 0),
  ([4, 8], 9000000, 861028),
  ([2, 5, 9], 6000000, 1906203),
  ([1, 3, 6, 10], 12000000, 1629046),
  ([8], 3823700, 688300),
  ([8], 8284700, 376030),
  ([19], 5000000, 0),
  ([4, 8], 0, 1504000),
];

CcbEstimate run(List<int> ages, int afni) => estimateCcb(
      children: [for (final a in ages) BenefitChild(age: a)],
      afniCents: afni,
    );

void main() {
  test('matches the independent reference within a dollar', () {
    for (final (ages, afni, expected) in cases) {
      expect(run(ages, afni).annualCents, closeTo(expected, 100),
          reason: 'children $ages at $afni');
    }
  });

  test('a child aged out, or not yet born, earns nothing', () {
    expect(run([18], 5000000).annualCents, 0);
    expect(run([19, 25], 5000000).children, 0);
    expect(run([], 5000000).annualCents, 0);
    expect(run([], 5000000).notes.first, contains('No children'));
  });

  test('the under-six rate stops the year the child turns six', () {
    expect(run([5], 0).annualCents, ccbUnderSixCents);
    expect(run([6], 0).annualCents, ccbSixToSeventeenCents);
    expect(ccbUnderSixCents, greaterThan(ccbSixToSeventeenCents));
  });

  test('the benefit falls as income rises and never goes negative', () {
    var previous = run([3, 7], 0).annualCents;
    for (var income = 1000000; income <= 30000000; income += 1000000) {
      final now = run([3, 7], income).annualCents;
      expect(now, lessThanOrEqualTo(previous));
      expect(now, greaterThanOrEqualTo(0));
      previous = now;
    }
    expect(run([3, 7], 30000000).annualCents, 0);
  });

  test('nothing is taken away below the first threshold', () {
    expect(run([3], ccbFirstThresholdCents).annualCents, ccbUnderSixCents);
    expect(run([3], ccbFirstThresholdCents - 1).annualCents, ccbUnderSixCents);
    expect(run([3], ccbFirstThresholdCents + 100000).annualCents,
        lessThan(ccbUnderSixCents));
  });

  test('shared custody pays half for that child', () {
    final full = estimateCcb(
        children: const [BenefitChild(age: 4), BenefitChild(age: 8)],
        afniCents: 0);
    final shared = estimateCcb(
      children: const [
        BenefitChild(age: 4, sharedCustody: true),
        BenefitChild(age: 8),
      ],
      afniCents: 0,
    );
    expect(shared.maximumCents, full.maximumCents - ccbUnderSixCents ~/ 2);
    expect(shared.notes.join(), contains('shared custody'));
  });

  test('a reduction can never take more than the benefit', () {
    final out = run([3], 100000000);
    expect(out.annualCents, 0);
    expect(out.reductionCents, out.maximumCents);
    expect(out.phasedOut, isTrue);
  });

  test('it says it is an estimate, and where the figures came from', () {
    final notes = run([3], 5000000).notes.join(' ');
    expect(notes, contains(ccbPeriodLabel));
    expect(notes, contains('tax free'));
    expect(notes, contains('CRA notice'));
  });

  test('with no income recorded it says so rather than pretending',
      () {
    expect(run([3], 0).notes.join(), contains('No family net income'));
    expect(run([3], 0).annualCents, ccbUnderSixCents);
  });

  test('negative income is refused', () {
    expect(() => run([3], -1), throwsArgumentError);
  });

  test('the monthly figure is the annual one, divided', () {
    final out = run([3, 7], 6000000);
    expect(out.monthlyCents, out.annualCents ~/ 12);
  });
}
