/// Tax planning: capital gains, marginal rates, RRIF minimums and the order
/// in which to draw down RRSP, TFSA and non-registered savings.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/money.dart';
import '../../data/models.dart';
import '../../engine/couple.dart';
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
      if (a.kind == AccountKind.rrsp || a.kind == AccountKind.rrif) rrsp += b;
      if (a.kind == AccountKind.tfsa) tfsa += b;
      if (a.kind == AccountKind.investment) nonReg += b;
    }
    final held = rrsp + tfsa + nonReg;
    final scale = held == 0 ? 0.0 : result.atRetirementCents / held;
    final real = ((realReturn(input.nominalReturnBps, input.inflation)) * 10000)
        .round();
    final ahead = result.retireYear - p.year;
    final survivorPct = p.data.intSetting('couple_survivor_pct') ?? 70;
    final pensionPct = p.data.intSetting('couple_pension_survivor_pct') ?? 60;
    final splitPension = (p.data.intSetting('couple_split') ?? 0) == 1;
    final rollReg = (p.data.intSetting('couple_roll_registered') ?? 1) == 1;
    final rollTfsa = (p.data.intSetting('couple_roll_tfsa') ?? 1) == 1;
    final rollNonReg = (p.data.intSetting('couple_roll_nonreg') ?? 1) == 1;
    final people = input.people.take(2).toList();
    final owners = [
      for (final r in people)
        p.data.members.where((m) => m.name == r.name).firstOrNull?.id
    ];
    // Each person's own accounts; an account with no owner is shared equally.
    int mine(int index, bool Function(Account) pick) {
      var total = 0;
      for (final a in p.data.openAccounts.where(pick)) {
        final b = math.max(0, p.data.balanceOf(a));
        if (a.ownerId == null) {
          total += b ~/ people.length;
        } else if (a.ownerId == owners[index]) {
          total += b;
        }
      }
      return (total * scale).round();
    }

    final spouses = <Spouse>[
      for (var i = 0; i < people.length; i++)
        () {
          final r = people[i];
          final nonRegHere = mine(i, (a) => a.kind == AccountKind.investment);
          final death = p.data.intSetting('couple_death_age_$i');
          // Ages here are on January 1; the planner's age is the age reached
          // in the year, so a birthday later in the year makes this one less.
          final startAge = r.age + ahead - 1;
          return Spouse(
            name: r.name,
            age: startAge,
            retireAge: r.retireAge,
            planToAge:
                math.max(startAge + 1, death ?? input.planToAge),
            rrspCents: mine(i, (a) => a.kind == AccountKind.rrsp),
            rrifCents: mine(i, (a) => a.kind == AccountKind.rrif),
            rrifConversionAge:
                p.data.intSetting('couple_rrif_age_$i') ?? 71,
            tfsaCents: mine(i, (a) => a.kind == AccountKind.tfsa),
            nonRegisteredCents: nonRegHere,
            nonRegisteredGainCents: nonRegHere * gainPct ~/ 100,
            cppAnnualCents: r.cppAt65MonthlyCents == null
                ? 0
                : cppAdjustedMonthly(r.cppAt65MonthlyCents!, r.cppStartAge) * 12,
            cppStartAge: r.cppStartAge,
            oasAnnualCents: r.oasYears == null
                ? 0
                : oasMonthly(r.oasYears!, r.oasStartAge) * 12,
            oasStartAge: r.oasStartAge,
            pensionAnnualCents: r.pensionAnnualCents,
          );
        }()
    ];
    final plan = CouplePlan(
      year: result.retireYear,
      people: spouses,
      spendingCents: input.spendingMonthlyCents * 12,
      realReturnBps: real,
      survivorSpendingPct: survivorPct,
      pensionSurvivorPct: pensionPct,
      splitPensionIncome: splitPension,
      registeredRollsToSpouse: rollReg,
      tfsaSuccessorSpouse: rollTfsa,
      nonRegisteredRollsOver: rollNonReg,
    );
    final ranked = held == 0 ? const <CoupleOutcome>[] : compareCouple(plan);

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
            'Same spending, same savings, four orders. The best has the largest estate after tax, among plans that last to the planned ages.',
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
                Wrap(spacing: 8, runSpacing: 4, children: [
                  FilterChip(
                    label: const Text('Split eligible pension income'),
                    selected: splitPension,
                    onSelected: (v) =>
                        store.setSetting('couple_split', v ? '1' : '0'),
                  ),
                  FilterChip(
                    label: const Text('RRSP/RRIF rolls to spouse'),
                    selected: rollReg,
                    onSelected: (v) =>
                        store.setSetting('couple_roll_registered', v ? '1' : '0'),
                  ),
                  FilterChip(
                    label: const Text('Spouse is TFSA successor holder'),
                    selected: rollTfsa,
                    onSelected: (v) =>
                        store.setSetting('couple_roll_tfsa', v ? '1' : '0'),
                  ),
                  FilterChip(
                    label: const Text('Non-registered rolls over at cost'),
                    selected: rollNonReg,
                    onSelected: (v) =>
                        store.setSetting('couple_roll_nonreg', v ? '1' : '0'),
                  ),
                  for (var i = 0; i < spouses.length; i++)
                    for (final age in const [65, 71])
                      ChoiceChip(
                        label: Text('${spouses[i].name}: RRIF at $age'),
                        selected: spouses[i].rrifConversionAge == age,
                        onSelected: (_) =>
                            store.setSetting('couple_rrif_age_$i', '$age'),
                      ),
                  for (final pct in const [60, 70, 80, 100])
                    ChoiceChip(
                      label: Text('Survivor spends $pct%'),
                      selected: pct == survivorPct,
                      onSelected: (_) =>
                          store.setSetting('couple_survivor_pct', '$pct'),
                    ),
                ]),
                const SizedBox(height: 10),
                DataGrid(
                  columns: [
                    'Order',
                    'Lasts?',
                    'Tax in retirement',
                    for (final s in spouses) 'Tax: ${s.name}',
                    'OAS repaid',
                    'Left after tax',
                  ],
                  rows: [
                    for (var i = 0; i < ranked.length; i++)
                      [
                        '${i == 0 ? '★ ' : ''}${ranked[i].strategy.label}',
                        ranked[i].lasts
                            ? 'Yes'
                            : 'Short in ${ranked[i].shortfallYear}',
                        money(ranked[i].totalTaxCents),
                        for (final t in ranked[i].taxByPerson) money(t),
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
                    'Starts in ${result.retireYear}, when the last person has retired. '
                    'Spending is ${money(plan.spendingCents ~/ 12)} a month after tax while everyone is alive'
                    '${spouses.length == 2 ? ' and $survivorPct% of that for the survivor (your choice, not a rule)' : ''}. '
                    'Each person is taxed on their own CPP, OAS, pension and withdrawals; accounts follow their owner and an account with no owner is shared equally. '
                    'When one dies, ${rollReg ? 'the RRSP/RRIF passes to the other without tax (assumes they are named beneficiary or successor annuitant)' : 'the RRSP/RRIF is taxed on the final return and leaves the household'}, the TFSA ${rollTfsa ? 'passes to the spouse as successor holder' : 'goes to another beneficiary'}, non-registered investments ${rollNonReg ? 'pass at cost' : 'are deemed sold and taxed'} (the deceased\'s final-return tax is kept apart from the survivor\'s own tax), and the survivor keeps $pensionPct% of a workplace pension (check your plan). '
                    'Pension splitting is ${splitPension ? 'on: up to half of eligible income moves to the other spouse when it lowers combined tax; eligible means a workplace pension at any age and RRIF payments from 65, never RRSP withdrawals, CPP or OAS, and both spouses must elect on their returns' : 'off'}. RRSPs convert to a RRIF at the age chosen above (71 is the latest allowed; converting by 65 makes the payments eligible for pension splitting). '
                    'Savings are scaled by one growth factor to the start year, so each person keeps their share; individual contribution plans are not tracked. '
                    'A ${rateText(real)} return after inflation and the ${result.retireYear} tax tables are used. CPP survivor benefits, age and pension credits are ignored, so tax is a little high. '
                    'A RRIF minimum is taken from age 71. "Left after tax" deducts the tax the last return would owe on the RRSP and gains. This is an estimate, not a guarantee.',
                    style: Theme.of(context).textTheme.bodySmall),
              ]),
      ),
    ];
  }
}
