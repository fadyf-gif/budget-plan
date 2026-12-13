/// What-if comparisons across cash flow, emergency savings and the three core
/// commitments. Nothing here changes stored records.
library;

import 'dart:math' as math;

import '../data/models.dart';
import 'mortgage.dart';
import 'payroll.dart';
import 'planning.dart';
import 'portfolio.dart';
import 'resp.dart';
import 'retirement.dart';

class Change {
  const Change({
    this.investMonthlyCents = 0,
    this.respMonthlyCents = 0,
    this.mortgageMonthlyCents = 0,
    this.newPaymentMonthlyCents = 0,
    this.retireDelayYears = 0,
    this.salaryChangePct = 0,
    this.loseIncomeOfMember,
    this.returnDeltaBps = 0,
    this.renewalRateDeltaBps = 0,
    this.expenseChangePct = 0,
    this.oneOffCents = 0,
  });

  final int investMonthlyCents;
  final int respMonthlyCents;
  final int mortgageMonthlyCents;

  /// For example the payment on a new vehicle.
  final int newPaymentMonthlyCents;
  final int retireDelayYears;
  final int salaryChangePct;
  final int? loseIncomeOfMember;
  final int returnDeltaBps;

  /// Applied to the mortgage from its renewal date.
  final int renewalRateDeltaBps;
  final int expenseChangePct;
  final int oneOffCents;
}

class Outcome {
  const Outcome({
    required this.netMonthlyCents,
    required this.surplusMonthlyCents,
    required this.emergencyTenths,
    required this.mortgagePayoffMonths,
    required this.mortgageInterestCents,
    required this.retirementMonthlyCents,
    required this.retirementTargetCents,
    required this.atRetirementCents,
    required this.education,
  });

  final int netMonthlyCents;

  /// Left after expenses and planned saving.
  final int surplusMonthlyCents;
  final int emergencyTenths;
  final int? mortgagePayoffMonths;
  final int? mortgageInterestCents;
  final int? retirementMonthlyCents;
  final int? retirementTargetCents;
  final int? atRetirementCents;

  /// Child name and projected RESP value when studies start.
  final List<(String, int)> education;
}

/// Change in yearly take-home pay from a salary change or a lost income.
int _payChange(Planning p, Change c) {
  var total = 0;
  for (final pay in p.pays) {
    final net = pay.netCents;
    if (net == null) continue;
    if (c.loseIncomeOfMember == pay.member.id) {
      total -= net;
      continue;
    }
    final input = pay.input;
    if (c.salaryChangePct == 0 || input == null) continue;
    final raised = PayInput(
      employmentCents:
          input.employmentCents * (100 + c.salaryChangePct) ~/ 100,
      otherTaxableCents: input.otherTaxableCents,
      payrollRrspCents: input.payrollRrspCents,
      pretaxDeductionsCents: input.pretaxDeductionsCents,
      aftertaxDeductionsCents: input.aftertaxDeductionsCents,
    );
    total += PayrollEngine.calculate(raised, year: p.year).netCents -
        PayrollEngine.calculate(input, year: p.year).netCents;
  }
  return total;
}

Outcome simulate(Planning p, Change c) {
  final net = p.netMonthly + _payChange(p, c) ~/ 12;
  final spending = p.spending.totalCents * (100 + c.expenseChangePct) ~/ 100 +
      c.newPaymentMonthlyCents;
  final core = p.spending.coreCents * (100 + c.expenseChangePct) ~/ 100 +
      c.newPaymentMonthlyCents;
  final surplus = net -
      spending -
      p.flow.savingsCents -
      c.investMonthlyCents -
      c.respMonthlyCents -
      c.mortgageMonthlyCents;
  final liquid = p.liquidCents - c.oneOffCents;
  final emergency =
      core <= 0 ? 0 : (math.max(0, liquid) * 10 ~/ core).clamp(0, 999);

  int? payoff;
  int? interest;
  var mortgageAnnual = 0;
  var mortgageMonths = 0;
  for (final view in p.mortgages) {
    final m = view.mortgage;
    final renewal = m.renewalDate;
    final after = renewal == null
        ? 0
        : math.max(0,
            (renewal.year - p.today.year) * 12 + renewal.month - p.today.month);
    final result = mortgageResult(
      m,
      view.balanceCents,
      extraCents: m.extraCents + c.mortgageMonthlyCents,
      renewalAfterMonths: c.renewalRateDeltaBps == 0 ? null : after,
      renewalRateBps: c.renewalRateDeltaBps == 0
          ? null
          : math.max(0, m.rateBps + c.renewalRateDeltaBps),
    );
    payoff = math.max(payoff ?? 0, result.months);
    interest = (interest ?? 0) + result.totalInterestCents;
    mortgageMonths = math.max(mortgageMonths, result.months);
    mortgageAnnual += view.monthlyCents * 12 + c.mortgageMonthlyCents * 12;
  }

  int? monthly;
  int? target;
  int? atRetirement;
  final base = p.retirement;
  if (base != null) {
    final working =
        base.people.where((r) => r.retireAge > r.age).length;
    // A shortfall in monthly cash flow comes out of saving first.
    final cut = math.min(0, surplus);
    final saving = c.investMonthlyCents + cut;
    final spareOneOff = math.max(0, c.oneOffCents - p.liquidCents);
    final input = base.copyWith(
      nominalReturnBps: base.nominalReturnBps + c.returnDeltaBps,
      spendingMonthlyCents:
          base.spendingMonthlyCents * (100 + c.expenseChangePct) ~/ 100,
      otherSavingsCents:
          math.max(0, base.otherSavingsCents - spareOneOff),
      people: [
        for (final r in base.people)
          r.copyWith(
            retireAge: r.retireAge + c.retireDelayYears,
            monthlySavingCents: math.max(
                0,
                r.monthlySavingCents +
                    (working == 0 || r.retireAge <= r.age
                        ? 0
                        : saving ~/ working)),
          ),
      ],
    );
    final withMortgage = RetirementInput(
      year: input.year,
      people: input.people,
      rrspCents: input.rrspCents,
      otherSavingsCents: input.otherSavingsCents,
      spendingMonthlyCents: input.spendingMonthlyCents,
      nominalReturnBps: input.nominalReturnBps,
      inflation: input.inflation,
      planToAge: input.planToAge,
      mortgageAnnualCents: mortgageAnnual,
      mortgageYears: (mortgageMonths / 12).ceil(),
      savingRrspShare: input.savingRrspShare,
    );
    final result = projectRetirement(withMortgage);
    monthly = result.sustainableMonthlyCents;
    target = result.targetMonthlyCents;
    atRetirement = result.atRetirementCents;
  }

  final education = <(String, int)>[
    for (final Child child in p.children)
      (
        child.member.name,
        projectEducation(
          birthYear: child.status.birthYear,
          year: p.year,
          balanceCents: child.balanceCents,
          yearlyContributionCents: child.yearlyContributionCents +
              c.respMonthlyCents * 12 ~/ p.children.length,
          status: child.status,
          startYear: child.member.eduStartYear,
          studyYears: child.member.eduYears,
          scenario: c.returnDeltaBps < 0
              ? Scenario.conservative
              : Scenario.base,
        ).savingsCents
      ),
  ];

  return Outcome(
    netMonthlyCents: net,
    surplusMonthlyCents: surplus,
    emergencyTenths: emergency,
    mortgagePayoffMonths: payoff,
    mortgageInterestCents: interest,
    retirementMonthlyCents: monthly,
    retirementTargetCents: target,
    atRetirementCents: atRetirement,
    education: education,
  );
}

/// Ready-made questions.
List<(String, Change)> presetChanges(Planning p) {
  Member? top;
  var best = 0;
  for (final pay in p.pays) {
    if ((pay.netCents ?? 0) > best) {
      best = pay.netCents!;
      top = pay.member;
    }
  }
  return [
    ('Invest \$500 more a month', const Change(investMonthlyCents: 50000)),
    if (p.children.isNotEmpty)
      ('Add \$200 a month to the RESP', const Change(respMonthlyCents: 20000)),
    if (p.mortgages.isNotEmpty)
      ('Pay \$300 a month extra on the mortgage',
          const Change(mortgageMonthlyCents: 30000)),
    ('New vehicle at \$650 a month',
        const Change(newPaymentMonthlyCents: 65000)),
    ('Retire 3 years later', const Change(retireDelayYears: 3)),
    ('5% salary increase', const Change(salaryChangePct: 5)),
    if (top != null && p.pays.length > 1)
      ('${top.name}\'s income stops', Change(loseIncomeOfMember: top.id)),
    ('Investment returns 2 points lower', const Change(returnDeltaBps: -200)),
    if (p.mortgages.isNotEmpty)
      ('Mortgage renews 2 points higher',
          const Change(renewalRateDeltaBps: 200)),
    ('Living costs 10% higher', const Change(expenseChangePct: 10)),
    ('\$15,000 unexpected expense', const Change(oneOffCents: 1500000)),
  ];
}
