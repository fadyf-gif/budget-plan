/// Goals proposed from what the household has recorded. Nothing is invented:
/// a goal appears only when a record makes it relevant, carries the figures
/// from those records, and says why it was proposed and what it assumes.
/// The household can accept, postpone, dismiss, edit and reorder every one.
library;

import 'dart:math' as math;

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'planning.dart';
import 'rules.dart';

class GoalSuggestion {
  const GoalSuggestion({
    required this.key,
    required this.name,
    required this.longTerm,
    required this.category,
    required this.targetCents,
    required this.savedCents,
    required this.priority,
    required this.rationale,
    this.plannedMonthlyCents,
    this.targetDate,
    this.linkedAccountId,
    this.linkedMemberId,
    this.assumptions = const [],
  });

  /// Stable across runs, so a goal is never created twice.
  final String key;
  final String name;
  final bool longTerm;
  final String category;
  final int targetCents;
  final int savedCents;

  /// 1 is most important. A starting point only.
  final int priority;
  final String rationale;
  final int? plannedMonthlyCents;
  final DateTime? targetDate;
  final int? linkedAccountId;
  final int? linkedMemberId;
  final List<String> assumptions;

  /// What is stored in the goal's notes.
  String get notes => [
        rationale,
        if (assumptions.isNotEmpty) 'Assumes: ${assumptions.join(' ')}',
      ].join('\n');
}

/// Capital that would pay [monthlyNeed] for good at a 4% withdrawal rate
/// (25 times the yearly amount). A rule of thumb for a starting target; the
/// Advisor's simulation tests it properly.
int capitalFor(int monthlyNeed) => monthlyNeed * 12 * 25;

List<GoalSuggestion> suggestGoals(Planning p) {
  final out = <GoalSuggestion>[];
  final data = p.data;

  // Costly debt: always first, because the rate is a certain cost.
  for (final d in p.debts.where((d) => d.highInterest && d.balanceCents > 0)) {
    out.add(GoalSuggestion(
      key: 'debt-${d.account.id}',
      name: 'Pay off ${d.account.name}',
      longTerm: false,
      category: 'Debt',
      targetCents: d.balanceCents,
      savedCents: 0,
      priority: 1,
      linkedAccountId: d.account.id,
      rationale:
          '${d.account.name} costs ${(d.rateBps ?? highInterestBps) / 100}% a year, a certain cost higher than most investments earn.',
      assumptions: const ['The rate stays the same.'],
    ));
  }

  // Any other debt with a balance: a car loan or a line of credit ends the
  // same way a mortgage does, by being paid off, and it is worth tracking as
  // a goal in its own right. This also catches a mortgage whose rate and
  // amortization have not been recorded yet, which the mortgage suggestion
  // below cannot see.
  final alreadySuggested = {
    for (final s in out) s.linkedAccountId,
    for (final m in p.mortgages) m.account.id,
  };
  for (final d in p.debts.where((d) => d.balanceCents > 0)) {
    if (alreadySuggested.contains(d.account.id)) continue;
    final isMortgage = d.account.kind == AccountKind.mortgage;
    final rate = d.rateBps;
    out.add(GoalSuggestion(
      key: 'payoff-${d.account.id}',
      name: 'Pay off ${d.account.name}',
      longTerm: isMortgage,
      category: isMortgage ? 'Mortgage' : 'Debt',
      // Measured by what has been paid off. Without the original amount
      // there is nothing to measure against, so progress starts at nothing.
      targetCents: d.balanceCents,
      savedCents: 0,
      priority: isMortgage ? 3 : 4,
      linkedAccountId: d.account.id,
      rationale: isMortgage
          ? 'Owing ${formatMoney(d.balanceCents, showCents: false)}. Record '
              'the rate and amortization on the mortgage to see when it '
              'clears and what paying extra would save.'
          : 'Owing ${formatMoney(d.balanceCents, showCents: false)}'
              '${rate == null ? '' : ' at ${rate / 100}%'}. This is reached '
              'by paying the balance down to nothing, so extra against it '
              'saves interest rather than earning a return.',
      assumptions: [
        if (rate == null)
          'No interest rate is recorded for this debt, so the cost of '
              'carrying it is not counted.',
      ],
      notes: 'Remove this suggestion if you would rather not track this debt '
          'as a goal.',
    ));
  }

  // Emergency savings, when cash is below the target.
  final core = p.spending.coreCents;
  if (core > 0 && p.liquidCents < p.emergencyTargetCents) {
    final starter = p.liquidCents < core;
    out.add(GoalSuggestion(
      key: 'emergency',
      name: 'Emergency fund',
      longTerm: false,
      category: 'Emergency',
      targetCents: p.emergencyTargetCents,
      savedCents: p.liquidCents,
      priority: starter ? 1 : 2,
      rationale:
          'Cash covers less than ${p.emergencyTargetMonths} months of core costs (${formatMoney(core, showCents: false)} a month).',
      assumptions: [
        'Target is ${p.emergencyTargetMonths} months of core costs; change it in the Advisor.',
      ],
    ));
  }

  // The mortgage, only when one is outstanding.
  for (final m in p.mortgages.where((m) => m.balanceCents > 0)) {
    final several = p.mortgages.length > 1;
    out.add(GoalSuggestion(
      key: 'mortgage-${m.account.id}',
      name: several ? 'Pay Off Mortgage (${m.account.name})' : 'Pay Off Mortgage',
      longTerm: true,
      category: 'Mortgage',
      // A mortgage is measured by what has been paid off, not by a sum to
      // accumulate: the target is the original loan and the progress is the
      // principal already repaid. Where the original was never recorded,
      // the balance stands in and progress reads as nothing yet.
      targetCents: m.mortgage.originalCents ?? m.balanceCents,
      savedCents: (m.mortgage.originalCents ?? m.balanceCents) - m.balanceCents,
      priority: 3,
      plannedMonthlyCents: m.monthlyCents,
      targetDate: addMonths(p.today, m.result.months),
      linkedAccountId: m.account.id,
      rationale:
          'Owing ${formatMoney(m.balanceCents, showCents: false)} at '
          '${m.mortgage.rateBps / 100}%. On the current payment it is clear '
          'in ${m.result.months} months. This goal is reached by paying the '
          'balance down to nothing, not by saving the amount up, so extra '
          'put against it saves interest rather than earning a return.',
      assumptions: const [
        'The rate stays the same until the term ends. Renewal rates are unknown.',
      ],
    ));
  }

  // RESP for each child, unless the household said they will not save.
  for (final c in p.children) {
    final id = c.member.id;
    final status = c.status;
    final resp = data.openAccounts
        .where((a) => a.kind == AccountKind.resp && a.beneficiaryId == id)
        .firstOrNull;
    // Contributions that would earn the full lifetime grant at 20%.
    final fullGrantContributions =
        cesgLifetimeMaxCents * 10000 ~/ cesgBasicRateBps;
    final target = math.max(0, fullGrantContributions - status.contributionsCents);
    out.add(GoalSuggestion(
      key: 'resp-$id',
      name: 'RESP for ${c.member.name}',
      longTerm: true,
      category: 'Education',
      targetCents: target,
      savedCents: resp == null ? 0 : math.max(0, data.balanceOf(resp)),
      priority: status.age >= 13 && status.unusedRoomCents > 0 ? 2 : 3,
      plannedMonthlyCents: c.yearlyContributionCents ~/ 12,
      linkedAccountId: resp?.id,
      linkedMemberId: id,
      rationale: resp == null
          ? 'No RESP is recorded for ${c.member.name}. A RESP can earn the CESG grant (20% of contributions, up to \$7,200 a child).'
          : 'RESP contributions recorded: ${formatMoney(status.contributionsCents, showCents: false)}; grants received: ${formatMoney(status.basicCents, showCents: false)}.',
      assumptions: const [
        'Grant eligibility and room must be confirmed with the RESP provider or CRA; the target is the contribution that earns the full lifetime grant, not a requirement.',
        'Remove this suggestion if you do not plan to use a RESP.',
      ],
    ));
  }

  // Retirement: one goal for each adult who is still working.
  final input = p.retirement;
  if (input != null) {
    final people = input.people;
    for (final r in people) {
      if (r.age >= r.retireAge) continue;
      final member = data.members.where((m) => m.name == r.name).firstOrNull;
      if (member == null) continue;
      final share = input.spendingMonthlyCents ~/ people.length;
      final cpp = r.cppAt65MonthlyCents == null
          ? 0
          : cppAdjustedMonthly(r.cppAt65MonthlyCents!, r.cppStartAge);
      final oas = r.oasYears == null ? 0 : oasMonthly(r.oasYears!, r.oasStartAge);
      final pension = r.pensionAnnualCents ~/ 12;
      final need = math.max(0, share - cpp - oas - pension);
      var saved = 0;
      for (final a in data.openAccounts.where((a) =>
          a.ownerId == member.id &&
          (a.kind == AccountKind.rrsp ||
              a.kind == AccountKind.rrif ||
              a.kind == AccountKind.tfsa ||
              a.kind == AccountKind.investment))) {
        saved += math.max(0, data.balanceOf(a));
      }
      final match = p.matchFor(member);
      final missed = match.available - match.received > 0;
      out.add(GoalSuggestion(
        key: 'retirement-${member.id}',
        name: people.length > 1 ? 'Retirement: ${r.name}' : 'Retirement savings',
        longTerm: true,
        category: 'Retirement',
        targetCents: capitalFor(need),
        savedCents: saved,
        priority: missed ? 2 : 3,
        plannedMonthlyCents: r.monthlySavingCents,
        targetDate: DateTime.utc(p.year + (r.retireAge - r.age), 1, 1),
        linkedMemberId: member.id,
        rationale:
            'Retiring at ${r.retireAge}, ${r.name} would need about ${formatMoney(need, showCents: false)} a month beyond ${formatMoney(cpp + oas + pension, showCents: false)} of CPP, OAS and pension.${missed ? ' An employer match is not being collected, which raises the priority.' : ''}',
        assumptions: [
          'Spending of ${formatMoney(share, showCents: false)} a month is this person\'s share of the household target, in today\'s dollars.',
          'The target is 25 times the yearly gap (a 4% rule of thumb); the Advisor\'s simulation is the better test.',
          'No employer pension is assumed unless one is entered.',
        ],
      ));
    }
  }

  // Registered room, only when the basics above are covered.
  final basicsCovered = !out.any((g) => g.priority == 1);
  if (basicsCovered) {
    for (final m in p.adults) {
      final room = p.tfsa(m).roomCents;
      if (room != null && room > 0) {
        out.add(GoalSuggestion(
          key: 'tfsa-${m.id}',
          name: 'TFSA: ${m.name}',
          longTerm: true,
          category: 'TFSA',
          targetCents: room,
          savedCents: 0,
          priority: 4,
          linkedMemberId: m.id,
          rationale:
              '${m.name} has ${formatMoney(room, showCents: false)} of TFSA room on record. Growth and withdrawals are tax-free.',
          assumptions: const ['Room is an estimate unless confirmed in CRA My Account.'],
        ));
      }
    }
  }

  out.sort((a, b) => a.priority.compareTo(b.priority));
  return out;
}
