import 'package:flutter_test/flutter_test.dart';
import 'package:budget_plan/logic/goal_planner.dart';

void main() {
  group('GoalPlanner', () {
    test('short-term monthly contribution covers target exactly after rounding up', () {
      final plan = GoalPlanner.shortTerm(targetCents: 100000, currentSavingsCents: 25000, months: 3, interval: 'Monthly');
      expect(plan.remainingCents, 75000);
      expect(plan.contributionPeriods, 3);
      expect(plan.contributionCents, 25000);
    });
    test('weekly contribution periods use 52 weeks per year', () {
      final plan = GoalPlanner.shortTerm(targetCents: 520000, currentSavingsCents: 0, months: 12, interval: 'Weekly');
      expect(plan.contributionPeriods, 52);
      expect(plan.contributionCents, 10000);
    });
    test('already funded goal requires no additional saving', () {
      final plan = GoalPlanner.shortTerm(targetCents: 10000, currentSavingsCents: 12000, months: 6, interval: 'Monthly');
      expect(plan.contributionCents, 0);
    });
    test('compound investment at zero return equals contributions', () {
      final result = GoalPlanner.compoundInvestment(startingBalanceCents: 100000, periodicContributionCents: 10000, annualReturnPercent: 0, years: 2);
      expect(result.futureValueCents, 340000);
      expect(result.estimatedGrowthCents, 0);
    });
    test('monthly compounding projection matches independently calculated formula', () {
      final result = GoalPlanner.compoundInvestment(startingBalanceCents: 1000000, periodicContributionCents: 50000, annualReturnPercent: 6, years: 10);
      expect(result.futureValueCents, 10419370);
      expect(result.totalContributionsCents, 7000000);
    });
    test('rejects invalid assumptions', () {
      expect(() => GoalPlanner.compoundInvestment(startingBalanceCents: 0, periodicContributionCents: 0, annualReturnPercent: -101, years: 5), throwsArgumentError);
    });
  });
}
