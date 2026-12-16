/// The three core commitments: retirement, education and the mortgage.
library;

import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../engine/allocation.dart';
import '../../engine/mortgage.dart';
import '../../engine/planning.dart';
import '../../engine/portfolio.dart';
import '../../engine/resp.dart';
import '../../engine/resp_funding.dart';
import '../../engine/retirement.dart';
import '../../ui/adviser_editors.dart';
import '../../ui/charts.dart';
import '../../ui/editors.dart';
import '../../ui/widgets.dart';
import 'common.dart';
import 'monte_carlo_panel.dart';

class RetirementView extends StatelessWidget {
  const RetirementView(this.p, {super.key});
  final Planning p;

  @override
  Widget build(BuildContext context) {
    final input = p.retirement;
    final result = p.projection;
    final people = Panel(
      title: 'Your details',
      note: 'CPP, pensions, employer matching and retirement ages.',
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final m in p.adults)
            OutlinedButton.icon(
              onPressed: () => editAdviserProfile(context, m),
              icon: const Icon(Icons.edit_outlined),
              label: Text(m.name),
            ),
        ]),
      ),
    );
    if (input == null || result == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Panel(
              child: Missing(
                  'Add birth years for the adults, and spending or a retirement spending target.')),
          gap,
          people,
        ],
      );
    }
    final extra = p.extraForRetirement;
    final savings = [
      for (final (_, v) in result.accumulation) v,
      for (final y in result.years) y.savingsCents,
    ];
    final labels = [
      for (final (year, _) in result.accumulation) '$year',
      for (final y in result.years) '${y.year}',
    ];
    final scenarios = [
      for (final s in Scenario.values)
        (
          s.label,
          s == Scenario.base
              ? result
              : projectRetirement(input.copyWith(
                  nominalReturnBps: input.nominalReturnBps + s.shiftBps))
        ),
    ];
    RetirementResult shifted(int years) =>
        projectRetirement(input.copyWith(people: [
          for (final r in input.people)
            r.copyWith(retireAge: (r.retireAge + years).clamp(r.age, 90)),
        ]));
    List<String> row(String label, RetirementResult r) => [
          label,
          money(r.atRetirementCents),
          money(r.sustainableMonthlyCents),
          r.depletedYear == null ? 'Lasts' : 'Short in ${r.depletedYear}',
        ];
    const columns = ['Case', 'Savings at retirement', 'A month', 'Outcome'];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResponsiveGrid(minWidth: 230, maxColumns: 4, children: [
          StatCard(
              label: 'Position',
              value: result.status,
              detail:
                  'Target ${money(result.targetMonthlyCents)} a month, today\'s dollars'),
          StatCard(
              label: 'Sustainable spending',
              value: money(result.sustainableMonthlyCents),
              detail: 'A month after tax, to age ${input.planToAge}'),
          StatCard(
              label: 'Savings in ${result.retireYear}',
              value: money(result.atRetirementCents),
              detail:
                  'About ${money(result.atRetirementNominalCents)} in that year\'s dollars'),
          StatCard(
              label: 'More saving needed',
              value: extra == null ? 'See below' : money(extra),
              detail: extra == null
                  ? 'Saving alone does not close the gap; retire later or spend less.'
                  : 'A month, on top of today\'s saving'),
        ]),
        gap,
        Panel(
          title: 'Savings over time',
          note: 'Today\'s dollars. A projection, not a forecast.',
          child: savings.length < 2
              ? const Missing('Not enough years to draw.')
              : LineGraph(
                  series: [LineSeries('Savings', savings)], xLabels: labels),
        ),
        gap,
        Panel(
          title: 'How it adds up',
          child: Column(children: [
            Fact('Contributions still to come',
                money(result.contributionsCents)),
            Fact('Investment growth', money(result.investmentGrowthCents)),
            Fact('CPP a month', money(result.cppMonthlyCents)),
            Fact('OAS a month', money(result.oasMonthlyCents)),
            Fact('Pensions and CPP, OAS together',
                money(result.guaranteedMonthlyCents)),
            Fact('OAS repaid in the first year', money(result.oasRecoveryCents)),
            Fact('Average tax rate in the first year',
                rateText(result.averageTaxRateBps)),
          ]),
        ),
        gap,
        MonteCarloPanel(input: input),
        gap,
        Panel(
          title: 'Scenarios and retirement age',
          child: DataGrid(columns: columns, rows: [
            for (final (label, r) in scenarios) row(label, r),
            row('Retire 2 years earlier', shifted(-2)),
            row('Retire 2 years later', shifted(2)),
          ]),
        ),
        gap,
        Panel(
          title: 'Stress tests',
          child: DataGrid(columns: columns, rows: [
            for (final (label, r) in stressTests(input)) row(label, r),
          ]),
        ),
        gap,
        Panel(
          title: 'Fixed withdrawal rates, for comparison',
          note:
              'A month before tax in the first year. These rules of thumb ignore CPP, OAS and your time span.',
          child: Column(children: [
            for (final (label, v) in withdrawalRates(result.atRetirementCents))
              Fact(label, money(v)),
          ]),
        ),
        gap,
        people,
      ],
    );
  }
}

class EducationView extends StatelessWidget {
  const EducationView(this.p, {super.key});
  final Planning p;

  @override
  Widget build(BuildContext context) {
    if (p.children.isEmpty) {
      return Panel(
        child: Missing(
          'Add each child as a financial dependant with a birth year.',
          actionLabel: 'Add a child',
          onAction: () => editMember(context, role: MemberRole.dependant),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ..._funding(context),
        for (final c in p.children) ...[_child(context, c), gap],
      ],
    );
  }

  List<Widget> _funding(BuildContext context) => [
        for (final a in p.data.resps) ...[
          () {
            final f = respFunding(p.data, a, p.year);
            final from = p.data.account(a.fundingAccountId);
            return Panel(
              title: '${a.name}: yearly funding',
              action: TextButton(
                onPressed: () => editAccount(context, account: a),
                child: const Text('Edit plan'),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text([
                    a.familyPlan ? 'Family plan' : 'Individual plan',
                    if (f.children.isEmpty)
                      'no beneficiary chosen'
                    else
                      'for ${f.children.map((m) => m.name).join(', ')}',
                    if (from != null) 'from ${from.name}',
                  ].join(' · ')),
                  Fact('Your contributions', money(f.personalCents)),
                  Fact(
                      f.basicIsOwnFigure
                          ? 'Basic grant (your figure)'
                          : 'Basic grant (estimate)',
                      f.basicCents == null ? 'Unknown' : money(f.basicCents!)),
                  if (f.additionalCents != null)
                    Fact('Additional grant (estimate)',
                        money(f.additionalCents!)),
                  Fact('Total added a year', money(f.totalCents),
                      strong: true),
                  Text(
                      '${f.note} Grants are paid by the government on your contributions; eligibility is decided when your provider applies.',
                      style: context.text.bodySmall),
                ],
              ),
            );
          }(),
          gap,
        ],
      ];

  Widget _child(BuildContext context, Child child) {
    final s = child.status;
    final m = child.member;
    EducationProjection project(Scenario scenario) => projectEducation(
          birthYear: s.birthYear,
          year: p.year,
          balanceCents: child.balanceCents,
          yearlyContributionCents: child.yearlyContributionCents,
          status: s,
          startYear: m.eduStartYear,
          yearlyCostCents: m.eduCostCents,
          studyYears: m.eduYears,
          scenario: scenario,
        );
    return Panel(
      title: '${m.name}, ${s.age}',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(s.eligibilityNote),
          if (!m.hasSin)
            const Text(
                'No Social Insurance Number recorded. The grant needs one.'),
          if (s.clbMayApply == true)
            const Text('The Canada Learning Bond may apply; ask your provider.'),
          const SizedBox(height: 8),
          Fact('Balance', money(child.balanceCents)),
          Fact(
              'Withdrawn so far',
              money(p.data.respYears
                  .where((r) => r.memberId == m.id)
                  .fold(0, (sum, r) => sum + r.withdrawalCents))),
          Fact('Lifetime grant still available',
              money(s.remainingLifetimeCesgCents)),
          Fact('Contributions recorded', money(s.contributionsCents)),
          Fact('Basic grant', money(s.basicCents)),
          Fact('Additional grant', money(s.additionalCents)),
          Fact('Learning Bond', money(s.clbCents)),
          Fact('Unused grant room', money(s.unusedRoomCents)),
          Fact('Lifetime contribution room left',
              money(s.remainingContributionCents)),
          Fact('Add before December 31', money(s.recommendedCents),
              strong: true),
          Fact('Basic grant that earns', money(s.potentialBasicCents)),
          if (s.potentialAdditionalCents > 0)
            Fact('Additional grant that earns',
                money(s.potentialAdditionalCents)),
          const SizedBox(height: 10),
          DataGrid(
            columns: const [
              'Year', 'You paid', 'Basic', 'Additional', 'Bond', 'Room left',
            ],
            rows: [
              for (final y in s.ledger.reversed)
                [
                  '${y.year}',
                  y.recorded ? money(y.contributionCents) : 'Not entered',
                  y.recorded
                      ? '${money(y.basicCents)}${y.basicIsEstimate ? ' est.' : ''}'
                      : '—',
                  money(y.additionalCents),
                  money(y.clbCents),
                  money(y.unusedAfterCents),
                ],
            ],
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton.icon(
              onPressed: () => editRespYear(context, m,
                  year: s.missingYears.isEmpty ? p.year : s.missingYears.first),
              icon: const Icon(Icons.add),
              label: const Text('Add a year'),
            ),
            for (final record
                in p.data.respYears.where((r) => r.memberId == m.id))
              InputChip(
                label: Text('${record.year}'),
                onPressed: () => editRespYear(context, m, record: record),
                onDeleted: () => deleteRecord(context, 'resp_years', record.id,
                    '${record.year} for ${m.name}'),
              ),
            OutlinedButton(
              onPressed: () => editAdviserProfile(context, m),
              child: const Text('Study plans'),
            ),
          ]),
          const SizedBox(height: 10),
          DataGrid(
            columns: const ['Projection', 'At start', 'Cost', 'Shortfall'],
            rows: [
              for (final scenario in Scenario.values)
                () {
                  final e = project(scenario);
                  return [
                    '${scenario.label}, ${e.startYear}',
                    money(e.savingsCents),
                    e.costCents == null ? 'Not given' : money(e.costCents!),
                    e.gapCents == null ? '—' : money(e.gapCents!),
                  ];
                }(),
            ],
          ),
          Details('Assumptions', const [
            (
              'Used here',
              [
                'Today\'s planned RESP contributions continue each year.',
                'The mix moves from XEQT to safer holdings as studies approach.',
                'Cost rises with inflation. Additional grant and Bond are not projected.',
              ]
            ),
          ], sources: const ['cesg', 'clb', 'pag']),
        ],
      ),
    );
  }
}

class MortgageSection extends StatelessWidget {
  const MortgageSection(this.p, {super.key});
  final Planning p;

  @override
  Widget build(BuildContext context) {
    final debts = p.data.openAccounts
        .where((a) => a.kind == AccountKind.mortgage)
        .toList();
    if (debts.isEmpty) {
      return Panel(
        child: Missing(
          'No mortgage recorded.',
          actionLabel: 'Add a mortgage',
          onAction: () => editAccount(context, kind: AccountKind.mortgage),
        ),
      );
    }
    final waiting =
        debts.where((a) => !p.mortgages.any((v) => v.account.id == a.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final a in waiting) ...[
          Panel(
            title: a.name,
            child: Missing(
              'Add the rate and amortization to analyse this mortgage.',
              actionLabel: 'Mortgage details',
              onAction: () => editMortgage(context, a),
            ),
          ),
          gap,
        ],
        for (final view in p.mortgages) ..._mortgage(context, view),
      ],
    );
  }

  List<Widget> _mortgage(BuildContext context, MortgageView view) {
    final m = view.mortgage;
    final base = view.result;
    final balance = view.balanceCents;
    if (balance <= 0) {
      return [Panel(title: view.account.name, child: const Text('Paid off.'))];
    }
    final frequency = PaymentFrequency.parse(m.frequency);
    final payoff = DateTime(p.year, p.today.month + base.months);
    final retireYears = p.retirement?.yearsToRetirement;
    int perPayment(int monthly) => monthly * 12 ~/ frequency.perYear;
    String years(int months) => '${(months / 12).toStringAsFixed(1)} years';

    final renewal = m.renewalDate;
    final untilRenewal = renewal == null
        ? 0
        : ((renewal.year - p.year) * 12 + renewal.month - p.today.month)
            .clamp(0, m.remainingMonths);

    final monthly = [
      p.allocation?.amountOf(LineKind.prepayment) ?? 0,
      p.allocation?.amountOf(LineKind.invest) ?? 0,
      p.allocation?.amountOf(LineKind.unallocated) ?? 0,
    ].fold<int>(0, (s, v) => s + v);
    final compare = monthly > 0 ? monthly : 30000;
    final horizon = (base.months / 12).ceil().clamp(1, 10);
    final strategies = comparePrepayOrInvest(
      balanceCents: balance,
      rateBps: m.rateBps,
      remainingMonths: m.remainingMonths,
      monthlyCents: compare,
      returnBps: Holding.xeqt.netBps(),
      years: horizon,
      variable: m.variableRate,
    );
    final even = breakEvenReturnBps(
      balanceCents: balance,
      rateBps: m.rateBps,
      remainingMonths: m.remainingMonths,
      monthlyCents: compare,
      years: horizon,
      variable: m.variableRate,
    );
    final alerts = privilegeWarnings(m, balance);

    return [
      Panel(
        title: view.account.name,
        action: TextButton(
          onPressed: () => editMortgage(context, view.account),
          child: const Text('Edit details'),
        ),
        child: Column(children: [
          Fact('Balance owing', money(balance)),
          Fact('Rate', '${rateText(m.rateBps)} ${m.variableRate ? 'variable' : 'fixed'}'),
          Fact('${frequency.label} payment', exactMoney(base.paymentCents + m.extraCents)),
          Fact('Interest in the next payment', exactMoney(base.firstInterestCents)),
          Fact('Principal in the next payment',
              exactMoney(base.paymentCents + m.extraCents - base.firstInterestCents)),
          Fact('Interest still to pay', money(base.totalInterestCents)),
          Fact('Paid off',
              base.paidOff ? '${payoff.year} (${years(base.months)})' : 'Never at this payment',
              strong: true),
          if (retireYears != null)
            Fact('Owing at retirement',
                money(base.balanceAfter(retireYears, balance))),
          if (renewal != null) Fact('Term renews', '${renewal.year}-${renewal.month.toString().padLeft(2, '0')}'),
        ]),
      ),
      if (alerts.isNotEmpty) ...[
        gap,
        Panel(
          title: 'Check before prepaying',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [for (final a in alerts) Text('• $a')],
          ),
        ),
      ],
      gap,
      Panel(
        title: 'Paying extra each month',
        child: DataGrid(
          columns: const ['Extra', 'Interest saved', 'Paid off in'],
          rows: [
            for (final extra in const [10000, 30000, 50000, 100000])
              () {
                final r = mortgageResult(m, balance,
                    extraCents: m.extraCents + perPayment(extra));
                return [
                  '${money(extra)} a month',
                  money(base.totalInterestCents - r.totalInterestCents),
                  years(r.months),
                ];
              }(),
          ],
        ),
      ),
      gap,
      Panel(
        title: 'If the rate changes at renewal',
        note: renewal == null
            ? 'No renewal date is recorded, so the new rate applies from today.'
            : null,
        child: DataGrid(
          columns: const ['Rate after renewal', 'Payment', 'Interest still to pay'],
          rows: [
            for (final delta in const [-100, 0, 100, 200])
              () {
                final rate = (m.rateBps + delta).clamp(0, 3000);
                final r = mortgageResult(m, balance,
                    renewalAfterMonths: untilRenewal, renewalRateBps: rate);
                final owing = untilRenewal == 0
                    ? balance
                    : base.balanceAfter(untilRenewal ~/ 12, balance);
                final payment = requiredPayment(owing,
                    rateBps: rate,
                    months: (m.remainingMonths - untilRenewal).clamp(1, 600),
                    frequency: frequency,
                    variable: m.variableRate);
                return [
                  rateText(rate),
                  money(payment),
                  money(r.totalInterestCents),
                ];
              }(),
          ],
        ),
      ),
      gap,
      Panel(
        title: 'Prepay, invest, or both?',
        note:
            '${money(compare)} a month over $horizon years. Investing assumes ${rateText(Holding.xeqt.netBps())} a year after fees, which is not guaranteed.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DataGrid(
              columns: const ['Choice', 'Invested', 'Still owing', 'Difference'],
              rows: [
                for (final s in strategies)
                  [
                    s.label,
                    money(s.investmentCents),
                    money(s.balanceCents),
                    money(s.netCents),
                  ],
              ],
            ),
            const SizedBox(height: 8),
            Text(
                'Investing comes out ahead only if it earns more than about ${rateText(even)} a year.'),
            const Text(
                'Prepaying saves a known amount but the money is hard to get back. Investments can be sold, but can fall. Tax on investment gains outside a TFSA or RRSP would lower the invested figures.'),
          ],
        ),
      ),
      gap,
    ];
  }
}
