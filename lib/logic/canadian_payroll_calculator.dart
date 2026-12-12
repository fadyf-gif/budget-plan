/// Canadian payroll planning estimates for a salaried employee resident in Ontario.
/// These calculations are estimates, not CRA payroll withholding calculations. They omit
/// TD1 claim variations, taxable benefits, pension adjustments, union dues, bonus
/// withholding, multiple-employer coordination and many personal tax credits.
class CanadianPayrollEstimate {
  const CanadianPayrollEstimate({
    required this.grossAnnualCents,
    required this.federalTaxCents,
    required this.ontarioTaxCents,
    required this.cppCents,
    required this.cpp2Cents,
    required this.eiCents,
    required this.additionalDeductionsCents,
    required this.rrspContributionCents,
  });

  final int grossAnnualCents;
  final int federalTaxCents;
  final int ontarioTaxCents;
  final int cppCents;
  final int cpp2Cents;
  final int eiCents;
  final int additionalDeductionsCents;
  final int rrspContributionCents;

  int get totalTaxCents => federalTaxCents + ontarioTaxCents;
  int get totalPayrollDeductionsCents =>
      totalTaxCents + cppCents + cpp2Cents + eiCents + additionalDeductionsCents;
  int get netAnnualCents => grossAnnualCents - totalPayrollDeductionsCents;
  int get netMonthlyCents => (netAnnualCents / 12).round();
}

class CanadianPayrollCalculator {
  const CanadianPayrollCalculator._();

  static const int taxYear = 2026;
  static const List<(double, double)> _federalBrackets = [
    (58523, .14),
    (117045, .205),
    (181440, .26),
    (258482, .29),
    (double.infinity, .33),
  ];
  static const List<(double, double)> _ontarioBrackets = [
    (53891, .0505),
    (107785, .0915),
    (150000, .1116),
    (220000, .1216),
    (double.infinity, .1316),
  ];

  static int _cents(double dollars) => (dollars * 100).round();

  static double _bracketTax(double income, List<(double, double)> brackets) {
    var tax = 0.0;
    var lower = 0.0;
    for (final (upper, rate) in brackets) {
      final taxable = (income - lower).clamp(0.0, upper - lower);
      tax += taxable * rate;
      if (income <= upper) break;
      lower = upper;
    }
    return tax;
  }

  static double _ontarioHealthPremium(double income) {
    if (income <= 20000) return 0;
    if (income <= 36000) return ((income - 20000) * .06).clamp(0, 300);
    if (income <= 48000) return (300 + (income - 36000) * .06).clamp(0, 450);
    if (income <= 72000) return (450 + (income - 48000) * .25).clamp(0, 600);
    if (income <= 200000) return (600 + (income - 72000) * .25).clamp(0, 750);
    return (750 + (income - 200000) * .25).clamp(0, 900);
  }

  static CanadianPayrollEstimate calculate({
    required int grossAnnualCents,
    int rrspContributionCents = 0,
    int additionalDeductionsCents = 0,
  }) {
    if (grossAnnualCents < 0 ||
        rrspContributionCents < 0 ||
        additionalDeductionsCents < 0) {
      throw ArgumentError('Income and deductions cannot be negative.');
    }
    final gross = grossAnnualCents / 100;
    final rrsp = (rrspContributionCents / 100).clamp(0.0, gross);
    final taxable = (gross - rrsp).clamp(0.0, gross);

    // 2026 federal BPA maximum. The minimum BPA applies at high income.
    final federalBpa = taxable <= 181440
        ? 16452.0
        : (16452 - ((taxable - 181440) * (16452 - 14829) / (258482 - 181440)))
            .clamp(14829.0, 16452.0);
    final federalGrossTax = _bracketTax(taxable, _federalBrackets);
    final federalCredits = (federalBpa + 1501.0) * .14;
    final federalTax = (federalGrossTax - federalCredits).clamp(0.0, double.infinity);

    const ontarioBpa = 12989.0;
    final ontarioGrossTax = _bracketTax(taxable, _ontarioBrackets);
    var ontarioTax = (ontarioGrossTax - ontarioBpa * .0505).clamp(0.0, double.infinity);
    final surtaxBase = (ontarioTax - 5818).clamp(0.0, double.infinity);
    final surtaxSecond = (ontarioTax - 7446).clamp(0.0, double.infinity);
    ontarioTax += surtaxBase * .20 + surtaxSecond * .16;
    ontarioTax += _ontarioHealthPremium(taxable);

    // Employee CPP: base + first additional contributions, then CPP2.
    final cppPensionable = (gross - 3500).clamp(0.0, 71100.0);
    final cpp = cppPensionable * .0595;
    final cpp2 = (gross - 74600).clamp(0.0, 10400.0) * .04;
    final ei = gross.clamp(0.0, 68900.0) * .0163;

    return CanadianPayrollEstimate(
      grossAnnualCents: grossAnnualCents,
      federalTaxCents: _cents(federalTax),
      ontarioTaxCents: _cents(ontarioTax),
      cppCents: _cents(cpp),
      cpp2Cents: _cents(cpp2),
      eiCents: _cents(ei),
      additionalDeductionsCents: additionalDeductionsCents,
      rrspContributionCents: rrspContributionCents,
    );
  }

  /// Estimated tax reduction from an RRSP deduction, excluding CPP/EI changes.
  static int estimatedRrspTaxSavingsCents({
    required int grossAnnualCents,
    required int contributionCents,
  }) {
    if (contributionCents < 0) {
      throw ArgumentError('Contribution cannot be negative.');
    }
    final before = calculate(grossAnnualCents: grossAnnualCents).totalTaxCents;
    final after = calculate(
      grossAnnualCents: grossAnnualCents,
      rrspContributionCents: contributionCents,
    ).totalTaxCents;
    return (before - after).clamp(0, before);
  }

  /// RESP grant estimate: 20% of the first $2,500 contributed per beneficiary/year.
  /// It is a grant, not a tax refund or deduction. Annual catch-up rules are excluded.
  static int estimatedBasicCesgCents(int annualContributionCents) {
    if (annualContributionCents < 0) {
      throw ArgumentError('Contribution cannot be negative.');
    }
    return (annualContributionCents.clamp(0, 250000) * .20).round();
  }
}
