import '../core/dates.dart';
import '../data/models.dart';
import 'household.dart';

/// Everything waiting for an answer, grouped the way the review shows it.
class DueGroups {
  const DueGroups({
    this.overdueIncome = const [],
    this.overdueExpenses = const [],
    this.dueToday = const [],
    this.postponed = const [],
  });

  final List<Occurrence> overdueIncome;
  final List<Occurrence> overdueExpenses;
  final List<Occurrence> dueToday;

  /// Waiting, but the household asked to be reminded later.
  final List<Occurrence> postponed;

  /// What should interrupt the household today.
  int get count =>
      overdueIncome.length + overdueExpenses.length + dueToday.length;
  bool get isEmpty => count == 0 && postponed.isEmpty;
}

/// Sorts pending occurrences into overdue income, overdue expenses and due
/// today. Each occurrence stays separate, oldest first.
DueGroups groupDue(HouseholdData data, DateTime today) {
  bool income(Occurrence o) =>
      data.recurringIncome.any((r) => r.id == o.recurringId);
  final known = {
    for (final r in [...data.recurring, ...data.recurringIncome]) r.id,
  };
  final overdueIncome = <Occurrence>[];
  final overdueExpenses = <Occurrence>[];
  final dueToday = <Occurrence>[];
  final postponed = <Occurrence>[];
  for (final o in data.occurrences) {
    if (!o.pending || !known.contains(o.recurringId)) continue;
    if (o.due.isAfter(today)) continue;
    final later = o.remindOn != null && o.remindOn!.isAfter(today);
    if (later) {
      postponed.add(o);
    } else if (!o.due.isBefore(today)) {
      dueToday.add(o);
    } else if (income(o)) {
      overdueIncome.add(o);
    } else {
      overdueExpenses.add(o);
    }
  }
  return DueGroups(
    overdueIncome: overdueIncome,
    overdueExpenses: overdueExpenses,
    dueToday: dueToday,
    postponed: postponed,
  );
}
