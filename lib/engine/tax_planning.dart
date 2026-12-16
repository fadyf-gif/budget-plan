/// Tax planning beyond payroll: capital gains, marginal rates, RRIF minimums
/// and the order in which to draw on RRSP, TFSA and non-registered savings.
///
/// All tax comes from the same Ontario income-tax calculation as the rest of
/// the app. Age, pension and other credits are not applied, so tax is a little
/// high. Brackets are assumed to rise with inflation, so every figure is in
/// today's dollars. Dividends and foreign income are not modelled.
library;

import 'dart:math' as math;

import '../core/money.dart';
import 'payroll.dart';
import 'rules.dart';
import 'tax_tables.dart';

/// Share of a capital gain that is taxable (unchanged; the 2024 proposal to
/// raise it was cancelled in March 2025).
const capitalGainsInclusionBps = 5000;

/// Ontario income tax on [incomeCents] of taxable income.
/// Income tax on [incomeCents] of ordinary income.
///
/// [ageAtYearEnd] and [eligiblePensionCents] let a retiree's age amount and
/// pension income amount be claimed. Left out, neither is claimed and the
/// figure is the same as it was before those credits were modelled, which
/// overstates tax for a retiree.
int incomeTaxOn(
  int incomeCents,
  int year, {
  int? ageAtYearEnd,
  int eligiblePensionCents = 0,
}) =>
    incomeCents <= 0
        ? 0
        : PayrollEngine.calculate(
                PayInput(
                  otherTaxableCents: incomeCents,
                  ageAtYearEnd: ageAtYearEnd,
                  eligiblePensionCents: eligiblePensionCents,
                ),
                year: year)
            .incomeTaxCents;

/// Extra tax caused by adding [extraCents] on top of [baseCents].
int taxOnExtra(int baseCents, int extraCents, int year) =>
    incomeTaxOn(baseCents + extraCents, year) - incomeTaxOn(baseCents, year);

/// OAS repaid at [incomeCents] of net income when [oasCents] a year is
/// received.
int oasRecoveryOn(int incomeCents, int oasCents, {int? year}) {
  final threshold =
      year == null ? oasRecoveryThresholdCents : oasRecoveryThresholdFor(year);
  return incomeCents <= threshold
      ? 0
      : math.min(oasCents,
            (incomeCents - threshold) *
                oasRecoveryRateBps ~/
                10000);
}

/// Tax on the next dollars earned at [incomeCents], in basis points, measured
/// over a $1,000 step.
int marginalRateBps(int incomeCents, int year, {int stepCents = 100000}) =>
    (taxOnExtra(incomeCents, stepCents, year) * 10000 / stepCents).round();

class CapitalGainResult {
  const CapitalGainResult({
    required this.gainCents,
    required this.taxableGainCents,
    required this.taxCents,
    required this.oasRecoveryCents,
    required this.lossCarryForwardCents,
    required this.afterTaxProceedsCents,
  });

  /// Proceeds less cost; negative for a loss.
  final int gainCents;
  final int taxableGainCents;
  final int taxCents;
  final int oasRecoveryCents;

  /// Net capital loss (the allowable half) that can be carried to other
  /// years; zero for a gain.
  final int lossCarryForwardCents;
  final int afterTaxProceedsCents;

  int get totalCostCents => taxCents + oasRecoveryCents;

  /// Tax and OAS repayment as a share of the gain, in basis points.
  int get averageRateOnGainBps =>
      gainCents <= 0 ? 0 : (totalCostCents * 10000 / gainCents).round();
}

/// Tax from selling an investment held outside a registered plan.
/// [otherIncomeCents] is the year's other net income, including any OAS. [carriedLossCents]
/// is an unused net capital loss from earlier years.
CapitalGainResult capitalGainTax({
  required int otherIncomeCents,
  required int proceedsCents,
  required int costBaseCents,
  required int year,
  int oasCents = 0,
  int carriedLossCents = 0,
}) {
  if (otherIncomeCents < 0 ||
      proceedsCents < 0 ||
      costBaseCents < 0 ||
      carriedLossCents < 0) {
    throw ArgumentError('Amounts cannot be negative.');
  }
  final gain = proceedsCents - costBaseCents;
  if (gain <= 0) {
    return CapitalGainResult(
      gainCents: gain,
      taxableGainCents: 0,
      taxCents: 0,
      oasRecoveryCents: 0,
      lossCarryForwardCents:
          mulDivRound(-gain, capitalGainsInclusionBps, 10000),
      afterTaxProceedsCents: proceedsCents,
    );
  }
  final included = mulDivRound(gain, capitalGainsInclusionBps, 10000);
  final used = math.min(included, carriedLossCents);
  final taxable = included - used;
  // The OAS repayment is deducted from taxable income (CRA line 23500) and
  // is also tax payable, so ordinary tax is found on income after it.
  final before = oasRecoveryOn(otherIncomeCents, oasCents, year: year);
  final after = oasRecoveryOn(otherIncomeCents + taxable, oasCents, year: year);
  final tax = incomeTaxOn(otherIncomeCents + taxable - after, year) -
      incomeTaxOn(otherIncomeCents - before, year);
  final recovery = after - before;
  return CapitalGainResult(
    gainCents: gain,
    taxableGainCents: taxable,
    taxCents: tax,
    oasRecoveryCents: recovery,
    lossCarryForwardCents: 0,
    afterTaxProceedsCents: proceedsCents - tax - recovery,
  );
}

// RRIF minimum withdrawals -------------------------------------------------

/// Prescribed factors for ages 71 to 95 and over, basis points
/// (Canada Revenue Agency, minimum withdrawal factors for RRIFs).
const _rrifFactorsBps = <int, int>{
  71: 528, 72: 540, 73: 553, 74: 567, 75: 582, 76: 598, 77: 617, 78: 636,
  79: 658, 80: 682, 81: 708, 82: 738, 83: 771, 84: 808, 85: 851, 86: 899,
  87: 955, 88: 1021, 89: 1099, 90: 1192, 91: 1306, 92: 1449, 93: 1634,
  94: 1879, 95: 2000,
};

/// Minimum yearly withdrawal as a share of the January 1 balance, for a
/// holder aged [age] at the start of the year. Under 71 the factor is
/// 1 / (90 - age).
int rrifFactorBps(int age) {
  if (age < 0 || age > 120) throw ArgumentError('Age out of range.');
  if (age >= 95) return 2000;
  if (age >= 71) return _rrifFactorsBps[age]!;
  return (10000 / (90 - age)).round();
}

/// The RRSP must become a RRIF by December 31 of the year the holder turns
/// 71, so the first minimum is due the next year, when the holder is 71 on
/// January 1 and the factor for age 71 applies.
const rrifFirstMinimumAge = 71;

/// The top of the range taxed at the lowest rate in both federal and Ontario
/// tables: income below this stays in the first bracket of each.
int lowestBracketTopCents(int year) {
  final t = TaxTable.forYear(year);
  return math.min(t.federal.first.upToCents!, t.ontario.first.upToCents!);
}

int rrifMinimumCents(int balanceCents, int age) =>
    mulDivRound(math.max(0, balanceCents), rrifFactorBps(age), 10000);

class RrifYear {
  const RrifYear(this.age, this.startCents, this.minimumCents, this.endCents);
  final int age;
  final int startCents;
  final int minimumCents;
  final int endCents;
}

/// Balance by age when only the minimum is withdrawn at the start of each
/// year and the rest earns [returnBps].
List<RrifYear> rrifSchedule({
  required int balanceCents,
  required int startAge,
  required int endAge,
  required int returnBps,
}) {
  final rows = <RrifYear>[];
  var balance = balanceCents;
  for (var age = startAge; age <= endAge; age++) {
    final minimum = rrifMinimumCents(balance, age);
    final end = ((balance - minimum) * (1 + returnBps / 10000)).round();
    rows.add(RrifYear(age, balance, minimum, end));
    balance = end;
  }
  return rows;
}

// Withdrawal order ---------------------------------------------------------

enum WithdrawalStrategy {
  nonRegisteredFirst('Non-registered first',
      'Spend non-registered savings, then RRSP/RRIF, then TFSA.'),
  rrspFirst('RRSP first', 'Spend the RRSP/RRIF first, then non-registered, then TFSA.'),
  bracketFill('Fill the lowest bracket',
      'Take RRSP/RRIF up to the first tax bracket each year, then non-registered, the rest of the RRSP, and TFSA last.'),
  proportional('In proportion',
      'Take from every account in proportion to its balance.');

  const WithdrawalStrategy(this.label, this.description);
  final String label;
  final String description;
}

class WithdrawalPlan {
  const WithdrawalPlan({
    required this.year,
    required this.startAge,
    required this.planToAge,
    required this.rrspCents,
    required this.tfsaCents,
    required this.nonRegisteredCents,
    required this.nonRegisteredGainCents,
    required this.spendingCents,
    required this.guaranteedCents,
    required this.oasCents,
    required this.realReturnBps,
    this.people = 1,
  });

  /// Calendar year of the first retirement year; sets the tax tables.
  final int year;

  /// Age at the start of the first year (the younger spouse when two).
  final int startAge;
  final int planToAge;
  final int rrspCents;
  final int tfsaCents;
  final int nonRegisteredCents;

  /// Unrealised gain inside the non-registered balance.
  final int nonRegisteredGainCents;

  /// After-tax spending a year, today's dollars, for the household.
  final int spendingCents;

  /// CPP, OAS and pensions a year for the household, all taxable.
  final int guaranteedCents;

  /// The OAS part of [guaranteedCents], which may be repaid.
  final int oasCents;

  /// Yearly return after inflation, basis points.
  final int realReturnBps;

  /// One or two people; income is split evenly.
  final int people;

  void validate() {
    if (people < 1 || people > 2) {
      throw ArgumentError('A plan covers one or two people.');
    }
    if (planToAge <= startAge) {
      throw ArgumentError('The plan age must be after the starting age.');
    }
    if (rrspCents < 0 ||
        tfsaCents < 0 ||
        nonRegisteredCents < 0 ||
        spendingCents < 0 ||
        guaranteedCents < 0 ||
        oasCents < 0 ||
        oasCents > guaranteedCents) {
      throw ArgumentError('Balances and income cannot be negative; OAS is part of guaranteed income.');
    }
    if (nonRegisteredGainCents < 0 ||
        nonRegisteredGainCents > nonRegisteredCents) {
      throw ArgumentError('The gain must be between zero and the balance.');
    }
  }
}

class WithdrawalYear {
  const WithdrawalYear({
    required this.age,
    required this.rrspWithdrawalCents,
    required this.nonRegisteredWithdrawalCents,
    required this.tfsaWithdrawalCents,
    required this.taxCents,
    required this.oasRecoveryCents,
    required this.surplusCents,
    required this.shortfallCents,
    required this.endBalanceCents,
  });
  final int age;
  final int rrspWithdrawalCents;
  final int nonRegisteredWithdrawalCents;
  final int tfsaWithdrawalCents;
  final int taxCents;
  final int oasRecoveryCents;

  /// Cash beyond spending (for example a forced RRIF minimum), saved in the
  /// non-registered account.
  final int surplusCents;

  /// Spending that could not be met.
  final int shortfallCents;
  final int endBalanceCents;
}

class WithdrawalOutcome {
  const WithdrawalOutcome({
    required this.strategy,
    required this.years,
    required this.totalTaxCents,
    required this.totalOasRecoveryCents,
    required this.shortfallAge,
    required this.endRrspCents,
    required this.endTfsaCents,
    required this.endNonRegisteredCents,
    required this.taxAtDeathCents,
  });

  final WithdrawalStrategy strategy;
  final List<WithdrawalYear> years;
  final int totalTaxCents;
  final int totalOasRecoveryCents;

  /// First age at which spending could not be met, or null.
  final int? shortfallAge;
  final int endRrspCents;
  final int endTfsaCents;
  final int endNonRegisteredCents;

  /// Tax on the final return if the plan ends with everything left.
  final int taxAtDeathCents;

  int get endTotalCents => endRrspCents + endTfsaCents + endNonRegisteredCents;
  int get afterTaxEstateCents => endTotalCents - taxAtDeathCents;
  bool get lasts => shortfallAge == null;
}

WithdrawalOutcome simulateWithdrawals(
    WithdrawalPlan plan, WithdrawalStrategy strategy) {
  plan.validate();
  final people = plan.people;
  final rate = plan.realReturnBps / 10000;
  final bracketTop = lowestBracketTopCents(plan.year);
  var rrsp = plan.rrspCents;
  var tfsa = plan.tfsaCents;
  var nonReg = plan.nonRegisteredCents;
  var gain = plan.nonRegisteredGainCents;
  var totalTax = 0;
  var totalRecovery = 0;
  int? shortfallAge;
  final rows = <WithdrawalYear>[];

  for (var age = plan.startAge; age < plan.planToAge; age++) {
    final year = plan.year + (age - plan.startAge);
    final minimum =
        age >= rrifFirstMinimumAge
            ? math.min(rrsp, rrifMinimumCents(rrsp, age))
            : 0;

    // Splits a requested amount between the accounts.
    (int, int, int) allocate(int want) {
      var r = 0, n = 0, t = 0;
      int take(int need, int available) => math.min(need, available);
      switch (strategy) {
        case WithdrawalStrategy.nonRegisteredFirst:
          n = take(want, nonReg);
          r = take(want - n, rrsp);
          t = take(want - n - r, tfsa);
        case WithdrawalStrategy.rrspFirst:
          r = take(want, rrsp);
          n = take(want - r, nonReg);
          t = take(want - r - n, tfsa);
        case WithdrawalStrategy.bracketFill:
          final fill = math.max(0, bracketTop * people - plan.guaranteedCents);
          r = take(math.min(want, fill), rrsp);
          n = take(want - r, nonReg);
          final moreR = take(want - r - n, rrsp - r);
          r += moreR;
          t = take(want - r - n, tfsa);
        case WithdrawalStrategy.proportional:
          final total = rrsp + tfsa + nonReg;
          if (total > 0) {
            final share = math.min(1.0, want / total);
            r = (rrsp * share).round();
            t = (tfsa * share).round();
            n = (nonReg * share).round();
          }
      }
      if (r < minimum) {
        // The forced minimum comes out of the RRSP; trim the others to
        // keep the total near the request.
        final extra = minimum - r;
        r = minimum;
        var cut = extra;
        final fromN = math.min(cut, n);
        n -= fromN;
        cut -= fromN;
        t -= math.min(cut, t);
      }
      return (r, n, t);
    }

    ({int tax, int recovery, int realizedGain}) taxFor(int r, int n) {
      final realized = nonReg == 0 ? 0 : mulDivRound(n, gain, nonReg);
      final included = mulDivRound(realized, capitalGainsInclusionBps, 10000);
      var tax = 0;
      var recovery = 0;
      for (var i = 0; i < people; i++) {
        final income = (plan.guaranteedCents + r + included) ~/ people;
        final back = oasRecoveryOn(income, plan.oasCents ~/ people, year: year);
        recovery += back;
        tax += incomeTaxOn(income - back, year) + back;
      }
      return (tax: tax, recovery: recovery, realizedGain: realized);
    }

    var want = math.max(0, plan.spendingCents - plan.guaranteedCents);
    var split = allocate(want);
    var taxes = taxFor(split.$1, split.$2);
    for (var pass = 0; pass < 12; pass++) {
      final next =
          math.max(0, plan.spendingCents - plan.guaranteedCents + taxes.tax);
      if ((next - want).abs() < 100) {
        want = next;
        split = allocate(want);
        taxes = taxFor(split.$1, split.$2);
        break;
      }
      want = next;
      split = allocate(want);
      taxes = taxFor(split.$1, split.$2);
    }

    final (r, n, t) = split;
    final withdrawn = r + n + t;
    final cash = plan.guaranteedCents + withdrawn - taxes.tax;
    final surplus = math.max(0, cash - plan.spendingCents);
    final shortfall = math.max(0, plan.spendingCents - cash);
    if (shortfall > 100) shortfallAge ??= age;

    rrsp -= r;
    tfsa -= t;
    nonReg -= n;
    gain = math.max(0, gain - taxes.realizedGain);
    nonReg += surplus;
    final nonRegGrowth = (nonReg * rate).round();
    gain += math.max(0, nonRegGrowth);
    rrsp = (rrsp * (1 + rate)).round();
    tfsa = (tfsa * (1 + rate)).round();
    nonReg = (nonReg * (1 + rate)).round();
    gain = math.min(gain, nonReg);

    totalTax += taxes.tax;
    totalRecovery += taxes.recovery;
    rows.add(WithdrawalYear(
      age: age,
      rrspWithdrawalCents: r,
      nonRegisteredWithdrawalCents: n,
      tfsaWithdrawalCents: t,
      taxCents: taxes.tax,
      oasRecoveryCents: taxes.recovery,
      surplusCents: surplus,
      shortfallCents: shortfall > 100 ? shortfall : 0,
      endBalanceCents: rrsp + tfsa + nonReg,
    ));
  }

  final deathYear = plan.year + (plan.planToAge - plan.startAge);
  final deathTax = taxOnExtra(
      0,
      rrsp + mulDivRound(gain, capitalGainsInclusionBps, 10000),
      deathYear);
  return WithdrawalOutcome(
    strategy: strategy,
    years: rows,
    totalTaxCents: totalTax,
    totalOasRecoveryCents: totalRecovery,
    shortfallAge: shortfallAge,
    endRrspCents: rrsp,
    endTfsaCents: tfsa,
    endNonRegisteredCents: nonReg,
    taxAtDeathCents: deathTax,
  );
}

/// Every strategy, best first: plans that last the whole time come first, then
/// the larger after-tax estate.
List<WithdrawalOutcome> compareWithdrawals(WithdrawalPlan plan) {
  final all = [
    for (final s in WithdrawalStrategy.values) simulateWithdrawals(plan, s),
  ];
  all.sort((a, b) {
    if (a.lasts != b.lasts) return a.lasts ? -1 : 1;
    if (!a.lasts && !b.lasts) {
      return b.shortfallAge!.compareTo(a.shortfallAge!);
    }
    return b.afterTaxEstateCents.compareTo(a.afterTaxEstateCents);
  });
  return all;
}
