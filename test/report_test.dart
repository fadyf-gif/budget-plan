import 'package:budget_plan/engine/monte_carlo.dart';
import 'package:budget_plan/engine/planning.dart';
import 'package:budget_plan/engine/report.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  test('report contains every section, assumptions and limits', () async {
    final store = await memoryStore();
    await seed(store);
    final text = buildPlanningReport(Planning(store.data, store.today));
    for (final h in [
      '1. Where you stand',
      '2. What to do, in order',
      '3. Retirement durability',
      '4. Action tracking',
      '5. Assumptions in use',
      '6. Information that would sharpen this',
      '7. Limits of this report',
    ]) {
      expect(text, contains(h));
    }
    expect(text, contains('Ontario only'));
    expect(text, contains('has not been run'));
    expect(text, isNot(contains('INSTRUCTIONS FOR THE AI')));
    await store.close();
  });

  test('assistant brief forbids recalculation', () async {
    final store = await memoryStore();
    await seed(store);
    final text = buildPlanningReport(Planning(store.data, store.today),
        forAssistant: true);
    expect(text, startsWith('INSTRUCTIONS FOR THE AI ASSISTANT'));
    expect(text, contains('Do not recalculate'));
    await store.close();
  });

  test('Monte Carlo sentence reflects the target', () {
    MonteCarloResult r(int ok) => MonteCarloResult(
          runs: 100,
          successes: ok,
          bands: const [],
          retireYear: 2040,
          failureYears: const [],
          spendingMonthlyCents: 0,
          sustainableMonthlyCents: null,
          volatilityBps: 1500,
          targetSuccessPct: 90,
        );
    expect(monteCarloSentence(r(95)), contains('95% of 100'));
    expect(monteCarloSentence(r(95)), contains('meets'));
    expect(monteCarloSentence(r(70)), contains('below'));
  });
}
