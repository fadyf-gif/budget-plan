/// Health measures, recommendations, warnings and the next-dollar ranking.
/// Every recommendation carries the numbers, rule and sources behind it.
library;

import 'dart:math' as math;

import '../core/money.dart';
import '../data/models.dart';
import 'allocation.dart';
import 'mortgage.dart';
import 'planning.dart';
import 'portfolio.dart';
import 'protection.dart';
import 'registered_room.dart';
import 'rules.dart';

enum Severity {
  urgent('Act now'),
  important('Important'),
  consider('Worth considering');

  const Severity(this.label);
  final String label;
}

enum Confidence {
  high('High'),
  medium('Medium'),
  low('Low');

  const Confidence(this.label);
  final String label;
}

class Recommendation {
  const Recommendation({
    required this.id,
    required this.severity,
    required this.title,
    required this.why,
    required this.when,
    required this.impact,
    required this.ifNot,
    required this.principle,
    required this.confidence,
    this.amountCents,
    this.amountNote = '',
    this.calculation = const [],
    this.sources = const [],
    this.assumptions = const [],
    this.limitations = const [],
    this.missing = const [],
  });

  final String id;
  final Severity severity;

  /// What to do.
  final String title;
  final String why;
  final int? amountCents;
  final String amountNote;
  final String when;
  final String impact;
  final String ifNot;
  final String principle;
  final List<String> calculation;

  /// Identifiers in the reference library.
  final List<String> sources;
  final List<String> assumptions;
  final List<String> limitations;
  final List<String> missing;
  final Confidence confidence;
}

class Warning {
  const Warning(this.title, this.detail, this.action);
  final String title;
  final String detail;
  final String action;
}

class Metric {
  const Metric(this.label, this.value, this.explanation, {this.formula});
  final String label;
  final String value;
  final String explanation;
  final String? formula;
}

String _money(int cents) => formatMoney(cents, showCents: false);
String _pct(int bps) => '${(bps / 100).toStringAsFixed(1)}%';
String _months(int tenths) => '${(tenths / 10).toStringAsFixed(1)} months';

/// XEQT unless the household's risk answers call for less in shares.
String _investment(Planning p) => switch (p.risk.suitable) {
      RiskLevel.low => Holding.fixed.label,
      RiskLevel.medium => Holding.balanced.label,
      _ => Holding.xeqt.label,
    };

List<Metric> healthMetrics(Planning p) {
  final d = p.data;
  final net = p.netMonthly;
  final gross = p.flow.grossMonthlyCents;
  final payroll = p.flow.payrollSavingsCents;
  final saved = p.flow.savingsCents + payroll;
  final totalDebt = p.debts.fold<int>(0, (s, x) => s + x.balanceCents);
  final service = p.spending.mortgageCents + p.spending.debtCents;
  final investments = d.openAccounts
      .where((a) => a.kind.isInvestment)
      .fold<int>(0, (s, a) => s + d.balanceOf(a));
  const notYet = 'Not known yet';
  final income = p.flow.incomeComplete && net > 0;

  final result = <Metric>[
    Metric('Take-home pay', income ? '${_money(net)} a month' : notYet,
        'Gross household income is ${_money(gross)} a month before tax.'),
    Metric('Expenses', '${_money(p.spending.totalCents)} a month',
        'Bills, debt payments, mortgage and everyday estimates.'),
    Metric(
        'Surplus',
        income ? '${_money(net - p.spending.totalCents)} a month' : notYet,
        income && net - p.spending.totalCents < 0
            ? 'Spending is above income; the difference has to come from savings or debt.'
            : 'What is left to save and invest.',
        formula: 'take-home pay − expenses'),
    Metric(
        'Savings rate',
        income
            ? _pct((saved * 10000 / (net + payroll)).round())
            : notYet,
        'Share of pay you currently plan to save, including saving taken from pay.',
        formula: '(planned saving + payroll saving) ÷ (take-home + payroll saving)'),
    Metric(
        'Debt to income',
        gross > 0 ? _pct((totalDebt * 10000 / (gross * 12)).round()) : notYet,
        'All debts, including the mortgage, compared with one year of gross income.',
        formula: 'total debt ÷ gross yearly income'),
    Metric(
        'Debt payments',
        gross > 0 ? _pct((service * 10000 / gross).round()) : notYet,
        'Share of gross income going to mortgage and debt payments.',
        formula: '(mortgage + debt payments) ÷ gross income'),
    Metric('Net worth', _money(d.netWorthCents()),
        'Everything you own less everything you owe.',
        formula: 'assets − liabilities'),
    Metric('Cash on hand', _money(p.liquidCents),
        'Chequing, savings and cash: available without selling investments.'),
    Metric(
        'Emergency cover',
        p.spending.coreCents > 0 ? _months(p.emergencyMonthsTenths) : notYet,
        'Target ${p.emergencyTargetMonths} months (${_money(p.emergencyTargetCents)}).',
        formula: 'cash ÷ monthly core expenses'),
    Metric('Investments', _money(investments),
        'Registered and non-registered investment accounts.'),
  ];

  final projection = p.projection;
  if (projection != null) {
    final ratio = projection.targetMonthlyCents <= 0
        ? 0
        : projection.sustainableMonthlyCents * 100 ~/
            projection.targetMonthlyCents;
    result.add(Metric('Retirement progress', '$ratio% of target',
        '${projection.status}: about ${_money(projection.sustainableMonthlyCents)} a month against a target of ${_money(projection.targetMonthlyCents)}, in today\'s dollars.',
        formula: 'sustainable spending ÷ target spending'));
  } else {
    result.add(const Metric('Retirement progress', 'Not known yet',
        'Add birth years and spending to project retirement.'));
  }
  if (p.children.isNotEmpty) {
    final grants =
        p.children.fold<int>(0, (s, c) => s + c.status.grantsCents);
    final unused =
        p.children.fold<int>(0, (s, c) => s + c.status.unusedRoomCents);
    result.add(Metric('Education grants', _money(grants),
        '${_money(unused)} of grant room not yet used across ${p.children.length} ${p.children.length == 1 ? 'child' : 'children'}.'));
  }
  for (final view in p.mortgages) {
    final original = view.mortgage.originalCents;
    result.add(Metric(
        'Mortgage progress',
        original == null || original <= 0
            ? '${_money(view.balanceCents)} owing'
            : '${math.max(0, 100 - view.balanceCents * 100 ~/ original)}% repaid',
        'Paid off in about ${(view.result.months / 12).toStringAsFixed(1)} years at the current payment.'));
  }
  return result;
}

List<Recommendation> recommendations(Planning p, [Allocation? allocation]) {
  final plan = allocation ?? p.allocation;
  final year = p.year;
  final result = <Recommendation>[];
  final core = p.spending.coreCents;

  // Money a family with young children is probably already receiving, that
  // the plan would otherwise be blind to.
  final ccb = p.ccbEstimate;
  if (ccb != null && ccb.annualCents > 0 && p.ccbRecordedAnnualCents == 0) {
    result.add(Recommendation(
      id: 'ccb-unrecorded',
      severity: Severity.important,
      title: 'Record your Canada Child Benefit',
      why: 'You have ${ccb.children} '
          '${ccb.children == 1 ? 'child' : 'children'} under 18 recorded but '
          'no child benefit, so every figure in this plan is short by '
          'whatever CRA actually pays you.',
      when: 'Next time you have your CRA notice to hand.',
      amountCents: ccb.monthlyCents,
      amountNote: 'a month, estimated',
      impact: 'About ${_money(ccb.annualCents)} a year, tax free, that your '
          'cash flow and savings plans are not counting.',
      ifNot: 'Surplus, goal funding and retirement saving all look smaller '
          'than they are.',
      principle: 'Plan with the money you actually receive.',
      calculation: [
        'Maximum for your children: ${_money(ccb.maximumCents)} a year',
        if (ccb.reductionCents > 0)
          'Less ${_money(ccb.reductionCents)} for family net income',
        'Estimated: ${_money(ccb.annualCents)} a year',
      ],
      assumptions: ccb.notes,
      limitations: const [
        'An estimate from your records, not a figure from CRA. Enter the '
            'amount on your benefit notice instead of relying on it.',
      ],
      missing: p.familyNetIncomeCents == null
          ? const ['Family net income, which decides how much is paid']
          : const [],
      confidence:
          p.familyNetIncomeCents == null ? Confidence.low : Confidence.medium,
    ));
  }

  if (plan != null && plan.shortfallCents > 0) {
    result.add(Recommendation(
      id: 'shortfall',
      severity: Severity.urgent,
      title: 'Close the monthly shortfall',
      why: 'Core costs are higher than take-home pay.',
      amountCents: plan.shortfallCents,
      amountNote: 'a month',
      when: 'Before adding any saving.',
      impact: 'Stops debt from growing each month.',
      ifNot: 'The gap is met from savings or borrowing until they run out.',
      principle: 'Cash flow comes before every other goal.',
      calculation: [
        'Core costs ${_money(core)} − take-home ${_money(p.netMonthly)} = ${_money(plan.shortfallCents)}',
      ],
      sources: const ['fp-standards'],
      confidence: Confidence.high,
    ));
  }

  if (core > 0 && p.liquidCents < p.emergencyTargetCents) {
    final starter = p.liquidCents < core;
    final monthly = plan?.amountOf(LineKind.emergency) ?? 0;
    result.add(Recommendation(
      id: 'emergency',
      severity: starter ? Severity.urgent : Severity.important,
      title: 'Build your emergency savings',
      why:
          'You hold ${_months(p.emergencyMonthsTenths)} of core expenses in cash; the target is ${p.emergencyTargetMonths}.',
      amountCents: monthly > 0 ? monthly : null,
      amountNote: monthly > 0 ? 'a month' : '',
      when: 'Starting with the next pay.',
      impact:
          'A further ${_money(p.emergencyTargetCents - p.liquidCents)} covers job loss or a large repair without borrowing.',
      ifNot:
          'A surprise cost would likely go on credit, or force selling investments at a bad time.',
      principle: 'Keep near-term money out of the market.',
      calculation: [
        'Target = ${_money(core)} × ${p.emergencyTargetMonths} = ${_money(p.emergencyTargetCents)}',
        'Gap = target − cash ${_money(p.liquidCents)} = ${_money(p.emergencyTargetCents - p.liquidCents)}',
      ],
      sources: const ['fp-standards', 'bogleheads'],
      assumptions: const ['The target length is a planning rule, not a law.'],
      confidence: Confidence.high,
    ));
  }

  for (final m in p.adults) {
    final match = p.matchFor(m);
    final missed = match.available - match.received;
    if (missed > 0) {
      result.add(Recommendation(
        id: 'match-${m.id}',
        severity: Severity.important,
        title: '${m.name}: collect the full employer match',
        why: 'Part of the match your employer offers is not being collected.',
        amountCents: match.shortfallContribution ~/ 12,
        amountNote: 'a month more from ${m.name}\'s pay',
        when: 'At the next enrolment window.',
        impact: '${_money(missed)} a year of employer money.',
        ifNot: 'The unmatched amount is normally lost for good.',
        principle: 'A match is part of pay and an immediate return.',
        calculation: [
          'Available ${_money(match.available)} − collected ${_money(match.received)} = ${_money(missed)} a year',
        ],
        sources: const ['fp-standards'],
        assumptions: const ['The match is on payroll RRSP contributions.'],
        limitations: const ['Check your plan for waiting and vesting rules.'],
        confidence: Confidence.high,
      ));
    }
  }

  for (final debt in p.debts.where((x) => x.highInterest)) {
    final rate = debt.rateBps;
    final yearly = debt.balanceCents * (rate ?? highInterestBps) ~/ 10000;
    result.add(Recommendation(
      id: 'debt-${debt.account.id}',
      severity: Severity.urgent,
      title: 'Repay ${debt.account.name} quickly',
      why: rate == null
          ? 'Credit card debt is usually expensive; the rate has not been entered.'
          : 'It charges ${_pct(rate)}, more than investments can be expected to earn.',
      amountCents: debt.balanceCents,
      amountNote: 'balance owing',
      when: 'As fast as cash flow allows, keeping a small cash cushion.',
      impact: 'Avoids about ${_money(yearly)} of interest a year.',
      ifNot: 'Interest compounds and takes money from every other goal.',
      principle: 'A certain saving at a high rate beats an uncertain return.',
      calculation: [
        '${_money(debt.balanceCents)} × ${_pct(rate ?? highInterestBps)} ≈ ${_money(yearly)} a year',
      ],
      sources: const ['fp-standards', 'bogleheads'],
      missing: rate == null ? const ['Interest rate'] : const [],
      confidence: rate == null ? Confidence.medium : Confidence.high,
    ));
  }

  for (final child in p.children) {
    final s = child.status;
    if (s.recommendedCents > 0 && s.potentialBasicCents > 0) {
      final lastChance = s.age >= 15;
      result.add(Recommendation(
        id: 'resp-${child.member.id}',
        severity: lastChance ? Severity.urgent : Severity.important,
        title: 'RESP for ${child.member.name}: collect this year\'s grant',
        why: s.shortYears.isEmpty
            ? 'A contribution this year earns a 20% government grant.'
            : 'Earlier years left grant room unused; one extra year can be caught up each year.',
        amountCents: s.recommendedCents,
        amountNote: 'before December 31, $year',
        when: 'By December 31, $year.',
        impact:
            '${_money(s.potentialBasicCents)} basic grant${s.potentialAdditionalCents > 0 ? ' plus about ${_money(s.potentialAdditionalCents)} additional grant' : ''}.',
        ifNot: s.lostCents > 0 || s.age >= 14
            ? 'Some grant may be lost for good as the child nears 17.'
            : 'The room carries forward, but only about two years of grant can be collected at once.',
        principle: 'Take matching grants before unmatched investing.',
        calculation: [
          'Grant room available: ${_money(s.unusedRoomCents)}',
          '${_money(s.recommendedCents)} × 20% = ${_money(s.potentialBasicCents)} (yearly maximum \$1,000 with carry-forward)',
        ],
        sources: const ['cesg'],
        assumptions: const ['The child stays eligible and resident in Canada.'],
        limitations: const [
          'Room is worked out from the history you entered; confirm it with your RESP provider or Service Canada.',
        ],
        missing: s.verified
            ? const []
            : ['History for ${s.missingYears.join(', ')}'],
        confidence: s.verified ? Confidence.high : Confidence.low,
      ));
    }
    if (s.clbMayApply == true) {
      result.add(Recommendation(
        id: 'clb-${child.member.id}',
        severity: Severity.important,
        title: 'Ask about the Canada Learning Bond for ${child.member.name}',
        why: 'Family income appears to be within the limit.',
        amountCents: null,
        when: 'At your next visit with the RESP provider.',
        impact:
            'Up to \$2,000 over childhood, with no contribution required from you.',
        ifNot: 'Bond money that could be in the plan stays unclaimed.',
        principle: 'Claim entitlements that cost nothing.',
        sources: const ['clb'],
        limitations: const ['Service Canada decides eligibility.'],
        confidence: Confidence.medium,
      ));
    }
  }

  final r = p.retirement;
  if (r != null) {
    final projection = p.projection!;
    final extra = p.extraForRetirement;
    final behind = projection.depletedYear != null;
    result.add(Recommendation(
      id: 'retirement',
      severity: behind ? Severity.important : Severity.consider,
      title: behind
          ? 'Increase retirement saving or adjust the plan'
          : 'Keep your retirement saving on course',
      why: behind
          ? 'At the current rate, savings run short in ${projection.depletedYear}.'
          : 'The projection meets your target on these assumptions.',
      amountCents: behind ? extra : null,
      amountNote: behind && extra != null ? 'more a month' : '',
      when: 'Review every year.',
      impact:
          'About ${_money(projection.sustainableMonthlyCents)} a month of retirement spending against ${_money(projection.targetMonthlyCents)} wanted.',
      ifNot: behind
          ? 'You would need to retire later, spend less or rely on home equity.'
          : 'Drifting from the saving rate would open a gap.',
      principle: 'Plan on conservative assumptions and revisit them yearly.',
      calculation: [
        'Savings at retirement (today\'s dollars): ${_money(projection.atRetirementCents)}',
        'CPP, OAS and pension: ${_money(projection.guaranteedMonthlyCents)} a month',
        'Sustainable spending to age ${r.planToAge}: ${_money(projection.sustainableMonthlyCents)} a month',
      ],
      sources: const ['pag', 'cpp', 'oas'],
      assumptions: p.assumptions
          .where((a) => a.contains('etirement') || a.startsWith('Inflation'))
          .toList(),
      limitations: const [
        'Returns arrive unevenly; the order of good and bad years matters and is not simulated.',
      ],
      missing: p.missing
          .where((m) => m.startsWith('CPP') || m.startsWith('Years of'))
          .toList(),
      confidence: p.missing.any((m) => m.startsWith('CPP'))
          ? Confidence.low
          : Confidence.medium,
    ));
  }

  for (final pay in p.pays) {
    final m = pay.member;
    final input = pay.input;
    final position = p.rrsp(m);
    if (input == null || pay.estimate == null) continue;
    if (position == null) {
      continue;
    }
    final marginal = marginalRateBps(input, year);
    // Money owed to a shortfall, emergency savings or costly debt goes there
    // before an RRSP is considered, so the advice never conflicts.
    final blocked = result.any((r) =>
        r.id == 'shortfall' || r.id == 'emergency' || r.id.startsWith('debt-'));
    final tfsaRoom = p.tfsa(m).roomCents;
    if (!blocked && position.roomCents > 0 && marginal >= 2900) {
      final amount = math.min(
          position.roomCents,
          (plan == null ? 0 : (plan.amountOf(LineKind.invest) +
                  plan.amountOf(LineKind.unallocated) +
                  plan.amountOf(LineKind.retirement))) *
              12);
      if (amount > 0) {
        final saving = rrspSaving(input, amount, year);
        result.add(Recommendation(
          id: 'rrsp-${m.id}',
          severity: Severity.consider,
          title: '${m.name}: compare an RRSP contribution',
          why:
              'The next dollar deducted saves about ${_pct(marginal)} in tax.',
          amountCents: amount,
          amountNote: 'over the year, from money already in the plan',
          when:
              'Contributions in the first 60 days of ${year + 1} can still be deducted for $year.',
          impact:
              'About ${_money(saving)} less income tax, which you could move to a TFSA.',
          ifNot:
              'Nothing is lost: unused room carries forward, perhaps to a year with a higher rate.',
          principle:
              'RRSPs work best when the rate now is above the rate at withdrawal.',
          calculation: [
            'Tax on current income − tax after deducting ${_money(amount)} = ${_money(saving)}',
            'Room on file: ${_money(position.roomCents)}',
            if (tfsaRoom != null) 'TFSA room on file: ${_money(tfsaRoom)}',
          ],
          assumptions: const [
            'Shortfall, emergency savings and costly debt are already covered.',
            'Marginal rate is for this year only; the rate when withdrawn is unknown.',
          ],
          sources: const ['cra-rrsp', 'cra-payroll'],
          limitations: const [
            'A refund is not guaranteed; it depends on tax already withheld and your whole return.',
            'Compare with the TFSA before deciding: the money is taxed when withdrawn.',
          ],
          confidence: Confidence.medium,
        ));
      }
    }
  }

  for (final view in p.mortgages) {
    final renewal = view.mortgage.renewalDate;
    if (renewal != null) {
      final days = renewal.difference(p.today).inDays;
      if (days >= 0 && days <= 365) {
        result.add(Recommendation(
          id: 'renewal-${view.account.id}',
          severity: days <= 120 ? Severity.urgent : Severity.important,
          title: 'Prepare for your mortgage renewal',
          why: 'The term ends in $days days.',
          when: 'Start comparing offers about four months ahead.',
          impact: 'A lower rate applies to the whole remaining balance.',
          ifNot: 'An automatic renewal may not be the best rate on offer.',
          principle: 'Negotiate before renewing.',
          calculation: [
            'Balance ${_money(view.balanceCents)}: 1 point of rate is about ${_money(view.balanceCents ~/ 100)} of interest a year',
          ],
          sources: const ['fcac-prepay'],
          confidence: Confidence.high,
        ));
      }
    }
    final extra = (plan?.amountOf(LineKind.prepayment) ?? 0) +
        (plan?.amountOf(LineKind.unallocated) ?? 0);
    if (extra > 0) {
      final m = view.mortgage;
      final faster = mortgageResult(m, view.balanceCents,
          extraCents: m.extraCents +
              extra * 12 ~/ PaymentFrequency.parse(m.frequency).perYear);
      result.add(Recommendation(
        id: 'prepay-${view.account.id}',
        severity: Severity.consider,
        title: 'Decide between prepaying and investing',
        why:
            'Prepaying saves ${_pct(m.rateBps)} for certain; investing may earn about ${_pct(Holding.xeqt.netBps())} but is not guaranteed.',
        amountCents: extra,
        amountNote: 'a month is free for either',
        when: 'After emergency savings and grants are on track.',
        impact:
            'Prepaying would save about ${_money(view.result.totalInterestCents - faster.totalInterestCents)} of interest and finish ${((view.result.months - faster.months) / 12).toStringAsFixed(1)} years sooner.',
        ifNot:
            'Investing keeps the money accessible and may grow more, with risk of loss.',
        principle: 'Weigh certainty and liquidity against expected return.',
        sources: const ['interest-act', 'fcac-prepay', 'pag'],
        limitations: privilegeWarnings(m, view.balanceCents),
        confidence: Confidence.medium,
      ));
    }
  }

  final suitable = p.risk.suitable;
  final holdsXeqt = p.data.openAccounts.any((a) =>
      a.kind.isInvestment && Holding.parse(a.holding) == Holding.xeqt);
  if (holdsXeqt && suitable != null && suitable != RiskLevel.high) {
    result.add(Recommendation(
      id: 'risk',
      severity: Severity.important,
      title: 'Check that 100% shares still suits you',
      why: [
        'Your answers and finances point to ${suitable.label.toLowerCase()} risk, while XEQT is entirely shares.',
        ...p.risk.capacityReasons,
      ].join(' '),
      when: 'Before the next large contribution.',
      impact: 'Avoids being forced to sell after a fall.',
      ifNot:
          'A large drop could arrive just when the money is needed or be hard to sit through.',
      principle:
          'Capacity to take risk and need for return matter as much as willingness.',
      sources: const ['cfa-allocation', 'vanguard', 'xeqt'],
      confidence: Confidence.medium,
    ));
  }

  final needs = protectionNeeds(p);
  final gaps = needs.where((n) => n.dependants > 0 && n.lifeGapCents > 0);
  for (final n in gaps) {
    result.add(Recommendation(
      id: 'life-${n.member.id}',
      severity: Severity.important,
      title: '${n.member.name}: review life insurance',
      why: 'Others depend on this income and recorded cover is below the estimate.',
      amountCents: n.lifeGapCents,
      amountNote: 'estimated gap in cover',
      when: 'This year.',
      impact: 'Keeps the household housed and goals funded after a death.',
      ifNot: 'Survivors may have to sell the home or cut essential costs.',
      principle: 'Insure losses the household could not absorb.',
      calculation: [
        for (final (label, amount) in n.lifeLines) '$label: ${_money(amount)}',
        'Recorded cover: ${_money(n.lifeCoverCents)}',
      ],
      sources: const ['fp-standards'],
      limitations: const [
        'A rough needs estimate, not a quote. Workplace cover you have not entered is not counted.',
      ],
      confidence: Confidence.low,
    ));
  }

  if (plan != null) {
    for (final verdict in plan.goals) {
      if (verdict.verdict == Affordability.affordable) continue;
      result.add(Recommendation(
        id: 'goal-${verdict.goal.id}',
        severity: verdict.goal.essential
            ? Severity.important
            : Severity.consider,
        title: '${verdict.goal.name}: ${verdict.verdict.label.toLowerCase()}',
        why: verdict.explanation,
        amountCents: verdict.requiredMonthlyCents,
        amountNote: 'a month needed',
        when: 'Before committing to the date.',
        impact: verdict.alternatives.isEmpty
            ? 'Keeps the core commitments funded.'
            : verdict.alternatives.join(' '),
        ifNot: 'The goal will be short on its date, or other plans pay for it.',
        principle: 'Do not fund wants with expensive borrowing.',
        sources: const ['fp-standards'],
        confidence: Confidence.medium,
      ));
    }
  }

  // Most urgent first. Within a level the order above stands: it is the
  // order money should be used in, and List.sort alone is not stable.
  final order = {for (var i = 0; i < result.length; i++) result[i]: i};
  result.sort((a, b) {
    final c = a.severity.index.compareTo(b.severity.index);
    return c != 0 ? c : order[a]!.compareTo(order[b]!);
  });
  return result;
}

List<Warning> warnings(Planning p, [Allocation? allocation]) {
  final plan = allocation ?? p.allocation;
  final result = <Warning>[];
  for (final m in p.adults) {
    final rrsp = p.rrsp(m);
    if (rrsp != null && rrsp.roomCents < 0) {
      result.add(Warning(
          '${m.name}: RRSP over the limit',
          'Contributions exceed the limit by ${_money(-rrsp.roomCents)}.${rrsp.penalizedExcessCents > 0 ? ' Above the \$2,000 allowance, a 1% monthly tax applies.' : ' This is within the \$2,000 allowance but cannot be deducted yet.'}',
          'Confirm against your Notice of Assessment and withdraw or stop contributing.'));
    }
    final tfsa = p.tfsa(m);
    final room = tfsa.roomCents;
    if (room != null && room < 0) {
      result.add(Warning(
          '${m.name}: TFSA over-contribution',
          'Records show ${_money(-room)} above your room. CRA charges 1% a month on the excess.',
          'Check CRA My Account and withdraw the excess.'));
    }
  }
  for (final child in p.children) {
    final s = child.status;
    if (s.overContributed) {
      result.add(Warning(
          'RESP for ${child.member.name} is over the lifetime limit',
          'Contributions exceed ${_money(respLifetimeLimitCents)} and the excess is taxed monthly.',
          'Speak with the provider about withdrawing the excess.'));
    }
    if (s.lostCents > 0) {
      result.add(Warning(
          '${child.member.name}: some grant can no longer be collected',
          'About ${_money(s.lostCents)} of lifetime grant is out of reach before age 17 ends.',
          'Contribute the planned amounts each remaining year.'));
    }
    if (s.missingYears.isNotEmpty) {
      result.add(Warning(
          '${child.member.name}: RESP history incomplete',
          'Nothing is entered for ${s.missingYears.length} past year(s). A blank year is not proof that nothing was paid.',
          'Ask your provider for the grant statement and enter each year.'));
    }
  }
  for (final view in p.mortgages) {
    for (final text in privilegeWarnings(view.mortgage, view.balanceCents)) {
      result.add(Warning('Mortgage prepayment', text,
          'Check your mortgage agreement before paying extra.'));
    }
    if (!view.result.paidOff) {
      result.add(const Warning(
          'Mortgage is not being repaid',
          'The recorded payment does not clear the balance.',
          'Check the payment and rate, or speak with your lender.'));
    }
  }
  if (plan != null) {
    for (final conflict in plan.conflicts) {
      if (conflict.contains('straight from pay')) continue;
      result.add(Warning('Plan does not fit', conflict,
          'Review the monthly plan and choose what to delay.'));
    }
  }
  final shortGoals = p.data.goals.where((g) =>
      !g.longTerm &&
      g.targetDate != null &&
      g.targetDate!.difference(p.today).inDays < 365 * 3);
  final xeqtOnly = p.data.openAccounts.any((a) =>
      a.kind == AccountKind.investment &&
      Holding.parse(a.holding) == Holding.xeqt);
  if (shortGoals.isNotEmpty && xeqtOnly && p.liquidCents <
      shortGoals.fold<int>(0, (s, g) => s + g.savedCents)) {
    result.add(const Warning(
        'Near-term money may be in shares',
        'Savings recorded for goals within three years exceed your cash.',
        'Keep that money in cash or a short-term deposit.'));
  }
  return result;
}

class NextDollar {
  const NextDollar(this.title, this.amountCents, this.why, this.benefit);
  final String title;
  final int amountCents;
  final String why;
  final String benefit;
}

/// Ranks uses of a one-time [amountCents]. The amounts add up to it.
List<NextDollar> nextDollars(Planning p, int amountCents) {
  var left = amountCents;
  final result = <NextDollar>[];
  void add(String title, int wanted, String why, String Function(int) benefit) {
    final amount = math.min(wanted, left);
    if (amount <= 0) return;
    left -= amount;
    result.add(NextDollar(title, amount, why, benefit(amount)));
  }

  final core = p.spending.coreCents;
  add(
      'Cash cushion',
      core - p.liquidCents,
      'You have less than one month of core expenses in cash.',
      (a) => 'Raises cover to ${_months(core <= 0 ? 0 : (p.liquidCents + a) * 10 ~/ core)}.');

  final expensive = p.debts.where((d) => d.highInterest).toList()
    ..sort((a, b) => (b.rateBps ?? 0).compareTo(a.rateBps ?? 0));
  for (final d in expensive) {
    final rate = d.rateBps ?? highInterestBps;
    add(
        'Pay down ${d.account.name}',
        d.balanceCents,
        'A certain saving at ${_pct(rate)}.',
        (a) => 'About ${_money(a * rate ~/ 10000)} less interest a year.');
  }

  final cushioned = result
      .where((r) => r.title == 'Cash cushion')
      .fold<int>(0, (s, r) => s + r.amountCents);
  add(
      'Emergency savings',
      (p.emergencyTargetCents - p.liquidCents - cushioned) ~/
          (p.emergencyMonthsTenths < 20 ? 1 : 2),
      'Builds towards ${p.emergencyTargetMonths} months of core expenses.',
      (a) => 'Available without selling anything.');

  final soon = p.data.goals.where((g) =>
      !g.longTerm &&
      g.essential &&
      g.targetDate != null &&
      g.targetDate!.difference(p.today).inDays <= 365);
  for (final g in soon) {
    add('Set aside for ${g.name}', g.targetCents - g.savedCents,
        'An essential goal due within a year.', (a) => 'Kept in cash.');
  }

  for (final child in p.children) {
    add(
        'RESP for ${child.member.name}',
        child.status.recommendedCents,
        child.status.verified
            ? 'Earns the education savings grant.'
            : 'Earns the education savings grant. Confirm the missing years first.',
        (a) => 'About ${_money(a ~/ 5)} of grant added.');
  }

  MemberPayChoice? best;
  for (final pay in p.pays) {
    final input = pay.input;
    final position = p.rrsp(pay.member);
    if (input == null || pay.estimate == null || position == null) continue;
    final rate = marginalRateBps(input, p.year);
    if (position.roomCents > 0 && (best == null || rate > best.rateBps)) {
      best = MemberPayChoice(pay.member, rate, position.roomCents);
    }
  }
  final mortgageRate =
      p.mortgages.isEmpty ? 0 : p.mortgages.first.mortgage.rateBps;

  if (best != null && best.rateBps >= 2900) {
    final choice = best;
    add(
        '${choice.member.name}\'s RRSP',
        choice.roomCents,
        'Deducting saves about ${_pct(choice.rateBps)} and the money is invested for retirement.',
        (a) => 'About ${_money(a * choice.rateBps ~/ 10000)} less tax.');
  }
  if (mortgageRate >= Holding.xeqt.netBps() - 100) {
    add(
        'Mortgage prepayment',
        p.mortgages.first.balanceCents,
        'The ${_pct(mortgageRate)} saving is certain and close to what investing might earn.',
        (a) => 'About ${_money(a * mortgageRate ~/ 10000)} less interest in the first year.');
  }
  for (final m in p.adults) {
    final room = p.tfsa(m).roomCents;
    if (room == null) continue;
    add('${m.name}\'s TFSA', room,
        'Tax-free growth with withdrawals whenever needed.',
        (a) => 'Invested in ${_investment(p)}.');
  }
  add(
      'Long-term investing',
      left,
      'No higher priority is recorded. Confirm your TFSA or RRSP room first.',
      (a) => 'Invested in ${_investment(p)}; value can fall.');
  return result;
}

class MemberPayChoice {
  const MemberPayChoice(this.member, this.rateBps, this.roomCents);
  final Member member;
  final int rateBps;
  final int roomCents;
}

/// Splits an expected RRSP tax saving between TFSA, emergency savings and
/// another goal. Percentages come from settings and default to all TFSA.
class RefundPlan {
  const RefundPlan(this.member, this.savingCents, this.tfsaCents,
      this.emergencyCents, this.goalCents, this.tfsaRoomCents);
  final Member member;
  final int savingCents;
  final int tfsaCents;
  final int emergencyCents;
  final int goalCents;
  final int? tfsaRoomCents;
}

List<RefundPlan> refundPlans(Planning p) {
  final emergencyPct =
      (p.data.intSetting('refund_emergency_pct') ?? 0).clamp(0, 100);
  final goalPct =
      (p.data.intSetting('refund_goal_pct') ?? 0).clamp(0, 100 - emergencyPct);
  final result = <RefundPlan>[];
  for (final pay in p.pays) {
    final input = pay.input;
    final position = p.rrsp(pay.member);
    if (input == null || pay.estimate == null || position == null) continue;
    final claim = math.max(0, position.claimCents);
    if (claim == 0) continue;
    final saving = rrspSaving(input, claim, p.year);
    final emergency = saving * emergencyPct ~/ 100;
    final goal = saving * goalPct ~/ 100;
    var tfsa = saving - emergency - goal;
    final room = p.tfsa(pay.member).roomCents;
    // Never suggest more than the room on file.
    if (room != null) tfsa = math.min(tfsa, math.max(0, room));
    result.add(
        RefundPlan(pay.member, saving, tfsa, emergency, goal, room));
  }
  return result;
}
