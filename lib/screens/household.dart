import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../data/models.dart';
import '../engine/household.dart';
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

class HouseholdPage extends StatefulWidget {
  const HouseholdPage({super.key});

  @override
  State<HouseholdPage> createState() => _HouseholdPageState();
}

class _HouseholdPageState extends State<HouseholdPage> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final year = store.today.year;
    final shown = data.members
        .where((m) => matches(_search, [
              m.name,
              m.role.label,
              for (final i in data.incomes)
                if (i.memberId == m.id) i.label,
            ]))
        .toList();
    final archived = data.allMembers.where((m) => m.archived).toList();
    final pays = data.pay(year);
    final flow = data.cashFlow(store.today);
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
        if (data.members.isNotEmpty) ...[
          ResponsiveGrid(
            minWidth: 165,
            children: [
              StatCard(label: 'Members', value: '${data.members.length}'),
              StatCard(
                  label: 'Gross income a year',
                  value:
                      money(pays.fold<int>(0, (s, p) => s + p.grossCents))),
              StatCard(
                  label: 'Take-home a month',
                  value: flow.incomeComplete
                      ? money(flow.netMonthlyCents)
                      : 'Incomplete'),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (data.members.length > 1)
          SearchBox(onChanged: (v) => setState(() => _search = v)),
        ResponsiveGrid(
          minWidth: 420,
          maxColumns: 2,
          children: [
            for (final m in shown) MemberCard(m, year, key: ValueKey(m.id)),
          ],
        ),
        if (data.members.isNotEmpty) ...[
          const SizedBox(height: 12),
          const LifeEventsPanel(),
        ],
        if (archived.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Panel(
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Archived people (${archived.length})'),
                children: [
                  for (final m in archived)
                    RecordTile(
                      title: m.name,
                      tags: const ['Archived'],
                      onEdit: () => editMember(context, member: m),
                      onDelete: () => deleteRecord(
                          context, 'members', m.id, m.name),
                      menu: {
                        'Restore': () =>
                            setArchived(context, 'members', m.id, false),
                        'History': () => showHistory(
                            context, 'members', m.id, m.name),
                      },
                    ),
                ],
              ),
            ),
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
    // Ended and future incomes stay listed; only current ones are counted.
    final incomes = data.allIncomes
        .where((i) => i.memberId == member.id && !i.archived)
        .toList();
    final today = AppScope.store(context).today;
    final deductions =
        data.deductions.where((d) => d.memberId == member.id).toList();
    final oldIncomes = data.allIncomes
        .where((i) => i.memberId == member.id && i.archived)
        .toList();
    final oldDeductions = data.allDeductions
        .where((d) => d.memberId == member.id && d.archived)
        .toList();
    final earner = data.earners.any((m) => m.id == member.id);
    final MemberPay? pay = earner ? data.payFor(member, year) : null;
    final supporters = data.supportersOf(member);
    final dependants = data.dependantsOf(member);
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RecordTile(
            title: member.name,
            tags: [member.role.label],
            subtitle: [
              if (member.birthYear != null) 'Born ${member.birthYear}',
              if (supporters.isNotEmpty)
                'Supported by ${supporters.map((m) => m.name).join(', ')}',
              if (dependants.isNotEmpty)
                'Supports ${dependants.map((m) => m.name).join(', ')}',
            ].join(' · '),
            onEdit: () => editMember(context, member: member),
            onDelete: () =>
                deleteRecord(context, 'members', member.id, member.name),
            menu: {
              'Archive': () =>
                  setArchived(context, 'members', member.id, true),
              'History': () =>
                  showHistory(context, 'members', member.id, member.name),
            },
          ),
          if (pay != null) ...[
            const Divider(),
            if (earner)
              Fact('Pay is deposited in',
                  data.salaryAccountFor(member.id)?.name ?? 'No account marked'),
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
              subtitle: [
                if (i.hourly)
                  '${exactMoney(i.amountCents)} an hour · ${i.hoursX100 / 100} h a week · ${i.payFrequency.label}'
                else if (i.type.isWork)
                  '${money(i.amountCents)} a year · ${i.payFrequency.label}'
                else
                  '${exactMoney(i.amountCents)} · ${i.per.label.toLowerCase()}',
                i.amountIsNet ? 'after deductions' : 'gross',
                if (!i.taxable) 'not taxable',
                if (i.startDate != null) 'from ${niceDate(i.startDate!)}',
                if (i.endDate != null) 'until ${niceDate(i.endDate!)}',
              ].join(' · '),
              tags: [
                if (i.type != IncomeType.employee) i.type.label,
                if (i.temporary) 'Temporary',
                if (i.startDate != null && i.startDate!.isAfter(today))
                  'Not started',
                if (i.endDate != null && i.endDate!.isBefore(today)) 'Ended',
                if (data.workPayPct(i) < 100) 'Reduced by a life event',
                if (i.isEstimate) 'Approximate',
              ],
              onEdit: () => editIncome(context, member, income: i),
              onDelete: () =>
                  deleteRecord(context, 'incomes', i.id, i.label),
              menu: {
                'Archive': () =>
                    setArchived(context, 'incomes', i.id, true),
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
                'Archive': () =>
                    setArchived(context, 'deductions', d.id, true),
                'History': () =>
                    showHistory(context, 'deductions', d.id, d.label),
              },
            ),
          if (oldIncomes.isNotEmpty || oldDeductions.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text(
                  'Archived income and deductions (${oldIncomes.length + oldDeductions.length})'),
              children: [
                for (final i in oldIncomes)
                  RecordTile(
                    title: i.label,
                    tags: const ['Archived'],
                    onEdit: () => editIncome(context, member, income: i),
                    onDelete: () =>
                        deleteRecord(context, 'incomes', i.id, i.label),
                    menu: {
                      'Restore': () =>
                          setArchived(context, 'incomes', i.id, false),
                    },
                  ),
                for (final d in oldDeductions)
                  RecordTile(
                    title: d.label,
                    tags: const ['Archived'],
                    onEdit: () =>
                        editDeduction(context, member, deduction: d),
                    onDelete: () =>
                        deleteRecord(context, 'deductions', d.id, d.label),
                    menu: {
                      'Restore': () =>
                          setArchived(context, 'deductions', d.id, false),
                    },
                  ),
              ],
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

class LifeEventsPanel extends StatelessWidget {
  const LifeEventsPanel({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final today = store.today;
    return Panel(
      title: 'Life events',
      note:
          'Leave, a new child, a job change or retirement. Each one can be edited or undone.',
      action: FilledButton.icon(
        onPressed: () => editLifeEvent(context),
        icon: const Icon(Icons.add),
        label: const Text('Add event'),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (data.lifeEvents.isEmpty) const Missing('Nothing recorded.'),
          for (final e in data.lifeEvents) _event(context, data, e, today),
        ],
      ),
    );
  }

  Widget _event(BuildContext context, HouseholdData data, LifeEvent e,
      DateTime today) {
    final name = data.member(e.memberId)?.name ?? '';
    final title = '${e.kind.label}: $name';
    final ended = e.end != null && e.end!.isBefore(today);
    final children = <Widget>[];
    if (!e.archived && !ended) {
      final (without, with_) = data.eventImpact(e, today);
      final change = with_.netMonthlyCents - without.netMonthlyCents;
      if (change != 0 || with_.netMonthlyCents != 0) {
        final from =
            e.start.isAfter(today) ? 'From ${niceDate(e.start)}' : 'Now';
        if (!with_.incomeComplete) {
          children.add(Text(
              '$from: take-home pay is incomplete, so the effect cannot be shown.'));
        } else if (change != 0) {
          children.addAll([
            Fact('$from: take-home a month without it',
                money(without.netMonthlyCents)),
            Fact('With it', money(with_.netMonthlyCents)),
            Fact(change < 0 ? 'Monthly income gap' : 'Monthly increase',
                money(change.abs()),
                strong: true),
          ]);
          if (with_.surplusCents < 0) {
            children.add(Text(
                'Shortfall: bills and everyday spending exceed take-home pay by ${money(-with_.surplusCents)} a month.',
                style: TextStyle(color: context.colors.negative)));
          } else if (with_.unallocatedCents < 0) {
            children.add(Text(
                'Planned saving no longer fits: short ${money(-with_.unallocatedCents)} a month.',
                style: TextStyle(color: context.colors.negative)));
          }
        }
      }
    }
    return Column(
      key: ValueKey('event-${e.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        RecordTile(
          title: title,
          tags: [if (e.archived) 'Archived', if (ended) 'Ended'],
          subtitle: [
            'From ${niceDate(e.start)}',
            if (e.end != null) 'to ${niceDate(e.end!)}',
            if (e.payPct < 100) '${e.payPct}% of usual pay from work',
            if (e.notes.isNotEmpty) e.notes,
          ].join(' · '),
          onEdit: () => editLifeEvent(context, event: e),
          onDelete: () => deleteRecord(context, 'life_events', e.id, title,
              consequence:
                  'Pay returns to usual. Benefits added for it are archived.'),
          menu: {
            e.archived ? 'Restore' : 'Archive': () =>
                setArchived(context, 'life_events', e.id, !e.archived),
            'History': () =>
                showHistory(context, 'life_events', e.id, title),
          },
        ),
        ...children,
        const Divider(),
      ],
    );
  }
}
