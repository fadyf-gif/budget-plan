/// Mortgage amortization, prepayment and the mortgage-or-invest comparison.
library;

import 'dart:math' as math;

import '../core/money.dart';
import '../data/models.dart';

enum PaymentFrequency {
  monthly('Monthly', 12),
  semimonthly('Twice a month', 24),
  biweekly('Every two weeks', 26),
  acceleratedBiweekly('Accelerated every two weeks', 26),
  weekly('Weekly', 52),
  acceleratedWeekly('Accelerated weekly', 52);

  const PaymentFrequency(this.label, this.perYear);
  final String label;
  final int perYear;

  static PaymentFrequency parse(String name) =>
      PaymentFrequency.values.firstWhere((f) => f.name == name,
          orElse: () => PaymentFrequency.monthly);
}

/// Fixed rates are compounded half-yearly; variable rates usually monthly.
int compoundsFor(bool variable) => variable ? 12 : 2;

/// The interest rate for one payment period.
double periodicRate(int rateBps, int perYear, int compounds) =>
    math.pow(1 + rateBps / 10000 / compounds, compounds / perYear).toDouble() -
    1;

/// The payment that clears [balanceCents] over [months].
int requiredPayment(
  int balanceCents, {
  required int rateBps,
  required int months,
  required PaymentFrequency frequency,
  bool variable = false,
}) {
  if (balanceCents <= 0) return 0;
  final compounds = compoundsFor(variable);
  double level(int perYear) {
    final n = math.max(1, (months * perYear / 12).round());
    final i = periodicRate(rateBps, perYear, compounds);
    return i == 0
        ? balanceCents / n
        : balanceCents * i / (1 - math.pow(1 + i, -n));
  }

  return switch (frequency) {
    PaymentFrequency.acceleratedBiweekly => (level(12) / 2).ceil(),
    PaymentFrequency.acceleratedWeekly => (level(12) / 4).ceil(),
    _ => level(frequency.perYear).ceil(),
  };
}

class MortgageYear {
  const MortgageYear(this.year, this.balanceCents, this.interestCents,
      this.principalCents);
  final int year;
  final int balanceCents;

  /// Interest and principal paid during this year.
  final int interestCents;
  final int principalCents;
}

class MortgageResult {
  const MortgageResult({
    required this.paymentCents,
    required this.firstInterestCents,
    required this.totalInterestCents,
    required this.payments,
    required this.perYear,
    required this.years,
    required this.paidOff,
  });

  final int paymentCents;
  final int firstInterestCents;
  final int totalInterestCents;

  /// Number of payments made until the balance reached zero.
  final int payments;
  final int perYear;
  final List<MortgageYear> years;

  /// False when the payment never clears the loan.
  final bool paidOff;

  int get months => (payments * 12 / perYear).ceil();

  /// Balance after [year] whole years.
  int balanceAfter(int year, int startCents) {
    if (year <= 0) return startCents;
    if (year > years.length) return paidOff ? 0 : years.last.balanceCents;
    return years[year - 1].balanceCents;
  }
}

/// Runs the loan payment by payment.
///
/// [extraCents] is added to every payment and [lumpCents] once a year. After
/// [renewalAfterMonths] the rate becomes [renewalRateBps] and the regular
/// payment is recalculated over the months left on the original schedule.
MortgageResult amortize({
  required int balanceCents,
  required int rateBps,
  required int remainingMonths,
  required PaymentFrequency frequency,
  bool variable = false,
  int? paymentCents,
  int extraCents = 0,
  int lumpCents = 0,
  int? renewalAfterMonths,
  int? renewalRateBps,
}) {
  if (balanceCents < 0 || rateBps < 0 || remainingMonths < 1) {
    throw ArgumentError('Invalid mortgage inputs.');
  }
  final perYear = frequency.perYear;
  var payment = paymentCents ??
      requiredPayment(balanceCents,
          rateBps: rateBps,
          months: remainingMonths,
          frequency: frequency,
          variable: variable);
  final firstPayment = payment;
  var rate = periodicRate(rateBps, perYear, compoundsFor(variable));
  final renewalPayment = renewalAfterMonths == null || renewalRateBps == null
      ? null
      : (renewalAfterMonths * perYear / 12).round();

  var balance = balanceCents;
  var totalInterest = 0;
  var yearInterest = 0;
  var yearPrincipal = 0;
  var firstInterest = 0;
  var count = 0;
  final years = <MortgageYear>[];
  final limit = perYear * 75;
  while (balance > 0 && count < limit) {
    if (renewalPayment != null && count == renewalPayment) {
      rate = periodicRate(renewalRateBps!, perYear, compoundsFor(variable));
      final left = math.max(1, remainingMonths - renewalAfterMonths!);
      payment = requiredPayment(balance,
          rateBps: renewalRateBps,
          months: left,
          frequency: frequency,
          variable: variable);
    }
    final interest = (balance * rate).round();
    var paid = payment + extraCents;
    if ((count + 1) % perYear == 0) paid += lumpCents;
    var principal = paid - interest;
    if (principal > balance) principal = balance;
    balance -= principal;
    totalInterest += interest;
    yearInterest += interest;
    yearPrincipal += principal;
    if (count == 0) firstInterest = interest;
    count++;
    if (count % perYear == 0 || balance <= 0) {
      years.add(MortgageYear(
          years.length + 1, balance, yearInterest, yearPrincipal));
      yearInterest = 0;
      yearPrincipal = 0;
    }
    // Interest alone exceeds the payment: it will never be repaid.
    if (balance > balanceCents * 3) break;
  }
  return MortgageResult(
    paymentCents: firstPayment,
    firstInterestCents: firstInterest,
    totalInterestCents: totalInterest,
    payments: count,
    perYear: perYear,
    years: years,
    paidOff: balance <= 0,
  );
}

/// [amortize] using a stored profile and the current balance.
MortgageResult mortgageResult(
  Mortgage m,
  int balanceCents, {
  int? extraCents,
  int? lumpCents,
  int? renewalAfterMonths,
  int? renewalRateBps,
}) =>
    amortize(
      balanceCents: balanceCents < 0 ? 0 : balanceCents,
      rateBps: m.rateBps,
      remainingMonths: m.remainingMonths,
      frequency: PaymentFrequency.parse(m.frequency),
      variable: m.variableRate,
      paymentCents: m.paymentCents,
      extraCents: extraCents ?? m.extraCents,
      lumpCents: lumpCents ?? m.lumpCents,
      renewalAfterMonths: renewalAfterMonths,
      renewalRateBps: renewalRateBps,
    );

int annualMortgagePayment(Mortgage m, int balanceCents) {
  if (balanceCents <= 0) return 0;
  final frequency = PaymentFrequency.parse(m.frequency);
  final payment = m.paymentCents ??
      requiredPayment(balanceCents,
          rateBps: m.rateBps,
          months: m.remainingMonths,
          frequency: frequency,
          variable: m.variableRate);
  return (payment + m.extraCents) * frequency.perYear + m.lumpCents;
}

/// Problems with planned prepayments against the lender's privileges.
List<String> privilegeWarnings(Mortgage m, int balanceCents) {
  final result = <String>[];
  final original = m.originalCents;
  if (m.lumpCents > 0) {
    if (m.lumpPrivilegeBps == null || original == null) {
      result.add(
          'Your lump-sum privilege is not recorded. Check the mortgage agreement before prepaying.');
    } else if (m.lumpCents >
        mulDivRound(original, m.lumpPrivilegeBps!, 10000)) {
      result.add(
          'The yearly lump sum is above your lender\'s privilege and may cost a penalty.');
    }
  }
  if (m.extraCents > 0) {
    if (m.increasePrivilegeBps == null) {
      result.add(
          'Your payment-increase privilege is not recorded. Check the mortgage agreement.');
    } else {
      final frequency = PaymentFrequency.parse(m.frequency);
      final payment = m.paymentCents ??
          requiredPayment(balanceCents,
              rateBps: m.rateBps,
              months: m.remainingMonths,
              frequency: frequency,
              variable: m.variableRate);
      if (m.extraCents >
          mulDivRound(payment, m.increasePrivilegeBps!, 10000)) {
        result.add(
            'The extra amount per payment is above your payment-increase privilege.');
      }
    }
  }
  return result;
}

class StrategyOutcome {
  const StrategyOutcome({
    required this.label,
    required this.prepayShare,
    required this.investmentCents,
    required this.balanceCents,
    required this.interestPaidCents,
    required this.payoffMonths,
  });

  final String label;

  /// Share of the monthly amount sent to the mortgage, 0 to 1.
  final double prepayShare;
  final int investmentCents;
  final int balanceCents;

  /// Interest paid within the comparison period.
  final int interestPaidCents;

  /// Months until the mortgage is gone, or null if after the period.
  final int? payoffMonths;

  /// Investments less the mortgage still owed.
  int get netCents => investmentCents - balanceCents;
}

/// Compares sending [monthlyCents] to the mortgage, to investments, or half to
/// each, over [years]. Every strategy spends the same cash each month: once
/// the mortgage is repaid, the freed payment is invested.
///
/// [returnBps] is the yearly return after fees and any tax on it.
List<StrategyOutcome> comparePrepayOrInvest({
  required int balanceCents,
  required int rateBps,
  required int remainingMonths,
  required int monthlyCents,
  required int returnBps,
  required int years,
  bool variable = false,
}) {
  final mortgageRate = periodicRate(rateBps, 12, compoundsFor(variable));
  final growth = periodicRate(returnBps.abs(), 12, 1) * (returnBps < 0 ? -1 : 1);
  final payment = requiredPayment(balanceCents,
      rateBps: rateBps,
      months: remainingMonths,
      frequency: PaymentFrequency.monthly,
      variable: variable);

  StrategyOutcome run(String label, double share) {
    var balance = balanceCents;
    var invested = 0.0;
    var interestPaid = 0;
    int? payoff = balance <= 0 ? 0 : null;
    final prepay = (monthlyCents * share).round();
    for (var month = 1; month <= years * 12; month++) {
      invested *= 1 + growth;
      var cash = payment + monthlyCents;
      if (balance > 0) {
        final interest = (balance * mortgageRate).round();
        interestPaid += interest;
        var toLoan = payment + prepay;
        if (toLoan > balance + interest) toLoan = balance + interest;
        balance += interest - toLoan;
        cash -= toLoan;
        if (balance <= 0) {
          balance = 0;
          payoff = month;
        }
      }
      invested += cash;
    }
    return StrategyOutcome(
      label: label,
      prepayShare: share,
      investmentCents: invested.round(),
      balanceCents: balance,
      interestPaidCents: interestPaid,
      payoffMonths: payoff,
    );
  }

  return [
    run('Prepay the mortgage', 1),
    run('Split half and half', 0.5),
    run('Invest', 0),
  ];
}

/// The yearly return at which investing ends level with prepaying.
int breakEvenReturnBps({
  required int balanceCents,
  required int rateBps,
  required int remainingMonths,
  required int monthlyCents,
  required int years,
  bool variable = false,
}) {
  var low = -500;
  var high = 2500;
  while (high - low > 1) {
    final middle = (low + high) ~/ 2;
    final result = comparePrepayOrInvest(
        balanceCents: balanceCents,
        rateBps: rateBps,
        remainingMonths: remainingMonths,
        monthlyCents: monthlyCents,
        returnBps: middle,
        years: years,
        variable: variable);
    if (result.last.netCents > result.first.netCents) {
      high = middle;
    } else {
      low = middle;
    }
  }
  return high;
}
