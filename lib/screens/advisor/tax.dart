/// RRSP and TFSA planning, and the protection review.
library;

import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../engine/advisor.dart';
import '../../core/iterable.dart';
import '../../engine/household.dart';
import '../../engine/payroll.dart';
import '../../engine/planning.dart';
import '../../engine/portfolio.dart';
import '../../engine/protection.dart';
import '../../engine/registered_room.dart';
import '../../ui/adviser_editors.dart';
import '../../ui/editors.dart';
import '../../ui/hbp_panel.dart';
import '../../ui/prompts.dart';
import '../../ui/widgets.dart';
import 'common.dart';

class TaxView extends StatelessWidget {
  const TaxView(this.p, {super.key});
  final Planning p;

  @override
  Widget build(BuildContext context) {
    final adults = p.adults.toList();
    if (adults.isEmpty) {
      return const Panel(child: Missing('Add the adults in your household.'));
    }
    final refunds = refundPlans(p);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const RegisteredPrompts(),
        for (final m in adults) ...[_person(context, m), gap],
        if (refunds.isNotEmpty)
          Panel(
            title: 'RRSP tax saving to TFSA',
            note:
                'An estimate of tax saved, not a promised refund. Change the split under Planning answers.',
            child: DataGrid(
              columns: const [
                'Person', 'Tax saved', 'To TFSA', 'Emergency', 'Other goal',
              ],
              rows: [
                for (final r in refunds)
                  [
                    r.member.name,
                    money(r.savingCents),
                    r.tfsaRoomCents == null
                        ? '${money(r.tfsaCents)} (room not entered)'
                        : money(r.tfsaCents),
                    money(r.emergencyCents),
                    money(r.goalCents),
                  ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _person(BuildContext context, Member m) {
    final position = p.rrsp(m);
    final tfsa = p.tfsa(m);
    final record = p.data.position(m.id, p.year);
    final pay = p.pays.where((x) => x.member.id == m.id).firstOrNull;
    final moves = p.data.tfsaMoves.where((x) => x.memberId == m.id).toList();
    return Panel(
      title: m.name,
      action: TextButton(
        onPressed: () => editTaxPosition(context, m),
        child: Text('${p.year} figures'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('RRSP', style: context.text.titleSmall),
          if (record?.confirmedOn != null)
            Text(
                'CRA figures entered ${niceDate(record!.confirmedOn!)}.',
                style: context.text.bodySmall),
          if (position == null)
            const Missing(
                'Enter the deduction limit from the Notice of Assessment. Room is never assumed.')
          else ...[
            Fact('Deduction limit', money(position.limitCents)),
            Fact('Contributed this year', money(position.contributedCents)),
            Fact('Earlier contributions not deducted',
                money(position.undeductedCents)),
            Fact('Deduction planned this year', money(position.claimCents)),
            Fact('Deduction carried forward',
                money(position.carryForwardCents)),
            Fact('Room left to contribute', money(position.roomCents),
                strong: true),
            ..._scenarios(context, m, pay, position, record, tfsa.roomCents),
          ],
          for (final move in p.data.rrspMoves
              .where((x) => x.memberId == m.id)
              .take(8))
            RecordTile(
              title: 'RRSP contribution',
              subtitle: [
                niceDate(move.date),
                if (move.notes.isNotEmpty) move.notes,
              ].join(' · '),
              amount: exactMoney(move.amountCents),
              onEdit: () => editRrspMove(context, m, move),
              onDelete: () => deleteRecord(context, 'rrsp_moves', move.id,
                  'this RRSP contribution'),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => editRrspMove(context, m),
              icon: const Icon(Icons.add),
              label: const Text('RRSP contribution'),
            ),
          ),
          HbpPanel(m),
          const Divider(height: 24),
          Text('TFSA', style: context.text.titleSmall),
          Align(
            alignment: Alignment.centerLeft,
            child: Pill(tfsa.roomCents == null
                ? 'Room unknown'
                : tfsa.confirmed
                    ? 'From the CRA figure'
                    : 'Estimated'),
          ),
          ...() {
            final y = tfsaYear(p.year, moves);
            return [
              Fact('${p.year} annual limit', money(y.limit)),
              Fact('Contributed this year', money(y.contributed)),
              Fact('Withdrawn this year', money(y.withdrawn)),
              Fact('Comes back as room in ${p.year + 1}', money(y.withdrawn)),
            ];
          }(),
          if (tfsa.roomCents != null)
            Fact('Room left', money(tfsa.roomCents!), strong: true),
          Text(tfsa.basis, style: context.text.bodySmall),
          for (final move in moves.take(8))
            RecordTile(
              title: move.withdrawal ? 'Withdrawal' : 'Contribution',
              subtitle:
                  '${move.date.year}-${move.date.month.toString().padLeft(2, '0')}-${move.date.day.toString().padLeft(2, '0')}',
              amount: exactMoney(move.amountCents),
              onEdit: () => editTfsaMove(context, m, move),
              onDelete: () => deleteRecord(
                  context, 'tfsa_moves', move.id, 'this TFSA record'),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: OutlinedButton.icon(
              onPressed: () => editTfsaMove(context, m),
              icon: const Icon(Icons.add),
              label: const Text('TFSA transaction'),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _scenarios(
    BuildContext context,
    Member m,
    MemberPay? pay,
    RrspPosition position,
    TaxPosition? record,
    int? tfsaRoom,
  ) {
    final input = pay?.input;
    if (input == null || pay!.estimate == null) {
      return const [
        Missing('Contribution scenarios need an Ontario salary on file.'),
      ];
    }
    final retirementRate = p.projection?.averageTaxRateBps;
    final years = p.retirement?.yearsToRetirement ?? 20;
    var growth = 1.0;
    for (var i = 0; i < years; i++) {
      growth *= 1 + realReturn(Holding.xeqt.netBps());
    }
    final scenarios = rrspScenarios(
      pay: input,
      year: p.year,
      roomCents: position.roomCents,
      tfsaRoomCents: tfsaRoom,
      retirementRateBps: retirementRate,
      growth: growth,
    );
    final now = marginalRateBps(input, p.year);
    final next = record?.nextIncomeCents;
    final claim = position.claimCents;
    return [
      const SizedBox(height: 8),
      DataGrid(
        columns: const [
          'Contribute',
          'Taxable income',
          'Tax saved',
          'Room after',
          'Saving to TFSA',
          'Versus TFSA',
        ],
        rows: [
          for (final s in scenarios)
            [
              money(s.contributionCents),
              money(s.taxableCents),
              money(s.taxSavingCents),
              s.roomAfterCents == null ? '—' : money(s.roomAfterCents!),
              money(s.tfsaFromSavingCents),
              s.rrspAdvantageCents == null
                  ? '—'
                  : money(s.rrspAdvantageCents!),
            ],
        ],
      ),
      Text(
        'Tax rate on the next dollar deducted: about ${rateText(now)}.'
        '${retirementRate == null ? '' : ' Expected average rate in retirement: about ${rateText(retirementRate)}.'}'
        ' "Versus TFSA" is the after-tax difference at retirement in today\'s dollars. Contributing is not automatically the best choice, and the money is then harder to reach.',
      ),
      if (next != null && claim > 0) ..._deferral(input, claim, next),
    ];
  }

  List<Widget> _deferral(PayInput input, int claim, int nextIncome) {
    final now = rrspSaving(input, claim, p.year);
    final later = rrspSaving(
        PayInput(employmentCents: nextIncome), claim, p.year + 1);
    return [
      const SizedBox(height: 6),
      Text(
          'Deducting ${money(claim)} this year saves about ${money(now)}; waiting until next year, on ${money(nextIncome)} of income, about ${money(later)}. Waiting also delays the money.'),
    ];
  }
}

class ProtectionView extends StatelessWidget {
  const ProtectionView(this.p, {super.key});
  final Planning p;

  @override
  Widget build(BuildContext context) {
    final needs = protectionNeeds(p);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          title: 'Emergency savings',
          child: Column(children: [
            Fact('Cash on hand', money(p.liquidCents)),
            Fact('Target (${p.emergencyTargetMonths} months)',
                money(p.emergencyTargetCents)),
          ]),
        ),
        gap,
        if (needs.isEmpty)
          const Panel(
              child: Missing('Add earners and their pay to estimate needs.')),
        for (final n in needs) ...[
          Panel(
            title: n.member.name,
            note:
                'A rough estimate to discuss with a licensed advisor. No product is recommended.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (label, amount) in n.lifeLines)
                  Fact(label, money(amount)),
                Fact('Estimated life insurance need', money(n.lifeNeedCents),
                    strong: true),
                Fact('Cover recorded', money(n.lifeCoverCents)),
                Fact('Gap', money(n.lifeGapCents), strong: true),
                const Divider(),
                Fact('Disability: $disabilityReplacementPct% of take-home, a month',
                    money(n.disabilityNeedMonthlyCents)),
                Fact('Monthly benefit recorded',
                    money(n.disabilityCoverMonthlyCents)),
                Fact('Critical illness cover recorded',
                    money(n.criticalCoverCents)),
                for (final policy
                    in p.data.policies.where((x) => x.memberId == n.member.id))
                  RecordTile(
                    title: policy.title,
                    subtitle: policy.type.label,
                    amount: money(policy.coverageCents),
                    onEdit: () => editPolicy(context,
                        member: n.member, policy: policy),
                    onDelete: () => deleteRecord(
                        context, 'policies', policy.id, 'this policy'),
                  ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: OutlinedButton.icon(
                    onPressed: () => editPolicy(context, member: n.member),
                    icon: const Icon(Icons.add),
                    label: const Text('Add cover'),
                  ),
                ),
              ],
            ),
          ),
          gap,
        ],
        const Panel(
          title: 'Also check',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('• Beneficiaries on RRSPs, TFSAs, pensions and policies.'),
              Text('• A current will, and powers of attorney for property and care.'),
              Text('• A guardian named for any minor children.'),
              Text('• Mortgage insurance compared with term life cover.'),
            ],
          ),
        ),
      ],
    );
  }
}
