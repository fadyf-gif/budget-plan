/// Investment risk analytics: statistics of a return history, the likely
/// range of a portfolio's outcomes, and the cost of fees.
///
/// No market history is built in. Past returns must be supplied by the
/// household (for example from a fund's published annual returns), and the
/// statistics describe that history only. They do not predict the future.
library;

import 'dart:math' as math;

/// A parsed list of periodic returns as decimals (0.05 = 5%).
class ReturnSeries {
  const ReturnSeries(this.returns, this.periodsPerYear);
  final List<double> returns;
  final int periodsPerYear;
}

/// Reads a pasted or imported history.
///
/// With [prices] false each line holds a return in percent (`2023,12.5`,
/// `Jan 2024; -3.1%` or just `7.2`). With [prices] true each line holds a
/// price or index level and returns are worked out between lines. A first
/// line that is not numeric is treated as a header.
ReturnSeries parseReturnSeries(String text,
    {required int periodsPerYear, bool prices = false}) {
  if (periodsPerYear < 1 || periodsPerYear > 365) {
    throw ArgumentError('Periods per year must be between 1 and 365.');
  }
  final values = <double>[];
  final lines = text.split(RegExp(r'\r?\n'));
  var seenData = false;
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty) continue;
    final parts = line.split(RegExp(r'[,;\t]'));
    final raw = parts.last.replaceAll(RegExp(r'[%\s$]'), '');
    final value = double.tryParse(raw);
    if (value == null || value.isNaN || value.isInfinite) {
      if (!seenData) continue; // header
      throw FormatException('Line ${i + 1} is not a number: "$line"');
    }
    seenData = true;
    values.add(value);
  }
  if (prices) {
    if (values.length < 2) {
      throw const FormatException('At least two prices are needed.');
    }
    for (var i = 0; i < values.length; i++) {
      if (values[i] <= 0) {
        throw FormatException('Price ${i + 1} must be above zero.');
      }
    }
    return ReturnSeries(
        [for (var i = 1; i < values.length; i++) values[i] / values[i - 1] - 1],
        periodsPerYear);
  }
  if (values.length < 2) {
    throw const FormatException('At least two returns are needed.');
  }
  for (var i = 0; i < values.length; i++) {
    if (values[i] <= -100) {
      throw FormatException('Return ${i + 1} cannot be -100% or lower.');
    }
  }
  return ReturnSeries([for (final v in values) v / 100], periodsPerYear);
}

class ReturnStats {
  const ReturnStats({
    required this.periods,
    required this.years,
    required this.totalReturnBps,
    required this.cagrBps,
    required this.meanAnnualBps,
    required this.volatilityBps,
    required this.maxDrawdownBps,
    required this.bestPeriodBps,
    required this.worstPeriodBps,
    required this.negativePct,
    required this.sharpe,
    required this.growthOf10000Cents,
  });

  final int periods;
  final double years;

  /// Whole-history return.
  final int totalReturnBps;

  /// Compound annual growth rate.
  final int cagrBps;

  /// Average period return scaled to a year (arithmetic).
  final int meanAnnualBps;

  /// Standard deviation of period returns scaled to a year.
  final int volatilityBps;

  /// Largest fall from a peak, as a negative number.
  final int maxDrawdownBps;
  final int bestPeriodBps;
  final int worstPeriodBps;
  final int negativePct;

  /// (average annual return - risk-free rate) / volatility; null when
  /// volatility is zero.
  final double? sharpe;
  final int growthOf10000Cents;
}

ReturnStats analyzeReturns(ReturnSeries series, {int riskFreeBps = 0}) {
  final r = series.returns;
  if (r.length < 2) throw ArgumentError('At least two returns are needed.');
  final ppy = series.periodsPerYear;
  var level = 1.0;
  var peak = 1.0;
  var drawdown = 0.0;
  var negatives = 0;
  var best = r.first;
  var worst = r.first;
  var sum = 0.0;
  for (final x in r) {
    level *= 1 + x;
    peak = math.max(peak, level);
    drawdown = math.min(drawdown, level / peak - 1);
    if (x < 0) negatives++;
    best = math.max(best, x);
    worst = math.min(worst, x);
    sum += x;
  }
  final mean = sum / r.length;
  var squares = 0.0;
  for (final x in r) {
    squares += (x - mean) * (x - mean);
  }
  final stdev = math.sqrt(squares / (r.length - 1));
  final years = r.length / ppy;
  final cagr = math.pow(level, 1 / years).toDouble() - 1;
  final annualMean = mean * ppy;
  final vol = stdev * math.sqrt(ppy);
  int bps(double v) => (v * 10000).round();
  return ReturnStats(
    periods: r.length,
    years: years,
    totalReturnBps: bps(level - 1),
    cagrBps: bps(cagr),
    meanAnnualBps: bps(annualMean),
    volatilityBps: bps(vol),
    maxDrawdownBps: bps(drawdown),
    bestPeriodBps: bps(best),
    worstPeriodBps: bps(worst),
    negativePct: (negatives * 100 / r.length).round(),
    sharpe: vol == 0 ? null : (annualMean - riskFreeBps / 10000) / vol,
    growthOf10000Cents: (1000000 * level).round(),
  );
}

/// Value of a portfolio after [years] at one percentile, with yearly log
/// returns normally distributed: median growth equal to the planning return
/// and standard deviation [volatilityBps].
class RiskRange {
  const RiskRange(this.years, this.lowCents, this.medianCents, this.highCents);
  final int years;
  final int lowCents;
  final int medianCents;
  final int highCents;
}

const _z95 = 1.6448536269514722; // one-sided 95%

/// 5th, 50th and 95th percentile value of [startCents] after each horizon,
/// with no contributions or withdrawals.
List<RiskRange> riskRanges({
  required int startCents,
  required int returnBps,
  required int volatilityBps,
  List<int> horizons = const [1, 5, 10, 20],
}) {
  if (startCents < 0 || volatilityBps < 0) {
    throw ArgumentError('Amount and volatility cannot be negative.');
  }
  final m = math.log(1 + returnBps / 10000);
  final s = volatilityBps / 10000;
  return [
    for (final n in horizons)
      RiskRange(
        n,
        (startCents * math.exp(n * m - _z95 * s * math.sqrt(n))).round(),
        (startCents * math.exp(n * m)).round(),
        (startCents * math.exp(n * m + _z95 * s * math.sqrt(n))).round(),
      ),
  ];
}

class FeeOutcome {
  const FeeOutcome(this.feeBps, this.finalCents, this.lostCents);
  final int feeBps;
  final int finalCents;

  /// Compared with the first (usually lowest) fee in the comparison.
  final int lostCents;
}

/// Final value with monthly compounding and month-end contributions, for each
/// fee. The net return is the gross return less the fee.
List<FeeOutcome> feeDrag({
  required int startCents,
  required int monthlyContributionCents,
  required int years,
  required int grossReturnBps,
  required List<int> feesBps,
}) {
  if (startCents < 0 || monthlyContributionCents < 0 || years <= 0) {
    throw ArgumentError('Invalid fee comparison inputs.');
  }
  if (feesBps.isEmpty) throw ArgumentError('Give at least one fee.');
  final values = <int>[];
  for (final fee in feesBps) {
    final monthly = (grossReturnBps - fee) / 10000 / 12;
    var v = startCents.toDouble();
    for (var m = 0; m < years * 12; m++) {
      v = v * (1 + monthly) + monthlyContributionCents;
    }
    values.add(v.round());
  }
  return [
    for (var i = 0; i < feesBps.length; i++)
      FeeOutcome(feesBps[i], values[i], values.first - values[i]),
  ];
}
