import 'dart:math' as math;

class ShortTermSavingsPlan {
  const ShortTermSavingsPlan({
    required this.remainingCents,
    required this.contributionPeriods,
    required this.contributionCents,
  });
  final int remainingCents;
  final int contributionPeriods;
  final int contributionCents;
}

class GoalProjection {
  const GoalProjection({
    required this.futureValueCents,
    required this.totalContributionsCents,
    required this.estimatedGrowthCents,
  });
  final int futureValueCents;
  final int totalContributionsCents;
  final int estimatedGrowthCents;
}

class GoalPlanner {
  const GoalPlanner._();

  static ShortTermSavingsPlan shortTerm({
    required int targetCents,
    required int currentSavingsCents,
    required int months,
    required String interval,
  }) {
    if (targetCents <= 0 || currentSavingsCents < 0 || months <= 0) {
      throw ArgumentError('Target and period must be positive; savings cannot be negative.');
    }
    final remaining = (targetCents - currentSavingsCents).clamp(0, targetCents);
    final periodsPerMonth = switch (interval) {
      'Weekly' => 52 / 12,
      'Bi-weekly' => 26 / 12,
      'Monthly' => 1.0,
      _ => throw ArgumentError('Unsupported contribution interval.'),
    };
    final periods = (months * periodsPerMonth).ceil();
    return ShortTermSavingsPlan(
      remainingCents: remaining,
      contributionPeriods: periods,
      contributionCents: remaining == 0 ? 0 : (remaining / periods).ceil(),
    );
  }

  /// Nominal annual return compounded at [compoundsPerYear], with contributions
  /// deposited at the end of each compounding period.
  static GoalProjection compoundInvestment({
    required int startingBalanceCents,
    required int periodicContributionCents,
    required double annualReturnPercent,
    required int years,
    int compoundsPerYear = 12,
  }) {
    if (startingBalanceCents < 0 || periodicContributionCents < 0 ||
        annualReturnPercent < -100 || years <= 0 || compoundsPerYear <= 0) {
      throw ArgumentError('Invalid investment projection inputs.');
    }
    final periods = years * compoundsPerYear;
    final rate = annualReturnPercent / 100 / compoundsPerYear;
    final growthFactor = math.pow(1 + rate, periods).toDouble();
    final startingFuture = startingBalanceCents * growthFactor;
    final contributionFuture = rate == 0
        ? periodicContributionCents * periods.toDouble()
        : periodicContributionCents * ((growthFactor - 1) / rate);
    final future = (startingFuture + contributionFuture).round();
    final contributions = startingBalanceCents + periodicContributionCents * periods;
    return GoalProjection(
      futureValueCents: future,
      totalContributionsCents: contributions,
      estimatedGrowthCents: future - contributions,
    );
  }
}
