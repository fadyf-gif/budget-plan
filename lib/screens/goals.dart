import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import '../engine/household.dart';
import '../ui/charts.dart';
import '../ui/alternatives_dialog.dart';
import '../ui/contribution_tracker.dart';
import '../ui/editors.dart';
import '../ui/scope.dart';
import '../ui/suggested_goals.dart';
import '../ui/widgets.dart';

class GoalsPage extends StatefulWidget {
  const GoalsPage({super.key});

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final data = AppScope.store(context).data;
    Widget heading(String title, String note, bool long) => Padding(
          padding: const EdgeInsets.fromLTRB(2, 8, 2, 8),
          child: Row(children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(title,
                      style: context.text.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700)),
                  Text(note, style: context.text.bodySmall),
                ],
              ),
            ),
            FilledButton.icon(
              onPressed: () => editGoal(context, long: long),
              icon: const Icon(Icons.add),
              label: const Text('Add'),
            ),
          ]),
        );
    bool shown(Goal g) => matches(_search, [g.name, g.category, g.notes]);
    final short = data.goals.where((g) => !g.longTerm && shown(g)).toList();
    final long = data.goals.where((g) => g.longTerm && shown(g)).toList();
    final target = data.goals
        .where((g) => !g.longTerm)
        .fold<int>(0, (s, g) => s + g.targetCents);
    final saved = data.goals.fold<int>(0, (s, g) => s + g.savedCents);
    final archived = data.allGoals.where((g) => g.archived).toList();
    return PageBody(
      title: 'Goals',
      children: [
        const SuggestedGoalsPanel(),
        if (data.goals.isNotEmpty) ...[
          ResponsiveGrid(
            minWidth: 165,
            children: [
              StatCard(label: 'Goals', value: '${data.goals.length}'),
              StatCard(label: 'Saved towards goals', value: money(saved)),
              StatCard(label: 'Savings targets', value: money(target)),
            ],
          ),
          const SizedBox(height: 8),
        ],
        if (data.goals.length > 1)
          SearchBox(onChanged: (v) => setState(() => _search = v)),
        heading('Savings goals', 'Vacation, emergency fund, car, renovation', false),
        if (short.isEmpty)
          const Panel(
              child: Missing(
                  'Add a target and date to see what to put aside each week or month.')),
        ResponsiveGrid(
          minWidth: 380,
          children: [for (final g in short) SavingsGoalCard(g)],
        ),
        const SizedBox(height: 16),
        heading('Investment goals',
            'Retirement, education, long-term wealth', true),
        if (long.isEmpty)
          const Panel(
              child: Missing(
                  'Add an investment goal to compare growth scenarios over many years.')),
        ResponsiveGrid(
          minWidth: 460,
          maxColumns: 2,
          children: [
            for (final g in long) InvestmentGoalCard(g, key: ValueKey(g.id)),
          ],
        ),
        if (archived.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Panel(
              child: ExpansionTile(
                tilePadding: EdgeInsets.zero,
                title: Text('Archived goals (${archived.length})'),
                children: [
                  for (final g in archived) _goalHeader(context, g),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

Widget _goalHeader(BuildContext context, Goal goal) => RecordTile(
      title: goal.name,
      tags: [goal.category, if (goal.archived) 'Archived'],
      onEdit: () => editGoal(context, goal: goal),
      onDelete: () => deleteRecord(context, 'goals', goal.id, goal.name),
      menu: {
        goal.archived ? 'Restore' : 'Archive': () =>
            setArchived(context, 'goals', goal.id, !goal.archived),
        'History': () => showHistory(context, 'goals', goal.id, goal.name),
        if (!goal.longTerm)
          'Other uses of this amount': () => showAlternatives(context, goal),
      },
    );

class SavingsGoalCard extends StatelessWidget {
  const SavingsGoalCard(this.goal, {super.key});
  final Goal goal;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final today = store.today;
    final plan = data.planFor(goal, today);
    if (plan == null) {
      return Panel(
        child: Column(children: [
          _goalHeader(context, goal),
          Missing('Add a target amount and date.',
              actionLabel: 'Complete',
              onAction: () => editGoal(context, goal: goal)),
        ]),
      );
    }
    final flow = data.cashFlow(today);
    // Money already promised to other goals is not available to this one.
    final others = data.goals
        .where((g) => !g.longTerm && g.id != goal.id)
        .fold<int>(0, (s, g) => s + (data.planFor(g, today)?.monthlyCents ?? 0));
    final free = flow.unallocatedCents - others;
    final late = plan.expectedDate == null ||
        plan.expectedDate!.isAfter(goal.targetDate!);

    String? warning;
    if (plan.remainingCents > 0 &&
        flow.incomeComplete &&
        flow.expensesCents > 0 &&
        plan.monthlyCents > free) {
      warning =
          'This needs ${money(plan.monthlyCents)} a month, but about ${money(free < 0 ? 0 : free)} is free after expenses, planned contributions and other goals.';
      if (free > 0) {
        final months = (plan.remainingCents + free - 1) ~/ free;
        warning =
            '$warning At that pace you would finish around ${shortMonth(addMonths(monthStart(today), months))}; consider that as the target date.';
      } else {
        warning = '$warning Review spending or lower the target first.';
      }
    }

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _goalHeader(context, goal),
          LinearProgressIndicator(value: plan.percentDone / 100, minHeight: 10),
          const SizedBox(height: 8),
          Fact('Saved',
              '${money(goal.savedCents)} of ${money(goal.targetCents)} (${plan.percentDone}%)'),
          Fact('Remaining', money(plan.remainingCents), strong: true),
          Fact('Wanted by', niceDate(goal.targetDate!)),
          if (plan.remainingCents > 0) ...[
            const Divider(),
            Fact('Each week', exactMoney(plan.weeklyCents)),
            Fact('Every two weeks', exactMoney(plan.biweeklyCents)),
            Fact('Each month', exactMoney(plan.monthlyCents)),
            if (goal.plannedCents != null) ...[
              Fact('Your plan (${goal.frequency.label.toLowerCase()})',
                  exactMoney(goal.plannedCents!)),
              Fact(
                  'Expected completion',
                  plan.expectedDate == null
                      ? 'Not reached'
                      : niceDate(plan.expectedDate!)),
              if (late)
                Text('Your planned amount finishes after the target date.',
                    style: TextStyle(color: context.colors.negative)),
            ],
          ] else
            Text('Fully funded.',
                style: TextStyle(color: context.colors.positive)),
          if (warning != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(warning,
                  style: TextStyle(color: context.colors.negative)),
            ),
          if (goal.interestBps > 0)
            Text('Includes ${goal.interestBps / 100}% interest, as you entered.',
                style: context.text.bodySmall),
          ContributionTracker(goal: goal),
        ],
      ),
    );
  }
}

class InvestmentGoalCard extends StatefulWidget {
  const InvestmentGoalCard(this.goal, {super.key});
  final Goal goal;

  @override
  State<InvestmentGoalCard> createState() => _InvestmentGoalCardState();
}

class _InvestmentGoalCardState extends State<InvestmentGoalCard> {
  // Unsaved what-if values; null means the saved assumption.
  int? _returnBps;
  int? _planned;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final saved = widget.goal;
    final rate = _returnBps ?? saved.returnBps ?? defaultReturnBps;
    final planned = _planned ?? saved.plannedCents ?? 0;
    final goal = Goal({...saved.row, 'planned_cents': planned});
    final moderate = data.projectGoal(goal, returnBps: rate);
    final conservative = data.projectGoal(goal, returnBps: rate - 200);
    final optimistic = data.projectGoal(goal, returnBps: rate + 200);
    final changed = _returnBps != null || _planned != null;
    String pct(int bps) => '${bps / 100}%';
    final sliderMax = [
      (saved.plannedCents ?? 0) * 3,
      200000,
      planned,
    ].reduce((a, b) => a > b ? a : b);

    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _goalHeader(context, saved),
          Fact('Invested so far', money(saved.savedCents)),
          Fact('Contribution (${saved.frequency.label.toLowerCase()})',
              exactMoney(planned)),
          Fact('Time horizon', '${saved.years} years'),
          ContributionTracker(goal: saved),
          const Divider(),
          Fact('Total contributions', money(moderate.contributedCents)),
          Fact('Estimated growth', money(moderate.growthCents)),
          Fact('Projected value', money(moderate.futureValueCents),
              strong: true),
          if (saved.inflationBps > 0)
            Fact('In today\'s money (${pct(saved.inflationBps)} inflation)',
                money(moderate.realValueCents)),
          const SizedBox(height: 8),
          LineGraph(
            series: [
              LineSeries('Moderate ${pct(rate)}',
                  [for (final p in moderate.points) p.valueCents]),
              LineSeries('Conservative ${pct(rate - 200)}',
                  [for (final p in conservative.points) p.valueCents],
                  dashed: true),
              LineSeries('Optimistic ${pct(rate + 200)}',
                  [for (final p in optimistic.points) p.valueCents],
                  dashed: true),
              LineSeries('Contributed',
                  [for (final p in moderate.points) p.contributedCents]),
            ],
            xLabels: [for (final p in moderate.points) 'Y${p.year}'],
          ),
          const SizedBox(height: 10),
          Text('Try a different return: ${pct(rate)}'),
          Slider(
            value: rate.clamp(-200, 1200).toDouble(),
            min: -200,
            max: 1200,
            divisions: 56,
            label: pct(rate),
            onChanged: (v) => setState(() => _returnBps = v.round()),
          ),
          Text('Try a different contribution: ${formatMoney(planned)}'),
          Slider(
            value: planned.toDouble(),
            max: sliderMax.toDouble(),
            divisions: 100,
            label: money(planned),
            onChanged: (v) =>
                setState(() => _planned = (v / 500).round() * 500),
          ),
          if (changed)
            Wrap(spacing: 8, children: [
              FilledButton(
                onPressed: () => trySave(context, () async {
                  await store.save('goals', {
                    'id': saved.id,
                    'return_bps': rate,
                    'planned_cents': planned,
                  });
                  if (mounted) {
                    setState(() {
                      _returnBps = null;
                      _planned = null;
                    });
                  }
                }),
                child: const Text('Save these assumptions'),
              ),
              TextButton(
                onPressed: () => setState(() {
                  _returnBps = null;
                  _planned = null;
                }),
                child: const Text('Reset'),
              ),
            ]),
          Text(
            '${saved.returnBps == null && _returnBps == null ? 'The 5% return is an app assumption. ' : ''}These are scenarios, not guaranteed returns.',
            style: context.text.bodySmall,
          ),
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            title: const Text('Year by year'),
            children: [
              for (final p in moderate.points.skip(1))
                Fact('Year ${p.year}: put in ${money(p.contributedCents)}',
                    money(p.valueCents)),
            ],
          ),
        ],
      ),
    );
  }
}
