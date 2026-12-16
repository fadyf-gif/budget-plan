/// The household's own action list, taken from the adviser's recommendations.
library;

import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../data/models.dart';
import '../../engine/actions.dart';
import '../../engine/advisor.dart';
import '../../engine/planning.dart';
import '../../ui/scope.dart';
import '../../ui/widgets.dart';
import 'common.dart';

class ActionsView extends StatelessWidget {
  const ActionsView(this.p, {super.key});
  final Planning p;

  Future<void> _run(BuildContext context, Future<void> Function() work) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await work();
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text('Could not save: $e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final all = store.data.actions;
    final recs = recommendations(p);
    final summary = summarizeActions(all, p.today);
    final live = all.where((a) => a.live).toList()
      ..sort((a, b) {
        final da = a.dueOn, db = b.dueOn;
        if (da == null && db == null) return a.id.compareTo(b.id);
        if (da == null) return 1;
        if (db == null) return -1;
        return da.compareTo(db);
      });
    final finished = all.where((a) => !a.live).toList().reversed.toList();
    final stale = noLongerRecommended(all, recs).map((a) => a.id).toSet();
    final suggestions = untracked(recs, all);

    Future<void> setStatus(ActionItem a, ActionStatus status) =>
        _run(context, () => store.save('actions', {
              'id': a.id,
              'status': status.dbName,
              'completed_on':
                  status == ActionStatus.done ? isoDate(p.today) : null,
            }));

    Future<void> pickDue(ActionItem a) async {
      final picked = await showDatePicker(
        context: context,
        initialDate: a.dueOn ?? p.today,
        firstDate: DateTime(2020),
        lastDate: DateTime(2100),
      );
      if (picked != null && context.mounted) {
        await _run(context,
            () => store.save('actions', {'id': a.id, 'due_on': isoDate(picked)}));
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResponsiveGrid(minWidth: 200, maxColumns: 4, children: [
          StatCard(label: 'To do', value: '${summary.open}'),
          StatCard(label: 'In progress', value: '${summary.inProgress}'),
          StatCard(
              label: 'Overdue',
              value: '${summary.overdue}',
              color: summary.overdue > 0
                  ? Theme.of(context).colorScheme.error
                  : null),
          StatCard(
              label: 'Done in 90 days',
              value: '${summary.doneRecently}',
              detail: '${summary.done} done in all'),
        ]),
        gap,
        Panel(
          title: 'Your actions',
          child: live.isEmpty
              ? const Missing(
                  'Nothing is being tracked. Add a suggestion below to start.')
              : Column(children: [
                  for (final a in live)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(a.status == ActionStatus.inProgress
                          ? Icons.timelapse
                          : Icons.radio_button_unchecked),
                      title: Text(a.title),
                      subtitle: Text([
                        a.status.label,
                        if (a.dueOn != null)
                          'due ${isoDate(a.dueOn!)}${a.overdueOn(p.today) ? ' (overdue)' : ''}',
                        if (a.amountCents != null) money(a.amountCents!),
                        if (stale.contains(a.id))
                          'no longer on the adviser\'s list, so it may be resolved',
                      ].join(' · ')),
                      trailing: PopupMenuButton<String>(
                        onSelected: (v) {
                          switch (v) {
                            case 'start':
                              setStatus(a, ActionStatus.inProgress);
                            case 'done':
                              setStatus(a, ActionStatus.done);
                            case 'due':
                              pickDue(a);
                            case 'dismiss':
                              setStatus(a, ActionStatus.dismissed);
                          }
                        },
                        itemBuilder: (_) => [
                          if (a.status == ActionStatus.open)
                            const PopupMenuItem(
                                value: 'start', child: Text('Start')),
                          const PopupMenuItem(
                              value: 'done', child: Text('Mark done')),
                          const PopupMenuItem(
                              value: 'due', child: Text('Set due date')),
                          const PopupMenuItem(
                              value: 'dismiss', child: Text('Dismiss')),
                        ],
                      ),
                    ),
                ]),
        ),
        gap,
        Panel(
          title: 'Suggested by the adviser',
          note: 'Ranked by urgency. Tracking keeps your decision and the date.',
          child: suggestions.isEmpty
              ? const Text('Every current recommendation is already tracked.')
              : Column(children: [
                  for (final r in suggestions)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(r.title),
                      subtitle: Text('${r.severity.label} · ${r.why}'),
                      trailing: TextButton(
                        onPressed: () => _run(
                            context,
                            () => store.save(
                                'actions', actionFrom(r, p.today))),
                        child: const Text('Track'),
                      ),
                    ),
                ]),
        ),
        if (finished.isNotEmpty) ...[
          gap,
          Panel(
            title: 'History',
            child: Column(children: [
              for (final a in finished)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(a.status == ActionStatus.done
                      ? Icons.check_circle_outline
                      : Icons.remove_circle_outline),
                  title: Text(a.title),
                  subtitle: Text([
                    a.status.label,
                    if (a.completedOn != null) isoDate(a.completedOn!),
                    if (a.amountCents != null) money(a.amountCents!),
                  ].join(' · ')),
                  trailing: TextButton(
                    onPressed: () => setStatus(a, ActionStatus.open),
                    child: const Text('Reopen'),
                  ),
                ),
            ]),
          ),
        ],
      ],
    );
  }
}
