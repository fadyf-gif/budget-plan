import '../core/money.dart';
import 'tax_tables.dart';

/// Annual figures for one person. All values are cents.
class PayInput {
  const PayInput({
    this.employmentCents = 0,
    this.otherTaxableCents = 0,
    this.payrollRrspCents = 0,
    this.pretaxDeductionsCents = 0,
    this.aftertaxDeductionsCents = 0,
    this.ageAtYearEnd,
    this.eligiblePensionCents = 0,
  });

  /// Salary, wages, bonuses and commissions from an employer.
  final int employmentCents;

  /// Taxable income that attracts no CPP or EI (interest, rent and so on).
  final int otherTaxableCents;

  /// RRSP contributions taken from pay.
  final int payrollRrspCents;

  /// Deductions that reduce taxable income (pension plan, union dues).
  final int pretaxDeductionsCents;

  /// Deductions taken from pay that do not change tax.
  final int aftertaxDeductionsCents;

  /// Age on 31 December. The age amount is claimed from 65; null means the
  /// age is not known and no age amount is claimed.
  final int? ageAtYearEnd;

  /// Income that qualifies for the pension income amount: a workplace
  /// pension at any age, and RRIF payments from 65. CPP, OAS and ordinary
  /// RRSP withdrawals never qualify (CRA line 31400).
  final int eligiblePensionCents;
}

class PayResult {
  const PayResult({
    required this.input,
    required this.year,
    required this.taxableCents,
    required this.federalTaxCents,
    required this.ontarioTaxCents,
    required this.surtaxCents,
    required this.healthPremiumCents,
    required this.taxReductionCents,
    required this.cppCents,
    required this.cpp2Cents,
    required this.eiCents,
  });

  final PayInput input;
  final int year;
  final int taxableCents;
  final int federalTaxCents;

  /// Total Ontario tax, including surtax and health premium, after reduction.
  final int ontarioTaxCents;
  final int surtaxCents;
  final int healthPremiumCents;
  final int taxReductionCents;
  final int cppCents;
  final int cpp2Cents;
  final int eiCents;

  int get grossCents => input.employmentCents + input.otherTaxableCents;
  int get incomeTaxCents => federalTaxCents + ontarioTaxCents;
  int get totalDeductionsCents =>
      incomeTaxCents +
      cppCents +
      cpp2Cents +
      eiCents +
      input.payrollRrspCents +
      input.pretaxDeductionsCents +
      input.aftertaxDeductionsCents;
  int get netCents => grossCents - totalDeductionsCents;
}

/// Annual income tax, CPP and EI estimate for an Ontario resident, following
/// the annual formulas in CRA guide T4127. It is not a pay stub: it assumes a
/// single employer all year, basic personal amounts only, and no other credits.
class PayrollEngine {
  const PayrollEngine._();

  static const supportedProvince = 'ON';

  static int _bracketTax(int income, List<Bracket> brackets) {
    var total = 0;
    var lower = 0;
    for (final bracket in brackets) {
      final upper = bracket.upToCents;
      final top = upper == null || income < upper ? income : upper;
      if (top > lower) total += mulDivRound(top - lower, bracket.ratePpm, 1000000);
      if (upper == null || income <= upper) break;
      lower = upper;
    }
    return total;
  }

  static int _max0(int v) => v < 0 ? 0 : v;
  static int _min(int a, int b) => a < b ? a : b;

  static int federalBasicAmount(TaxTable t, int netIncome) {
    if (netIncome <= t.federalBpaPhaseStart) return t.federalBpaMax;
    if (netIncome >= t.federalBpaPhaseEnd) return t.federalBpaMin;
    return t.federalBpaMax -
        mulDivRound(
          netIncome - t.federalBpaPhaseStart,
          t.federalBpaMax - t.federalBpaMin,
          t.federalBpaPhaseEnd - t.federalBpaPhaseStart,
        );
  }

  static int healthPremium(int income) {
    int band(int base, int from, int ratePpm, int cap) =>
        _min(cap, base + mulDivRound(income - from, ratePpm, 1000000));
    if (income <= 2000000) return 0;
    if (income <= 3600000) return band(0, 2000000, 60000, 30000);
    if (income <= 4800000) return band(30000, 3600000, 60000, 45000);
    if (income <= 7200000) return band(45000, 4800000, 250000, 60000);
    if (income <= 20000000) return band(60000, 7200000, 250000, 75000);
    return band(75000, 20000000, 250000, 90000);
  }

  static PayResult calculate(PayInput input, {required int year}) {
    final values = [
      input.employmentCents,
      input.otherTaxableCents,
      input.payrollRrspCents,
      input.pretaxDeductionsCents,
      input.aftertaxDeductionsCents,
    ];
    if (values.any((v) => v < 0)) {
      throw ArgumentError('Income and deductions cannot be negative.');
    }
    final t = TaxTable.forYear(year);
    final employment = input.employmentCents;

    final pensionable = _max0(_min(employment, t.ympe) - t.cppExemption);
    final cpp = _min(mulDivRound(pensionable, t.cppRatePpm, 1000000), t.cppMax);
    final cpp2 = _min(
      mulDivRound(
          _max0(_min(employment, t.yampe) - t.ympe), t.cpp2RatePpm, 1000000),
      t.cpp2Max,
    );
    final ei = _min(
      mulDivRound(
          _min(employment, t.eiMaxEarnings), t.eiRatePpm, 1000000),
      t.eiMax,
    );

    // CPP splits into a base part (tax credit) and an enhanced part
    // (deduction); CPP2 is entirely a deduction.
    final cppBase = mulDivRound(cpp, t.cppBaseRatePpm, t.cppRatePpm);
    final cppEnhanced = cpp - cppBase;

    final taxable = _max0(employment +
        input.otherTaxableCents -
        input.payrollRrspCents -
        input.pretaxDeductionsCents -
        cppEnhanced -
        cpp2);

    // Age amount: claimed from 65, reduced by 15% of net income above the
    // threshold. Taxable income stands in for net income here, which is
    // exact for the incomes this app models.
    final age = input.ageAtYearEnd;
    final ageAmount = age == null || age < 65
        ? 0
        : _max0(t.federalAgeAmount -
            mulDivRound(_max0(taxable - t.federalAgeThreshold), 150000, 1000000));
    final pensionAmount =
        _min(federalPensionAmountCents, _max0(input.eligiblePensionCents));

    final federalCredits = federalBasicAmount(t, taxable) +
        cppBase +
        ei +
        ageAmount +
        pensionAmount +
        _min(t.employmentAmount, employment);
    final federal = _max0(_bracketTax(taxable, t.federal) -
        mulDivRound(federalCredits, t.federal.first.ratePpm, 1000000));

    // Ontario has its own pension income amount. It also has an age amount,
    // which this app does not claim because no published figure for it could
    // be sourced; leaving it out overstates Ontario tax slightly, which is
    // the safe direction.
    final ontarioCredits = t.ontarioBpa +
        cppBase +
        ei +
        _min(t.ontarioPensionAmount, _max0(input.eligiblePensionCents));
    final basic = _max0(_bracketTax(taxable, t.ontario) -
        mulDivRound(ontarioCredits, t.ontario.first.ratePpm, 1000000));
    final surtax = mulDivRound(_max0(basic - t.surtaxFirst), 200000, 1000000) +
        mulDivRound(_max0(basic - t.surtaxSecond), 360000, 1000000);
    final beforeReduction = basic + surtax;
    final reduction = _max0(_min(
        beforeReduction, 2 * t.ontarioReduction - beforeReduction));
    final premium = healthPremium(taxable);

    return PayResult(
      input: input,
      year: t.year,
      taxableCents: taxable,
      federalTaxCents: federal,
      ontarioTaxCents: beforeReduction - reduction + premium,
      surtaxCents: surtax,
      healthPremiumCents: premium,
      taxReductionCents: reduction,
      cppCents: cpp,
      cpp2Cents: cpp2,
      eiCents: ei,
    );
  }

  /// Income tax saved by deducting [deductionCents] on top of [input]
  /// (a personal RRSP or FHSA contribution claimed at filing time).
  static int taxSavingsCents(
    PayInput input,
    int deductionCents, {
    required int year,
  }) {
    if (deductionCents < 0) {
      throw ArgumentError('Contribution cannot be negative.');
    }
    final before = calculate(input, year: year);
    final after = calculate(
      PayInput(
        employmentCents: input.employmentCents,
        otherTaxableCents: input.otherTaxableCents,
        payrollRrspCents: input.payrollRrspCents,
        pretaxDeductionsCents: input.pretaxDeductionsCents + deductionCents,
        aftertaxDeductionsCents: input.aftertaxDeductionsCents,
      ),
      year: year,
    );
    return _max0(before.incomeTaxCents - after.incomeTaxCents);
  }
}
