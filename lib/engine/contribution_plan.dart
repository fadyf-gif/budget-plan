/// Planned contributions, interval by interval, against what was confirmed.
library;

import '../core/dates.dart';
import '../data/models.dart';
import 'household.dart';
import 'schedule.dart';

enum IntervalStatus { completed, adjusted, missed, due, upcoming }

class Interval {
  const Interval({
    required this.start,
    required this.end,
    required this.plannedCents,
    required this.status,
    this.contribution,
  });

  final DateTime start;

  /// The last day of the interval.
  final DateTime end;
  final int plannedCents;
  final IntervalStatus status;
  final Contribution? contribution;
  int get actualCents => contribution?.actualCents ?? 0;
}

class ContributionPlan {
  const ContributionPlan(this.intervals);
  final List<Interval> intervals;

  int get plannedCents => _sum(intervals.where((i) =>
      i.status != IntervalStatus.upcoming && i.status != IntervalStatus.due),
      (i) => i.plannedCents);
  int get completedCents => _sum(intervals, (i) => i.actualCents);
  int get missed =>
      intervals.where((i) => i.status == IntervalStatus.missed).length;
  int get adjusted =>
      intervals.where((i) => i.status == IntervalStatus.adjusted).length;
  int get completed => intervals
      .where((i) =>
          i.status == IntervalStatus.completed ||
          i.status == IntervalStatus.adjusted)
      .length;

  static int _sum(Iterable<Interval> list, int Function(Interval) f) =>
      list.fold(0, (s, i) => s + f(i));
}

/// Intervals from [start] to the one running on [today], for a regular
/// contribution of [plannedCents]. Custom schedules are not tracked.
ContributionPlan trackContributions(
  HouseholdData data, {
  int? goalId,
  int? accountId,
  required DateTime? start,
  required Frequency frequency,
  required int plannedCents,
  required DateTime today,
}) {
  if (start == null || plannedCents <= 0 || frequency == Frequency.custom) {
    return const ContributionPlan([]);
  }
  final starts = occurrences(
      anchor: start,
      frequency: frequency,
      from: start,
      to: today.add(const Duration(days: 400)));
  final result = <Interval>[];
  for (var i = 0; i < starts.length; i++) {
    final from = starts[i];
    if (from.isAfter(today)) {
      // Only the next interval is shown ahead of time.
      if (result.isNotEmpty && result.last.start.isAfter(today)) break;
    }
    final end = i + 1 < starts.length
        ? starts[i + 1].subtract(const Duration(days: 1))
        : from.add(const Duration(days: 30));
    Contribution? found;
    for (final c in data.contributions) {
      if (c.done &&
          c.periodStart == from &&
          c.goalId == goalId &&
          (goalId != null || c.accountId == accountId)) {
        found = c;
      }
    }
    final IntervalStatus status;
    if (found != null) {
      status = found.actualCents == found.plannedCents
          ? IntervalStatus.completed
          : IntervalStatus.adjusted;
    } else if (from.isAfter(today)) {
      status = IntervalStatus.upcoming;
    } else if (end.isBefore(today)) {
      status = IntervalStatus.missed;
    } else {
      status = IntervalStatus.due;
    }
    result.add(Interval(
        start: from,
        end: end,
        plannedCents: found?.plannedCents ?? plannedCents,
        status: status,
        contribution: found));
  }
  return ContributionPlan(result);
}
