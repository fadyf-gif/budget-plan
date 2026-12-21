import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../data/models.dart';
import '../engine/schedule.dart';
import '../ui/adviser_editors.dart';
import '../engine/occurrences.dart';
import '../ui/due_review.dart';
import '../ui/editors.dart';
import '../ui/scope.dart';
import '../ui/widgets.dart';

enum _Tab { bills, insurance, everyday, transactions }

class SpendingPage extends StatefulWidget {
  const SpendingPage({super.key});

  @override
  State<SpendingPage> createState() => _SpendingPageState();
}

class _SpendingPageState extends State<SpendingPage> {
  _Tab _tab = _Tab.bills;
  bool _archived = false;
  String _search = '';
  String _billSearch = '';

  @override
  Widget build(BuildContext context) => PageBody(
        title: 'Spending',
        actions: [
          SegmentedButton<_Tab>(
            segments: const [
              ButtonSegment(value: _Tab.bills, label: Text('Bills')),
              ButtonSegment(value: _Tab.insurance, label: Text('Insurance')),
              ButtonSegment(value: _Tab.everyday, label: Text('Everyday')),
              ButtonSegment(
                  value: _Tab.transactions, label: Text('Transactions')),
            ],
            selected: {_tab},
            onSelectionChanged: (v) => setState(() => _tab = v.first),
          ),
        ],
        children: switch (_tab) {
          _Tab.bills => _bills(context),
          _Tab.insurance => [const InsuranceList()],
          _Tab.everyday => [const EverydayEstimates()],
          _Tab.transactions => _transactions(context),
        },
      );

  List<Widget> _bills(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final annual = data
        .activeRecurring(store.today)
        .fold<int>(0, (s, r) => s + r.annual);
    final shown = data.recurring
        .where((r) =>
            (_archived || !r.archived) &&
            matches(_billSearch,
                [r.name, r.category, r.notes, data.account(r.assetId)?.name]))
        .toList()
      ..sort((a, b) => b.annual.compareTo(a.annual));
    // Payments recorded elsewhere that the totals include.
    final elsewhere = data
        .obligations(store.today)
        .where((o) => o.source != 'bill')
        .toList();
    final committed = data
        .obligations(store.today)
        .fold<int>(0, (s, o) => s + o.annualCents);
    // Everyday spending is money going out of the household every month just
    // as surely as a bill is, so the totals at the top count both.
    final everyday =
        data.budgets.fold<int>(0, (s, b) => s + b.monthlyCents) * 12;
    final all = committed + everyday;
    return [
      ResponsiveGrid(
        minWidth: 165,
        children: [
          StatCard(label: 'A week', value: money(weeklyFromAnnual(all))),
          StatCard(
            label: 'A month',
            value: money(monthlyFromAnnual(all)),
            detail: everyday == 0
                ? 'Bills and payments'
                : '${money(monthlyFromAnnual(committed))} bills and payments '
                    '+ ${money(monthlyFromAnnual(everyday))} everyday',
          ),
          StatCard(label: 'A year', value: money(all)),
        ],
      ),
      const SizedBox(height: 12),
      if (elsewhere.isNotEmpty) ...[
        Panel(
          title: 'Also counted in these totals',
          note:
              'From ${money(monthlyFromAnnual(annual))} of bills a month, plus payments recorded on insurance policies, mortgages and debts.',
          child: Column(
            children: [
              for (final o in elsewhere)
                Fact('${o.name} (${o.category})',
                    '${money(monthlyFromAnnual(o.annualCents))} a month'),
            ],
          ),
        ),
        const SizedBox(height: 12),
      ],
      Panel(
        title: 'Recurring payments and income',
        action: Wrap(spacing: 8, children: [
          OutlinedButton.icon(
            onPressed: () => editRecurring(context, income: true),
            icon: const Icon(Icons.add),
            label: const Text('Income'),
          ),
          FilledButton.icon(
            onPressed: () => editRecurring(context),
            icon: const Icon(Icons.add),
            label: const Text('Payment'),
          ),
        ]),
        child: Column(
          children: [
            if (groupDue(data, AppScope.store(context).today).count > 0)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.notifications_active_outlined),
                title: Text(
                    '${groupDue(data, AppScope.store(context).today).count} waiting for your confirmation'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => const DueReviewPage())),
              ),
            for (final r in data.recurringIncome.where((r) => _archived || !r.archived))
              RecurringTile(r),
            if (data.recurring.length > 1)
              SearchBox(onChanged: (v) => setState(() => _billSearch = v)),
            if (shown.isEmpty)
              Missing(_billSearch.isEmpty
                  ? 'No bills yet. Add rent or mortgage, utilities, insurance and loans.'
                  : 'Nothing matches that search.'),
            for (final r in shown) RecurringTile(r),
            if (data.recurring.any((r) => r.archived))
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Show archived'),
                value: _archived,
                onChanged: (v) => setState(() => _archived = v),
              ),
          ],
        ),
      ),
    ];
  }

  List<Widget> _transactions(BuildContext context) {
    final data = AppScope.store(context).data;
    final query = _search.toLowerCase();
    final shown = data.entries
        .where((e) =>
            query.isEmpty ||
            e.description.toLowerCase().contains(query) ||
            e.category.toLowerCase().contains(query) ||
            (data.account(e.accountId)?.name.toLowerCase().contains(query) ??
                false))
        .take(300)
        .toList();
    return [
      Panel(
        title: 'Transactions',
        note: 'Optional. Recording them lets you compare actual spending with your estimates.',
        action: FilledButton.icon(
          onPressed: () => editEntry(context),
          icon: const Icon(Icons.add),
          label: const Text('Add'),
        ),
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search), labelText: 'Search'),
              onChanged: (v) => setState(() => _search = v),
            ),
            if (shown.isEmpty) const Missing('No transactions to show.'),
            for (final e in shown)
              RecordTile(
                title: e.description,
                subtitle:
                    '${niceDate(e.date)} · ${e.category} · ${data.account(e.accountId)?.name ?? ''}${e.destinationId == null ? '' : ' → ${data.account(e.destinationId)?.name ?? ''}'}',
                amount:
                    '${e.type == 'expense' ? '- ' : (e.type == 'income' ? '+ ' : '')}${exactMoney(e.amountCents)}',
                onEdit: () => editEntry(context, entry: e),
                tags: [if (e.occurrenceId != null) 'From schedule'],
                onDelete: () => _deleteEntry(context, e),
                menu: {
                  'Reverse': () => _reverse(context, e),
                  'History': () =>
                      showHistory(context, 'entries', e.id, e.description),
                },
              ),
          ],
        ),
      ),
      if (data.voidedEntries.isNotEmpty) ...[
        const SizedBox(height: 12),
        Panel(
          title: 'Reversed transactions',
          note: 'Kept for your records. They no longer count in any balance or report.',
          child: Column(
            children: [
              for (final e in data.voidedEntries)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: Text(e.description),
                  subtitle: Text(
                      '${niceDate(e.date)} · ${data.account(e.accountId)?.name ?? ''} · reversed ${e.voidedOn == null ? '' : niceDate(e.voidedOn!)}'),
                  trailing: Text(exactMoney(e.amountCents)),
                ),
            ],
          ),
        ),
      ],
    ];
  }

  Future<void> _reverse(BuildContext context, Entry e) async {
    final store = AppScope.store(context);
    final ok = await confirm(context,
        title: 'Reverse ${e.description}?',
        message:
            'The account balance goes back as if it was never recorded. The transaction stays in your history${e.occurrenceId == null ? '' : ', and the scheduled item returns to your review list'}.',
        action: 'Reverse');
    if (ok && context.mounted) {
      await trySave(context, () => store.reverseEntry(e.id));
    }
  }

  Future<void> _deleteEntry(BuildContext context, Entry e) {
    final store = AppScope.store(context);
    if (store.deleteBlocker('entries', e.id) != null &&
        e.occurrenceId != null) {
      return _reverse(context, e);
    }
    return deleteRecord(context, 'entries', e.id, e.description,
        consequence: 'The account balance changes back.');
  }
}

class RecurringTile extends StatelessWidget {
  const RecurringTile(this.payment, {super.key});
  final Recurring payment;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final r = payment;
    final next = r.datesBetween(
        store.today, store.today.add(const Duration(days: 800)));
    Future<void> flag(String column, bool value) => trySave(context, () async {
          await store.save('recurring', {'id': r.id, column: value ? 1 : 0});
        });
    final amountText = r.isIncome
        ? '${exactMoney(r.amountCents)} each time'
        : null;
    final every = r.frequency == Frequency.custom
        ? 'Every ${r.every} ${r.unit.label}'
        : r.frequency.label;
    return RecordTile(
      title: r.name,
      tags: [
        if (r.isIncome) 'Income',
        if (r.cancelled) 'Cancelled',
        if (r.trackFrom != null) 'Confirms each time',
        if (r.paused) 'Paused',
        if (r.archived) 'Archived',
        if (r.variable) 'Varies',
        if (r.endDate != null && r.endDate!.isBefore(store.today)) 'Ended',
      ],
      subtitle:
          '${r.category} · $every${next.isEmpty ? '' : ' · next ${niceDate(next.first)}'}',
      amount: amountText ?? (r.frequency == Frequency.monthly
          ? '${exactMoney(r.amountCents)} a month'
          : '${exactMoney(r.amountCents)} · ${money(monthlyFromAnnual(r.annual))} a month'),
      onEdit: () => editRecurring(context, payment: r, income: r.isIncome),
      onDelete: () => deleteRecord(context, 'recurring', r.id, r.name),
      menu: {
        r.paused ? 'Resume' : 'Pause': () =>
            trySave(context, () => store.setSchedulePaused(r.id, !r.paused)),
        r.cancelled ? 'Restore schedule' : 'Cancel future occurrences': () =>
            trySave(context,
                () => store.setScheduleCancelled(r.id, !r.cancelled)),
        r.archived ? 'Restore' : 'Archive': () => flag('archived', !r.archived),
        'History': () => showHistory(context, 'recurring', r.id, r.name),
      },
    );
  }
}

class InsuranceList extends StatefulWidget {
  const InsuranceList({super.key});

  @override
  State<InsuranceList> createState() => _InsuranceListState();
}

class _InsuranceListState extends State<InsuranceList> {
  bool _archived = false;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final active =
        data.policies.where((p) => !p.expiredOn(store.today)).toList();
    final yearly = active.fold<int>(0, (s, p) => s + p.annualPremiumCents);
    final shown = data.allPolicies
        .where((p) =>
            (_archived || !p.archived) &&
            matches(_search, [
              p.title,
              p.type.label,
              p.beneficiary,
              p.notes,
              data.member(p.memberId)?.name,
            ]))
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResponsiveGrid(
          minWidth: 165,
          children: [
            StatCard(label: 'Policies', value: '${active.length}'),
            StatCard(
                label: 'Premiums a month',
                value: money(monthlyFromAnnual(yearly))),
            StatCard(label: 'Premiums a year', value: money(yearly)),
          ],
        ),
        const SizedBox(height: 12),
        Panel(
          title: 'Insurance policies',
          note:
              'Premiums are spending. Coverage is protection and is never added to what you own.',
          action: FilledButton.icon(
            onPressed: () => editPolicy(context),
            icon: const Icon(Icons.add),
            label: const Text('Add'),
          ),
          child: Column(
            children: [
              if (data.allPolicies.length > 1)
                SearchBox(onChanged: (v) => setState(() => _search = v)),
              if (shown.isEmpty) const Missing('No policies to show.'),
              for (final p in shown)
                RecordTile(
                  title: p.title,
                  tags: [
                    p.type.label,
                    if (p.archived) 'Archived',
                    if (p.expiredOn(store.today)) 'Expired',
                    if (p.recurringId != null) 'Paid as a bill',
                  ],
                  subtitle: [
                    if (data.member(p.memberId) case final m?) m.name,
                    if (p.coverageCents > 0)
                      'Covers ${money(p.coverageCents)}',
                    if (p.renewalDate != null)
                      'Renews ${niceDate(p.renewalDate!)}',
                    if (p.expiryDate != null)
                      'Ends ${niceDate(p.expiryDate!)}',
                    if (p.beneficiary.isNotEmpty)
                      'Beneficiary: ${p.beneficiary}',
                  ].join(' · '),
                  amount: p.premiumCents == 0
                      ? 'No premium entered'
                      : '${exactMoney(p.premiumCents)} · ${p.frequency.label.toLowerCase()}',
                  onEdit: () => editPolicy(context, policy: p),
                  onDelete: () =>
                      deleteRecord(context, 'policies', p.id, p.title),
                  menu: {
                    p.archived ? 'Restore' : 'Archive': () =>
                        setArchived(context, 'policies', p.id, !p.archived),
                    'History': () =>
                        showHistory(context, 'policies', p.id, p.title),
                  },
                ),
              if (data.allPolicies.any((p) => p.archived))
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Show archived'),
                  value: _archived,
                  onChanged: (v) => setState(() => _archived = v),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class EverydayEstimates extends StatefulWidget {
  const EverydayEstimates({super.key});

  @override
  State<EverydayEstimates> createState() => _EverydayEstimatesState();
}

class _EverydayEstimatesState extends State<EverydayEstimates> {
  bool _archived = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final actual = data.actualByCategory(store.today);
    final total = data.budgets.fold<int>(0, (s, b) => s + b.monthlyCents);
    final archived = data.allBudgets.where((b) => b.archived).toList();
    Widget tile(Budget b, String? note) {
      final person = data.member(b.memberId);
      return RecordTile(
        title: b.title,
        tags: [
          if (b.name.isNotEmpty) b.category,
          if (person != null) person.name,
          if (b.isEstimate) 'Estimate',
          if (b.archived) 'Archived',
        ],
        subtitle: note,
        amount: '${money(b.monthlyCents)} a month',
        onEdit: () =>
            b.name.isEmpty && b.memberId == null && !b.archived
                ? editBudget(context, b.category)
                : editEstimate(context, budget: b),
        onDelete: () =>
            deleteRecord(context, 'budgets', b.id, '${b.title} estimate'),
        menu: {
          b.archived ? 'Restore' : 'Archive': () =>
              setArchived(context, 'budgets', b.id, !b.archived),
          'History': () => showHistory(context, 'budgets', b.id, b.title),
        },
      );
    }

    return Panel(
      title: 'Everyday spending: ${money(total)} a month',
      note:
          'Rough monthly amounts are enough. They are labelled as estimates and can be changed at any time.',
      action: FilledButton.icon(
        onPressed: () => editEstimate(context),
        icon: const Icon(Icons.add),
        label: const Text('Add another'),
      ),
      child: Column(
        children: [
          for (final category in variableCategories)
            Builder(builder: (context) {
              final own =
                  data.budgets.where((b) => b.category == category).toList();
              final spent = actual[category];
              final recorded = spent == null
                  ? ''
                  : 'Recorded this month: ${exactMoney(spent)}';
              if (own.isEmpty) {
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(category),
                  subtitle: Text(recorded.isEmpty ? 'Not estimated' : recorded),
                  trailing: TextButton(
                    onPressed: () => editBudget(context, category),
                    child: const Text('Set amount'),
                  ),
                );
              }
              return Column(
                children: [
                  for (final (i, b) in own.indexed)
                    tile(b, i == 0 && recorded.isNotEmpty ? recorded : null),
                ],
              );
            }),
          if (archived.isNotEmpty) ...[
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Show archived'),
              value: _archived,
              onChanged: (v) => setState(() => _archived = v),
            ),
            if (_archived)
              for (final b in archived) tile(b, null),
          ],
        ],
      ),
    );
  }
}
