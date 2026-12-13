import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../data/models.dart';
import '../engine/schedule.dart';
import '../ui/editors.dart';
import '../ui/scope.dart';
import '../ui/widgets.dart';

enum _Tab { bills, everyday, transactions }

class SpendingPage extends StatefulWidget {
  const SpendingPage({super.key});

  @override
  State<SpendingPage> createState() => _SpendingPageState();
}

class _SpendingPageState extends State<SpendingPage> {
  _Tab _tab = _Tab.bills;
  bool _archived = false;
  String _search = '';

  @override
  Widget build(BuildContext context) => PageBody(
        title: 'Spending',
        actions: [
          SegmentedButton<_Tab>(
            segments: const [
              ButtonSegment(value: _Tab.bills, label: Text('Bills')),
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
    final shown = data.recurring.where((r) => _archived || !r.archived).toList()
      ..sort((a, b) => b.annual.compareTo(a.annual));
    return [
      ResponsiveGrid(
        minWidth: 165,
        children: [
          StatCard(label: 'A week', value: money(weeklyFromAnnual(annual))),
          StatCard(label: 'A month', value: money(monthlyFromAnnual(annual))),
          StatCard(label: 'A year', value: money(annual)),
        ],
      ),
      const SizedBox(height: 12),
      Panel(
        title: 'Recurring payments',
        action: FilledButton.icon(
          onPressed: () => editRecurring(context),
          icon: const Icon(Icons.add),
          label: const Text('Add'),
        ),
        child: Column(
          children: [
            if (shown.isEmpty)
              const Missing(
                  'No bills yet. Add rent or mortgage, utilities, insurance and loans.'),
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
                onDelete: () => deleteRecord(
                    context, 'entries', e.id, e.description,
                    consequence: 'The account balance changes back.'),
                menu: {
                  'History': () =>
                      showHistory(context, 'entries', e.id, e.description),
                },
              ),
          ],
        ),
      ),
    ];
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
    final every = r.frequency == Frequency.custom
        ? 'Every ${r.every} ${r.unit.label}'
        : r.frequency.label;
    return RecordTile(
      title: r.name,
      tags: [
        if (r.paused) 'Paused',
        if (r.archived) 'Archived',
        if (r.variable) 'Varies',
        if (r.endDate != null && r.endDate!.isBefore(store.today)) 'Ended',
      ],
      subtitle:
          '${r.category} · $every${next.isEmpty ? '' : ' · next ${niceDate(next.first)}'}',
      amount: r.frequency == Frequency.monthly
          ? '${exactMoney(r.amountCents)} a month'
          : '${exactMoney(r.amountCents)} · ${money(monthlyFromAnnual(r.annual))} a month',
      onEdit: () => editRecurring(context, payment: r),
      onDelete: () => deleteRecord(context, 'recurring', r.id, r.name),
      menu: {
        r.paused ? 'Resume' : 'Pause': () => flag('paused', !r.paused),
        r.archived ? 'Restore' : 'Archive': () => flag('archived', !r.archived),
        'History': () => showHistory(context, 'recurring', r.id, r.name),
      },
    );
  }
}

class EverydayEstimates extends StatelessWidget {
  const EverydayEstimates({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final actual = data.actualByCategory(store.today);
    final total = data.budgets.fold<int>(0, (s, b) => s + b.monthlyCents);
    return Panel(
      title: 'Everyday spending: ${money(total)} a month',
      note:
          'Rough monthly amounts are enough. They are labelled as estimates and can be changed at any time.',
      child: Column(
        children: [
          for (final category in variableCategories)
            Builder(builder: (context) {
              final budget = data.budgets
                  .where((b) => b.category == category)
                  .toList();
              final spent = actual[category];
              final recorded = spent == null
                  ? ''
                  : 'Recorded this month: ${exactMoney(spent)}';
              if (budget.isEmpty) {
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
              final b = budget.first;
              return RecordTile(
                title: category,
                tags: [if (b.isEstimate) 'Estimate'],
                subtitle: recorded.isEmpty ? null : recorded,
                amount: '${money(b.monthlyCents)} a month',
                onEdit: () => editBudget(context, category),
                onDelete: () => deleteRecord(
                    context, 'budgets', b.id, '$category estimate'),
                menu: {
                  'History': () =>
                      showHistory(context, 'budgets', b.id, category),
                },
              );
            }),
        ],
      ),
    );
  }
}
