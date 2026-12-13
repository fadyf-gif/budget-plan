/// All money is held as integer cents. Rates are integers too:
/// basis points (1% = 100) or parts per million (1% = 10000).
library;

/// Rounds `a * b / d` half away from zero using integer arithmetic.
int mulDivRound(int a, int b, int d) {
  assert(d > 0);
  final product = BigInt.from(a) * BigInt.from(b);
  final divisor = BigInt.from(d);
  final half = divisor ~/ BigInt.two;
  final rounded = product.isNegative
      ? -((-product + half) ~/ divisor)
      : (product + half) ~/ divisor;
  return rounded.toInt();
}

/// Parses user input such as `1,234.5` or `$80 000` into cents.
/// Returns null when the text is not a plain amount with at most two decimals.
int? parseCents(String input, {bool allowNegative = false}) {
  var text = input.replaceAll(RegExp(r'[\s,$]'), '');
  var negative = false;
  if (text.startsWith('-')) {
    if (!allowNegative) return null;
    negative = true;
    text = text.substring(1);
  }
  final match = RegExp(r'^(\d{0,12})(?:\.(\d{0,2}))?$').firstMatch(text);
  if (match == null) return null;
  final whole = match.group(1) ?? '';
  final fraction = match.group(2) ?? '';
  if (whole.isEmpty && fraction.isEmpty) return null;
  final cents = int.parse(whole.isEmpty ? '0' : whole) * 100 +
      int.parse(fraction.padRight(2, '0'));
  return negative ? -cents : cents;
}

/// Parses a percentage such as `5.25` into basis points (525).
int? parseBps(String input) =>
    parseCents(input.replaceAll('%', ''), allowNegative: true);

String formatMoney(int cents, {bool showCents = true}) {
  final negative = cents < 0;
  var value = cents.abs();
  if (!showCents) value = ((value + 50) ~/ 100) * 100;
  final whole = (value ~/ 100).toString();
  final grouped = StringBuffer();
  for (var i = 0; i < whole.length; i++) {
    if (i > 0 && (whole.length - i) % 3 == 0) grouped.write(',');
    grouped.write(whole[i]);
  }
  final fraction =
      showCents ? '.${(value % 100).toString().padLeft(2, '0')}' : '';
  return '${negative && value != 0 ? '-' : ''}\$$grouped$fraction';
}

/// Plain decimal text for editing fields and CSV (no symbol or grouping).
String centsToText(int cents) {
  final sign = cents < 0 ? '-' : '';
  final value = cents.abs();
  return '$sign${value ~/ 100}.${(value % 100).toString().padLeft(2, '0')}';
}

String formatPercent(num numerator, num denominator) {
  if (denominator == 0) return 'n/a';
  return '${(numerator * 100 / denominator).round()}%';
}
