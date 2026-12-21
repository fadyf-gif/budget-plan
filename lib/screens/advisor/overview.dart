/// Summary, monthly plan, next dollar and what-if views.
library;

import 'dart:convert';

import 'package:flutter/material.dart';

import '../../core/dates.dart';
import '../../core/iterable.dart';
import '../../core/money.dart';
import '../../data/models.dart';
import '../../engine/advisor.dart';
import '../../engine/allocation.dart';
import '../../engine/household.dart';
import '../../engine/planning.dart';
import '../../engine/references.dart';
import '../../engine/report.dart';
import '../../engine/scenario.dart';
import '../../ui/forms.dart';
import '../../ui/scope.dart';
import '../../ui/widgets.dart';
import 'common.dart';

class SummaryView extends StatefulWidget {
  const SummaryView(this.p, {super.key});
  final Planning p;

  @override
  State<SummaryView> createState() => _SummaryViewState();
}

class _SummaryViewState extends State<SummaryView> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final actions = recommendations(p);
    final alerts = warnings(p);
    final shown = _all ? actions : actions.take(4).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (p.missing.isNotEmpty) ...[
          Panel(
            title: 'Information that would sharpen this',
            note: 'Nothing is guessed. Affected figures are left out or marked.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final m in p.missing) Text('• $m')],
            ),
          ),
          gap,
        ],
        if (alerts.isNotEmpty) ...[
          Panel(
            title: 'Warnings',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final w in alerts)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.warning_amber_outlined,
                        color: context.colors.negative),
                    title: Text(w.title),
                    subtitle: Text('${w.detail}\nWhat to do: ${w.action}'),
                  ),
              ],
            ),
          ),
          gap,
        ],
        Text('What to do, in order', style: context.text.titleLarge),
        Wrap(children: [
          TextButton.icon(
            onPressed:
                actions.isEmpty ? null : () => _saveReview(context, actions),
            icon: const Icon(Icons.download_outlined),
            label: const Text('Save yearly review'),
          ),
          TextButton.icon(
            onPressed: () => _saveReport(context, forAssistant: false),
            icon: const Icon(Icons.description_outlined),
            label: const Text('Full report'),
          ),
          TextButton.icon(
            onPressed: () => _saveReport(context, forAssistant: true),
            icon: const Icon(Icons.smart_toy_outlined),
            label: const Text('AI-ready brief'),
          ),
        ]),
        const SizedBox(height: 8),
        if (actions.isEmpty)
          const Panel(
              child: Missing(
                  'Add income, spending and savings to get recommendations.'))
        else
          ResponsiveGrid(
            minWidth: 420,
            maxColumns: 2,
            children: [for (final a in shown) RecommendationCard(a, p.year)],
          ),
        if (actions.length > 4)
          TextButton(
            onPressed: () => setState(() => _all = !_all),
            child: Text(
                _all ? 'Show fewer' : 'Show all ${actions.length} actions'),
          ),
        gap,
        Text('Financial health', style: context.text.titleLarge),
        const SizedBox(height: 8),
        ResponsiveGrid(
          minWidth: 250,
          maxColumns: 4,
          children: [
            for (final m in healthMetrics(p))
              StatCard(
                label: m.label,
                value: m.value,
                detail: m.formula == null
                    ? m.explanation
                    : '${m.explanation}\n= ${m.formula}',
              ),
          ],
        ),
        if (p.assumptions.isNotEmpty) ...[
          gap,
          Panel(
            title: 'Assumptions in use',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final a in p.assumptions) Text('• $a')],
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _saveReport(BuildContext context,
      {required bool forAssistant}) async {
    final p = widget.p;
    final files = AppScope.filesOf(context);
    final text = buildPlanningReport(p, forAssistant: forAssistant);
    final name = forAssistant
        ? 'planning-brief-for-ai-${p.year}.txt'
        : 'planning-report-${p.year}.txt';
    final saved = await files.save(name, utf8.encode(text));
    if (saved && context.mounted) toast(context, 'Report saved.');
  }

  Future<void> _saveReview(
      BuildContext context, List<Recommendation> actions) async {
    final p = widget.p;
    final files = AppScope.filesOf(context);
    final text = StringBuffer()
      ..writeln('Wealth review ${p.year}, prepared ${isoDate(p.today)}')
      ..writeln('Educational planning, not licensed advice.')
      ..writeln();
    for (final m in healthMetrics(p)) {
      text.writeln('${m.label}: ${m.value}');
    }
    text.writeln();
    for (var i = 0; i < actions.length; i++) {
      final a = actions[i];
      text
        ..writeln('${i + 1}. ${a.title} [${a.severity.label}]')
        ..writeln('   ${a.why}');
      if (a.amountCents != null) {
        text.writeln(
            '   Amount: ${formatMoney(a.amountCents!)} ${a.amountNote}');
      }
      text
        ..writeln('   When: ${a.when}')
        ..writeln('   Effect: ${a.impact}');
      for (final line in a.calculation) {
        text.writeln('   $line');
      }
    }
    final saved = await files.save('wealth-review-${p.year}.txt',
        utf8.encode(text.toString()));
    if (saved && context.mounted) toast(context, 'Review saved.');
  }
}

class PlanView extends StatelessWidget {
  const PlanView(this.p, {super.key});
  final Planning p;

  @override
  Widget build(BuildContext context) {
    final plan = p.allocation;
    if (plan == null) {
      return const Panel(
          child: Missing(
              'The monthly plan needs take-home pay for every earner and your spending.'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          title: 'Where each month\'s ${money(plan.incomeCents)} goes',
          note: 'Each dollar is used once; the lines add up to take-home pay.',
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DataGrid(
                columns: const ['Use', 'Amount', 'Short by'],
                rows: [
                  for (final l in plan.lines)
                    [
                      l.detail == null
                          ? l.kind.label
                          : '${l.kind.label}: ${l.detail}',
                      money(l.amountCents),
                      l.shortCents > 0 ? money(l.shortCents) : '—',
                    ],
                  ['Total', money(plan.totalCents), ''],
                ],
              ),
              Details('Why this order', [
                (
                  'Reasons',
                  [for (final l in plan.lines) '${l.kind.label}: ${l.why}']
                ),
              ]),
            ],
          ),
        ),
        if (plan.conflicts.isNotEmpty) ...[
          gap,
          Panel(
            title: 'Where the plan is stretched',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [for (final c in plan.conflicts) Text('• $c')],
            ),
          ),
        ],
        gap,
        Text('Goals', style: context.text.titleLarge),
        const SizedBox(height: 8),
        if (plan.goals.isEmpty)
          const Panel(child: Missing('No short or medium-term goals yet.'))
        else
          ResponsiveGrid(children: [for (final v in plan.goals) _goal(v)]),
      ],
    );
  }

  Widget _goal(GoalVerdict v) => Panel(
        title: v.goal.name,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(v.verdict.label),
            const SizedBox(height: 6),
            Fact('Needed a month', money(v.requiredMonthlyCents)),
            Fact('Free after higher priorities',
                money(v.availableMonthlyCents)),
            Text(v.explanation),
            for (final a in v.alternatives) Text('• $a'),
          ],
        ),
      );
}

class NextDollarView extends StatefulWidget {
  const NextDollarView(this.p, {super.key});
  final Planning p;

  @override
  State<NextDollarView> createState() => _NextDollarViewState();
}

class _NextDollarViewState extends State<NextDollarView> {
  final _amount = TextEditingController(text: '1000');

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cents = parseCents(_amount.text.trim());
    final valid = cents != null && cents > 0 && cents <= 100000000000;
    final ranked =
        valid ? nextDollars(widget.p, cents) : const <NextDollar>[];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          title: 'What should I do with my next dollars?',
          child: Align(
            alignment: Alignment.centerLeft,
            child: SizedBox(
              width: 240,
              child: TextField(
                key: const Key('next-amount'),
                controller: _amount,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: 'One-time amount',
                  prefixText: '\$ ',
                  errorText: valid ? null : 'Enter an amount above zero.',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ),
        ),
        gap,
        for (var i = 0; i < ranked.length; i++) ...[
          Panel(
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: CircleAvatar(child: Text('${i + 1}')),
              title: Text(
                  '${ranked[i].title}: ${money(ranked[i].amountCents)}'),
              subtitle: Text('${ranked[i].why}\n${ranked[i].benefit}'),
            ),
          ),
          gap,
        ],
      ],
    );
  }
}

class ScenarioView extends StatefulWidget {
  const ScenarioView(this.p, {super.key});
  final Planning p;

  @override
  State<ScenarioView> createState() => _ScenarioViewState();
}

class _ScenarioViewState extends State<ScenarioView> {
  String? _selected;
  Change? _custom;

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final presets = presetChanges(p);
    final change = _selected == 'Your own change'
        ? _custom
        : presets.where((x) => x.$1 == _selected).firstOrNull?.$2;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          title: 'Try a change',
          note: 'Nothing is saved to your records.',
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (label, _) in presets)
                ChoiceChip(
                  label: Text(label),
                  selected: _selected == label,
                  onSelected: (_) => setState(() => _selected = label),
                ),
              ActionChip(
                avatar: const Icon(Icons.edit_outlined, size: 18),
                label: const Text('Your own change'),
                onPressed: _ownChange,
              ),
            ]),
          ),
        ),
        gap,
        if (change == null)
          const Panel(child: Missing('Choose a change to compare.'))
        else
          Panel(
            title: _selected,
            child: _compare(simulate(p, const Change()), simulate(p, change)),
          ),
      ],
    );
  }

  Future<void> _ownChange() async {
    final v = await showRecordForm(
      context,
      title: 'Your own change',
      intro: 'Fill in only what changes.',
      fields: [
        const Field('invest', 'Extra invested each month', FieldType.money),
        Field('resp', 'Extra to the RESP each month', FieldType.money,
            why: _recordedRespNote(AppScope.store(context).data)),
        const Field('mortgage', 'Extra on the mortgage each month',
            FieldType.money),
        const Field('payment', 'New monthly payment or cost', FieldType.money),
        const Field('oneoff', 'One-time expense', FieldType.money),
        const Field('salary', 'Salary change', FieldType.whole,
            suffix: '%', allowNegative: true, min: -100, max: 200),
        const Field('delay', 'Retire this many years later', FieldType.whole,
            allowNegative: true, min: -10, max: 15),
      ],
    );
    if (v == null || !mounted) return;
    setState(() {
      _selected = 'Your own change';
      _custom = Change(
        investMonthlyCents: v['invest'] as int? ?? 0,
        respMonthlyCents: v['resp'] as int? ?? 0,
        mortgageMonthlyCents: v['mortgage'] as int? ?? 0,
        newPaymentMonthlyCents: v['payment'] as int? ?? 0,
        oneOffCents: v['oneoff'] as int? ?? 0,
        salaryChangePct: v['salary'] as int? ?? 0,
        retireDelayYears: v['delay'] as int? ?? 0,
      );
    });
  }

  Widget _compare(Outcome now, Outcome then) {
    String cash(int? v) => v == null ? '—' : money(v);
    String years(int? m) =>
        m == null ? '—' : '${(m / 12).toStringAsFixed(1)} years';
    String months(int t) => (t / 10).toStringAsFixed(1);
    return DataGrid(
      columns: const ['Measure', 'Now', 'With change'],
      rows: [
        ['Take-home a month', cash(now.netMonthlyCents), cash(then.netMonthlyCents)],
        ['Left over a month', cash(now.surplusMonthlyCents), cash(then.surplusMonthlyCents)],
        ['Months of emergency cover', months(now.emergencyTenths), months(then.emergencyTenths)],
        if (now.mortgagePayoffMonths != null) ...[
          ['Mortgage paid off in', years(now.mortgagePayoffMonths), years(then.mortgagePayoffMonths)],
          ['Mortgage interest still to pay', cash(now.mortgageInterestCents), cash(then.mortgageInterestCents)],
        ],
        if (now.retirementMonthlyCents != null) ...[
          ['Retirement spending a month', cash(now.retirementMonthlyCents), cash(then.retirementMonthlyCents)],
          ['Retirement target', cash(now.retirementTargetCents), cash(then.retirementTargetCents)],
          ['Savings at retirement', cash(now.atRetirementCents), cash(then.atRetirementCents)],
        ],
        for (var i = 0; i < now.education.length; i++)
          [
            '${now.education[i].$1}: RESP when studies start',
            cash(now.education[i].$2),
            cash(then.education[i].$2),
          ],
      ],
    );
  }
}

class SourcesView extends StatelessWidget {
  const SourcesView({super.key});

  @override
  Widget build(BuildContext context) => Panel(
        title: 'Reference library',
        note:
            'Figures were last compared with official sources on $rulesCheckedOn. Books are cited for general principles only.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final r in references)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(r.title),
                subtitle: SelectableText(
                    '${r.kind.label}. ${r.usedFor}${r.url.isEmpty ? '' : '\n${r.url}'}'),
              ),
          ],
        ),
      );
}

/// What the household already puts into RESPs, so a what-if asks for the
/// change on top rather than looking like the same question again.
String _recordedRespNote(HouseholdData data) {
  final monthly = data.openAccounts
          .where((a) => a.kind == AccountKind.resp)
          .fold<int>(0, (s, a) => s + a.annualContributionCents) ~/
      12;
  return monthly == 0
      ? 'On top of anything already recorded on the RESP accounts.'
      : 'On top of the ${money(monthly)} a month already recorded on your '
          'RESP accounts. Leave it empty to keep that as it is.';
}
