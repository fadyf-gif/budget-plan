import 'package:budget_plan/engine/risk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parsing', () {
    test('reads returns with a header, percent signs and labels', () {
      final s = parseReturnSeries('Year,Return\n2022,-8.5%\n2023;12\n7.25\n',
          periodsPerYear: 1);
      expect(s.returns, [-0.085, 0.12, 0.0725]);
    });

    test('works out returns from prices', () {
      final s = parseReturnSeries('100\n110\n99', periodsPerYear: 12, prices: true);
      expect(s.returns[0], closeTo(0.10, 1e-12));
      expect(s.returns[1], closeTo(-0.10, 1e-12));
      expect(s.periodsPerYear, 12);
    });

    test('rejects bad input with a line number', () {
      expect(() => parseReturnSeries('5\nabc\n6', periodsPerYear: 1),
          throwsA(isA<FormatException>().having(
              (e) => e.message, 'message', contains('Line 2'))));
      expect(() => parseReturnSeries('5', periodsPerYear: 1),
          throwsFormatException);
      expect(() => parseReturnSeries('5\n-100', periodsPerYear: 1),
          throwsFormatException);
      expect(() => parseReturnSeries('100\n0', periodsPerYear: 1, prices: true),
          throwsFormatException);
      expect(() => parseReturnSeries('1\n2', periodsPerYear: 0),
          throwsArgumentError);
    });
  });

  group('statistics', () {
    test('compound growth, volatility and negatives of +10% / -10%', () {
      final stats = analyzeReturns(const ReturnSeries([0.1, -0.1, 0.1, -0.1], 1));
      // 1.1 * 0.9 * 1.1 * 0.9 = 0.9801
      expect(stats.totalReturnBps, -199);
      expect(stats.cagrBps, closeTo(-50, 1)); // 0.9801^(1/4) - 1
      expect(stats.meanAnnualBps, 0);
      // sample stdev of 4 values of +-0.1 = 0.1 * sqrt(4/3)
      expect(stats.volatilityBps, closeTo(1155, 1));
      expect(stats.negativePct, 50);
      expect(stats.bestPeriodBps, 1000);
      expect(stats.worstPeriodBps, -1000);
      expect(stats.growthOf10000Cents, 980100);
    });

    test('maximum drawdown is the largest fall from a peak', () {
      final stats = analyzeReturns(const ReturnSeries([0.2, -0.5, 0.1], 1));
      expect(stats.maxDrawdownBps, -5000); // 1.2 -> 0.6
      final rising = analyzeReturns(const ReturnSeries([0.1, 0.1, 0.1], 1));
      expect(rising.maxDrawdownBps, 0);
    });

    test('monthly data is scaled to a year', () {
      final monthly = analyzeReturns(
          const ReturnSeries([0.01, -0.01, 0.01, -0.01], 12));
      // stdev = 0.01 * sqrt(4/3); annual = * sqrt(12)
      expect(monthly.volatilityBps, closeTo(400, 1));
      expect(monthly.years, closeTo(4 / 12, 1e-12));
    });

    test('Sharpe uses the risk-free rate and is null without volatility', () {
      final s = analyzeReturns(const ReturnSeries([0.12, 0.08], 1),
          riskFreeBps: 200);
      // mean 10%, stdev sqrt(((.02)^2*2)/1)=0.028284
      expect(s.sharpe, closeTo((0.10 - 0.02) / 0.0282843, 1e-3));
      expect(analyzeReturns(const ReturnSeries([0.05, 0.05], 1)).sharpe,
          isNull);
    });
  });

  group('risk ranges', () {
    test('median follows the planning return and the range widens', () {
      final r = riskRanges(
          startCents: 10000000, returnBps: 600, volatilityBps: 1500);
      expect(r.first.medianCents, closeTo(10600000, 2));
      expect(r[2].medianCents, closeTo(10000000 * 1.06 * 1.06 * 1.06 * 1.06 *
          1.06 * 1.06 * 1.06 * 1.06 * 1.06 * 1.06, 5));
      for (final x in r) {
        expect(x.lowCents, lessThan(x.medianCents));
        expect(x.medianCents, lessThan(x.highCents));
      }
      expect(r.last.highCents - r.last.lowCents,
          greaterThan(r.first.highCents - r.first.lowCents));
      // 1-year 5th percentile: exp(ln1.06 - 1.645*0.15) - 1 = about -17.5%
      expect(r.first.lowCents / 10000000, closeTo(0.8282, 0.0005));
    });

    test('zero volatility collapses the range', () {
      final r = riskRanges(
          startCents: 100000, returnBps: 500, volatilityBps: 0);
      for (final x in r) {
        expect(x.lowCents, x.highCents);
      }
    });
  });

  group('fee drag', () {
    test('matches the closed form with no contributions', () {
      final out = feeDrag(
          startCents: 10000000,
          monthlyContributionCents: 0,
          years: 10,
          grossReturnBps: 600,
          feesBps: [0]);
      // 100,000 * 1.005^120 = 181,939.67
      expect(out.single.finalCents, closeTo(18193967, 2));
      expect(out.single.lostCents, 0);
    });

    test('higher fees always cost more, and the loss is the difference', () {
      final out = feeDrag(
          startCents: 5000000,
          monthlyContributionCents: 100000,
          years: 25,
          grossReturnBps: 650,
          feesBps: [19, 100, 225]);
      expect(out[0].finalCents, greaterThan(out[1].finalCents));
      expect(out[1].finalCents, greaterThan(out[2].finalCents));
      expect(out[1].lostCents, out[0].finalCents - out[1].finalCents);
      expect(out[2].lostCents, greaterThan(out[1].lostCents));
      expect(out[2].lostCents, greaterThan(10000000)); // over $100,000
    });

    test('zero return with contributions only adds them up', () {
      final out = feeDrag(
          startCents: 100000,
          monthlyContributionCents: 10000,
          years: 2,
          grossReturnBps: 0,
          feesBps: [0]);
      expect(out.single.finalCents, 100000 + 24 * 10000);
    });
  });
}
