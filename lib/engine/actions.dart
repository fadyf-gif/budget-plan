/// Tracking of recommendations the household has chosen to act on.
library;

import '../data/models.dart';
import 'advisor.dart';

class ActionSummary {
  const ActionSummary({
    required this.open,
    required this.inProgress,
    required this.overdue,
    required this.done,
    required this.dismissed,
    required this.doneRecently,
    required this.completedAmountCents,
  });
  final int open;
  final int inProgress;
  final int overdue;
  final int done;
  final int dismissed;

  /// Done within the last 90 days.
  final int doneRecently;

  /// Sum of the amounts attached to finished actions.
  final int completedAmountCents;

  int get live => open + inProgress;
}

ActionSummary summarizeActions(List<ActionItem> actions, DateTime today) {
  var open = 0, progress = 0, overdue = 0, done = 0, dismissed = 0;
  var recent = 0, amount = 0;
  final cutoff = today.subtract(const Duration(days: 90));
  for (final a in actions) {
    switch (a.status) {
      case ActionStatus.open:
        open++;
      case ActionStatus.inProgress:
        progress++;
      case ActionStatus.done:
        done++;
        amount += a.amountCents ?? 0;
        final when = a.completedOn;
        if (when != null && !when.isBefore(cutoff)) recent++;
      case ActionStatus.dismissed:
        dismissed++;
    }
    if (a.overdueOn(today)) overdue++;
  }
  return ActionSummary(
    open: open,
    inProgress: progress,
    overdue: overdue,
    done: done,
    dismissed: dismissed,
    doneRecently: recent,
    completedAmountCents: amount,
  );
}

/// Recommendations that have no live action yet, most urgent first.
List<Recommendation> untracked(
    List<Recommendation> recommendations, List<ActionItem> actions) {
  final tracked = {
    for (final a in actions)
      if (a.live) a.recKey,
  };
  return [
    for (final r in recommendations)
      if (!tracked.contains(r.id)) r,
  ];
}

/// Live actions whose recommendation no longer appears, which usually means
/// the underlying problem was fixed.
List<ActionItem> noLongerRecommended(
    List<ActionItem> actions, List<Recommendation> recommendations) {
  final current = {for (final r in recommendations) r.id};
  return [
    for (final a in actions)
      if (a.live && !current.contains(a.recKey)) a,
  ];
}

/// Column values for a new action taken from [r].
Map<String, Object?> actionFrom(Recommendation r, DateTime today,
    {DateTime? due}) {
  String two(int n) => n.toString().padLeft(2, '0');
  String iso(DateTime d) => '${d.year}-${two(d.month)}-${two(d.day)}';
  return {
    'rec_key': r.id,
    'title': r.title,
    'detail': r.why,
    'amount_cents': r.amountCents,
    'status': ActionStatus.open.dbName,
    'due_on': due == null ? null : iso(due),
    'created_on': iso(today),
  };
}
