/// Education grant history, catch-up room and projections for one child.
/// Unused grant room is tracked separately from RESP contribution room.
library;

import 'dart:math' as math;

import '../data/models.dart';
import 'portfolio.dart';
import 'rules.dart';

/// Grant room a child has accumulated by the end of [year].
int cesgRoomAccrued(int birthYear, int year) {
  var total = 0;
  final last = math.min(year, birthYear + 17);
  for (var y = math.max(birthYear, 1998); y <= last; y++) {
    total += y < 2007 ? cesgAnnualRoomBefore2007Cents : cesgAnnualRoomCents;
  }
  return math.min(total, cesgLifetimeMaxCents);
}

/// Basic grant paid on [contribution] when [unused] room is available.
int basicGrantOn(int contribution, int unused) => math.max(
    0,
    math.min(contribution * cesgBasicRateBps ~/ 10000,
        math.min(unused, cesgAnnualPaymentMaxCents)));

class RespLedgerYear {
  const RespLedgerYear({
    required this.year,
    required this.recorded,
    required this.contributionCents,
    required this.basicCents,
    required this.basicIsEstimate,
    required this.additionalCents,
    required this.clbCents,
    required this.unusedAfterCents,
  });

  final int year;

  /// False when nothing has been entered for the year.
  final bool recorded;
  final int contributionCents;
  final int basicCents;
  final bool basicIsEstimate;
  final int additionalCents;
  final int clbCents;
  final int unusedAfterCents;
}

class RespPlanYear {
  const RespPlanYear(this.year, this.contributionCents, this.grantCents);
  final int year;
  final int contributionCents;
  final int grantCents;
}

enum GrantEligibility { eligible, ineligible, unknown }

class RespStatus {
  const RespStatus({
    required this.birthYear,
    required this.age,
    required this.ledger,
    required this.missingYears,
    required this.shortYears,
    required this.contributionsCents,
    required this.basicCents,
    required this.additionalCents,
    required this.clbCents,
    required this.unusedRoomCents,
    required this.thisYearContributionCents,
    required this.eligibility,
    required this.eligibilityNote,
    required this.recommendedCents,
    required this.potentialBasicCents,
    required this.additionalRateBps,
    required this.potentialAdditionalCents,
    required this.plan,
    required this.clbMayApply,
  });

  final int birthYear;
  final int age;
  final List<RespLedgerYear> ledger;

  /// Past years with nothing entered; a gap is not proof nothing was paid.
  final List<int> missingYears;

  /// Recorded past years that did not use that year's grant room.
  final List<int> shortYears;
  final int contributionsCents;
  final int basicCents;
  final int additionalCents;
  final int clbCents;
  final int unusedRoomCents;
  final int thisYearContributionCents;
  final GrantEligibility eligibility;
  final String eligibilityNote;

  /// Further contribution this year that collects the most basic grant.
  final int recommendedCents;
  final int potentialBasicCents;
  final int? additionalRateBps;
  final int potentialAdditionalCents;

  /// Contributions that collect the most grant in each remaining year.
  final List<RespPlanYear> plan;
  final bool? clbMayApply;

  bool get verified => missingYears.isEmpty;
  int get grantsCents => basicCents + additionalCents;
  int get remainingLifetimeCesgCents =>
      math.max(0, cesgLifetimeMaxCents - grantsCents);
  int get remainingContributionCents =>
      math.max(0, respLifetimeLimitCents - contributionsCents);

  /// Basic grant still reachable from this year on.
  int get reachableCents => plan.fold(0, (s, y) => s + y.grantCents);

  /// Entitlement that no contribution schedule can now collect.
  int get lostCents => math.max(0, remainingLifetimeCesgCents - reachableCents);
  bool get overContributed => contributionsCents > respLifetimeLimitCents;
}

/// Builds the status from recorded years. [openedYear] limits which earlier
/// years can hold contributions.
RespStatus respStatus({
  required int birthYear,
  required int year,
  required Iterable<RespYear> records,
  int? openedYear,
  int? familyNetIncomeCents,
  int children = 1,
}) {
  final byYear = {for (final r in records) r.year: r};
  final ledger = <RespLedgerYear>[];
  final missing = <int>[];
  final short = <int>[];
  var contributions = 0;
  var basic = 0;
  var additional = 0;
  var clb = 0;

  final first = math.max(birthYear, 1998);
  for (var y = first; y <= year; y++) {
    final r = byYear[y];
    final contribution = r?.contributionCents ?? 0;
    final extra = r?.additionalCents ?? 0;
    final unused = math.max(
        0,
        math.min(cesgRoomAccrued(birthYear, y) - basic,
            cesgLifetimeMaxCents - basic - additional));
    final estimated = r?.basicCents == null;
    final paid = r?.basicCents ??
        (y <= birthYear + 17 ? basicGrantOn(contribution, unused) : 0);
    contributions += contribution;
    basic += paid;
    additional += extra;
    clb += r?.clbCents ?? 0;
    final beforeOpening = openedYear != null && y < openedYear;
    if (r == null && y < year && !beforeOpening && y <= birthYear + 17) {
      missing.add(y);
    } else if (y < year &&
        y <= birthYear + 17 &&
        paid < math.min(cesgAnnualRoomCents, unused)) {
      short.add(y);
    }
    ledger.add(RespLedgerYear(
      year: y,
      recorded: r != null,
      contributionCents: contribution,
      basicCents: paid,
      basicIsEstimate: r != null && estimated && paid > 0,
      additionalCents: extra,
      clbCents: r?.clbCents ?? 0,
      unusedAfterCents: math.max(0, cesgRoomAccrued(birthYear, y) - basic),
    ));
  }

  final age = year - birthYear;
  final thisYear = byYear[year]?.contributionCents ?? 0;
  final thisYearGrant = ledger.isEmpty ? 0 : ledger.last.basicCents;

  var eligibility = GrantEligibility.eligible;
  var note = 'Eligible for the grant this year.';
  // At 16 and 17 the child needs earlier contributions.
  if (age > 17) {
    eligibility = GrantEligibility.ineligible;
    note = 'Grants stop after the year the child turns 17.';
  } else if (age >= 16) {
    final early = [
      for (final r in byYear.values)
        if (r.year <= birthYear + 15) r.contributionCents,
    ];
    final met = early.fold<int>(0, (s, c) => s + c) >= 200000 ||
        early.where((c) => c >= 10000).length >= 4;
    if (met) {
      note = 'Meets the age 16 and 17 condition from recorded contributions.';
    } else if (missing.any((y) => y <= birthYear + 15)) {
      eligibility = GrantEligibility.unknown;
      note =
          'At 16 and 17 the grant needs \$2,000 contributed, or \$100 in each of 4 years, before the end of the year the child turned 15. Complete the history to check.';
    } else {
      eligibility = GrantEligibility.ineligible;
      note =
          'The age 16 and 17 condition was not met by the end of the year the child turned 15.';
    }
  }

  final lifetimeLeft = math.max(0, cesgLifetimeMaxCents - basic - additional);
  final contributionLeft =
      math.max(0, respLifetimeLimitCents - contributions);

  var recommended = 0;
  var potential = 0;
  if (eligibility != GrantEligibility.ineligible) {
    final room = math.max(
        0, cesgRoomAccrued(birthYear, year) - (basic - thisYearGrant));
    final target = math.min(
        math.min(room, cesgAnnualPaymentMaxCents), lifetimeLeft + thisYearGrant);
    final needed = target * 10000 ~/ cesgBasicRateBps;
    recommended =
        math.min(math.max(0, needed - thisYear), contributionLeft);
    potential = basicGrantOn(
            thisYear + recommended, math.min(room, target)) -
        thisYearGrant;
    potential = math.max(0, potential);
  }

  final rate = familyNetIncomeCents == null
      ? null
      : additionalCesgRateBps(familyNetIncomeCents, year);
  var additionalPotential = 0;
  if (rate != null && eligibility == GrantEligibility.eligible) {
    final already = byYear[year]?.additionalCents ?? 0;
    final base = math.min(thisYear + recommended, cesgAdditionalOnCents);
    additionalPotential = math.max(
        0,
        math.min(base * rate ~/ 10000 - already,
            lifetimeLeft - potential));
  }

  final plan = <RespPlanYear>[];
  var granted = basic - thisYearGrant;
  var paidIn = contributions - thisYear;
  if (eligibility != GrantEligibility.ineligible) {
    for (var y = year; y <= birthYear + 17; y++) {
      final room = math.max(0, cesgRoomAccrued(birthYear, y) - granted);
      final grant = math.min(
          math.min(room, cesgAnnualPaymentMaxCents),
          math.max(0, cesgLifetimeMaxCents - granted - additional));
      if (grant <= 0) continue;
      var contribution = grant * 10000 ~/ cesgBasicRateBps;
      contribution =
          math.min(contribution, math.max(0, respLifetimeLimitCents - paidIn));
      if (contribution <= 0) break;
      final earned = contribution * cesgBasicRateBps ~/ 10000;
      granted += earned;
      paidIn += contribution;
      plan.add(RespPlanYear(y, contribution, earned));
    }
  }

  bool? clbMay;
  if (birthYear >= clbFirstBirthYear && age <= 15) {
    if (familyNetIncomeCents != null) {
      final limit = clbThresholdByChildren[children] ?? clbIncomeThresholdCents;
      clbMay = familyNetIncomeCents <= limit &&
          clb < clbLifetimeMaxCents;
    }
  } else {
    clbMay = false;
  }

  return RespStatus(
    birthYear: birthYear,
    age: age,
    ledger: ledger,
    missingYears: missing,
    shortYears: short,
    contributionsCents: contributions,
    basicCents: basic,
    additionalCents: additional,
    clbCents: clb,
    unusedRoomCents: math.max(
        0,
        math.min(cesgRoomAccrued(birthYear, year) - basic,
            cesgLifetimeMaxCents - basic - additional)),
    thisYearContributionCents: thisYear,
    eligibility: eligibility,
    eligibilityNote: note,
    recommendedCents: recommended,
    potentialBasicCents: potential,
    additionalRateBps: rate,
    potentialAdditionalCents: additionalPotential,
    plan: plan,
    clbMayApply: clbMay,
  );
}

class EducationProjection {
  const EducationProjection({
    required this.startYear,
    required this.savingsCents,
    required this.costCents,
    required this.grantsCents,
    required this.contributionsCents,
  });

  final int startYear;

  /// Projected RESP value when studies start.
  final int savingsCents;

  /// Total cost in that year's dollars, or null when no estimate was given.
  final int? costCents;
  final int grantsCents;
  final int contributionsCents;

  int? get gapCents =>
      costCents == null ? null : math.max(0, costCents! - savingsCents);
}

/// Grows the current balance with [yearlyContributionCents] and the basic
/// grant it earns. The mix becomes more cautious as studies approach.
EducationProjection projectEducation({
  required int birthYear,
  required int year,
  required int balanceCents,
  required int yearlyContributionCents,
  required RespStatus status,
  int? startYear,
  int? yearlyCostCents,
  int studyYears = 4,
  Scenario scenario = Scenario.base,
}) {
  final start = math.max(year, startYear ?? birthYear + 18);
  var value = balanceCents.toDouble();
  var grants = 0;
  var paid = 0;
  var granted = status.basicCents;
  var total = status.contributionsCents;
  for (var y = year; y < start; y++) {
    final left = start - y;
    final holding = left > 10
        ? Holding.xeqt
        : left > 5
            ? Holding.balanced
            : left > 2
                ? Holding.fixed
                : Holding.cash;
    value *= 1 + holding.netBps(scenario) / 10000;
    var contribution = math.min(
        yearlyContributionCents, math.max(0, respLifetimeLimitCents - total));
    if (y == year) {
      contribution =
          math.max(0, contribution - status.thisYearContributionCents);
    }
    var grant = 0;
    if (y <= birthYear + 17 &&
        status.eligibility != GrantEligibility.ineligible) {
      grant = basicGrantOn(contribution,
          math.max(0, cesgRoomAccrued(birthYear, y) - granted));
      grant = math.min(grant, math.max(0, cesgLifetimeMaxCents - granted));
    }
    value += contribution + grant;
    paid += contribution;
    total += contribution;
    grants += grant;
    granted += grant;
  }
  int? cost;
  if (yearlyCostCents != null) {
    cost = 0;
    for (var i = 0; i < studyYears; i++) {
      cost = cost! +
          (yearlyCostCents *
                  math.pow(1 + inflationBps / 10000, start - year + i))
              .round();
    }
  }
  return EducationProjection(
    startYear: start,
    savingsCents: value.round(),
    costCents: cost,
    grantsCents: grants,
    contributionsCents: paid,
  );
}
