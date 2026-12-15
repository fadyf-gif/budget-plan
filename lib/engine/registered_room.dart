/// RRSP and TFSA room, and the effect of RRSP contributions.
library;

import 'dart:math' as math;

import '../data/models.dart';
import 'payroll.dart';
import 'rules.dart';

/// Keeps the four RRSP quantities apart: the limit, contributions made,
/// deductions claimed and deductions carried forward.
class RrspPosition {
  const RrspPosition({
    required this.limitCents,
    required this.contributedCents,
    required this.undeductedCents,
    required this.claimCents,
  });

  /// Deduction limit for the year from the Notice of Assessment.
  final int limitCents;
  final int contributedCents;
  final int undeductedCents;

  /// What the person plans to deduct this year.
  final int claimCents;

  /// Room left to contribute. Contributions use room even when not deducted.
  int get roomCents => limitCents - undeductedCents - contributedCents;

  /// Deduction that stays available for later years.
  int get carryForwardCents =>
      math.max(0, undeductedCents + contributedCents - claimCents);

  /// Above the limit plus the $2,000 allowance, 1% a month is charged.
  int get penalizedExcessCents =>
      math.max(0, -roomCents - rrspExcessAllowanceCents);
}

/// Null when the deduction limit has not been entered.
RrspPosition? rrspPosition(TaxPosition? p,
    {int scheduledCents = 0, int recordedCents = 0}) {
  final limit = p?.rrspLimitCents;
  if (p == null || limit == null) return null;
  // The entered total and the records describe the same money: never added.
  final contributed = [p.rrspContributedCents, recordedCents, scheduledCents]
      .reduce(math.max);
  final available = contributed + p.rrspUndeductedCents;
  return RrspPosition(
    limitCents: limit,
    contributedCents: contributed,
    undeductedCents: p.rrspUndeductedCents,
    claimCents: p.rrspClaimCents ?? math.min(available, math.max(0, limit)),
  );
}

/// Contributions of the year before that still have to be deducted: what a
/// new year starts with. Null until that year's claim is recorded.
int? carriedInto(TaxPosition? previous, {int recordedCents = 0}) {
  final claimed = previous?.rrspDeductedCents;
  if (previous == null || claimed == null) return null;
  final contributed =
      math.max(previous.rrspContributedCents, recordedCents);
  return math.max(0, previous.rrspUndeductedCents + contributed - claimed);
}

/// This year's TFSA activity across all of one person's accounts.
({int limit, int contributed, int withdrawn}) tfsaYear(
    int year, Iterable<TfsaMove> moves) {
  int sum(bool withdrawals) => moves
      .where((m) => m.date.year == year && m.withdrawal == withdrawals)
      .fold(0, (s, m) => s + m.amountCents);
  return (
    limit: tfsaLimitFor(year),
    contributed: sum(false),
    withdrawn: sum(true),
  );
}

class TfsaRoom {
  const TfsaRoom({
    required this.roomCents,
    required this.basis,
    required this.confirmed,
  });

  /// Null when there is not enough information.
  final int? roomCents;
  final String basis;

  /// True when built from the CRA figure.
  final bool confirmed;
}

/// Room now, across all of one person's TFSAs.
TfsaRoom tfsaRoom({
  required int year,
  required Iterable<TfsaMove> moves,
  required Iterable<TaxPosition> positions,
  int? birthYear,
}) {
  int sum(int y, bool withdrawals) => moves
      .where((m) => m.date.year == y && m.withdrawal == withdrawals)
      .fold(0, (s, m) => s + m.amountCents);

  // The latest CRA figure, carried forward with recorded activity.
  TaxPosition? cra;
  for (final p in positions) {
    if (p.tfsaRoomCents != null &&
        p.year <= year &&
        (cra == null || p.year > cra.year)) {
      cra = p;
    }
  }
  if (cra != null) {
    var room = cra.tfsaRoomCents! - sum(cra.year, false);
    for (var y = cra.year + 1; y <= year; y++) {
      room += tfsaLimitFor(y) + sum(y - 1, true) - sum(y, false);
    }
    return TfsaRoom(
      roomCents: room,
      basis:
          'CRA room on January 1, ${cra.year}, adjusted for the contributions and withdrawals you recorded.',
      confirmed: true,
    );
  }
  if (birthYear != null && positions.any((p) => p.tfsaHistoryComplete)) {
    var room = 0;
    for (var y = math.max(tfsaFirstYear, birthYear + tfsaAge); y <= year; y++) {
      room += tfsaLimitFor(y) - sum(y, false) + sum(y - 1, true);
    }
    return TfsaRoom(
      roomCents: room,
      basis:
          'Annual limits since age 18, assuming Canadian residence throughout and a complete history.',
      confirmed: false,
    );
  }
  return const TfsaRoom(
    roomCents: null,
    basis:
        'Enter the CRA room figure, or confirm that your TFSA history here is complete.',
    confirmed: false,
  );
}

/// Tax saved by deducting [amount] in [year] on top of [pay].
int rrspSaving(PayInput pay, int amount, int year) =>
    PayrollEngine.taxSavingsCents(pay, amount, year: year);

/// Marginal income tax rate, in basis points, on the next $1,000 deducted.
int marginalRateBps(PayInput pay, int year) =>
    rrspSaving(pay, 100000, year) ~/ 10;

class RrspScenario {
  const RrspScenario({
    required this.contributionCents,
    required this.taxSavingCents,
    required this.taxableCents,
    required this.roomAfterCents,
    required this.tfsaFromSavingCents,
    required this.rrspAdvantageCents,
    required this.cashNeededNowCents,
  });

  final int contributionCents;
  final int taxSavingCents;
  final int taxableCents;
  final int? roomAfterCents;

  /// Part of the saving that fits in the TFSA.
  final int tfsaFromSavingCents;

  /// After-tax gain at withdrawal against putting the same cash in a TFSA.
  /// Negative when the RRSP does worse.
  final int? rrspAdvantageCents;
  final int cashNeededNowCents;
}

/// Compares contribution amounts. [retirementRateBps] is the tax rate expected
/// on withdrawal, [growth] the value multiple of one dollar by then.
List<RrspScenario> rrspScenarios({
  required PayInput pay,
  required int year,
  int? roomCents,
  int? tfsaRoomCents,
  int? retirementRateBps,
  double growth = 1,
  List<int> amounts = const [0, 200000, 500000, 1000000],
}) {
  final all = <int>{
    ...amounts.where((a) => roomCents == null || a <= math.max(0, roomCents)),
    if (roomCents != null && roomCents > 0) roomCents,
  }.toList()
    ..sort();
  return [
    for (final amount in all)
      () {
        final saving = rrspSaving(pay, amount, year);
        final result = PayrollEngine.calculate(
            PayInput(
              employmentCents: pay.employmentCents,
              otherTaxableCents: pay.otherTaxableCents,
              payrollRrspCents: pay.payrollRrspCents,
              pretaxDeductionsCents: pay.pretaxDeductionsCents + amount,
              aftertaxDeductionsCents: pay.aftertaxDeductionsCents,
            ),
            year: year);
        return RrspScenario(
          contributionCents: amount,
          taxSavingCents: saving,
          taxableCents: result.taxableCents,
          roomAfterCents: roomCents == null ? null : roomCents - amount,
          tfsaFromSavingCents: tfsaRoomCents == null
              ? 0
              : math.min(saving, math.max(0, tfsaRoomCents)),
          rrspAdvantageCents: retirementRateBps == null
              ? null
              : (growth * (saving - amount * retirementRateBps / 10000))
                  .round(),
          cashNeededNowCents: amount,
        );
      }(),
  ];
}
