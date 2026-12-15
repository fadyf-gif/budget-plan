import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../data/models.dart';
import '../engine/occurrences.dart';
import 'editors.dart';
import 'forms.dart';
import 'scope.dart';
import 'widgets.dart';

/// One screen for everything scheduled that has come due and not yet been
/// confirmed. Nothing here moves money until it is confirmed.
class DueReviewPage extends StatelessWidget {
  const DueReviewPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final groups = groupDue(store.data, store.today);
    return Scaffold(
      appBar: AppBar(title: const Text('Review what is due')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Nothing changes in your accounts until you confirm it. Each item is separate, so you can confirm, correct, skip or postpone it on its own.',
              style: context.text.bodyMedium,
            ),
            const SizedBox(height: 12),
            if (groups.isEmpty)
              const Panel(
                  title: 'All caught up',
                  child: Missing('Nothing is waiting for you.')),
            _section(context, 'Overdue income', groups.overdueIncome),
            _section(context, 'Overdue expenses', groups.overdueExpenses),
            _section(context, 'Due today', groups.dueToday),
            _section(context, 'Postponed', groups.postponed,
                note: 'You asked to be reminded later.'),
          ],
        ),
      ),
    );
  }

  Widget _section(BuildContext context, String title, List<Occurrence> items,
      {String? note}) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        title: '$title (${items.length})',
        note: note,
        child: Column(
          children: [for (final o in items) OccurrenceTile(o)],
        ),
      ),
    );
  }
}

class OccurrenceTile extends StatelessWidget {
  const OccurrenceTile(this.occurrence, {super.key});
  final Occurrence occurrence;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final o = occurrence;
    final schedule = store.scheduleOf(o);
    if (schedule == null) return const SizedBox.shrink();
    final account = store.data.account(schedule.accountId);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(spacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(schedule.name,
                style: context.text.bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600)),
            Pill(schedule.isIncome ? 'Income' : 'Expense'),
          ]),
          Text(
            '${niceDate(o.due)} · expected ${exactMoney(o.expectedCents)} · ${account?.name ?? 'No account chosen'}',
            style: context.text.bodySmall
                ?.copyWith(color: context.scheme.onSurfaceVariant),
          ),
          const SizedBox(height: 4),
          Wrap(spacing: 8, runSpacing: 4, children: [
            FilledButton(
              onPressed: () => confirmOccurrenceDialog(context, o),
              child: Text(schedule.isIncome ? 'Confirm received' : 'Confirm paid'),
            ),
            OutlinedButton(
              onPressed: () => trySave(context, () => store.skipOccurrence(o.id)),
              child: const Text('Skip'),
            ),
            PopupMenuButton<String>(
              tooltip: 'More',
              onSelected: (v) async {
                switch (v) {
                  case 'tomorrow':
                    await trySave(
                        context,
                        () => store.postponeOccurrence(
                            o.id, store.today.add(const Duration(days: 1))));
                  case 'week':
                    await trySave(
                        context,
                        () => store.postponeOccurrence(
                            o.id, store.today.add(const Duration(days: 7))));
                  case 'schedule':
                    await editRecurring(context,
                        payment: schedule, income: schedule.isIncome);
                }
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'tomorrow', child: Text('Remind me tomorrow')),
                PopupMenuItem(value: 'week', child: Text('Remind me in a week')),
                PopupMenuItem(value: 'schedule', child: Text('Edit the schedule')),
              ],
              child: const Padding(
                padding: EdgeInsets.all(8),
                child: Text('Remind me later / more'),
              ),
            ),
          ]),
        ],
      ),
    );
  }
}

/// Asks for what really happened, starting from what was expected, then
/// records it. This is the only step that touches an account.
Future<void> confirmOccurrenceDialog(
    BuildContext context, Occurrence occurrence) async {
  final store = AppScope.store(context);
  final schedule = store.scheduleOf(occurrence);
  if (schedule == null) return;
  final accounts = [
    for (final a in store.data.openAccounts) (a.id as Object, a.name),
  ];
  if (accounts.isEmpty) {
    toast(context, 'Add an account first.');
    return;
  }
  final values = await showRecordForm(
    context,
    title: schedule.isIncome
        ? 'Confirm ${schedule.name} received'
        : 'Confirm ${schedule.name} paid',
    intro:
        'Scheduled for ${niceDate(occurrence.due)}. Change anything that was different.',
    initial: {
      'amount_cents': occurrence.expectedCents,
      'occurred_on': isoDate(occurrence.due.isAfter(store.today)
          ? store.today
          : occurrence.due),
      'account_id': schedule.accountId ?? accounts.first.$1,
      'description': schedule.name,
    },
    fields: [
      const Field('amount_cents', 'Actual amount', FieldType.money,
          required: true, empty: 0),
      const Field('occurred_on', 'Date', FieldType.date, required: true),
      Field('account_id', 'Account', FieldType.choice,
          required: true, options: accounts),
      const Field('description', 'Description (optional)', FieldType.text),
    ],
    validate: (v) =>
        (v['amount_cents'] as int? ?? 0) <= 0 ? 'Enter an amount above zero.' : null,
  );
  if (values == null || !context.mounted) return;
  await trySave(
      context,
      () => store.confirmOccurrence(
            occurrence.id,
            actualCents: values['amount_cents']! as int,
            on: parseDate(values['occurred_on']! as String)!,
            accountId: values['account_id']! as int,
            description: values['description'] as String?,
          ));
}
