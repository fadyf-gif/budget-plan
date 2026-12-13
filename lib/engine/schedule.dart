import '../core/dates.dart';
import '../core/money.dart';

enum Frequency {
  weekly('Weekly', 52),
  biweekly('Every two weeks', 26),
  semimonthly('Twice a month', 24),
  monthly('Monthly', 12),
  quarterly('Every three months', 4),
  semiannual('Twice a year', 2),
  annual('Once a year', 1),
  custom('Custom interval', 0);

  const Frequency(this.label, this.perYear);
  final String label;
  final int perYear;

  static Frequency parse(String? name) => Frequency.values.firstWhere(
        (f) => f.name == name,
        orElse: () => Frequency.monthly,
      );
}

enum IntervalUnit {
  days('days'),
  weeks('weeks'),
  months('months');

  const IntervalUnit(this.label);
  final String label;

  static IntervalUnit parse(String? name) => IntervalUnit.values.firstWhere(
        (u) => u.name == name,
        orElse: () => IntervalUnit.months,
      );
}

/// Annual equivalent of an amount paid at [frequency].
int annualCents(
  int amountCents,
  Frequency frequency, {
  int every = 1,
  IntervalUnit unit = IntervalUnit.months,
}) {
  if (frequency != Frequency.custom) return amountCents * frequency.perYear;
  final n = every < 1 ? 1 : every;
  switch (unit) {
    case IntervalUnit.days:
      return mulDivRound(amountCents, 36525, n * 100);
    case IntervalUnit.weeks:
      return mulDivRound(amountCents, 52, n);
    case IntervalUnit.months:
      return mulDivRound(amountCents, 12, n);
  }
}

int monthlyFromAnnual(int annual) => mulDivRound(annual, 1, 12);
int weeklyFromAnnual(int annual) => mulDivRound(annual, 1, 52);

/// Payment dates in [from]..[to] (inclusive) for a schedule anchored on
/// [anchor], limited to [start] and [end] when supplied.
List<DateTime> occurrences({
  required DateTime anchor,
  required Frequency frequency,
  required DateTime from,
  required DateTime to,
  DateTime? start,
  DateTime? end,
  int every = 1,
  IntervalUnit unit = IntervalUnit.months,
}) {
  var low = from;
  var high = to;
  if (start != null && start.isAfter(low)) low = start;
  if (end != null && end.isBefore(high)) high = end;
  if (high.isBefore(low)) return const [];

  final result = <DateTime>[];
  void add(DateTime d) {
    if (!d.isBefore(low) && !d.isAfter(high)) result.add(d);
  }

  void byDays(int step) {
    var offset = low.difference(anchor).inDays ~/ step - 1;
    while (true) {
      final d = anchor.add(Duration(days: offset * step));
      if (d.isAfter(high)) break;
      add(d);
      offset++;
    }
  }

  // Each date is derived from the anchor, so a payment on the 31st returns to
  // the 31st after a short month.
  void byMonths(int step) {
    final gap = (low.year - anchor.year) * 12 + low.month - anchor.month;
    var k = gap ~/ step - 1;
    while (true) {
      final d = addMonths(anchor, k * step);
      if (d.isAfter(high)) break;
      add(d);
      k++;
    }
  }

  final n = every < 1 ? 1 : every;
  switch (frequency) {
    case Frequency.weekly:
      byDays(7);
    case Frequency.biweekly:
      byDays(14);
    case Frequency.semimonthly:
      final first = anchor.day > 15 ? anchor.day - 15 : anchor.day;
      var month = monthStart(low);
      while (!month.isAfter(high)) {
        final last = daysInMonth(month.year, month.month);
        add(DateTime.utc(month.year, month.month, first));
        add(DateTime.utc(
            month.year, month.month, first + 15 > last ? last : first + 15));
        month = addMonths(month, 1);
      }
    case Frequency.monthly:
      byMonths(1);
    case Frequency.quarterly:
      byMonths(3);
    case Frequency.semiannual:
      byMonths(6);
    case Frequency.annual:
      byMonths(12);
    case Frequency.custom:
      switch (unit) {
        case IntervalUnit.days:
          byDays(n);
        case IntervalUnit.weeks:
          byDays(7 * n);
        case IntervalUnit.months:
          byMonths(n);
      }
  }
  return result;
}
