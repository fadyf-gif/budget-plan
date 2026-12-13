/// Gives every dollar of take-home pay one job. Lines are filled in order from
/// a single remaining amount, so nothing can be allocated twice.
library;

import 'dart:math' as math;

import '../core/money.dart';
import '../data/models.dart';
import 'mortgage.dart';
import 'planning.dart';
import 'portfolio.dart';
import 'retirement.dart';

enum LineKind {
  essentials('Essential expenses'),
  mortgage('Mortgage'),
  debtMinimum('Debt payments'),
  discretionary('Discretionary spending'),
  emergency('Emergency savings'),
  match('Employer matching'),
  highDebt('Extra debt repayment'),
  resp('RESP'),
  retirement('Retirement investing'),
  goals('Short-term goals'),
  prepayment('Additional mortgage payment'),
  invest('Extra long-term investing'),
  unallocated('Not yet assigned');

  const LineKind(this.label);
  final String label;
}

class AllocationLine {
  const AllocationLine(this.kind, this.amountCents, this.wantedCents, this.why,
      [this.detail]);
  final LineKind kind;
  final int amountCents;

  /// What the plan would put here if money were not limited.
  final int wantedCents;
  final String why;
  final String? detail;
  int get shortCents => math.max(0, wantedCents - amountCents);
}

enum Affordability {
  affordable('Affordable without affecting core commitments'),
  withAdjustments('Affordable with adjustments'),
  onlyDelayed('Affordable only if delayed'),
  notAffordable('Not currently affordable');

  const Affordability(this.label);
  final String label;
}

class GoalVerdict {
  const GoalVerdict({
    required this.goal,
    required this.requiredMonthlyCents,
    required this.availableMonthlyCents,
    required this.verdict,
    required this.monthsAtAvailable,
    required this.explanation,
    required this.alternatives,
  });

  final Goal goal;
  final int requiredMonthlyCents;
  final int availableMonthlyCents;
  final Affordability verdict;

  /// Months to finish at the amount actually available.
  final int? monthsAtAvailable;
  final String explanation;
  final List<String> alternatives;
}

class Allocation {
  const Allocation({
    required this.incomeCents,
    required this.lines,
    required this.shortfallCents,
    required this.goals,
    required this.conflicts,
  });

  final int incomeCents;
  final List<AllocationLine> lines;

  /// Core costs not covered by take-home pay.
  final int shortfallCents;
  final List<GoalVerdict> goals;
  final List<String> conflicts;

  int amountOf(LineKind kind) =>
      lines.where((l) => l.kind == kind).fold(0, (s, l) => s + l.amountCents);
  int get totalCents => lines.fold(0, (s, l) => s + l.amountCents);
}

/// Null until take-home pay and expenses are both known.
Allocation? buildAllocation(Planning p) {
  if (!p.flow.incomeComplete ||
      p.netMonthly <= 0 ||
      p.spending.totalCents <= 0) {
    return null;
  }
  String money(int c) => formatMoney(c, showCents: false);
  final income = p.netMonthly;
  final lines = <AllocationLine>[];
  final conflicts = <String>[];
  var left = income;

  int take(LineKind kind, int wanted, String why, [String? detail]) {
    if (wanted <= 0) return 0;
    final amount = math.min(wanted, math.max(0, left));
    left -= amount;
    lines.add(AllocationLine(kind, amount, wanted, why, detail));
    return amount;
  }

  final s = p.spending;
  take(LineKind.essentials, s.essentialCents,
      'Housing costs, utilities, food, transport and children come first.');
  take(LineKind.mortgage, s.mortgageCents, 'Your contractual payment.');
  take(LineKind.debtMinimum, s.debtCents,
      'Missing a debt payment costs more than anything else here.');
  final shortfall = math.max(0, s.coreCents - income);
  take(LineKind.discretionary, math.min(s.discretionaryCents, math.max(0, left)),
      'The lifestyle spending you planned.');
  if (s.discretionaryCents > math.max(0, income - s.coreCents)) {
    conflicts.add(
        'Planned discretionary spending of ${money(s.discretionaryCents)} a month does not fit after essential costs.');
  }

  // Starter cushion before anything optional.
  final starter = s.coreCents - p.liquidCents;
  if (starter > 0) {
    take(LineKind.emergency, math.max(1, starter ~/ 3),
        'Cash is below one month of core expenses, so this is filled first.');
  }

  var matchCost = 0;
  for (final m in p.adults) {
    matchCost += p.matchFor(m).shortfallContribution;
  }
  take(LineKind.match, matchCost ~/ 12,
      'Your employer adds money to these contributions.');

  final expensive = p.debts.where((d) => d.highInterest).toList()
    ..sort((a, b) => (b.rateBps ?? 0).compareTo(a.rateBps ?? 0));
  if (expensive.isNotEmpty) {
    final total = expensive.fold<int>(0, (s, d) => s + d.balanceCents);
    take(
        LineKind.highDebt,
        total,
        'Repaying debt at this rate is a certain return higher than investments can be expected to earn.',
        expensive.map((d) => d.account.name).join(', '));
  }

  final gap = p.emergencyTargetCents -
      p.liquidCents -
      lines
          .where((l) => l.kind == LineKind.emergency)
          .fold<int>(0, (s, l) => s + l.amountCents);
  if (gap > 0) {
    take(
        LineKind.emergency,
        math.min(gap ~/ 12, math.max(0, left) ~/ 2),
        'Builds towards ${p.emergencyTargetMonths} months of core expenses over about a year, using at most half of what is left.');
  }

  // Essential, high-priority goals come before optional long-term extras.
  final verdictInputs = p.data.goals.where((g) => !g.longTerm).toList()
    ..sort((a, b) {
      if (a.essential != b.essential) return a.essential ? -1 : 1;
      return a.priority.compareTo(b.priority);
    });
  int need(Goal g) {
    final plan = p.data.planFor(g, p.today);
    if (plan != null) return plan.monthlyCents;
    final planned = g.plannedCents ?? 0;
    final perYear = g.frequency.perYear == 0 ? 12 : g.frequency.perYear;
    return planned * perYear ~/ 12;
  }

  final funded = <int, int>{};
  for (final g in verdictInputs.where((g) => g.essential && g.priority <= 2)) {
    funded[g.id] = take(LineKind.goals, need(g),
        'Essential goal, priority ${g.priority}.', g.name);
  }

  for (final child in p.children) {
    final status = child.status;
    final yearly =
        status.thisYearContributionCents + status.recommendedCents;
    if (yearly <= 0 || status.recommendedCents <= 0) continue;
    final monthsLeft = 13 - p.today.month;
    final monthly = math.max(yearly ~/ 12,
        math.min(status.recommendedCents ~/ monthsLeft, yearly ~/ 6));
    take(
        LineKind.resp,
        monthly,
        'Collects ${money(status.potentialBasicCents)} more grant this year${status.verified ? '' : ', once the history is confirmed'}.',
        child.member.name);
  }

  final retirement = p.retirement;
  if (retirement != null) {
    final payroll = p.flow.payrollSavingsCents;
    final current = retirement.people
        .fold<int>(0, (s, r) => s + r.monthlySavingCents);
    final extra = requiredExtraMonthly(retirement);
    final needed = extra == null ? current : current + extra;
    // With no shortfall, keep what is already being saved.
    final target = math.max(current, needed) - payroll;
    take(
        LineKind.retirement,
        math.max(0, target),
        extra == null || extra == 0
            ? 'Keeps your current retirement saving going.'
            : 'Your current saving plus ${money(extra)} a month needed to reach the retirement target.',
        _destination(p));
    if (payroll > 0) {
      conflicts.add(
          '${money(payroll)} a month also goes to retirement straight from pay, before the take-home shown here.');
    }
  }

  final verdicts = <GoalVerdict>[];
  for (final g in verdictInputs) {
    final required = need(g);
    final first = funded.containsKey(g.id);
    final available = first ? funded[g.id]! : math.max(0, left);
    if (!first && required > 0) {
      funded[g.id] = take(LineKind.goals, required,
          'Priority ${g.priority}${g.essential ? ', essential' : ''}.', g.name);
    }
    verdicts.add(_verdict(p, g, required, available,
        lines.where((l) => l.kind == LineKind.discretionary).fold(0, (s, l) => s + l.amountCents)));
  }

  if (left > 0) {
    final spare = left;
    final preference = p.data.settings['surplus_preference'];
    if (p.mortgages.isNotEmpty) {
      final rate = p.mortgages.first.mortgage.rateBps;
      final expected = Holding.xeqt.netBps();
      final share = switch (preference) {
        'mortgage' => 1.0,
        'invest' => 0.0,
        'split' => 0.5,
        _ => rate >= expected - 100 ? 0.5 : 0.25,
      };
      take(
          LineKind.prepayment,
          (spare * share).round(),
          preference == null
              ? 'Your mortgage rate is ${(rate / 100).toStringAsFixed(2)}% (certain saving) against an expected, uncertain ${(expected / 100).toStringAsFixed(1)}% from investing.'
              : 'Following your surplus preference.');
    }
    take(LineKind.invest, left, 'Money beyond current commitments.',
        _destination(p));
  }

  for (final line in lines) {
    if (line.shortCents > 100 && line.kind != LineKind.highDebt) {
      conflicts.add(
          '${line.kind.label}${line.detail == null ? '' : ' (${line.detail})'} is short by ${money(line.shortCents)} a month.');
    }
  }
  if (shortfall > 0) {
    conflicts.insert(0,
        'Core costs exceed take-home pay by ${money(shortfall)} a month. Nothing else can be funded until this changes.');
  }

  // Combine the two emergency instalments into one row.
  final merged = <AllocationLine>[];
  for (final line in lines) {
    final at = line.kind == LineKind.emergency
        ? merged.indexWhere((l) => l.kind == LineKind.emergency)
        : -1;
    if (at >= 0) {
      final a = merged[at];
      merged[at] = AllocationLine(a.kind, a.amountCents + line.amountCents,
          a.wantedCents + line.wantedCents, a.why, a.detail);
    } else {
      merged.add(line);
    }
  }
  final used = merged.fold<int>(0, (s, l) => s + l.amountCents);
  if (income > used) {
    merged.add(AllocationLine(LineKind.unallocated, income - used,
        income - used, 'Free to assign.'));
  }
  return Allocation(
    incomeCents: income,
    lines: merged,
    shortfallCents: shortfall,
    goals: verdicts,
    conflicts: conflicts,
  );
}

/// Where long-term money should go first: RRSP or TFSA.
String _destination(Planning p) {
  var highest = 0;
  for (final pay in p.pays) {
    final gross = pay.estimate?.taxableCents ?? 0;
    if (gross > highest) highest = gross;
  }
  return highest >= 9000000
      ? 'RRSP first at your tax bracket, then TFSA'
      : highest >= 5800000
          ? 'Split between RRSP and TFSA'
          : 'TFSA first at your tax bracket';
}

GoalVerdict _verdict(Planning p, Goal g, int required, int available,
    int discretionary) {
  String money(int c) => formatMoney(c, showCents: false);
  final remaining = math.max(0, g.targetCents - g.savedCents);
  final adjustable = discretionary ~/ 4;
  final months =
      available > 0 ? (remaining + available - 1) ~/ available : null;
  Affordability verdict;
  if (required <= available) {
    verdict = Affordability.affordable;
  } else if (required <= available + adjustable) {
    verdict = Affordability.withAdjustments;
  } else if (g.canDelay && available + adjustable > 0 &&
      remaining ~/ (available + adjustable) <= 120) {
    verdict = Affordability.onlyDelayed;
  } else {
    verdict = Affordability.notAffordable;
  }

  final alternatives = <String>[];
  var explanation = remaining == 0
      ? 'Already funded.'
      : 'Needs ${money(required)} a month; ${money(available)} is free after higher priorities.';
  final shortBy = math.max(0, required - available);
  if (shortBy > 0 && remaining > 0) {
    if (months != null && g.canDelay) {
      alternatives.add('Take about $months months at ${money(available)} a month.');
    }
    if (adjustable > 0) {
      alternatives.add(
          'Trim a quarter of discretionary spending to free ${money(adjustable)} a month.');
    }
    if (g.partialOk && required > 0) {
      alternatives.add(
          'Accept about ${money(math.min(g.targetCents, g.savedCents + available * remaining ~/ required))} by the date.');
    }
    final retirement = p.retirement;
    if (retirement != null && required > 0) {
      final count = (remaining / required).ceil();
      final diverted = math.min(shortBy * count, remaining);
      final now = projectRetirement(retirement).sustainableMonthlyCents;
      final after = projectRetirement(retirement.copyWith(
              otherSavingsCents:
                  math.max(0, retirement.otherSavingsCents - diverted)))
          .sustainableMonthlyCents;
      if (now > after) {
        explanation +=
            ' Taking the difference from retirement saving would lower retirement spending by about ${money(now - after)} a month.';
      }
    }
  }
  return GoalVerdict(
    goal: g,
    requiredMonthlyCents: required,
    availableMonthlyCents: available,
    verdict: verdict,
    monthsAtAvailable: months,
    explanation: explanation,
    alternatives: alternatives,
  );
}

/// Extra payments per month that fit within the recorded privileges.
int allowedExtraMonthly(Mortgage m, int balanceCents) {
  final original = m.originalCents;
  if (m.lumpPrivilegeBps == null || original == null) return 0;
  return mulDivRound(original, m.lumpPrivilegeBps!, 10000) ~/ 12;
}
