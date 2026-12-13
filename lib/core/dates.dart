/// Calendar dates are stored as `yyyy-MM-dd` and handled in UTC so that
/// daylight saving changes never shift a day.
library;

DateTime dateOnly(DateTime d) => DateTime.utc(d.year, d.month, d.day);

String isoDate(DateTime d) =>
    '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

DateTime? parseDate(String? text) {
  if (text == null || text.length < 10) return null;
  final m = RegExp(r'^(\d{4})-(\d{2})-(\d{2})').firstMatch(text);
  if (m == null) return null;
  final year = int.parse(m.group(1)!);
  final month = int.parse(m.group(2)!);
  final day = int.parse(m.group(3)!);
  final result = DateTime.utc(year, month, day);
  if (result.month != month || result.day != day) return null;
  return result;
}

int daysInMonth(int year, int month) => DateTime.utc(year, month + 1, 0).day;

/// Adds whole months, clamping to the end of shorter months.
DateTime addMonths(DateTime d, int months) {
  final index = d.year * 12 + d.month - 1 + months;
  final year = index ~/ 12;
  final month = index % 12 + 1;
  final last = daysInMonth(year, month);
  return DateTime.utc(year, month, d.day > last ? last : d.day);
}

DateTime monthStart(DateTime d) => DateTime.utc(d.year, d.month);
DateTime monthEnd(DateTime d) => DateTime.utc(d.year, d.month + 1, 0);

const monthNames = [
  'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
  'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
];

String shortMonth(DateTime d) => '${monthNames[d.month - 1]} ${d.year % 100}';
String niceDate(DateTime d) => '${monthNames[d.month - 1]} ${d.day}, ${d.year}';
