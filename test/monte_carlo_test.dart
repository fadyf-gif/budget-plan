import 'dart:math' as math;

import 'package:budget_plan/engine/monte_carlo.dart';
import 'package:budget_plan/engine/payroll.dart';
import 'package:budget_plan/engine/retirement.dart';
import 'package:flutter_test/flutter_test.dart';

RetirementInput household({int spending = 200000, int return_ = 500}) =>
    RetirementInput(
      year: 2026,
      people: const [
        Retiree(
            name: 'A',
            age: 35,
            retireAge: 65,
            monthlySavingCents: 100000,
            cppAt65MonthlyCents: 100000,
            oasYears: 40),
      ],
      rrspCents: 5000000,
      otherSavingsCents: 3000000,
      spendingMonthlyCents: spending,
      nominalReturnBps: return_,
    );

const quick = MonteCarloSettings(runs: 600);

void main() {
  clusteringTests();
  referenceTests();
  test('zero volatility reproduces the deterministic projection', () {
    final input = household();
    final fixed = projectRetirement(input, solve: false);
    final mc = simulateRetirement(input,
        settings: const MonteCarloSettings(runs: 20, volatilityBps: 0),
        solve: false);
    expect(mc.successRate, fixed.depletedYear == null ? 1.0 : 0.0);
    for (final v in [
      mc.atRetirement.p10Cents,
      mc.atRetirement.p50Cents,
      mc.atRetirement.p90Cents
    ]) {
      expect(v, closeTo(fixed.atRetirementCents, 100));
    }
    // The interpolated tax table may differ from the exact tax by a few
    // dollars a year, so allow a small difference at the end.
    final endFixed = fixed.years.last.savingsCents;
    expect((mc.atEnd.p50Cents - endFixed).abs(),
        lessThan(endFixed.abs() ~/ 100 + 20000));
  });

  test('the same seed gives the same answer; another seed differs', () {
    final input = household();
    final a = simulateRetirement(input, settings: quick, solve: false);
    final b = simulateRetirement(input, settings: quick, solve: false);
    expect(a.successes, b.successes);
    expect(a.atRetirement.p50Cents, b.atRetirement.p50Cents);
    final c = simulateRetirement(input,
        settings: const MonteCarloSettings(runs: 600, seed: 7), solve: false);
    expect(c.atRetirement.p50Cents, isNot(a.atRetirement.p50Cents));
  });

  test('percentile bands are ordered and the median is near the plan', () {
    final input = household();
    final mc = simulateRetirement(input, settings: quick, solve: false);
    for (final b in mc.bands) {
      expect(b.p10Cents, lessThanOrEqualTo(b.p25Cents));
      expect(b.p25Cents, lessThanOrEqualTo(b.p50Cents));
      expect(b.p50Cents, lessThanOrEqualTo(b.p75Cents));
      expect(b.p75Cents, lessThanOrEqualTo(b.p90Cents));
    }
    expect(mc.bands.length,
        input.yearsToRetirement + 1 + input.retirementYears);
    final fixed = projectRetirement(input, solve: false).atRetirementCents;
    expect(mc.atRetirement.p50Cents, closeTo(fixed, fixed * 0.15));
    expect(mc.atRetirement.p10Cents, lessThan(mc.atRetirement.p90Cents));
  });

  test('volatility makes a borderline plan fragile', () {
    final base = household();
    final edge = projectRetirement(base).sustainableMonthlyCents;
    final input = household(spending: edge);
    final calm = simulateRetirement(input,
        settings: const MonteCarloSettings(runs: 600, volatilityBps: 0),
        solve: false);
    final rough = simulateRetirement(input, settings: quick, solve: false);
    expect(calm.successRate, 1.0);
    expect(rough.successRate, lessThan(0.85));
    expect(rough.successRate, greaterThan(0.15));
    expect(rough.failureYears, isNotEmpty);
    expect(rough.medianFailureYear, isNotNull);
  });

  test('more volatility never raises success for the same spending', () {
    final input = household(spending: 260000);
    final low = simulateRetirement(input,
        settings: const MonteCarloSettings(runs: 600, volatilityBps: 800),
        solve: false);
    final high = simulateRetirement(input,
        settings: const MonteCarloSettings(runs: 600, volatilityBps: 2000),
        solve: false);
    expect(high.successRate, lessThanOrEqualTo(low.successRate + 0.02));
  });

  test('success falls as spending rises (same random numbers)', () {
    var previous = 1.0;
    for (final spending in [150000, 200000, 250000, 300000, 400000, 700000]) {
      final mc = simulateRetirement(household(spending: spending),
          settings: quick, solve: false);
      expect(mc.successRate, lessThanOrEqualTo(previous));
      previous = mc.successRate;
    }
    expect(previous, lessThan(0.5));
  });

  test('solved spending meets the target success rate', () {
    final input = household();
    const settings = MonteCarloSettings(runs: 600, targetSuccessPct: 90);
    final solved = simulateRetirement(input, settings: settings);
    final spend = solved.sustainableMonthlyCents!;
    final deterministic = projectRetirement(input).sustainableMonthlyCents;
    expect(spend, lessThan(deterministic));
    final check = simulateRetirement(input,
        settings: settings, spendingMonthlyCents: spend, solve: false);
    expect(check.successRate, greaterThanOrEqualTo(0.9));
    final over = simulateRetirement(input,
        settings: settings, spendingMonthlyCents: spend + 5000, solve: false);
    expect(over.successRate, lessThan(0.9));
  });

  test('a market fall before retirement lowers the median outcome', () {
    final input = household();
    final base = simulateRetirement(input, settings: quick, solve: false);
    final hit = simulateRetirement(input,
        settings: quick,
        shock: const Shock(dropBeforeRetirementPct: 30),
        solve: false);
    expect(hit.atRetirement.p50Cents, lessThan(base.atRetirement.p50Cents));
  });

  test('the tax curve matches exact tax within a few dollars', () {
    final curve = TaxCurve(2026);
    for (final dollars in [0, 5000, 20000, 47500, 61000, 88000, 123456,
        150000, 220000, 300000, 450000, 700000]) {
      final cents = dollars * 100;
      final exact = PayrollEngine.calculate(
              PayInput(otherTaxableCents: cents),
              year: 2026)
          .incomeTaxCents;
      expect((curve(cents) - exact).abs(), lessThan(1000),
          reason: 'income $dollars');
    }
  });

  test('portfolio volatility follows the equity share', () {
    expect(portfolioVolatilityBps(100), equityVolatilityBps);
    expect(portfolioVolatilityBps(0), fixedIncomeVolatilityBps);
    final mixed = portfolioVolatilityBps(60);
    expect(mixed, greaterThan(fixedIncomeVolatilityBps));
    expect(mixed, lessThan(equityVolatilityBps));
    expect(() => portfolioVolatilityBps(120), throwsArgumentError);
  });

  test('invalid settings are rejected', () {
    final input = household();
    expect(
        () => simulateRetirement(input,
            settings: const MonteCarloSettings(runs: 1)),
        throwsArgumentError);
    expect(
        () => simulateRetirement(input,
            settings: const MonteCarloSettings(volatilityBps: -1)),
        throwsArgumentError);
    expect(
        () => simulateRetirement(input,
            settings: const MonteCarloSettings(targetSuccessPct: 100)),
        throwsArgumentError);
  });
}

void clusteringTests() {
  group('volatility clustering and inflation variability', () {
    List<List<double>> paths(MonteCarloSettings s) => buildReturnPaths(
        settings: s, nominalReturnBps: 650, inflationBps: 200, years: 30);

    test('switched off, nothing changes from the independent model', () {
      const base = MonteCarloSettings(runs: 200);
      final a = paths(base);
      final b = paths(const MonteCarloSettings(
          runs: 200, volatilityClustering: false, inflationVolBps: 0));
      expect(a, b);
    });

    double meanOf(Iterable<double> v) => v.reduce((a, b) => a + b) / v.length;

    test('clustering keeps average volatility but makes bad years cluster', () {
      const runs = 3000;
      final off = paths(const MonteCarloSettings(runs: runs));
      final on = paths(
          const MonteCarloSettings(runs: runs, volatilityClustering: true));
      double sd(List<List<double>> p) {
        final all = [for (final r in p) ...r];
        final m = meanOf(all);
        return math.sqrt(meanOf(all.map((x) => (x - m) * (x - m))));
      }

      // Long-run volatility within 5% of each other.
      expect(sd(on) / sd(off), closeTo(1, 0.05));
      // Lag-1 correlation of squared deviations: ~0 when independent,
      // clearly positive with clusters.
      double lag1(List<List<double>> p) {
        final all = [for (final r in p) ...r];
        final m = meanOf(all);
        final sq = [
          for (final r in p) [for (final x in r) (x - m) * (x - m)]
        ];
        final mean = meanOf([for (final r in sq) ...r]);
        var num = 0.0, den = 0.0;
        for (final r in sq) {
          for (var i = 1; i < r.length; i++) {
            num += (r[i] - mean) * (r[i - 1] - mean);
          }
          for (final x in r) {
            den += (x - mean) * (x - mean);
          }
        }
        return num / den;
      }

      expect(lag1(off).abs(), lessThan(0.03));
      expect(lag1(on), greaterThan(0.05));
      // Fatter tails: excess kurtosis rises.
      double kurt(List<List<double>> p) {
        final all = [for (final r in p) ...r];
        final m = meanOf(all);
        final v = meanOf(all.map((x) => math.pow(x - m, 2).toDouble()));
        return meanOf(all.map((x) => math.pow(x - m, 4).toDouble())) / (v * v);
      }

      expect(kurt(on), greaterThan(kurt(off) + 0.2));
    });

    test('inflation variability widens the spread and keeps the average', () {
      final fixed = paths(const MonteCarloSettings(runs: 2000));
      final varying =
          paths(const MonteCarloSettings(runs: 2000, inflationVolBps: 200));
      double sd(List<List<double>> p) {
        final all = [for (final r in p) ...r];
        final m = meanOf(all);
        return math.sqrt(meanOf(all.map((x) => (x - m) * (x - m))));
      }

      expect(sd(varying), greaterThan(sd(fixed)));
      expect(meanOf([for (final r in varying) ...r]),
          closeTo(meanOf([for (final r in fixed) ...r]), 0.01));
    });

    test('rejects out-of-range inflation variability', () {
      expect(() => const MonteCarloSettings(inflationVolBps: 2000).validate(),
          throwsArgumentError);
    });
  });
}

/// Checks the return process and the ruin mechanics against
/// tool/monte_carlo_reference.py, which was written separately and uses
/// Python's own random numbers. Agreement within sampling error is evidence
/// about the model, not about one implementation of it.
void referenceTests() {
  group('against the independent reference', () {
    // python3 tool/monte_carlo_reference.py, 200,000 runs of 30 years,
    // 6.5% nominal, 2% inflation, 15% volatility, $1,000,000 drawn at
    // $50,000 a year in today's dollars:
    //   mean real return 0.05594, sd 0.15932, ruin 0.3799,
    //   median final balance 390,944.
    const refMean = 0.05594;
    const refSd = 0.15932;
    const refRuin = 0.3799;
    const refMedian = 390944.0;

    final paths = buildReturnPaths(
      settings: const MonteCarloSettings(runs: 20000, volatilityBps: 1500),
      nominalReturnBps: 650,
      inflationBps: 200,
      years: 30,
    );

    test('the yearly real returns have the same mean and spread', () {
      final all = [for (final run in paths) ...run];
      final mean = all.reduce((a, b) => a + b) / all.length;
      final sd = math.sqrt(all
              .map((x) => (x - mean) * (x - mean))
              .reduce((a, b) => a + b) /
          all.length);
      // 600,000 draws, so the standard error of the mean is about 0.0002.
      expect(mean, closeTo(refMean, 0.002));
      expect(sd, closeTo(refSd, 0.004));
    });

    test('the same withdrawals run out as often', () {
      var ruined = 0;
      final finals = <double>[];
      for (final run in paths) {
        var balance = 1000000.0;
        var failed = false;
        for (final r in run) {
          balance = (balance - 50000) * (1 + r);
          if (balance <= 0) {
            failed = true;
            break;
          }
        }
        if (failed) ruined++;
        finals.add(balance < 0 ? 0 : balance);
      }
      finals.sort();
      final median = finals[(finals.length - 1) ~/ 2];
      // 20,000 runs: the standard error on a ~38% probability is 0.0034, so
      // 1.5 points covers four of them.
      expect(ruined / paths.length, closeTo(refRuin, 0.015));
      // Medians converge more slowly; 8% is still a tight check on a figure
      // that spans zero to several million.
      expect(median, closeTo(refMedian, refMedian * 0.08));
    });

    test('a different seed gives the same answer, within sampling error', () {
      final other = buildReturnPaths(
        settings: const MonteCarloSettings(
            runs: 20000, volatilityBps: 1500, seed: 7654321),
        nominalReturnBps: 650,
        inflationBps: 200,
        years: 30,
      );
      final all = [for (final run in other) ...run];
      final mean = all.reduce((a, b) => a + b) / all.length;
      expect(mean, closeTo(refMean, 0.002));
      expect(other, isNot(paths), reason: 'a different seed, different draws');
    });
  });
}
