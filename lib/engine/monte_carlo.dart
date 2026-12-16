/// Monte Carlo retirement simulation.
///
/// The deterministic projection in `retirement.dart` assumes every year earns
/// the same return. Real markets do not, and the order of good and bad years
/// matters most just before and after retirement. This runs the same
/// projection many times with a different random return in every year.
///
/// Model, stated plainly:
/// - The portfolio's yearly nominal return is lognormal. Its median growth
///   is the planning return the household already uses (after fees), so the
///   median path sits close to the deterministic projection.
/// - Volatility is the standard deviation of the yearly log return. It is an
///   assumption, not a measurement; the household can change it.
/// - CPP, OAS, pensions and spending are not random. Inflation is fixed
///   unless an inflation variability is set.
/// - Returns are independent from year to year unless volatility
///   clustering is on (calm and turbulent regimes that persist). Even then
///   real crashes can be deeper and longer than this model, so results are
///   estimates, not guarantees.
/// - The same random numbers are reused when spending changes, so success
///   rates always fall as spending rises.
library;

import 'dart:math' as math;

import 'payroll.dart';
import 'retirement.dart';

/// Typical yearly volatility (standard deviation) assumptions, basis points.
/// These are app assumptions chosen to be round and plausible for broad
/// diversified funds, not published forecasts.
const equityVolatilityBps = 1500;
const fixedIncomeVolatilityBps = 500;
const equityBondCorrelationPct = 20;

/// Volatility of a mix of equity and fixed income, in basis points.
int portfolioVolatilityBps(int equityPct,
    {int equityVolBps = equityVolatilityBps,
    int fixedVolBps = fixedIncomeVolatilityBps,
    int correlationPct = equityBondCorrelationPct}) {
  if (equityPct < 0 || equityPct > 100) {
    throw ArgumentError('Equity share must be between 0 and 100.');
  }
  final w = equityPct / 100;
  final e = equityVolBps.toDouble();
  final f = fixedVolBps.toDouble();
  final variance = w * w * e * e +
      (1 - w) * (1 - w) * f * f +
      2 * w * (1 - w) * (correlationPct / 100) * e * f;
  return math.sqrt(variance).round();
}

class MonteCarloSettings {
  const MonteCarloSettings({
    this.runs = 5000,
    this.seed = 20260101,
    this.volatilityBps = equityVolatilityBps,
    this.targetSuccessPct = 90,
    this.volatilityClustering = false,
    this.inflationVolBps = 0,
  });

  final int runs;
  final int seed;

  /// Standard deviation of the yearly log return, basis points.
  final int volatilityBps;

  /// Success rate used when solving for sustainable spending.
  final int targetSuccessPct;

  /// Markets alternate between calm and turbulent stretches. When on, each
  /// year is calm or turbulent (turbulent volatility is twice calm), the
  /// state persists from year to year, and the two are scaled so the
  /// long-run average variance equals [volatilityBps] squared. This
  /// produces clusters of bad years and fatter tails than independent
  /// draws, with the same average return and volatility.
  final bool volatilityClustering;

  /// Standard deviation of yearly inflation around the planned rate, basis
  /// points. Zero keeps inflation fixed. It lowers or raises the real
  /// return in the years it hits.
  final int inflationVolBps;

  void validate() {
    if (runs < 10 || runs > 100000) {
      throw ArgumentError('Runs must be between 10 and 100,000.');
    }
    if (volatilityBps < 0 || volatilityBps > 10000) {
      throw ArgumentError('Volatility must be between 0% and 100%.');
    }
    if (inflationVolBps < 0 || inflationVolBps > 1000) {
      throw ArgumentError('Inflation variability must be between 0% and 10%.');
    }
    if (targetSuccessPct < 50 || targetSuccessPct > 99) {
      throw ArgumentError('Target success must be between 50% and 99%.');
    }
  }
}

/// Savings (today's dollars) at one point in time across all runs.
class MonteCarloBand {
  const MonteCarloBand(
      this.year, this.p10Cents, this.p25Cents, this.p50Cents, this.p75Cents,
      this.p90Cents);
  final int year;
  final int p10Cents;
  final int p25Cents;
  final int p50Cents;
  final int p75Cents;
  final int p90Cents;
}

class MonteCarloResult {
  const MonteCarloResult({
    required this.runs,
    required this.successes,
    required this.bands,
    required this.retireYear,
    required this.failureYears,
    required this.spendingMonthlyCents,
    required this.sustainableMonthlyCents,
    required this.volatilityBps,
    required this.targetSuccessPct,
  });

  final int runs;
  final int successes;

  /// One entry per year from today to the end of the plan.
  final List<MonteCarloBand> bands;
  final int retireYear;

  /// Year the money ran out in each failed run, ascending.
  final List<int> failureYears;
  final int spendingMonthlyCents;

  /// Highest monthly spending that still meets the target success rate, or
  /// null when it was not solved.
  final int? sustainableMonthlyCents;
  final int volatilityBps;
  final int targetSuccessPct;

  double get successRate => runs == 0 ? 0 : successes / runs;
  int get successPct => (successRate * 100).round();

  MonteCarloBand get atRetirement =>
      bands.firstWhere((b) => b.year == retireYear, orElse: () => bands.first);
  MonteCarloBand get atEnd => bands.last;

  /// Median year the money runs out among failed runs, or null.
  int? get medianFailureYear =>
      failureYears.isEmpty ? null : failureYears[failureYears.length ~/ 2];

  /// Plain-language rating of the success rate.
  String get rating {
    final pct = successPct;
    if (pct >= 90) return 'Strong';
    if (pct >= 75) return 'Reasonable';
    if (pct >= 60) return 'Fragile';
    return 'At risk';
  }
}

/// Income tax on retirement income, interpolated from a table so thousands of
/// simulated years run quickly. Tax is piecewise linear in income, so a
/// $250 grid is accurate to a few dollars.
class TaxCurve {
  TaxCurve(this.year) {
    for (var i = 0; i <= _points; i++) {
      _table.add(PayrollEngine.calculate(
              PayInput(otherTaxableCents: i * _stepCents),
              year: year)
          .incomeTaxCents);
    }
  }

  static const _stepCents = 25000;
  static const _points = 2400;

  final int year;
  final List<int> _table = [];

  int call(int taxableCents) {
    if (taxableCents <= 0) return 0;
    final position = taxableCents / _stepCents;
    final index = position.floor();
    if (index >= _points) {
      final slope = _table[_points] - _table[_points - 1];
      return _table[_points] +
          (slope * (taxableCents - _points * _stepCents) / _stepCents)
              .round();
    }
    final low = _table[index];
    final high = _table[index + 1];
    return low + ((high - low) * (position - index)).round();
  }
}

/// Real (after inflation) return for every year of every run. The first
/// stream of random numbers is the same whatever the options, so turning
/// clustering or inflation variability on or off changes only what it should.
List<List<double>> buildReturnPaths({
  required MonteCarloSettings settings,
  required int nominalReturnBps,
  required int inflationBps,
  required int years,
}) {
  final random = math.Random(settings.seed);
  final draws = <List<double>>[
    for (var r = 0; r < settings.runs; r++)
      [for (var y = 0; y < years; y++) _normal(random)],
  ];
  final median = math.log(1 + nominalReturnBps / 10000);
  final sigma = settings.volatilityBps / 10000;
  final inflation = 1 + inflationBps / 10000;

  // Calm and turbulent regimes: P(calm stays calm) 0.9, P(turbulent stays
  // turbulent) 0.6, so 20% of years are turbulent in the long run.
  const calmStays = 0.9, turbulentStays = 0.6;
  const turbulentShare = 0.2, ratio = 2.0;
  final calmSigma = sigma /
      math.sqrt(1 + (ratio * ratio - 1) * turbulentShare);
  final extra = math.Random(settings.seed ^ 0x5bd1e995);

  return [
    for (var r = 0; r < settings.runs; r++)
      () {
        var turbulent = extra.nextDouble() < turbulentShare;
        return [
          for (var y = 0; y < years; y++)
            () {
              if (settings.volatilityClustering) {
                final u = extra.nextDouble();
                turbulent = turbulent ? u < turbulentStays : u >= calmStays;
              }
              final s = !settings.volatilityClustering
                  ? sigma
                  : (turbulent ? calmSigma * ratio : calmSigma);
              final infl = settings.inflationVolBps == 0
                  ? inflation
                  : inflation *
                      (1 +
                          settings.inflationVolBps / 10000 * _normal(extra))
                          .clamp(0.9, 1.2);
              return math.exp(median + s * draws[r][y]) / infl - 1;
            }(),
        ];
      }(),
  ];
}

double _normal(math.Random random) {
  // Box-Muller; 1 - nextDouble() keeps the argument of log above zero.
  final u1 = 1 - random.nextDouble();
  final u2 = random.nextDouble();
  return math.sqrt(-2 * math.log(u1)) * math.cos(2 * math.pi * u2);
}

int _percentile(List<int> sorted, int pct) {
  final index = ((sorted.length - 1) * pct / 100).round();
  return sorted[index];
}

/// Runs the simulation. [spendingMonthlyCents] overrides the household's
/// target when given. Set [solve] to also find the spending that meets the
/// target success rate.
MonteCarloResult simulateRetirement(
  RetirementInput input, {
  MonteCarloSettings settings = const MonteCarloSettings(),
  Shock shock = const Shock(),
  int? spendingMonthlyCents,
  bool solve = true,
}) {
  settings.validate();
  final working = spendingMonthlyCents == null
      ? input
      : input.copyWith(spendingMonthlyCents: spendingMonthlyCents);
  final horizon = input.yearsToRetirement;
  final years = horizon + input.retirementYears;
  final tax = TaxCurve(input.year);

  final paths = buildReturnPaths(
    settings: settings,
    nominalReturnBps: input.nominalReturnBps,
    inflationBps: input.inflation,
    years: years,
  );
  List<double> path(int run) => paths[run];

  RetirementResult runOne(int run, RetirementInput i) => projectRetirement(i,
      shock: shock, solve: false, returns: path(run), taxFn: (taxable, _) => tax(taxable));

  int successesAt(RetirementInput i, int runs) {
    var ok = 0;
    for (var r = 0; r < runs; r++) {
      if (runOne(r, i).depletedYear == null) ok++;
    }
    return ok;
  }

  final points = horizon + 1 + input.retirementYears;
  final columns = <List<int>>[for (var p = 0; p < points; p++) <int>[]];
  final failures = <int>[];
  var successes = 0;
  var retireYear = input.year + horizon;
  for (var r = 0; r < settings.runs; r++) {
    final result = runOne(r, working);
    retireYear = result.retireYear;
    if (result.depletedYear == null) {
      successes++;
    } else {
      failures.add(result.depletedYear!);
    }
    var p = 0;
    for (final (_, value) in result.accumulation) {
      columns[p++].add(value);
    }
    for (final y in result.years) {
      columns[p++].add(y.savingsCents);
    }
  }
  failures.sort();

  final bands = <MonteCarloBand>[];
  for (var p = 0; p < points; p++) {
    final sorted = columns[p]..sort();
    bands.add(MonteCarloBand(
      input.year + p,
      _percentile(sorted, 10),
      _percentile(sorted, 25),
      _percentile(sorted, 50),
      _percentile(sorted, 75),
      _percentile(sorted, 90),
    ));
  }

  int? sustainable;
  if (solve) {
    final solveRuns = math.min(settings.runs, 2000);
    final needed = (solveRuns * settings.targetSuccessPct / 100).ceil();
    var low = 0;
    var high = 20000000; // $200,000 a month
    while (high - low > 500) {
      final middle = (low + high) ~/ 2;
      final ok = successesAt(
          working.copyWith(spendingMonthlyCents: middle), solveRuns);
      if (ok >= needed) {
        low = middle;
      } else {
        high = middle;
      }
    }
    sustainable = low;
  }

  return MonteCarloResult(
    runs: settings.runs,
    successes: successes,
    bands: bands,
    retireYear: retireYear,
    failureYears: failures,
    spendingMonthlyCents: working.spendingMonthlyCents,
    sustainableMonthlyCents: sustainable,
    volatilityBps: settings.volatilityBps,
    targetSuccessPct: settings.targetSuccessPct,
  );
}
