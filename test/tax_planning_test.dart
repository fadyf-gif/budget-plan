import 'package:budget_plan/engine/tax_planning.dart';
import 'package:flutter_test/flutter_test.dart';

WithdrawalPlan plan({
  int rrsp = 0,
  int tfsa = 0,
  int nonReg = 0,
  int gain = 0,
  int spending = 3000000,
  int guaranteed = 0,
  int oas = 0,
  int real = 0,
  int startAge = 65,
  int planTo = 85,
  int people = 1,
}) =>
    WithdrawalPlan(
      year: 2026,
      startAge: startAge,
      planToAge: planTo,
      rrspCents: rrsp,
      tfsaCents: tfsa,
      nonRegisteredCents: nonReg,
      nonRegisteredGainCents: gain,
      spendingCents: spending,
      guaranteedCents: guaranteed,
      oasCents: oas,
      realReturnBps: real,
      people: people,
    );

void main() {
  group('capital gains', () {
    test('half the gain is taxed at the marginal rate', () {
      final r = capitalGainTax(
          otherIncomeCents: 10000000,
          proceedsCents: 3000000,
          costBaseCents: 2000000,
          year: 2026);
      expect(r.gainCents, 1000000);
      expect(r.taxableGainCents, 500000);
      // About $100,000 of income: federal 20.5% + Ontario 9.15% with the
      // 20% surtax, close to 31.5%, on $5,000.
      expect(r.taxCents, inInclusiveRange(145000, 170000));
      expect(r.afterTaxProceedsCents, 3000000 - r.taxCents);
      expect(r.averageRateOnGainBps, inInclusiveRange(1450, 1700));
    });

    test('a loss has no tax and becomes a carry-forward', () {
      final r = capitalGainTax(
          otherIncomeCents: 8000000,
          proceedsCents: 1000000,
          costBaseCents: 1600000,
          year: 2026);
      expect(r.gainCents, -600000);
      expect(r.taxCents, 0);
      expect(r.lossCarryForwardCents, 300000);
      expect(r.afterTaxProceedsCents, 1000000);
    });

    test('carried losses reduce the taxable gain first', () {
      final base = capitalGainTax(
          otherIncomeCents: 6000000,
          proceedsCents: 2000000,
          costBaseCents: 1000000,
          year: 2026);
      final covered = capitalGainTax(
          otherIncomeCents: 6000000,
          proceedsCents: 2000000,
          costBaseCents: 1000000,
          year: 2026,
          carriedLossCents: 500000);
      expect(base.taxableGainCents, 500000);
      expect(covered.taxableGainCents, 0);
      expect(covered.taxCents, 0);
      final partly = capitalGainTax(
          otherIncomeCents: 6000000,
          proceedsCents: 2000000,
          costBaseCents: 1000000,
          year: 2026,
          carriedLossCents: 200000);
      expect(partly.taxableGainCents, 300000);
      expect(partly.taxCents, lessThan(base.taxCents));
    });

    test('a gain on top of high income can trigger OAS repayment', () {
      final low = capitalGainTax(
          otherIncomeCents: 5000000,
          proceedsCents: 6000000,
          costBaseCents: 1000000,
          year: 2026,
          oasCents: 800000);
      final high = capitalGainTax(
          otherIncomeCents: 9000000,
          proceedsCents: 6000000,
          costBaseCents: 1000000,
          year: 2026,
          oasCents: 800000);
      expect(low.oasRecoveryCents, 0);
      // 9,000,000 + 2,500,000 = 11,500,000; over 9,532,300 by 1,967,700 x 15%
      expect(high.oasRecoveryCents, 295155);
      expect(high.totalCostCents, high.taxCents + high.oasRecoveryCents);
    });

    test('negative inputs are rejected', () {
      expect(
          () => capitalGainTax(
              otherIncomeCents: -1,
              proceedsCents: 1,
              costBaseCents: 1,
              year: 2026),
          throwsArgumentError);
    });
  });

  group('marginal rates', () {
    test('rise with income and sit in a plausible range', () {
      final low = marginalRateBps(4000000, 2026);
      final mid = marginalRateBps(10000000, 2026);
      final high = marginalRateBps(30000000, 2026);
      expect(low, inInclusiveRange(1500, 3200));
      expect(mid, inInclusiveRange(2900, 3400));
      expect(high, inInclusiveRange(5000, 5500));
      expect(high, greaterThan(mid));
    });
  });

  group('RRIF', () {
    test('factors follow the CRA table', () {
      expect(rrifFactorBps(65), 400); // 1 / 25
      expect(rrifFactorBps(70), 500); // 1 / 20
      expect(rrifFactorBps(71), 528);
      expect(rrifFactorBps(72), 540);
      expect(rrifFactorBps(80), 682);
      expect(rrifFactorBps(90), 1192);
      expect(rrifFactorBps(94), 1879);
      expect(rrifFactorBps(95), 2000);
      expect(rrifFactorBps(105), 2000);
      expect(() => rrifFactorBps(-1), throwsArgumentError);
    });

    test('the minimum is the factor times the January balance', () {
      expect(rrifMinimumCents(10000000, 72), 540000);
      expect(rrifMinimumCents(10000000, 95), 2000000);
      expect(rrifMinimumCents(0, 80), 0);
    });

    test('a schedule never goes negative and the minimum rises with age', () {
      final rows = rrifSchedule(
          balanceCents: 50000000, startAge: 72, endAge: 95, returnBps: 300);
      expect(rows.first.minimumCents, 2700000);
      for (final row in rows) {
        expect(row.endCents, greaterThanOrEqualTo(0));
        expect(row.endCents,
            ((row.startCents - row.minimumCents) * 1.03).round());
      }
      expect(rows.last.minimumCents / rows.last.startCents, closeTo(0.20, 1e-4));
    });
  });

  group('withdrawal order', () {
    test('a TFSA alone pays tax-free and runs out on the right year', () {
      final ok = simulateWithdrawals(
          plan(tfsa: 60000000, spending: 3000000),
          WithdrawalStrategy.nonRegisteredFirst);
      expect(ok.totalTaxCents, 0);
      expect(ok.lasts, isTrue);
      expect(ok.endTfsaCents, 0);
      final short = simulateWithdrawals(
          plan(tfsa: 59000000, spending: 3000000),
          WithdrawalStrategy.nonRegisteredFirst);
      expect(short.shortfallAge, 84);
      expect(short.lasts, isFalse);
    });

    test('with one account every strategy gives the same result', () {
      final p = plan(rrsp: 90000000, spending: 4000000, real: 200);
      final results = [
        for (final s in WithdrawalStrategy.values) simulateWithdrawals(p, s),
      ];
      for (final r in results) {
        expect(r.totalTaxCents, closeTo(results.first.totalTaxCents, 2000));
        expect(r.endTotalCents, closeTo(results.first.endTotalCents, 2000));
        expect(r.shortfallAge, results.first.shortfallAge);
      }
      expect(results.first.totalTaxCents, greaterThan(0));
    });

    test('every funded year balances: income and savings pay spending and tax',
        () {
      final p = plan(
          rrsp: 40000000,
          tfsa: 8000000,
          nonReg: 15000000,
          gain: 4000000,
          guaranteed: 2200000,
          oas: 800000,
          spending: 5500000,
          real: 300);
      for (final s in WithdrawalStrategy.values) {
        final out = simulateWithdrawals(p, s);
        for (final y in out.years) {
          final cash = p.guaranteedCents +
              y.rrspWithdrawalCents +
              y.nonRegisteredWithdrawalCents +
              y.tfsaWithdrawalCents -
              y.taxCents;
          if (y.shortfallCents == 0) {
            expect(cash - y.surplusCents, closeTo(p.spendingCents, 200),
                reason: '${s.name} at ${y.age}');
          }
          expect(y.endBalanceCents, greaterThanOrEqualTo(0));
        }
      }
    });

    test('strategies differ and the best one has the largest estate', () {
      final p = plan(
          rrsp: 80000000,
          tfsa: 10000000,
          nonReg: 40000000,
          gain: 10000000,
          guaranteed: 1800000,
          oas: 800000,
          spending: 5500000,
          real: 300,
          planTo: 90);
      final ranked = compareWithdrawals(p);
      expect(ranked.length, WithdrawalStrategy.values.length);
      final estates = {for (final r in ranked) r.afterTaxEstateCents};
      expect(estates.length, greaterThan(1));
      final lasting = ranked.where((r) => r.lasts).toList();
      expect(lasting, isNotEmpty);
      expect(ranked.first.afterTaxEstateCents,
          lasting.map((r) => r.afterTaxEstateCents).reduce((a, b) => a > b ? a : b));
    });

    test('the RRIF minimum is withdrawn from age 72 even when not needed', () {
      final p = plan(
          rrsp: 80000000,
          nonReg: 40000000,
          gain: 0,
          spending: 2000000,
          startAge: 72,
          planTo: 76);
      final out = simulateWithdrawals(p, WithdrawalStrategy.nonRegisteredFirst);
      expect(out.years.first.rrspWithdrawalCents,
          rrifMinimumCents(80000000, 72));
      expect(out.years.first.surplusCents, greaterThan(0));
    });

    test('high income repays OAS', () {
      final p = plan(
          rrsp: 60000000,
          guaranteed: 6000000,
          oas: 800000,
          spending: 9000000,
          startAge: 66,
          planTo: 68);
      final out = simulateWithdrawals(p, WithdrawalStrategy.rrspFirst);
      expect(out.totalOasRecoveryCents, greaterThan(0));
      for (final y in out.years) {
        expect(y.oasRecoveryCents, lessThanOrEqualTo(800000));
      }
    });

    test('two people split income and pay less tax than one', () {
      final one = simulateWithdrawals(
          plan(rrsp: 150000000, spending: 9000000, people: 1),
          WithdrawalStrategy.rrspFirst);
      final two = simulateWithdrawals(
          plan(rrsp: 150000000, spending: 9000000, people: 2),
          WithdrawalStrategy.rrspFirst);
      expect(two.totalTaxCents, lessThan(one.totalTaxCents));
    });

    test('invalid plans are rejected', () {
      expect(
          () => simulateWithdrawals(plan(planTo: 65),
              WithdrawalStrategy.rrspFirst),
          throwsArgumentError);
      expect(
          () => simulateWithdrawals(plan(people: 3),
              WithdrawalStrategy.rrspFirst),
          throwsArgumentError);
      expect(
          () => simulateWithdrawals(plan(nonReg: 100, gain: 200),
              WithdrawalStrategy.rrspFirst),
          throwsArgumentError);
    });
  });

  group('audit regressions', () {
    test('lowest bracket is the lower of the federal and Ontario tops', () {
      // CRA 2026: federal first bracket ends at 58,523; Ontario at 53,891.
      expect(lowestBracketTopCents(2026), 5389100);
      // 2027: federal 60,044; Ontario 55,023.
      expect(lowestBracketTopCents(2027), 5502300);
    });

    test('bracket fill takes RRSP only up to the Ontario top', () {
      final out = simulateWithdrawals(
          plan(
              rrsp: 100000000,
              tfsa: 10000000,
              nonReg: 50000000,
              gain: 10000000,
              spending: 6000000,
              startAge: 65,
              planTo: 66),
          WithdrawalStrategy.bracketFill);
      final first = out.years.first;
      expect(first.rrspWithdrawalCents, 5389100);
      expect(first.nonRegisteredWithdrawalCents, greaterThan(0));
    });

    test('RRIF minimum starts at 71 using the age-71 factor', () {
      final out = simulateWithdrawals(
          plan(
              rrsp: 100000000,
              spending: 1000000,
              guaranteed: 1000000,
              startAge: 70,
              planTo: 72),
          WithdrawalStrategy.nonRegisteredFirst);
      expect(out.years[0].rrspWithdrawalCents, 0); // age 70
      // CRA factor at 71 is 5.28%: 100,000,000 x 0.0528.
      expect(out.years[1].rrspWithdrawalCents, 5280000);
    });

    test('OAS recovery threshold follows the tax year', () {
      // CRA: 2026 $95,323, 2027 $97,801; 15% of income above, capped at OAS.
      expect(oasRecoveryOn(10000000, 900000, year: 2026),
          (10000000 - 9532300) * 15 ~/ 100);
      expect(oasRecoveryOn(10000000, 900000, year: 2027),
          (10000000 - 9780100) * 15 ~/ 100);
      expect(oasRecoveryOn(9780100, 900000, year: 2027), 0);
      expect(oasRecoveryOn(30000000, 900000, year: 2027), 900000);
    });

    // Expected values from tool/oas_reference.py (an independent Python
    // implementation): [year, net income, OAS, recovery, income tax on net
    // income less the recovery]. The recovery is deducted from taxable income
    // and is also payable.
    test('OAS recovery and tax match the independent reference', () {
      const cases = [
        [2026, 8000000, 915000, 0, 1549724],
        [2026, 9632300, 915000, 15000, 2031581],
        [2026, 13000000, 915000, 520155, 3068575],
        [2026, 20000000, 915000, 915000, 6030577],
        [2026, 11000000, 915000, 220155, 2397583],
        [2027, 9632300, 915000, 0, 2011823],
        [2027, 11000000, 915000, 182985, 2383729],
        [2027, 20000000, 915000, 5957860 - 5957860 + 915000, 5957860],
      ];
      for (final c in cases) {
        final back = oasRecoveryOn(c[1], c[2], year: c[0]);
        expect(back, closeTo(c[3], 1), reason: '$c recovery');
        expect(incomeTaxOn(c[1] - back, c[0]), closeTo(c[4], 15),
            reason: '$c tax');
      }
    });

    test('a gain that triggers recovery matches the reference', () {
      // 2026: other income 90,000 incl. OAS 9,150; sale gain 40,000 of which
      // 20,000 is taxable, so net income 110,000. Reference: recovery
      // 2,201.55 and tax on 110,000 - 2,201.55 = 23,975.83, less the tax on
      // 90,000 (no recovery).
      final r = capitalGainTax(
          otherIncomeCents: 9000000,
          proceedsCents: 5000000,
          costBaseCents: 1000000,
          year: 2026,
          oasCents: 915000);
      expect(r.oasRecoveryCents, closeTo(220155, 1));
      final base = incomeTaxOn(9000000, 2026);
      expect(r.taxCents, closeTo(2397583 - base, 15));
    });
  });
}
