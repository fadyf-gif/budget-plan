/// Home Buyers' Plan repayments, following the CRA rules as published:
/// repaid over up to 15 years; the first repayment year is the second year
/// after the withdrawal year, or the fifth year after it for a first
/// withdrawal in the temporary relief window; each year's minimum is the
/// balance divided by the years left; anything below the minimum, by 60 days
/// after year end, is included in that year's income.
library;

import '../core/iterable.dart';
import '../data/models.dart';

/// First and last withdrawal years that qualify for the five-year deferral.
/// CRA's page gives the window as 2022 to 2028 in its text but 2026 in one
/// example, so the household can always enter the year CRA confirmed.
const hbpDeferralFirstYear = 2022;
const hbpDeferralLastYear = 2028;
const hbpRepaymentYears = 15;

/// The most one person can withdraw in a participation period: $35,000
/// before April 16, 2024 and $60,000 from then on (CRA: "Currently, the
/// maximum you can withdraw is $60,000"). Only the year is recorded, so 2024
/// gets the higher figure.
int hbpWithdrawalLimitCents(int year) => year < 2024 ? 3500000 : 6000000;

int hbpFirstRepaymentYear(int withdrawalYear) =>
    withdrawalYear >= hbpDeferralFirstYear &&
            withdrawalYear <= hbpDeferralLastYear
        ? withdrawalYear + 5
        : withdrawalYear + 2;

/// The last day to count a contribution towards [year]: 60 days after the
/// end of the year.
DateTime hbpDeadline(int year) =>
    DateTime.utc(year + 1, 1, 1).add(const Duration(days: 59));

class HbpYear {
  const HbpYear({
    required this.year,
    required this.openingCents,
    required this.minimumCents,
    required this.repaidCents,
    required this.closed,
    required this.shortfallCents,
    required this.fromCra,
  });

  final int year;

  /// Still to repay at the start of the year.
  final int openingCents;
  final int minimumCents;

  /// Designated as repayment for this year.
  final int repaidCents;

  /// The 60-day window after the year has passed.
  final bool closed;

  /// What was not repaid by the deadline. Included in income, not a cash cost.
  final int shortfallCents;
  final bool fromCra;

  int get remainingRequiredCents =>
      minimumCents > repaidCents ? minimumCents - repaidCents : 0;

  int get closingCents {
    final after = openingCents - repaidCents - shortfallCents;
    return after < 0 ? 0 : after;
  }
}

class HbpSummary {
  const HbpSummary({
    required this.plan,
    required this.firstYear,
    required this.lastYear,
    required this.years,
    required this.outstandingCents,
    required this.totalRepaidCents,
    required this.incomeInclusionCents,
    required this.nextMinimumCents,
  });

  final HbpPlan plan;
  final int firstYear;

  /// The final year of the 15-year period.
  final int lastYear;
  final List<HbpYear> years;

  /// What is still to repay today.
  final int outstandingCents;
  final int totalRepaidCents;

  /// Total of unpaid minimums included in income.
  final int incomeInclusionCents;

  /// The minimum for the year after the current one, if repayments carry on.
  final int nextMinimumCents;

  HbpYear? yearOf(int year) =>
      years.where((y) => y.year == year).firstOrNull;
}

/// Works through every repayment year up to today. A CRA figure for a year
/// replaces the estimate for that year and later years carry on from it.
HbpSummary computeHbp(
  HbpPlan plan,
  List<HbpRepayment> repayments,
  DateTime today,
) {
  final first = plan.firstRepaymentOverride ??
      hbpFirstRepaymentYear(plan.withdrawalYear);
  final last = first + hbpRepaymentYears - 1;
  final mine = repayments.where((r) => r.planId == plan.id).toList();
  int repaidIn(int y) =>
      mine.where((r) => r.year == y).fold(0, (s, r) => s + r.amountCents);
  // Repaid before the first required year simply lowers what is owed.
  final early = mine
      .where((r) => r.year < first)
      .fold<int>(0, (s, r) => s + r.amountCents);

  var balance = plan.withdrawalCents - early;
  if (balance < 0) balance = 0;
  final years = <HbpYear>[];
  var included = 0;
  var totalRepaid = early;
  final thisYear = today.year;
  final stop = thisYear < last ? thisYear : last;
  for (var y = first; y <= stop; y++) {
    final cra = plan.craYear == y && plan.craBalanceCents != null;
    if (cra) balance = plan.craBalanceCents!;
    final left = last - y + 1;
    var minimum = plan.craYear == y && plan.craMinimumCents != null
        ? plan.craMinimumCents!
        : (balance + left - 1) ~/ left;
    if (minimum > balance) minimum = balance;
    var repaid = repaidIn(y);
    if (repaid > balance) repaid = balance;
    final closed = today.isAfter(hbpDeadline(y));
    final shortfall = closed && minimum > repaid ? minimum - repaid : 0;
    final year = HbpYear(
      year: y,
      openingCents: balance,
      minimumCents: minimum,
      repaidCents: repaid,
      closed: closed,
      shortfallCents: shortfall,
      fromCra: cra,
    );
    years.add(year);
    included += shortfall;
    totalRepaid += repaid;
    balance = year.closingCents;
  }
  // Years after the first still count toward the total even when the plan
  // has not reached them yet (repaid in advance is already in `early`).
  var next = 0;
  if (thisYear < last && balance > 0) {
    final from = thisYear < first ? first : thisYear + 1;
    final left = last - from + 1;
    if (left > 0) next = (balance + left - 1) ~/ left;
  }
  return HbpSummary(
    plan: plan,
    firstYear: first,
    lastYear: last,
    years: years,
    outstandingCents: balance,
    totalRepaidCents: totalRepaid,
    incomeInclusionCents: included,
    nextMinimumCents: next,
  );
}

/// What to set aside each month to meet this year's remaining requirement
/// by the deadline. This is savings planning, not a repayment.
int hbpMonthlySavingsTarget(HbpYear year, DateTime today) {
  if (year.remainingRequiredCents == 0) return 0;
  final deadline = hbpDeadline(year.year);
  var months =
      (deadline.year - today.year) * 12 + deadline.month - today.month;
  if (months < 1) months = 1;
  return (year.remainingRequiredCents + months - 1) ~/ months;
}
