/// Return assumptions and the preferred investment.
///
/// Asset-class returns are the FP Canada 2026 Projection Assumption
/// Guidelines, before fees. The mix used for XEQT is an approximation of the
/// fund's regional weights made by this app, and the conservative scenario is
/// the app's own stress setting. None of these is a forecast.
library;

const inflationBps = 210;
const cashReturnBps = 240;
const fixedReturnBps = 320;
const canadianEquityBps = 630;
const usEquityBps = 640;
const internationalEquityBps = 660;
const emergingEquityBps = 750;

/// XEQT's published management expense ratio (September 30, 2026).
const xeqtMerBps = 19;

/// Approximate XEQT mix: U.S. 45%, Canada 25%, developed international 25%,
/// emerging 5%.
const equityReturnBps = (usEquityBps * 45 +
        canadianEquityBps * 25 +
        internationalEquityBps * 25 +
        emergingEquityBps * 5) ~/
    100;

const conservativeShiftBps = -200;
const optimisticShiftBps = 50;

enum Scenario {
  conservative('Conservative', conservativeShiftBps),
  base('Base case', 0),
  optimistic('Optimistic', optimisticShiftBps);

  const Scenario(this.label, this.shiftBps);
  final String label;
  final int shiftBps;
}

enum Holding {
  xeqt('XEQT (100% equity)', 100, xeqtMerBps),
  balanced('Balanced (60% equity)', 60, 25),
  fixed('Bonds or GICs', 0, 15),
  cash('Cash or high-interest savings', 0, 0);

  const Holding(this.label, this.equityPct, this.feeBps);
  final String label;
  final int equityPct;
  final int feeBps;

  static Holding? parse(String name) {
    for (final h in Holding.values) {
      if (h.name == name) return h;
    }
    return null;
  }

  /// Expected yearly return before fees.
  int get grossBps => this == cash
      ? cashReturnBps
      : (equityReturnBps * equityPct + fixedReturnBps * (100 - equityPct)) ~/
          100;

  /// After fees, shifted for [scenario]. Cash does not swing by scenario.
  int netBps([Scenario scenario = Scenario.base]) =>
      grossBps - feeBps + (this == cash ? 0 : scenario.shiftBps);
}

/// Yearly return after inflation, in basis points.
double realReturn(int nominalBps, [int inflation = inflationBps]) =>
    (1 + nominalBps / 10000) / (1 + inflation / 10000) - 1;

enum RiskLevel {
  low('Low'),
  medium('Medium'),
  high('High');

  const RiskLevel(this.label);
  final String label;
}

class RiskProfile {
  const RiskProfile({
    required this.tolerance,
    required this.capacity,
    required this.capacityReasons,
  });

  /// Willingness to sit through losses; null until the question is answered.
  final RiskLevel? tolerance;

  /// Ability to absorb losses, from the household's finances.
  final RiskLevel capacity;
  final List<String> capacityReasons;

  /// The lower of the two decides.
  RiskLevel? get suitable => tolerance == null
      ? null
      : (tolerance!.index < capacity.index ? tolerance : capacity);
}

/// [reaction] is the answer to a 30% fall: sell, worry, hold or buy.
RiskProfile assessRisk({
  String? reaction,
  required int yearsToRetirement,
  required int emergencyMonthsTenths,
  required bool stableIncome,
  required bool highInterestDebt,
}) {
  final tolerance = switch (reaction) {
    'sell' => RiskLevel.low,
    'worry' => RiskLevel.medium,
    'hold' || 'buy' => RiskLevel.high,
    _ => null,
  };
  var capacity = RiskLevel.high;
  final reasons = <String>[];
  void limit(RiskLevel to, String why) {
    if (to.index < capacity.index) capacity = to;
    reasons.add(why);
  }

  if (yearsToRetirement < 5) {
    limit(RiskLevel.low, 'Retirement is less than 5 years away.');
  } else if (yearsToRetirement < 10) {
    limit(RiskLevel.medium, 'Retirement is less than 10 years away.');
  }
  if (emergencyMonthsTenths < 30) {
    limit(RiskLevel.medium,
        'Cash covers less than 3 months of expenses, so a loss might have to be sold to pay bills.');
  }
  if (!stableIncome) {
    limit(RiskLevel.medium, 'Income varies.');
  }
  if (highInterestDebt) {
    limit(RiskLevel.medium, 'There is high-interest debt.');
  }
  return RiskProfile(
      tolerance: tolerance, capacity: capacity, capacityReasons: reasons);
}

/// Where money for a goal belongs, given when it is needed.
Holding holdingForHorizon(int months, RiskLevel? suitable) {
  if (months < 36) return Holding.cash;
  if (months < 60) return Holding.fixed;
  if (months < 120) return Holding.balanced;
  return suitable == RiskLevel.high ? Holding.xeqt : Holding.balanced;
}
