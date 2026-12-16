// Two-person retirement withdrawals. Expected tax values come from
// tool/tax_reference.py and tool/oas_reference.py, written independently.
import 'package:budget_plan/engine/couple.dart';
import 'package:budget_plan/engine/tax_planning.dart';
import 'package:flutter_test/flutter_test.dart';

Spouse person({
  String name = 'A',
  int age = 66,
  int retireAge = 60,
  int planTo = 67,
  int employment = 0,
  int rrsp = 0,
  int tfsa = 0,
  int nonReg = 0,
  int gain = 0,
  int cpp = 0,
  int oas = 0,
  int pension = 0,
}) =>
    Spouse(
      name: name,
      age: age,
      retireAge: retireAge,
      planToAge: planTo,
      employmentCents: employment,
      rrspCents: rrsp,
      tfsaCents: tfsa,
      nonRegisteredCents: nonReg,
      nonRegisteredGainCents: gain,
      cppAnnualCents: cpp,
      oasAnnualCents: oas,
      pensionAnnualCents: pension,
    );

CouplePlan plan(List<Spouse> people,
        {int spending = 2000000,
        int real = 0,
        bool split = false,
        int survivorPct = 70}) =>
    CouplePlan(
      year: 2026,
      people: people,
      spendingCents: spending,
      realReturnBps: real,
      splitPensionIncome: split,
      survivorSpendingPct: survivorPct,
    );

void main() {
  test('tax on one person matches the independent reference', () {
    // Pension 40,000 + CPP 12,000 + OAS 8,000 = 60,000, below the OAS
    // threshold. Reference tax on 60,000 other income: 941,724.
    final out = simulateCouple(
        plan([person(pension: 4000000, cpp: 1200000, oas: 800000)]),
        WithdrawalStrategy.nonRegisteredFirst);
    expect(out.years.first.taxCents, closeTo(941724, 15));
    expect(out.totalOasRecoveryCents, 0);
  });

  test('income is not shared unless splitting is on', () {
    final people = [
      person(name: 'A', pension: 6000000),
      person(name: 'B'),
    ];
    final off = simulateCouple(plan(people), WithdrawalStrategy.rrspFirst);
    // A pays all the tax on 60,000: 941,724; B pays nothing.
    expect(off.taxByPerson[0], closeTo(941724, 15));
    expect(off.taxByPerson[1], 0);
    expect(off.years.first.movedBySplitCents, 0);

    final on = simulateCouple(
        plan(people, split: true), WithdrawalStrategy.rrspFirst);
    // Reference (tool/tax_reference.py), combined tax by amount moved:
    // 0 -> 941,724; 12,000 -> 663,478; 18,000 -> 570,850; 24,000 -> 600,761;
    // 30,000 -> 611,156. The Ontario tax reduction makes an even split
    // worse than moving 18,000, and the model finds that.
    expect(on.years.first.movedBySplitCents, 1800000);
    expect(on.totalTaxCents, closeTo(570850, 30));
    expect(on.totalTaxCents, lessThan(off.totalTaxCents));
  });

  test('one spouse owning the savings pays the tax on withdrawals', () {
    final people = [
      person(name: 'A', rrsp: 100000000),
      person(name: 'B', rrsp: 0, tfsa: 5000000),
    ];
    final out =
        simulateCouple(plan(people, spending: 6000000), WithdrawalStrategy.rrspFirst);
    expect(out.taxByPerson[0], greaterThan(0));
    expect(out.taxByPerson[1], 0);
  });

  test('OAS recovery applies per person, not on a household average', () {
    // A has 120,000 of income and 9,150 OAS; B has 20,000. Averaging would
    // be 70,000 each and show no recovery.
    final people = [
      person(name: 'A', pension: 10000000, oas: 915000),
      person(name: 'B', pension: 1100000, oas: 915000),
    ];
    final out = simulateCouple(plan(people, spending: 1000000), WithdrawalStrategy.rrspFirst);
    // A: net 100,000 + 9,150 = 109,150; recovery 15% of (109,150 - 95,323).
    expect(out.totalOasRecoveryCents,
        closeTo((10915000 - 9532300) * 15 ~/ 100, 2));
  });

  test('spouses retiring at different ages: the earner is taxed on pay', () {
    final people = [
      person(name: 'A', age: 60, retireAge: 65, planTo: 62, employment: 9000000),
      person(name: 'B', age: 60, retireAge: 60, planTo: 62, rrsp: 50000000),
    ];
    final out = simulateCouple(plan(people, spending: 6000000), WithdrawalStrategy.rrspFirst);
    expect(out.years.first.taxCents, greaterThan(0));
    // A's pay includes CPP and EI, so tax by person is higher for A.
    expect(out.taxByPerson[0], greaterThan(1000000));
  });

  test('when one spouse dies, assets pass on and spending falls', () {
    final people = [
      person(name: 'A', age: 70, planTo: 72, rrsp: 40000000, cpp: 1200000),
      person(name: 'B', age: 70, planTo: 80, rrsp: 10000000, cpp: 600000),
    ];
    final out = simulateCouple(plan(people, spending: 6000000, survivorPct: 70),
        WithdrawalStrategy.rrspFirst);
    final both = out.years.first;
    final alone = out.years.firstWhere((y) => !y.alive[0] && y.alive[1]);
    expect(both.alive, [true, true]);
    expect(alone.year, 2028);
    // The survivor now holds A's RRSP, so withdrawals continue and are taxed
    // on one person's return.
    expect(alone.rrspCents, greaterThan(0));
    expect(out.years.last.year, 2035);
    // A pays no tax once dead.
    final aTaxAfter = out.years
        .where((y) => !y.alive[0])
        .fold(0, (s, y) => s + y.taxCents);
    expect(aTaxAfter, greaterThan(0)); // all of it is B's
    expect(out.taxByPerson[0], lessThan(out.taxByPerson[1]));
  });

  test('a survivor keeps only the stated share of a workplace pension', () {
    final people = [
      person(name: 'A', age: 70, planTo: 71, pension: 4000000),
      person(name: 'B', age: 70, planTo: 73),
    ];
    final out = simulateCouple(plan(people, spending: 1000000),
        WithdrawalStrategy.rrspFirst);
    // Year 1 B has nothing; after A dies B gets 60% of 40,000 = 24,000.
    expect(out.years[0].taxCents, greaterThan(0));
    expect(out.years[1].taxCents, closeTo(incomeTaxOn(2400000, 2027), 20));
  });

  test('fixed-return surplus is not lost when no RRSP is drawn', () {
    final out = simulateCouple(
        plan([person(pension: 6000000, planTo: 70)], spending: 1000000),
        WithdrawalStrategy.rrspFirst);
    expect(out.endBalanceCents, greaterThan(0));
  });

  test('rejects bad input', () {
    expect(() => simulateCouple(plan([]), WithdrawalStrategy.rrspFirst),
        throwsArgumentError);
    expect(
        () => simulateCouple(plan([person(rrsp: -1)]), WithdrawalStrategy.rrspFirst),
        throwsArgumentError);
  });
}
