/// PlanInterval-by-interval confirmation of planned contributions.
library;

import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import '../engine/contribution_plan.dart';
import '../engine/schedule.dart';
import 'scope.dart';
import 'widgets.dart';

/// For one goal, or for one account's own regular contribution.
class ContributionTracker extends StatelessWidget {
  const ContributionTracker({this.goal, this.account, super.key})
      : assert((goal == null) != (account == null));
  final Goal? goal;
  final Account? account;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final today = store.today;
    final planned = goal != null ? goal!.plannedCents ?? 0 : account!.contributionCents;
    final frequency =
        goal != null ? goal!.frequency : account!.contributionFrequency;
    final toId = goal != null ? goal!.savingAccountId : account!.id;
    final fromId =
        goal != null ? goal!.fundingAccountId : account!.fundingAccountId;
    if (account != null && account!.viaPayroll) return const SizedBox.shrink();
    final plan = trackContributions(data,
        goalId: goal?.id,
        accountId: account?.id,
        start: goal != null ? goal!.planStart : account!.planStart,
        frequency: frequency,
        plannedCents: planned,
        today: today);
    if (plan.intervals.isEmpty) {
      if (planned > 0 && frequency == Frequency.custom) {
        return const Text(
            'Confirmations are not available for custom schedules.');
      }
      return const SizedBox.shrink();
    }
    // Intervals that have not started cannot be confirmed yet.
    final shown = plan.intervals.reversed
        .where((i) => i.status != IntervalStatus.upcoming)
        .take(12)
        .toList();
    final name = goal != null ? goal!.name : account!.name;

    String label(PlanInterval i) =>
        '${niceDate(i.start)} · ${exactMoney(i.plannedCents)}';
    String? note(PlanInterval i) {
      switch (i.status) {
        case IntervalStatus.completed:
          return 'Done ${niceDate(i.contribution!.date)}';
        case IntervalStatus.adjusted:
          return 'Done ${niceDate(i.contribution!.date)}: ${exactMoney(i.actualCents)} instead of ${exactMoney(i.plannedCents)}';
        case IntervalStatus.missed:
          return 'Not confirmed';
        case IntervalStatus.due:
          return 'Due now';
        case IntervalStatus.upcoming:
          return 'Coming up';
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Divider(),
        Text('Contributions', style: context.text.titleSmall),
        Fact('Planned so far', exactMoney(plan.plannedCents)),
        Fact('Confirmed', exactMoney(plan.completedCents)),
        Fact('Confirmed intervals',
            '${plan.completed}, of which ${plan.adjusted} adjusted'),
        Fact('Not confirmed', '${plan.missed}'),
        if (goal != null && goal!.targetCents > 0)
          Fact(
              'Remaining target',
              exactMoney(goal!.targetCents > goal!.savedCents
                  ? goal!.targetCents - goal!.savedCents
                  : 0)),
        for (final i in shown)
          CheckboxListTile(
            key: ValueKey('interval-${i.start.toIso8601String()}'),
            dense: true,
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            value: i.contribution != null,
            title: const Text('Contribution completed'),
            subtitle: Text('${label(i)}\n${note(i)}'),
            isThreeLine: true,
            onChanged: (_) async {
                    if (i.contribution != null) {
                      final ok = await confirm(context,
                          title: 'Undo this contribution?',
                          message:
                              'The savings and balances are put back. A reversing transaction is added and the history is kept.',
                          action: 'Undo');
                      if (ok && context.mounted) {
                        await _run(context,
                            () => store.reverseContribution(i.contribution!.id));
                      }
                    } else {
                      await _confirm(context, i, name, toId, fromId);
                    }
                  },
          ),
      ],
    );
  }

  Future<void> _run(BuildContext context, Future<void> Function() action) async {
    try {
      await action();
    } on StateError catch (e) {
      if (context.mounted) toast(context, e.message);
    }
  }

  Future<void> _confirm(BuildContext context, PlanInterval i, String name,
      int? toId, int? fromId) async {
    final store = AppScope.store(context);
    final data = store.data;
    final cash = [for (final a in data.openAccounts) if (a.kind.isCashLike) a];
    final targets = [
      for (final a in data.openAccounts)
        if (!a.kind.isLiability) a
    ];
    if (cash.isEmpty || targets.length < 2) {
      toast(context,
          'Add the account the money comes from and the account it goes to first.');
      return;
    }
    final result = await showDialog<_Confirmation>(
      context: context,
      builder: (_) => _ConfirmDialog(
          interval: i,
          name: name,
          cash: cash,
          targets: targets,
          from: fromId,
          to: toId,
          today: store.today,
          data: data,
          goalId: goal?.id),
    );
    if (result == null || !context.mounted) return;
    await _run(
        context,
        () => store.confirmContribution(
              goalId: goal?.id,
              toId: result.to,
              fromId: result.from,
              periodStart: i.start,
              periodEnd: i.end,
              plannedCents: i.plannedCents,
              actualCents: result.cents,
              on: result.on,
              existingEntryId: result.entryId,
            ));
  }
}

class _Confirmation {
  const _Confirmation(this.cents, this.on, this.from, this.to, this.entryId);
  final int cents;
  final DateTime on;
  final int from;
  final int to;
  final int? entryId;
}

class _ConfirmDialog extends StatefulWidget {
  const _ConfirmDialog({
    required this.interval,
    required this.name,
    required this.cash,
    required this.targets,
    required this.from,
    required this.to,
    required this.today,
    required this.data,
    required this.goalId,
  });
  final PlanInterval interval;
  final String name;
  final List<Account> cash;
  final List<Account> targets;
  final int? from;
  final int? to;
  final DateTime today;
  final dynamic data;
  final int? goalId;

  @override
  State<_ConfirmDialog> createState() => _ConfirmDialogState();
}

class _ConfirmDialogState extends State<_ConfirmDialog> {
  late final amount =
      TextEditingController(text: centsToText(widget.interval.plannedCents));
  late int? from = widget.cash.any((a) => a.id == widget.from)
      ? widget.from
      : (widget.cash.length == 1
          ? widget.cash.first.id
          : _onlySalaryAccount());
  late int? to = widget.targets.any((a) => a.id == widget.to)
      ? widget.to
      : null;
  late DateTime on = widget.today.isBefore(widget.interval.start)
      ? widget.interval.start
      : widget.today;
  int? entryId;
  String? error;

  /// With one account marked for pay, savings come from there by default.
  int? _onlySalaryAccount() {
    final marked = [
      for (final a in widget.cash)
        if (a.salaryMemberId != null) a.id
    ];
    return marked.length == 1 ? marked.first : null;
  }

  /// Transfers already recorded into the chosen account in this interval and
  /// not yet counted for another confirmation.
  List<Entry> get existing {
    if (to == null) return const [];
    final used = {
      for (final c in widget.data.contributions as List<Contribution>)
        if (c.done && c.entryId != null) c.entryId
    };
    return [
      for (final e in widget.data.entries as List<Entry>)
        if (e.type == 'transfer' &&
            e.destinationId == to &&
            !used.contains(e.id) &&
            !e.date.isBefore(widget.interval.start) &&
            !e.date.isAfter(widget.interval.end))
          e
    ];
  }

  @override
  Widget build(BuildContext context) {
    final found = existing;
    return AlertDialog(
      title: Text('Confirm ${widget.name}'),
      content: SizedBox(
        width: 380,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('PlanInterval starting ${niceDate(widget.interval.start)}'),
              const SizedBox(height: 8),
              TextField(
                key: const ValueKey('confirm-amount'),
                controller: amount,
                enabled: entryId == null,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                    labelText: 'Amount actually contributed',
                    prefixText: '\$ ',
                    helperText: 'Planned ${exactMoney(widget.interval.plannedCents)}'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                key: const ValueKey('confirm-from'),
                initialValue: from,
                decoration: const InputDecoration(labelText: 'Taken from'),
                items: [
                  for (final a in widget.cash)
                    DropdownMenuItem(value: a.id, child: Text(a.name)),
                ],
                onChanged: (v) => setState(() => from = v),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                key: const ValueKey('confirm-to'),
                initialValue: to,
                decoration: const InputDecoration(labelText: 'Put into'),
                items: [
                  for (final a in widget.targets)
                    if (a.id != from)
                      DropdownMenuItem(value: a.id, child: Text(a.name)),
                ],
                onChanged: (v) => setState(() {
                  to = v;
                  entryId = null;
                }),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: entryId != null
                    ? null
                    : () async {
                        final picked = await showDatePicker(
                          context: context,
                          initialDate: on,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                        );
                        if (picked != null) setState(() => on = dateOnly(picked));
                      },
                icon: const Icon(Icons.event),
                label: Text('Date: ${niceDate(on)}'),
              ),
              if (found.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text('A transfer is already recorded. Use it so the money is not deducted twice:',
                    style: context.text.bodySmall),
                for (final e in found)
                  RadioListTile<int?>(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    value: e.id,
                    groupValue: entryId,
                    title: Text('${exactMoney(e.amountCents)} on ${niceDate(e.date)}'),
                    onChanged: (v) => setState(() => entryId = v),
                  ),
                if (entryId != null)
                  TextButton(
                      onPressed: () => setState(() => entryId = null),
                      child: const Text('Record a new transfer instead')),
              ],
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                    'This is a transfer between your accounts, not spending.',
                    style: context.text.bodySmall),
              ),
              if (error != null)
                Text(error!, style: TextStyle(color: context.colors.negative)),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel')),
        FilledButton(
          onPressed: () {
            final cents = entryId != null
                ? 1
                : parseCents(amount.text);
            if (from == null || to == null) {
              setState(() => error = 'Choose both accounts.');
            } else if (cents == null || cents <= 0) {
              setState(() => error = 'Enter an amount above zero.');
            } else {
              Navigator.pop(
                  context, _Confirmation(cents, on, from!, to!, entryId));
            }
          },
          child: const Text('Confirm'),
        ),
      ],
    );
  }
}
