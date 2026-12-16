import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/iterable.dart';
import '../data/models.dart';
import '../engine/household.dart';
import '../engine/hbp.dart';
import 'editors.dart';
import 'forms.dart';
import 'scope.dart';
import 'widgets.dart';

/// Home Buyers' Plan withdrawals and repayments for one person, kept beside
/// their RRSP. Repayments are only ever designated by the household.
class HbpPanel extends StatelessWidget {
  const HbpPanel(this.member, {super.key});
  final Member member;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final plans = data.hbpPlans
        .where((p) => p.memberId == member.id && !p.archived)
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(height: 24),
        Text("Home Buyers' Plan (HBP)", style: context.text.titleSmall),
        if (plans.isEmpty)
          const Missing(
              'No HBP withdrawal recorded. Add one if money was taken from an RRSP to buy a first home.'),
        for (final plan in plans) _PlanView(plan),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => editHbpPlan(context, member),
            icon: const Icon(Icons.add),
            label: const Text('HBP withdrawal'),
          ),
        ),
      ],
    );
  }
}

class _PlanView extends StatelessWidget {
  const _PlanView(this.plan);
  final HbpPlan plan;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final today = store.today;
    final s = computeHbp(plan, data.hbpRepayments, today);
    final current = s.yearOf(today.year);
    final mine = data.hbpRepayments.where((r) => r.planId == plan.id).toList();
    // What the app's own records say, for comparing with CRA's figure.
    final estimate = plan.craYear == null
        ? null
        : computeHbp(
                HbpPlan({
                  ...plan.row,
                  'cra_year': null,
                  'cra_balance_cents': null,
                  'cra_minimum_cents': null,
                }),
                data.hbpRepayments,
                today)
            .yearOf(plan.craYear!);
    final craGap = estimate != null && plan.craBalanceCents != null
        ? plan.craBalanceCents! - estimate.openingCents
        : null;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RecordTile(
            title: 'Withdrawn in ${plan.withdrawalYear}',
            subtitle:
                'First repayment year ${s.firstYear}${plan.firstRepaymentOverride == null ? '' : ' (CRA confirmed)'} · repaid by ${s.lastYear}',
            amount: exactMoney(plan.withdrawalCents),
            onEdit: () => editHbpPlan(context, member(data, plan), plan: plan),
            onDelete: () => trySave(
                context, () => store.archive('hbp_plans', plan.id)),
            menu: {
              'History': () =>
                  showHistory(context, 'hbp_plans', plan.id, 'HBP withdrawal'),
            },
          ),
          Fact('Still to repay', exactMoney(s.outstandingCents), strong: true),
          Fact('Repaid so far', exactMoney(s.totalRepaidCents)),
          if (current != null) ...[
            Fact('${today.year} minimum', exactMoney(current.minimumCents)),
            Fact('Repaid for ${today.year}', exactMoney(current.repaidCents)),
            Fact('Still required for ${today.year}',
                exactMoney(current.remainingRequiredCents)),
            Fact('Deadline', niceDate(hbpDeadline(today.year))),
            if (current.remainingRequiredCents > 0)
              Fact('Set aside each month (savings plan, not a repayment)',
                  exactMoney(hbpMonthlySavingsTarget(current, today))),
          ] else if (today.year < s.firstYear)
            Fact('First repayment due', '${s.firstYear}'),
          if (s.outstandingCents > 0)
            Fact('Minimum next year', exactMoney(s.nextMinimumCents)),
          if (s.incomeInclusionCents > 0)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'Unpaid minimums of ${exactMoney(s.incomeInclusionCents)} are generally added to your taxable income by CRA. This is a tax amount, not a cash expense, and it has been taken off what is left to repay.',
                style: context.text.bodySmall
                    ?.copyWith(color: context.colors.negative),
              ),
            ),
          if (craGap != null)
            Fact(
                'CRA vs your records (${plan.craYear})',
                craGap == 0
                    ? 'Match'
                    : '${craGap > 0 ? '+' : '-'}${exactMoney(craGap.abs())} · CRA says ${exactMoney(plan.craBalanceCents!)}'),
          for (final r in mine)
            ListTile(
              contentPadding: EdgeInsets.zero,
              dense: true,
              title: Text('${exactMoney(r.amountCents)} repaid for ${r.year}'),
              subtitle: Text(_moveText(data, r.moveId)),
              trailing: IconButton(
                tooltip: 'Remove designation',
                icon: const Icon(Icons.undo),
                onPressed: () => trySave(
                    context, () => store.removeHbpDesignation(r.id)),
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => designateHbp(context, plan),
              icon: const Icon(Icons.link),
              label: const Text('Designate an RRSP contribution as repayment'),
            ),
          ),
        ],
      ),
    );
  }

  Member member(HouseholdData data, HbpPlan plan) =>
      data.members.firstWhere((m) => m.id == plan.memberId);

  String _moveText(HouseholdData data, int moveId) {
    final move = data.rrspMoves.where((m) => m.id == moveId).firstOrNull;
    return move == null
        ? 'RRSP contribution'
        : 'From the ${niceDate(move.date)} contribution of ${exactMoney(move.amountCents)}. Not counted as a deduction.';
  }
}

Future<void> editHbpPlan(BuildContext context, Member member,
    {HbpPlan? plan}) async {
  final store = AppScope.store(context);
  final values = await showRecordForm(
    context,
    title: plan == null
        ? '${member.name}: HBP withdrawal'
        : 'Edit HBP withdrawal',
    intro:
        'Repayment normally starts the second year after the withdrawal, or the fifth year for qualifying recent withdrawals. Enter the CRA figures from your statement of account to override the estimate.',
    initial: plan?.row ?? {'withdrawal_year': store.today.year},
    fields: const [
      Field('withdrawal_year', 'Year of withdrawal', FieldType.whole,
          required: true, min: 1992, max: 2100),
      Field('withdrawal_cents', 'Amount withdrawn', FieldType.money,
          required: true, empty: 0),
      Field('first_repayment_year', 'First repayment year, if CRA says different',
          FieldType.whole, min: 1992, max: 2200),
      Field('cra_year', 'CRA figures are for the year', FieldType.whole,
          min: 1992, max: 2200),
      Field('cra_balance_cents', 'CRA: still to repay at the start of that year',
          FieldType.money),
      Field('cra_minimum_cents', 'CRA: minimum for that year', FieldType.money),
      Field('notes', 'Notes (optional)', FieldType.text),
    ],
    validate: (v) {
      if ((v['withdrawal_cents'] as int? ?? 0) <= 0) {
        return 'Enter the amount withdrawn.';
      }
      final year = v['withdrawal_year'] as int? ?? store.today.year;
      final limit = hbpWithdrawalLimitCents(year);
      if ((v['withdrawal_cents'] as int) > limit) {
        return 'The HBP limit for $year is ${money(limit)} a person.';
      }
      if (v['cra_year'] == null &&
          (v['cra_balance_cents'] != null || v['cra_minimum_cents'] != null)) {
        return 'Enter the year the CRA figures are for.';
      }
      return null;
    },
  );
  if (values == null || !context.mounted) return;
  await trySave(
      context,
      () => store.save('hbp_plans', {
            if (plan != null) 'id': plan.id,
            'member_id': member.id,
            ...values,
          }));
}

/// Chooses which RRSP contribution, how much and for which year. Nothing is
/// designated unless the household does it here.
Future<void> designateHbp(BuildContext context, HbpPlan plan) async {
  final store = AppScope.store(context);
  final data = store.data;
  final moves = [
    for (final m in data.rrspMoves)
      if (m.memberId == plan.memberId && m.amountCents > data.hbpDesignated(m.id))
        m,
  ];
  if (moves.isEmpty) {
    toast(context,
        'Record the RRSP contribution first, then designate all or part of it.');
    return;
  }
  final values = await showRecordForm(
    context,
    title: 'Designate as HBP repayment',
    intro:
        'This part of the contribution repays the plan. It is not an RRSP deduction.',
    initial: {
      'rrsp_move_id': moves.first.id,
      'repayment_year': moves.first.date.year,
      'amount_cents': moves.first.amountCents - data.hbpDesignated(moves.first.id),
    },
    fields: [
      Field('rrsp_move_id', 'Contribution', FieldType.choice, required: true, options: [
        for (final m in moves)
          (
            m.id as Object,
            '${niceDate(m.date)} · ${exactMoney(m.amountCents)} (${exactMoney(m.amountCents - data.hbpDesignated(m.id))} left)'
          ),
      ]),
      const Field('amount_cents', 'Amount to designate', FieldType.money,
          required: true, empty: 0),
      const Field('repayment_year', 'Repayment year', FieldType.whole,
          required: true,
          min: 1992,
          max: 2200,
          why:
              'A contribution in the first 60 days of a year can count for the year before.'),
    ],
  );
  if (values == null || !context.mounted) return;
  await trySave(
      context,
      () => store.designateHbpRepayment(
            planId: plan.id,
            moveId: values['rrsp_move_id']! as int,
            year: values['repayment_year']! as int,
            cents: values['amount_cents']! as int,
          ));
}
