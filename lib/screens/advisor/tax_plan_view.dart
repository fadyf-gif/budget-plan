/// Tax planning: capital gains, marginal rates, RRIF minimums and the order
/// in which to draw down RRSP, TFSA and non-registered savings.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../engine/planning.dart';
import '../../engine/portfolio.dart';
import '../../engine/rules.dart';
import '../../engine/tax_planning.dart';
import '../../ui/scope.dart';
import '../../ui/widgets.dart';
import 'common.dart';

class TaxPlanView extends StatefulWidget {
  const TaxPlanView(this.p, {super.key});
  final Planning p;

  @override
  State<TaxPlanView> createState() => _TaxPlanViewState();
}

class _TaxPlanViewState extends State<TaxPlanView> {
  final _income = TextEditingController(text: '60000');
  final _proceeds = TextEditingController(text: '30000');
  final _cost = TextEditingController(text: '20000');
  final _loss = TextEditingController(text: '0');
  bool _oas = false;

  @override
  void dispose() {
    _income.dispose();
    _proceeds.dispose();
    _cost.dispose();
    _loss.dispose();
    super.dispose();
  }

  int _cents(TextEditingController c) => parseCents(c.text) ?? 0;

  Widget _field(TextEditingController c, String label) => SizedBox(
        width: 200,
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: label, prefixText: r'$ '),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final income = _cents(_income);
    final gain = capitalGainTax(
      otherIncomeCents: income,
      proceedsCents: _cents(_proceeds),
      costBaseCents: _cents(_cost),
      year: p.year,
      oasCents: _oas ? oasMonthlyAt65Cents * 12 : 0,
      carriedLossCents: _cents(_loss),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          title: 'Selling an investment outside a registered account',
          note:
              'Half of a capital gain is taxable and is added to the year\'s other income. Ontario 2026 rates; dividends are not included.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              _field(_income, 'Other income this year (include OAS)'),
              _field(_proceeds, 'Sale proceeds'),
              _field(_cost, 'What you paid (cost base)'),
              _field(_loss, 'Unused net capital losses'),
            ]),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('I receive Old Age Security'),
              subtitle: const Text('Checks whether the gain triggers a repayment'),
              value: _oas,
              onChanged: (v) => setState(() => _oas = v),
            ),
            Fact('Gain', money(gain.gainCents)),
            Fact('Taxable part', money(gain.taxableGainCents)),
            Fact('Tax on the gain', money(gain.taxCents), strong: true),
            if (_oas) Fact('OAS repaid because of it', money(gain.oasRecoveryCents)),
            Fact('Kept after tax', money(gain.afterTaxProceedsCents)),
            if (gain.gainCents > 0)
              Fact('Share of the gain lost to tax',
                  rateText(gain.averageRateOnGainBps)),
            if (gain.lossCarryForwardCents > 0)
              Text(
                  'A loss: ${money(gain.lossCarryForwardCents)} of net capital loss can offset gains in other years.'),
            const SizedBox(height: 4),
            Fact('Tax on your next dollar at ${money(income)}',
                rateText(marginalRateBps(income, p.year))),
          ]),
        ),
        gap,
        ..._retirement(context),
      ],
    );
  }

  List<Widget> _retirement(BuildContext context) {
    final p = widget.p;
    final input = p.retirement;
    final result = p.projection;
    if (input == null || result == null) {
      return const [
        Panel(
            child: Missing(
                'Retirement tax planning needs birth years for the adults and a retirement spending target.')),
      ];
    }
    final store = AppScope.store(context);
    final gainPct = p.data.intSetting('nonreg_gain_pct') ?? 30;

    var rrsp = 0;
    var tfsa = 0;
    var nonReg = 0;
    for (final a in p.data.openAccounts) {
      final b = math.max(0, p.data.balanceOf(a));
      if (a.kind == AccountKind.rrsp) rrsp += b;
      if (a.kind == AccountKind.tfsa) tfsa += b;
      if (a.kind == AccountKind.investment) nonReg += b;
    }
    final held = rrsp + tfsa + nonReg;
    final scale = held == 0 ? 0.0 : result.atRetirementCents / held;
    final real = ((realReturn(input.nominalReturnBps, input.inflation)) * 10000)
        .round();
    final startAge =
        input.people.map((x) => x.retireAge).reduce((a, b) => math.max(a, b));
    final nonRegAtRetirement = (nonReg * scale).round();
    final plan = WithdrawalPlan(
      year: result.retireYear,
      startAge: startAge,
      planToAge: math.max(startAge + 1, input.planToAge),
      rrspCents: (rrsp * scale).round(),
      tfsaCents: (tfsa * scale).round(),
      nonRegisteredCents: nonRegAtRetirement,
      nonRegisteredGainCents: nonRegAtRetirement * gainPct ~/ 100,
      spendingCents: input.spendingMonthlyCents * 12,
      guaranteedCents: result.guaranteedMonthlyCents * 12,
      oasCents: result.oasMonthlyCents * 12,
      realReturnBps: real,
      people: math.min(2, input.people.length),
    );
    final ranked = held == 0 ? const <WithdrawalOutcome>[] : compareWithdrawals(plan);

    return [
      if (rrsp > 0)
        Panel(
          title: 'RRIF minimum withdrawals',
          note:
              'The RRSP must become a RRIF by the end of the year you turn 71. Minimums are a share of the January balance, set by the CRA. Shown in today\'s dollars with your RRSP of ${money(rrsp)} growing at the real return.',
          child: DataGrid(
            columns: const ['Age', 'Share', 'Minimum a year', 'Balance after'],
            rows: [
              for (final r in rrifSchedule(
                  balanceCents: rrsp,
                  startAge: 71,
                  endAge: 95,
                  returnBps: real))
                if (const {71, 75, 80, 85, 90, 95}.contains(r.age))
                  [
                    '${r.age}',
                    rateText(rrifFactorBps(r.age)),
                    money(r.minimumCents),
                    money(r.endCents),
                  ],
            ],
          ),
        ),
      gap,
      Panel(
        title: 'In what order to spend your savings',
        note:
            'Same spending, same savings, four orders. The best has the largest estate after tax, among plans that last to age ${plan.planToAge}.',
        child: held == 0
            ? const Missing('Add RRSP, TFSA or other investment balances.')
            : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text('Share of non-registered savings that is unrealised gain',
                    style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 6),
                Wrap(spacing: 8, children: [
                  for (final pct in const [0, 15, 30, 50, 70])
                    ChoiceChip(
                      label: Text('$pct%'),
                      selected: pct == gainPct,
                      onSelected: (_) =>
                          store.setSetting('nonreg_gain_pct', '$pct'),
                    ),
                ]),
                const SizedBox(height: 10),
                DataGrid(
                  columns: const [
                    'Order',
                    'Lasts?',
                    'Tax in retirement',
                    'OAS repaid',
                    'Left after tax',
                  ],
                  rows: [
                    for (var i = 0; i < ranked.length; i++)
                      [
                        '${i == 0 ? '★ ' : ''}${ranked[i].strategy.label}',
                        ranked[i].lasts
                            ? 'Yes'
                            : 'Short at ${ranked[i].shortfallAge}',
                        money(ranked[i].totalTaxCents),
                        money(ranked[i].totalOasRecoveryCents),
                        money(ranked[i].afterTaxEstateCents),
                      ],
                  ],
                ),
                const SizedBox(height: 8),
                for (final s in WithdrawalStrategy.values)
                  Text('${s.label}: ${s.description}',
                      style: Theme.of(context).textTheme.bodySmall),
                const SizedBox(height: 8),
                Text(
                    'Assumes spending of ${money(plan.spendingCents ~/ 12)} a month after tax from age $startAge, '
                    '${money(plan.guaranteedCents ~/ 12)} a month of CPP, OAS and pensions, '
                    '${plan.people == 2 ? 'income split evenly between two people, ' : ''}'
                    'a ${rateText(real)} return after inflation, and tax brackets that rise with inflation. '
                    'Age and pension credits are ignored, so tax is a little high. A RRIF minimum is taken from age 71 (the year after the RRIF is opened). '
                    '"Left after tax" deducts the tax the final return would owe on the RRSP and gains.',
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
      ),
    ];
  }
}
