import 'package:flutter/material.dart';

import '../data/models.dart';
import '../engine/household.dart';
import '../engine/schedule.dart';
import '../ui/editors.dart';
import '../ui/forms.dart';
import '../ui/scope.dart';
import '../ui/widgets.dart';

Future<void> renameHousehold(BuildContext context) async {
  final store = AppScope.store(context);
  final values = await showRecordForm(context,
      title: 'Household name',
      initial: {'name': store.data.settings['household_name']},
      fields: const [
        Field('name', 'What should we call your household?', FieldType.text,
            required: true,
            example: 'The Rivera family',
            why: 'Shown on your overview and exported summaries.'),
      ]);
  if (values != null) {
    await store.setSetting('household_name', values['name']! as String);
  }
}

class HouseholdPage extends StatelessWidget {
  const HouseholdPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final year = store.today.year;
    return PageBody(
      title: 'Household and income',
      subtitle: data.name,
      actions: [
        OutlinedButton.icon(
          onPressed: () => renameHousehold(context),
          icon: const Icon(Icons.edit_outlined),
          label: const Text('Rename'),
        ),
        FilledButton.icon(
          onPressed: () => editMember(context),
          icon: const Icon(Icons.person_add_alt),
          label: const Text('Add member'),
        ),
      ],
      children: [
        if (data.members.isEmpty)
          Panel(
            child: Missing(
              'Add the people whose money you plan together. Start with an income earner.',
              actionLabel: 'Add member',
              onAction: () => editMember(context),
            ),
          ),
        ResponsiveGrid(
          minWidth: 420,
          maxColumns: 2,
          children: [
            for (final m in data.members) MemberCard(m, year),
          ],
        ),
      ],
    );
  }
}

class MemberCard extends StatelessWidget {
  const MemberCard(this.member, this.year, {super.key});
  final Member member;
  final int year;

  @override
  Widget build(BuildContext context) {
    final data = AppScope.store(context).data;
    final incomes = data.incomes.where((i) => i.memberId == member.id).toList();
    final deductions =
        data.deductions.where((d) => d.memberId == member.id).toList();
    final earner = data.earners.any((m) => m.id == member.id);
    final MemberPay? pay = earner ? data.payFor(member, year) : null;
    final supporter = data.member(member.supportedById);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RecordTile(
            title: member.name,
            tags: [member.role.label],
            subtitle: [
              if (member.birthYear != null) 'Born ${member.birthYear}',
              if (supporter != null) 'Supported by ${supporter.name}',
            ].join(' · '),
            onEdit: () => editMember(context, member: member),
            onDelete: () => deleteRecord(
                context, 'members', member.id, member.name,
                consequence:
                    'Their income and deductions are deleted too. Their accounts stay, without an owner.'),
            menu: {
              'History': () =>
                  showHistory(context, 'members', member.id, member.name),
            },
          ),
          if (pay != null) ...[
            const Divider(),
            if (pay.netCents != null) ...[
              Fact('Gross a year', money(pay.grossCents)),
              Fact('Take-home a year', money(pay.netCents!), strong: true),
              Fact('Take-home a month', money((pay.netCents! / 12).round())),
              Fact(
                  'Per paycheque (${pay.payFrequency.label.toLowerCase()})',
                  exactMoney(pay.perPayCents!)),
              Align(
                alignment: Alignment.centerLeft,
                child: Pill(pay.source == PaySource.confirmed
                    ? 'Confirmed from pay stub'
                    : 'Estimate'),
              ),
            ],
            if (pay.rrspSavingsCents > 0)
              Fact(
                  pay.personalRrspCents == 0
                      ? 'RRSP tax reduction (already in take-home)'
                      : 'Estimated RRSP tax savings',
                  money(pay.rrspSavingsCents)),
            if (pay.personalRrspCents > 0)
              Text(
                  'Contributions you make yourself are usually reflected when you file, not on each paycheque. The benefit depends on your room and tax situation.',
                  style: context.text.bodySmall),
            if (pay.fhsaSavingsCents > 0)
              Fact('Estimated FHSA tax savings', money(pay.fhsaSavingsCents)),
            for (final note in pay.notes)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(note,
                    style: context.text.bodySmall
                        ?.copyWith(color: context.colors.negative)),
              ),
            if (pay.estimate != null)
              ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: const Text('How this is calculated'),
                expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                children: payExplanation(context, pay),
              ),
          ],
          const Divider(),
          for (final i in incomes)
            RecordTile(
              title: i.label,
              subtitle: i.hourly
                  ? '${exactMoney(i.amountCents)} an hour · ${i.hoursX100 / 100} h a week · ${i.payFrequency.label}'
                  : '${money(i.amountCents)} a year · ${i.payFrequency.label}',
              tags: [if (i.isEstimate) 'Approximate'],
              onEdit: () => editIncome(context, member, income: i),
              onDelete: () =>
                  deleteRecord(context, 'incomes', i.id, i.label),
              menu: {
                'History': () =>
                    showHistory(context, 'incomes', i.id, i.label),
              },
            ),
          for (final d in deductions)
            RecordTile(
              title: d.label,
              subtitle:
                  '${exactMoney(d.amountCents)} · ${d.frequency.label} · ${d.pretax ? 'Before tax' : 'After tax'}',
              onEdit: () => editDeduction(context, member, deduction: d),
              onDelete: () =>
                  deleteRecord(context, 'deductions', d.id, d.label),
              menu: {
                'History': () =>
                    showHistory(context, 'deductions', d.id, d.label),
              },
            ),
          Wrap(
            spacing: 8,
            children: [
              TextButton.icon(
                onPressed: () => editIncome(context, member),
                icon: const Icon(Icons.add),
                label: const Text('Income'),
              ),
              if (earner)
                TextButton.icon(
                  onPressed: () => editDeduction(context, member),
                  icon: const Icon(Icons.add),
                  label: const Text('Deduction'),
                ),
              if (earner)
                TextButton.icon(
                  onPressed: () => editAccount(context,
                      kind: AccountKind.rrsp, ownerId: member.id),
                  icon: const Icon(Icons.add),
                  label: const Text('RRSP'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
