import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../data/models.dart';
import '../engine/advisor.dart';
import '../engine/assumptions.dart';
import '../engine/household.dart';
import '../engine/insights.dart';
import '../engine/occurrences.dart';
import '../engine/planning.dart';
import '../ui/assumptions_view.dart';
import '../ui/breakdown.dart';
import '../ui/charts.dart';
import '../ui/due_review.dart';
import '../ui/premium.dart';
import '../ui/editors.dart';
import '../ui/prompts.dart';
import '../ui/scope.dart';
import '../ui/widgets.dart';
import 'checklist.dart';
import 'shell.dart';

class OverviewPage extends StatefulWidget {
  const OverviewPage({required this.go, super.key});
  final void Function(Section) go;

  @override
  State<OverviewPage> createState() => _OverviewPageState();
}

class _OverviewPageState extends State<OverviewPage> {
  bool _gross = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final today = store.today;
    final flow = data.cashFlow(today);
    final colors = context.colors;
    final insights = buildInsights(data, today);
    final missing = checklist(data).where((c) => !c.done).toList();
    final dueAssumptions = dueForReview(assumptionsFor(data), today);

    final income = _gross ? flow.grossMonthlyCents : flow.netMonthlyCents;
    final incomeKnown =
        _gross ? flow.grossMonthlyCents > 0 : flow.incomeComplete;
    final incomeLabel = _gross ? 'Gross income' : 'Take-home pay';

    final history = data.netWorthHistory(today);
    final lastMonthWorth = history.length > 1 ? history[history.length - 2].$2 : null;
    final worth = data.netWorthCents();
    final thisMonth = data.actualByCategory(today);
    final lastMonth = data.actualByCategory(addMonths(monthStart(today), -1));
    final planned = data.plannedByCategory(today);
    int total(Map<String, int> m) => m.values.fold(0, (a, b) => a + b);

    Widget needIncome() => Missing(
          data.earners.isEmpty
              ? 'Add an income earner to see this.'
              : 'Take-home pay is unknown for at least one earner.',
          actionLabel: 'Complete income',
          onAction: () => widget.go(Section.household),
        );

    final categories = planned.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final topCategories = categories.take(7).toList();
    final otherPlanned =
        categories.skip(7).fold<int>(0, (s, e) => s + e.value);

    final assets = <String, int>{};
    final debts = <String, int>{};
    for (final a in data.openAccounts) {
      final balance = data.balanceOf(a);
      final into = a.kind.isLiability ? debts : assets;
      into[a.kind.label] = (into[a.kind.label] ?? 0) + balance;
    }
    final growth = data.openAccounts
        .where((a) => a.kind.isInvestment && data.balanceOf(a) + a.contributionCents > 0)
        .toList();
    var combined = <int>[];
    if (growth.isNotEmpty) {
      final projections = [for (final a in growth) data.projectAccount(a, today)];
      final years = projections
          .map((p) => p.points.length)
          .reduce((a, b) => a < b ? a : b);
      combined = [
        for (var i = 0; i < years; i++)
          projections.fold<int>(0, (s, p) => s + p.points[i].valueCents),
      ];
    }
    final upcoming = data.upcoming(today, days: 14);
    final advice = recommendations(Planning.of(data, today));
    final headline = advice.isEmpty ? null : advice.first;

    final (standing, standingColour) = switch ((
      data.openAccounts.isEmpty,
      lastMonthWorth,
      flow.incomeComplete,
    )) {
      (true, _, _) => (
          'Add an account to see where the household stands.',
          colors.muted
        ),
      (false, null, _) => (
          'Recorded from ${data.openAccounts.length} '
              '${data.openAccounts.length == 1 ? 'account' : 'accounts'}. '
              'A month-to-month comparison appears once there is an earlier month.',
          colors.muted
        ),
      (false, final previous?, final complete) => (
          '${worth >= previous ? 'Up' : 'Down'} '
              '${money((worth - previous).abs())} since last month'
              '${complete ? '.' : ', though take-home pay is not complete yet.'}',
          worth >= previous ? colors.positive : colors.negative
        ),
    };

    return PageBody(
      title: data.name,
      subtitle: 'Overview for ${niceDate(today)}',
      actions: [
        SegmentedButton<bool>(
          segments: const [
            ButtonSegment(value: false, label: Text('Net')),
            ButtonSegment(value: true, label: Text('Gross')),
          ],
          selected: {_gross},
          onSelectionChanged: (v) => setState(() => _gross = v.first),
        ),
        FilledButton.icon(
          onPressed: () => editEntry(context),
          icon: const Icon(Icons.add),
          label: const Text('Transaction'),
        ),
      ],
      children: [
        DashboardIntro(
          eyebrow: 'Net worth',
          cents: worth,
          known: data.openAccounts.isNotEmpty,
          standing: standing,
          standingColor: standingColour,
          secondary: [
            HeadlineFigure(
                label: '$incomeLabel / month',
                cents: income,
                known: incomeKnown,
                detail: incomeKnown ? '${money(income * 12)} a year' : 'Not yet known'),
            HeadlineFigure(
              label: 'Monthly surplus',
              cents: flow.surplusCents,
              known: flow.incomeComplete,
              color: !flow.incomeComplete
                  ? null
                  : (flow.surplusCents < 0 ? colors.negative : colors.positive),
              detail: flow.incomeComplete
                  ? 'Take-home minus expenses'
                  : 'Income is incomplete',
            ),
          ],
        ),
        const SizedBox(height: 12),
        if (groupDue(data, today).count > 0) ...[
          Panel(
            title: 'Waiting for your confirmation',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.notifications_active_outlined),
              title: Text(
                  '${groupDue(data, today).count} scheduled ${groupDue(data, today).count == 1 ? 'item is' : 'items are'} due'),
              subtitle: const Text(
                  'Nothing changes in your accounts until you confirm.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => const DueReviewPage())),
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (dueAssumptions.isNotEmpty) ...[
          Panel(
            title: 'Figures to review (${dueAssumptions.length})',
            note: 'This app has no internet connection, so it cannot tell '
                'when a government figure changes.',
            child: Column(children: [
              for (final a in dueAssumptions.take(3))
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  isThreeLine: true,
                  dense: true,
                  leading: const Icon(Icons.fact_check_outlined),
                  title: Text(
                      '${a.spec.label}: ${assumptionValueText(a)}'),
                  subtitle: Text([
                    a.reviewedOn == null
                        ? 'Never checked on this device'
                        : 'Last checked ${isoDate(a.reviewedOn!)}',
                    a.spec.affects,
                  ].join(' · ')),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showAssumptionSheet(context, a),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: Wrap(spacing: 8, children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).push(
                        MaterialPageRoute<void>(
                            builder: (_) => const AssumptionsPage())),
                    child: Text(dueAssumptions.length > 3
                        ? 'See all ${dueAssumptions.length}'
                        : 'Open financial assumptions'),
                  ),
                  TextButton(
                    onPressed: () => trySave(context, () async {
                      for (final a in dueAssumptions) {
                        await store.reviewAssumption(a.key, status: a.status);
                      }
                    }),
                    child: const Text('I have looked at these'),
                  ),
                ]),
              ),
            ]),
          ),
          const SizedBox(height: 12),
        ],
        if (missing.isNotEmpty) ...[
          Panel(
            title: 'Finish setting up',
            note: 'Figures below only include what you have entered.',
            child: Column(
              children: [
                for (final item in missing)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    leading: const Icon(Icons.radio_button_unchecked),
                    title: Text(item.title),
                    subtitle: Text(item.why),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => widget.go(item.section),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (headline != null) ...[
          FeatureCard(
            eyebrow: '${headline.severity.label} · ${niceDate(today)}',
            title: headline.title,
            action: FilledButton(
              onPressed: () => widget.go(Section.advisor),
              child: const Text('See the reasoning'),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(headline.why),
                if (headline.impact.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(headline.impact),
                ],
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        const RegisteredPrompts(),
        ResponsiveGrid(
          minWidth: 165,
          maxColumns: 4,
          children: [
            StatCard(
              label: 'Expenses / month',
              value: money(flow.expensesCents),
              detail:
                  '${money(flow.recurringCents)} recurring, ${money(flow.variableCents)} everyday',
            ),
            StatCard(label: 'Assets', value: money(data.assetsCents())),
            StatCard(label: 'Debts', value: money(data.liabilitiesCents())),
            StatCard(
                label: 'Registered savings',
                value: money(data.registeredCents)),
            StatCard(
              label: 'Planned saving / month',
              value: money(flow.savingsCents + flow.payrollSavingsCents),
              detail: flow.payrollSavingsCents > 0
                  ? '${money(flow.payrollSavingsCents)} of it through pay'
                  : null,
            ),
          ],
        ),
        if (data.openAccounts.isNotEmpty) ...[
          const SizedBox(height: 12),
          const NetWorthBreakdownPanel(),
        ],
        const SizedBox(height: 12),
        ResponsiveGrid(
          minWidth: 380,
          maxColumns: 2,
          children: [
            Panel(
              title: 'Income and expenses',
              note: 'Monthly',
              child: !incomeKnown
                  ? needIncome()
                  : Bars([
                      Slice(incomeLabel, income),
                      Slice('Expenses', flow.expensesCents,
                          color: colors.negative),
                    ]),
            ),
            Panel(
              title: 'Where income goes',
              note: _gross ? 'Share of gross pay' : 'Share of take-home pay',
              child: !incomeKnown || income == 0
                  ? needIncome()
                  : Donut([
                      if (_gross && flow.incomeComplete)
                        Slice('Tax and payroll', flow.grossMonthlyCents - flow.netMonthlyCents),
                      Slice('Expenses', flow.expensesCents),
                      Slice('Planned saving', flow.savingsCents),
                      Slice(
                          'Unassigned',
                          (_gross ? flow.netMonthlyCents : income) -
                              flow.expensesCents -
                              flow.savingsCents),
                    ], centre: money(income)),
            ),
            Panel(
              title: 'Expenses by category',
              note: 'Planned, per month',
              child: categories.isEmpty
                  ? Missing('No bills or spending estimates yet.',
                      actionLabel: 'Add spending',
                      onAction: () => widget.go(Section.spending))
                  : Donut([
                      for (final e in topCategories) Slice(e.key, e.value),
                      if (otherPlanned > 0) Slice('Other', otherPlanned),
                    ]),
            ),
            Panel(
              title: 'Planned and actual spending',
              note: 'This month against your plan and last month',
              child: thisMonth.isEmpty && lastMonth.isEmpty
                  ? Missing(
                      'Record transactions to compare them with your estimates.',
                      actionLabel: 'Record a transaction',
                      onAction: () => editEntry(context))
                  : Bars([
                      Slice('Planned per month', total(planned)),
                      Slice('Recorded this month so far', total(thisMonth)),
                      Slice('Recorded last month', total(lastMonth)),
                    ]),
            ),
            Panel(
              title: 'Assets and debts',
              child: assets.isEmpty && debts.isEmpty
                  ? Missing('Add accounts to see what you own and owe.',
                      actionLabel: 'Add accounts',
                      onAction: () => widget.go(Section.wealth))
                  : Column(children: [
                      Donut([
                        Slice('Assets', data.assetsCents(), color: colors.positive),
                        Slice('Debts', data.liabilitiesCents(), color: colors.negative),
                      ], centre: money(worth)),
                      const SizedBox(height: 8),
                      for (final e in assets.entries) Fact(e.key, money(e.value)),
                      for (final e in debts.entries)
                        Fact(e.key, '- ${money(e.value)}'),
                    ]),
            ),
            Panel(
              title: 'Net worth over time',
              child: history.length < 2
                  ? const Missing(
                      'A trend appears once balances span two months. Update balances as they change.')
                  : LineGraph(
                      series: [
                        LineSeries('Net worth', [for (final h in history) h.$2]),
                      ],
                      xLabels: [for (final h in history) shortMonth(h.$1)],
                    ),
            ),
            Panel(
              title: 'Goal progress',
              child: data.goals.where((g) => g.targetCents > 0).isEmpty
                  ? Missing('No savings goals yet.',
                      actionLabel: 'Add a goal',
                      onAction: () => widget.go(Section.goals))
                  : Column(children: [
                      for (final g in data.goals.where((g) => g.targetCents > 0))
                        _GoalProgress(data, g),
                    ]),
            ),
            Panel(
              title: 'Investment growth',
              note: combined.isEmpty
                  ? null
                  : 'All investment accounts together. A scenario using each account\'s return assumption (5% if not set).',
              child: combined.length < 2
                  ? Missing('Add an investment or registered account.',
                      actionLabel: 'Add account',
                      onAction: () => widget.go(Section.wealth))
                  : LineGraph(
                      series: [LineSeries('Projected value', combined)],
                      xLabels: [
                        for (var i = 0; i < combined.length; i++)
                          '${today.year + i}',
                      ],
                    ),
            ),
            Panel(
              title: 'Insights',
              action: TextButton(
                  onPressed: () => widget.go(Section.reports),
                  child: const Text('All')),
              child: insights.isEmpty
                  ? const Missing(
                      'Insights appear once income and expenses are complete.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final i in insights.take(3)) InsightRow(i),
                      ],
                    ),
            ),
            Panel(
              title: 'Due in the next 14 days',
              child: upcoming.isEmpty
                  ? const Missing(
                      'Nothing dated. Add payment dates to recurring bills.')
                  : Column(children: [
                      for (final (date, r) in upcoming.take(8))
                        Fact('${niceDate(date)} · ${r.name}',
                            exactMoney(r.amountCents)),
                    ]),
            ),
          ],
        ),
      ],
    );
  }
}

class _GoalProgress extends StatelessWidget {
  const _GoalProgress(this.data, this.goal);
  final HouseholdData data;
  final Goal goal;

  @override
  Widget build(BuildContext context) {
    final share = (goal.savedCents / goal.targetCents).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Fact(goal.name,
              '${money(goal.savedCents)} of ${money(goal.targetCents)}'),
          LinearProgressIndicator(value: share, minHeight: 8),
        ],
      ),
    );
  }
}

class InsightRow extends StatelessWidget {
  const InsightRow(this.insight, {super.key});
  final Insight insight;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (insight.tone) {
      InsightTone.good => (Icons.check_circle_outline, context.colors.positive),
      InsightTone.warning => (Icons.error_outline, context.colors.negative),
      InsightTone.neutral => (Icons.lightbulb_outline, context.scheme.primary),
    };
    return ListTile(
      contentPadding: EdgeInsets.zero,
      leading: Icon(icon, color: color),
      title: Text(insight.title),
      subtitle: Text(insight.explanation),
    );
  }
}
