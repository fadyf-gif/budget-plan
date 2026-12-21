import 'dart:math' as math;

import '../core/dates.dart';
import '../core/money.dart';
import 'schedule.dart';

class YearPoint {
  const YearPoint({
    required this.year,
    required this.valueCents,
    required this.contributedCents,
    required this.realValueCents,
  });

  final int year;
  final int valueCents;

  /// Starting balance plus everything added so far.
  final int contributedCents;

  /// Value in today's purchasing power.
  final int realValueCents;

  int get growthCents => valueCents - contributedCents;
}

class Projection {
  const Projection(this.points);
  final List<YearPoint> points;

  YearPoint get last => points.last;
  int get futureValueCents => last.valueCents;
  int get contributedCents => last.contributedCents;
  int get growthCents => last.growthCents;
  int get realValueCents => last.realValueCents;
}

/// Compound growth with regular contributions.
///
/// [returnBps] is a nominal annual rate compounded [compoundsPerYear] times;
/// fees are subtracted from it. The rate is converted to an equivalent rate
/// per contribution period, so contribution and compounding frequencies may
/// differ. [extraAnnualCents] (for grants) is added at each year end for the
/// first [extraYears] years.
Projection project({
  required int startCents,
  required int contributionCents,
  required int contributionsPerYear,
  required int returnBps,
  required int years,
  int feeBps = 0,
  int inflationBps = 0,
  int compoundsPerYear = 12,
  bool contributeAtStart = false,
  int extraAnnualCents = 0,
  int extraYears = 0,
}) {
  if (startCents < 0 ||
      contributionCents < 0 ||
      contributionsPerYear < 1 ||
      compoundsPerYear < 1 ||
      years < 1 ||
      years > 100 ||
      feeBps < 0) {
    throw ArgumentError('Invalid investment projection inputs.');
  }
  final nominal = (returnBps - feeBps) / 10000;
  final base = 1 + nominal / compoundsPerYear;
  if (base <= 0) throw ArgumentError('Return is too negative to project.');
  final periodRate =
      math.pow(base, compoundsPerYear / contributionsPerYear).toDouble() - 1;
  final inflation = inflationBps / 10000;

  var value = startCents.toDouble();
  var contributed = startCents;
  final points = <YearPoint>[
    YearPoint(
        year: 0,
        valueCents: startCents,
        contributedCents: startCents,
        realValueCents: startCents),
  ];
  for (var year = 1; year <= years; year++) {
    for (var p = 0; p < contributionsPerYear; p++) {
      if (contributeAtStart) value += contributionCents;
      value *= 1 + periodRate;
      if (!contributeAtStart) value += contributionCents;
      contributed += contributionCents;
    }
    if (year <= extraYears) {
      value += extraAnnualCents;
      contributed += extraAnnualCents;
    }
    points.add(YearPoint(
      year: year,
      valueCents: value.round(),
      contributedCents: contributed,
      realValueCents: (value / math.pow(1 + inflation, year)).round(),
    ));
  }
  return Projection(points);
}

class SavingsPlan {
  const SavingsPlan({
    required this.remainingCents,
    required this.percentDone,
    required this.weeklyCents,
    required this.biweeklyCents,
    required this.monthlyCents,
    required this.requiredCents,
    required this.periods,
    required this.expectedDate,
  });

  final int remainingCents;
  final int percentDone;
  final int weeklyCents;
  final int biweeklyCents;
  final int monthlyCents;

  /// Required amount at the chosen frequency.
  final int requiredCents;
  final int periods;

  /// When the goal is reached at the planned contribution (or on the target
  /// date when no planned amount is given). Null if never reached.
  final DateTime? expectedDate;
}

/// Whole contribution periods between two dates, never less than one.
int periodsBetween(DateTime from, DateTime to, Frequency frequency) {
  final days = to.difference(from).inDays;
  int count;
  switch (frequency) {
    case Frequency.weekly:
      count = days ~/ 7;
    case Frequency.biweekly:
      count = days ~/ 14;
    default:
      var months = (to.year - from.year) * 12 + to.month - from.month;
      if (addMonths(from, months).isAfter(to)) months--;
      final perYear = frequency.perYear == 0 ? 12 : frequency.perYear;
      count = months * perYear ~/ 12;
  }
  return count < 1 ? 1 : count;
}

int _payment(int target, int saved, int periods, int perYear, int interestBps) {
  if (saved >= target) return 0;
  if (interestBps <= 0) {
    return (target - saved + periods - 1) ~/ periods;
  }
  final rate = interestBps / 10000 / perYear;
  final growth = math.pow(1 + rate, periods).toDouble();
  final needed = target - saved * growth;
  if (needed <= 0) return 0;
  return (needed * rate / (growth - 1)).ceil();
}

/// Plan for a short-term goal. Interest is only applied when [interestBps] is
/// above zero.
SavingsPlan savingsPlan({
  required int targetCents,
  required int savedCents,
  required DateTime today,
  required DateTime targetDate,
  Frequency frequency = Frequency.monthly,
  int? plannedCents,
  int interestBps = 0,
}) {
  if (targetCents <= 0 || savedCents < 0) {
    throw ArgumentError('Target must be positive; savings cannot be negative.');
  }
  int required(Frequency f) => _payment(targetCents, savedCents,
      periodsBetween(today, targetDate, f), f.perYear, interestBps);

  final remaining = savedCents >= targetCents ? 0 : targetCents - savedCents;
  final periods = periodsBetween(today, targetDate, frequency);
  final perYear = frequency.perYear == 0 ? 12 : frequency.perYear;

  DateTime? expected;
  if (remaining == 0) {
    expected = today;
  } else if (plannedCents == null) {
    expected = targetDate;
  } else if (plannedCents > 0) {
    var balance = savedCents.toDouble();
    var n = 0;
    while (balance < targetCents && n < perYear * 100) {
      balance = balance * (1 + interestBps / 10000 / perYear) + plannedCents;
      n++;
    }
    if (balance >= targetCents) {
      expected = switch (frequency) {
        Frequency.weekly => today.add(Duration(days: 7 * n)),
        Frequency.biweekly => today.add(Duration(days: 14 * n)),
        _ => addMonths(today, (n * 12 / perYear).ceil()),
      };
    }
  }

  final done = savedCents >= targetCents
      ? 100
      : mulDivRound(savedCents, 100, targetCents);
  return SavingsPlan(
    remainingCents: remaining,
    percentDone: done,
    weeklyCents: required(Frequency.weekly),
    biweeklyCents: required(Frequency.biweekly),
    monthlyCents: required(Frequency.monthly),
    requiredCents: _payment(
        targetCents, savedCents, periods, perYear, interestBps),
    periods: periods,
    expectedDate: expected,
  );
}

/// Where a debt stands, for a goal whose point is to clear it.
///
/// A savings goal asks "how much more do I need?". A payoff asks "how much
/// is left, and when does it end?" — different arithmetic, different words,
/// and a different sense of finished.
class PayoffPlan {
  const PayoffPlan({
    required this.owingCents,
    required this.originalCents,
    required this.repaidCents,
    required this.percentDone,
    required this.monthlyPaymentCents,
    required this.clearedOn,
    required this.monthsLeft,
    required this.interestLeftCents,
  });

  /// What is still owed today.
  final int owingCents;

  /// What was borrowed, where it is recorded. Equal to the balance when it
  /// is not, in which case progress cannot be measured.
  final int originalCents;

  /// Principal paid off so far.
  final int repaidCents;

  /// 0 to 100, floored so a debt still owing never reads as finished.
  final int percentDone;

  final int monthlyPaymentCents;

  /// When the current payment clears it, or null when the terms are not
  /// recorded or the payment never clears the debt.
  final DateTime? clearedOn;
  final int? monthsLeft;

  /// Interest still to pay on the current schedule.
  final int interestLeftCents;

  bool get cleared => owingCents <= 0;

  /// True when the original amount is unknown, so progress is not meaningful.
  bool get progressUnknown => originalCents <= owingCents;
}
