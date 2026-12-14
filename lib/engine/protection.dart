/// A rough needs estimate for insurance, so gaps can be discussed. It is a
/// planning rule of the app, not an insurance standard or a quote.
library;

import 'dart:math' as math;

import '../data/models.dart';
import 'planning.dart';

class ProtectionNeed {
  const ProtectionNeed({
    required this.member,
    required this.lifeNeedCents,
    required this.lifeCoverCents,
    required this.lifeLines,
    required this.disabilityNeedMonthlyCents,
    required this.disabilityCoverMonthlyCents,
    required this.criticalCoverCents,
    required this.dependants,
    required this.yearsReplaced,
  });

  final Member member;
  final int lifeNeedCents;
  final int lifeCoverCents;

  /// (label, signed amount) making up the life need.
  final List<(String, int)> lifeLines;
  final int disabilityNeedMonthlyCents;
  final int disabilityCoverMonthlyCents;
  final int criticalCoverCents;
  final int dependants;
  final int yearsReplaced;

  int get lifeGapCents => math.max(0, lifeNeedCents - lifeCoverCents);
  int get disabilityGapCents =>
      math.max(0, disabilityNeedMonthlyCents - disabilityCoverMonthlyCents);
}

/// Life cover replaces this share of take-home pay.
const incomeReplacementPct = 70;

/// Disability cover target, as a share of take-home pay.
const disabilityReplacementPct = 60;

List<ProtectionNeed> protectionNeeds(Planning p) {
  final debts = p.debts.fold<int>(0, (s, d) => s + d.balanceCents);
  var youngest = 99;
  for (final c in p.children) {
    youngest = math.min(youngest, c.status.age);
  }
  final dependants =
      p.data.members.where((m) => m.role == MemberRole.dependant).length;
  final int years =
      dependants == 0 ? 0 : math.max(5, 18 - math.min(youngest, 18));
  var education = 0;
  for (final c in p.children) {
    final yearly = c.member.eduCostCents;
    if (yearly != null) {
      education += math.max(0, yearly * c.member.eduYears - c.balanceCents);
    }
  }
  // Savings a survivor could use; registered retirement savings are excluded.
  final usable = p.data.openAccounts
      .where((a) =>
          a.kind.isCashLike ||
          a.kind == AccountKind.tfsa ||
          a.kind == AccountKind.investment)
      .fold<int>(0, (s, a) => s + math.max(0, p.data.balanceOf(a)));

  final result = <ProtectionNeed>[];
  for (final pay in p.pays) {
    final m = pay.member;
    // Benefits are not pay that a death or disability would take away.
    final net =
        pay.netCents == null ? null : pay.netCents! - pay.benefitNetCents;
    if (net == null || net <= 0) continue;
    int cover(String kind) => p.data.policies
        .where((x) =>
            x.memberId == m.id && x.kind == kind && !x.expiredOn(p.today))
        .fold(0, (s, x) => s + x.coverageCents);
    final replacement = net * incomeReplacementPct ~/ 100 * years;
    final lines = <(String, int)>[
      ('Debts, including the mortgage', debts),
      ('$years years of $incomeReplacementPct% of take-home pay', replacement),
      ('Education not yet saved', education),
      ('Less savings a survivor could use', -usable),
    ];
    final need = math.max(0, lines.fold<int>(0, (s, l) => s + l.$2));
    result.add(ProtectionNeed(
      member: m,
      lifeNeedCents: need,
      lifeCoverCents: cover('life'),
      lifeLines: lines,
      disabilityNeedMonthlyCents: net * disabilityReplacementPct ~/ 1200,
      disabilityCoverMonthlyCents: cover('disability'),
      criticalCoverCents: cover('critical'),
      dependants: dependants,
      yearsReplaced: years,
    ));
  }
  return result;
}
