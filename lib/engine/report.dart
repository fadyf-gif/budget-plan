/// Plain-language planning report built only from numbers the engines already
/// computed. Nothing here calculates a new financial figure; it words results,
/// and lists assumptions and limits next to them so they can be checked.
library;

import '../core/dates.dart';
import '../core/money.dart';
import 'actions.dart';
import 'advisor.dart';
import 'monte_carlo.dart';
import 'planning.dart';

/// Things the app does not model, stated in every report.
const reportLimits = <String>[
  'Tax tables are Ontario only (federal plus Ontario). Other provinces are not supported.',
  'Dividends, foreign income and pension splitting are not modelled.',
  'Monte Carlo uses normally distributed log returns with fixed volatility; real markets have fatter tails and clustering.',
  'No historical market data is built in. Risk statistics use returns you enter.',
  'The working database is not encrypted; encrypted backups are available.',
  'This is educational planning, not licensed financial, tax or legal advice.',
];

String monteCarloSentence(MonteCarloResult r) {
  final pct = r.runs == 0 ? 0 : (r.successes * 100 / r.runs).round();
  final verdict = pct >= r.targetSuccessPct
      ? 'meets your ${r.targetSuccessPct}% target'
      : 'is below your ${r.targetSuccessPct}% target';
  return 'In $pct% of ${r.runs} simulated market paths the money lasted to the '
      'end of the plan, which $verdict.';
}

/// The full report. [monteCarlo] is optional; when absent the report says the
/// simulation has not been run rather than guessing.
String buildPlanningReport(
  Planning p, {
  MonteCarloResult? monteCarlo,
  bool forAssistant = false,
}) {
  final out = StringBuffer();
  if (forAssistant) {
    out
      ..writeln('INSTRUCTIONS FOR THE AI ASSISTANT')
      ..writeln('The figures below were computed by the app. Explain and '
          'prioritise them in plain language. Do not recalculate, change or '
          'invent figures. If something is missing, say so and ask the user.')
      ..writeln();
  }
  out
    ..writeln('Financial planning report ${p.year}')
    ..writeln('Prepared ${isoDate(p.today)}')
    ..writeln();

  out.writeln('1. Where you stand');
  for (final m in healthMetrics(p)) {
    out.writeln('- ${m.label}: ${m.value}. ${m.explanation}');
  }
  out.writeln();

  final recs = recommendations(p);
  out.writeln('2. What to do, in order');
  if (recs.isEmpty) {
    out.writeln('No recommendations yet: add income, spending and savings.');
  }
  for (var i = 0; i < recs.length; i++) {
    final a = recs[i];
    out.writeln('${i + 1}. ${a.title} [${a.severity.label}] - ${a.why}');
    if (a.amountCents != null) {
      out.writeln('   Amount: ${formatMoney(a.amountCents!)} ${a.amountNote}');
    }
    out.writeln('   When: ${a.when}. Effect: ${a.impact}');
  }
  out.writeln();

  out.writeln('3. Retirement durability');
  out.writeln(monteCarlo == null
      ? 'The Monte Carlo simulation has not been run in this session. Open '
          'Advisor, Commitments and run it to add the result.'
      : monteCarloSentence(monteCarlo));
  out.writeln();

  final s = summarizeActions(p.data.actions, p.today);
  out.writeln('4. Action tracking');
  out.writeln('${s.live} in progress or open (${s.overdue} overdue), '
      '${s.done} done (${s.doneRecently} in the last 90 days), '
      '${s.dismissed} dismissed.');
  out.writeln();

  out.writeln('5. Assumptions in use');
  if (p.assumptions.isEmpty) out.writeln('None recorded.');
  for (final a in p.assumptions) {
    out.writeln('- $a');
  }
  out.writeln();

  out.writeln('6. Information that would sharpen this');
  if (p.missing.isEmpty) out.writeln('Nothing flagged.');
  for (final m in p.missing) {
    out.writeln('- $m');
  }
  out.writeln();

  out.writeln('7. Limits of this report');
  for (final l in reportLimits) {
    out.writeln('- $l');
  }
  return out.toString();
}
