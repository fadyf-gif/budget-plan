/// What the amount set aside for a short-term goal could do elsewhere, from
/// figures already recorded. Illustrations only.
library;

import 'dart:math' as math;

import '../core/money.dart';
import '../data/models.dart';
import 'household.dart';
import 'investments.dart';
import 'mortgage.dart';
import 'planning.dart';
import 'portfolio.dart';

class MortgageAlternative {
  const MortgageAlternative({
    required this.name,
    required this.appliedCents,
    required this.interestSavedCents,
    required this.monthsSooner,
    required this.privilegeNote,
  });

  final String name;

  /// The amount, or the balance owed when that is less.
  final int appliedCents;
  final int interestSavedCents;
  final int monthsSooner;
  final String privilegeNote;
}

class RetirementAlternative {
  const RetirementAlternative({
    required this.years,
    required this.whose,
    required this.returnBps,
    required this.futureCents,
    required this.todayCents,
  });

  final int years;

  /// The person whose planned retirement sets the horizon.
  final String whose;

  /// Yearly return after fees.
  final int returnBps;
  final int futureCents;

  /// [futureCents] in today's purchasing power.
  final int todayCents;
}

/// Each side is either an estimate or the reason there is none.
class Alternatives {
  const Alternatives(
      {this.mortgage,
      this.mortgageMissing,
      this.retirement,
      this.retirementMissing});

  final MortgageAlternative? mortgage;
  final String? mortgageMissing;
  final RetirementAlternative? retirement;
  final String? retirementMissing;
}

Alternatives compareAlternatives(
    HouseholdData data, int amountCents, DateTime today) {
  final (mortgage, mortgageMissing) = _mortgage(data, amountCents);
  final (retirement, retirementMissing) =
      _retirement(data, amountCents, today.year);
  return Alternatives(
      mortgage: mortgage,
      mortgageMissing: mortgageMissing,
      retirement: retirement,
      retirementMissing: retirementMissing);
}

(MortgageAlternative?, String?) _mortgage(HouseholdData data, int amount) {
  final owed = [
    for (final (account, mortgage) in data.openMortgages)
      if (data.balanceOf(account) > 0) (account, mortgage),
  ]..sort((a, b) => b.$2.rateBps.compareTo(a.$2.rateBps));
  if (owed.isEmpty) {
    final unlinked = data.openAccounts.any(
        (a) => a.kind == AccountKind.mortgage && data.balanceOf(a) > 0);
    return (
      null,
      unlinked
          ? 'The mortgage rate and amortization are not recorded yet.'
          : 'No mortgage with a balance is recorded.'
    );
  }
  final (account, m) = owed.first;
  final balance = data.balanceOf(account);
  final now = mortgageResult(m, balance);
  if (!now.paidOff) {
    return (null, 'The recorded mortgage payment does not repay the loan.');
  }
  final applied = math.min(amount, balance);
  // The payment stays the same, so the saving shows as an earlier payoff.
  final after = amortize(
    balanceCents: balance - applied,
    rateBps: m.rateBps,
    remainingMonths: m.remainingMonths,
    frequency: PaymentFrequency.parse(m.frequency),
    variable: m.variableRate,
    paymentCents: now.paymentCents,
    extraCents: m.extraCents,
    lumpCents: m.lumpCents,
  );
  final original = m.originalCents;
  final privilege = m.lumpPrivilegeBps;
  final note = original == null || privilege == null
      ? 'Check your lender\'s prepayment rules first.'
      : applied + m.lumpCents > mulDivRound(original, privilege, 10000)
          ? 'This is above your yearly lump-sum privilege and may cost a penalty.'
          : 'Within your recorded lump-sum privilege.';
  return (
    MortgageAlternative(
      name: account.name,
      appliedCents: applied,
      interestSavedCents: now.totalInterestCents - after.totalInterestCents,
      monthsSooner: now.months - after.months,
      privilegeNote: note,
    ),
    null
  );
}

(RetirementAlternative?, String?) _retirement(
    HouseholdData data, int amount, int year) {
  // The soonest planned retirement, which gives the more cautious figure.
  int? years;
  var whose = '';
  for (final member in data.members) {
    final born = member.birthYear;
    if (member.role == MemberRole.dependant || born == null) continue;
    final left = born + (member.retirementAge ?? defaultRetirementAge) - year;
    if (left >= 1 && (years == null || left < years)) {
      years = left;
      whose = member.name;
    }
  }
  if (years == null) {
    return (
      null,
      'No birth year of an adult who has yet to retire is recorded.'
    );
  }
  final horizon = math.min(years, 100);
  final rate = retirementReturn(data).bps;
  final future = project(
    startCents: amount,
    contributionCents: 0,
    contributionsPerYear: 12,
    returnBps: rate,
    years: horizon,
    inflationBps: inflationBps,
  );
  return (
    RetirementAlternative(
      years: horizon,
      whose: whose,
      returnBps: rate,
      futureCents: future.futureValueCents,
      todayCents: future.realValueCents,
    ),
    null
  );
}
