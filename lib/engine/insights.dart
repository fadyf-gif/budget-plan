import '../core/dates.dart';
import '../core/iterable.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'household.dart';
import 'investments.dart';

enum InsightTone { good, warning, neutral }

class Insight {
  const Insight(this.title, this.explanation, [this.tone = InsightTone.neutral]);
  final String title;

  /// The arithmetic behind the statement.
  final String explanation;
  final InsightTone tone;
}

/// Statements drawn only from records that are complete enough to support them.
List<Insight> buildInsights(HouseholdData data, DateTime today) {
  String money(int c) => formatMoney(c, showCents: false);
  final result = <Insight>[];
  final flow = data.cashFlow(today);
  final hasExpenses = flow.expensesCents > 0;
  final ready = flow.incomeComplete && flow.netMonthlyCents > 0 && hasExpenses;

  if (ready) {
    final s = flow.surplusCents;
    result.add(Insight(
      s >= 0
          ? 'Estimated monthly surplus of ${money(s)}'
          : 'Estimated monthly shortfall of ${money(-s)}',
      'Take-home pay ${money(flow.netMonthlyCents)} minus recurring ${money(flow.recurringCents)} and variable ${money(flow.variableCents)}.',
      s >= 0 ? InsightTone.good : InsightTone.warning,
    ));
    if (flow.recurringCents > 0) {
      result.add(Insight(
        'Recurring payments use ${formatPercent(flow.recurringCents, flow.netMonthlyCents)} of take-home pay',
        '${money(flow.recurringCents)} of ${money(flow.netMonthlyCents)} a month.',
        flow.recurringCents * 100 > flow.netMonthlyCents * 60
            ? InsightTone.warning
            : InsightTone.neutral,
      ));
    }
    final saved = flow.savingsCents + flow.payrollSavingsCents;
    if (saved > 0) {
      final base = flow.netMonthlyCents + flow.payrollSavingsCents;
      result.add(Insight(
        'Planned savings rate of ${formatPercent(saved, base)}',
        '${money(saved)} in planned contributions out of ${money(base)} of take-home pay (including payroll contributions).',
      ));
    }
    if (flow.unallocatedCents < 0 && flow.surplusCents >= 0) {
      result.add(Insight(
        'Planned contributions are ${money(-flow.unallocatedCents)} a month more than the surplus',
        'Contributions from take-home pay ${money(flow.savingsCents)} against a surplus of ${money(flow.surplusCents)}.',
        InsightTone.warning,
      ));
    }
  }

  final cash = data.openAccounts
      .where((a) => a.kind.isCashLike)
      .fold<int>(0, (s, a) => s + data.balanceOf(a));
  if (hasExpenses && data.openAccounts.any((a) => a.kind.isCashLike)) {
    final tenths = cash <= 0 ? 0 : cash * 10 ~/ flow.expensesCents;
    result.add(Insight(
      'Cash and savings cover about ${tenths ~/ 10}.${tenths % 10} months of expenses',
      '${money(cash)} in chequing, savings and cash divided by ${money(flow.expensesCents)} of monthly expenses.',
      tenths < 30 ? InsightTone.warning : InsightTone.good,
    ));
  }

  final annualBills = data
      .activeRecurring(today)
      .where((r) => r.frequency.name == 'annual')
      .fold<int>(0, (s, r) => s + r.amountCents);
  if (annualBills > 0) {
    result.add(Insight(
      'Yearly bills cost about ${money((annualBills + 6) ~/ 12)} a month',
      '${money(annualBills)} of once-a-year payments divided by 12. Setting this aside avoids a large one-off hit.',
    ));
  }

  final account = data.openAccounts
      .where((a) => a.kind.isInvestment && a.contributionCents > 0)
      .firstOrNull;
  if (account != null) {
    final now = data.projectAccount(account, today);
    final (years, label) = data.horizonFor(account, today.year);
    final perYear = account.contributionFrequency.perYear;
    final step = 120000 ~/ (perYear == 0 ? 12 : perYear);
    final more = project(
      startCents: 0,
      contributionCents: step,
      contributionsPerYear: perYear == 0 ? 12 : perYear,
      returnBps: account.returnBps ?? defaultReturnBps,
      feeBps: account.feeBps,
      years: years.clamp(1, 100),
    );
    final rate = (account.returnBps ?? defaultReturnBps) / 100;
    result.add(Insight(
      'An extra \$100 a month into ${account.name} could add ${money(more.futureValueCents)}',
      'On top of ${money(now.futureValueCents)} $label, assuming $rate% a year${account.returnBps == null ? ' (app assumption)' : ''}. A scenario, not a guarantee.',
    ));
  }

  final thisMonth = data.actualByCategory(today);
  final lastMonth = data.actualByCategory(addMonths(monthStart(today), -1));
  if (thisMonth.isNotEmpty && lastMonth.isNotEmpty) {
    int variable(Map<String, int> m) => m.entries
        .where((e) => variableCategories.contains(e.key))
        .fold(0, (s, e) => s + e.value);
    final a = variable(thisMonth);
    final b = variable(lastMonth);
    if (a > b) {
      result.add(Insight(
        'Recorded variable spending is already ${money(a - b)} above last month',
        '${money(a)} so far this month against ${money(b)} for all of last month.',
        InsightTone.warning,
      ));
    }
  }
  return result;
}
