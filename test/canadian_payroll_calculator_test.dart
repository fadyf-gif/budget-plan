import 'package:flutter_test/flutter_test.dart';
import 'package:budget_plan/logic/canadian_payroll_calculator.dart';

void main() {
  group('CanadianPayrollCalculator 2026 Ontario', () {
    test('CPP, CPP2 and EI respect annual maximums', () {
      final result = CanadianPayrollCalculator.calculate(grossAnnualCents: 20000000);
      expect(result.cppCents, 423045);
      expect(result.cpp2Cents, 41600);
      expect(result.eiCents, 112307);
    });

    test('CPP basic exemption is applied', () {
      final result = CanadianPayrollCalculator.calculate(grossAnnualCents: 350000);
      expect(result.cppCents, 0);
    });

    test('EI is capped at maximum insurable earnings', () {
      final result = CanadianPayrollCalculator.calculate(grossAnnualCents: 10000000);
      expect(result.eiCents, 112307);
    });

    test('RRSP deduction cannot increase estimated income tax', () {
      final base = CanadianPayrollCalculator.calculate(grossAnnualCents: 9000000);
      final withRrsp = CanadianPayrollCalculator.calculate(
        grossAnnualCents: 9000000,
        rrspContributionCents: 1000000,
      );
      expect(withRrsp.totalTaxCents, lessThan(base.totalTaxCents));
      expect(
        CanadianPayrollCalculator.estimatedRrspTaxSavingsCents(
          grossAnnualCents: 9000000,
          contributionCents: 1000000,
        ),
        base.totalTaxCents - withRrsp.totalTaxCents,
      );
    });

    test('TFSA has no tax deduction; RESP basic grant is 20% up to 500 dollars', () {
      expect(CanadianPayrollCalculator.estimatedBasicCesgCents(250000), 50000);
      expect(CanadianPayrollCalculator.estimatedBasicCesgCents(500000), 50000);
      expect(CanadianPayrollCalculator.estimatedBasicCesgCents(0), 0);
    });

    test('rejects negative input', () {
      expect(
        () => CanadianPayrollCalculator.calculate(grossAnnualCents: -1),
        throwsArgumentError,
      );
    });
  });
}
