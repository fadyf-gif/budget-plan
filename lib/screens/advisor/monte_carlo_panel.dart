/// Monte Carlo retirement simulation shown beside the main projection.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../engine/monte_carlo.dart';
import '../../engine/retirement.dart';
import '../../ui/charts.dart';
import '../../ui/scope.dart';
import '../../ui/widgets.dart';
import 'common.dart';

class _Job {
  const _Job(this.input, this.settings);
  final RetirementInput input;
  final MonteCarloSettings settings;
}

MonteCarloResult _run(_Job job) =>
    simulateRetirement(job.input, settings: job.settings);

class MonteCarloPanel extends StatefulWidget {
  const MonteCarloPanel({required this.input, super.key});
  final RetirementInput input;

  @override
  State<MonteCarloPanel> createState() => _MonteCarloPanelState();
}

class _MonteCarloPanelState extends State<MonteCarloPanel> {
  static const _mixes = [100, 80, 60, 40, 20];
  static const _targets = [80, 90, 95];

  int? _equityPct;
  int? _target;
  MonteCarloResult? _result;
  bool _running = false;
  String? _error;

  int get _equity => _equityPct ?? _saved('mc_equity_pct') ?? 100;
  int get _targetPct => _target ?? _saved('mc_target_pct') ?? 90;
  bool get _clustering => (_saved('mc_clustering') ?? 1) == 1;
  int get _inflationVol => _saved('mc_infl_vol') ?? 100;

  int? _saved(String key) => AppScope.store(context).data.intSetting(key);

  Future<void> _remember(String key, int value) =>
      AppScope.store(context).setSetting(key, '$value');

  Future<void> _simulate() async {
    final settings = MonteCarloSettings(
      // The share volatility can be set on the Financial assumptions screen.
      volatilityBps: portfolioVolatilityBps(_equity,
          equityVolBps: AppScope.store(context)
              .data
              .assumed('volatility', equityVolatilityBps)),
      targetSuccessPct: _targetPct,
      volatilityClustering: _clustering,
      inflationVolBps: _inflationVol,
    );
    setState(() {
      _running = true;
      _error = null;
    });
    try {
      final result = await compute(_run, _Job(widget.input, settings));
      if (!mounted) return;
      setState(() => _result = result);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = 'The simulation could not run: $e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final input = widget.input;
    final r = _result;
    final volatility = portfolioVolatilityBps(_equity);
    return Panel(
      title: 'Monte Carlo: how likely is the money to last?',
      note:
          'Runs your plan 5,000 times with a different random return each year. '
          'A forecast of likelihood, not a promise.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Investment mix in the simulation',
              style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final pct in _mixes)
              ChoiceChip(
                label: Text('$pct% equity'),
                selected: pct == _equity,
                onSelected: (_) {
                  setState(() {
                    _equityPct = pct;
                    _result = null;
                  });
                  _remember('mc_equity_pct', pct);
                },
              ),
          ]),
          const SizedBox(height: 4),
          Text(
              'Assumed volatility ${rateText(volatility)} a year; the return '
              'stays at ${rateText(input.nominalReturnBps)} a year, as in the projection above.',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 10),
          Text('Market behaviour',
              style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilterChip(
              label: const Text('Bad years come in clusters'),
              selected: _clustering,
              onSelected: (v) {
                setState(() => _result = null);
                _remember('mc_clustering', v ? 1 : 0);
              },
            ),
            for (final bps in const [0, 100, 200])
              ChoiceChip(
                label: Text(bps == 0
                    ? 'Inflation fixed'
                    : 'Inflation varies ±${rateText(bps)}'),
                selected: bps == _inflationVol,
                onSelected: (_) {
                  setState(() => _result = null);
                  _remember('mc_infl_vol', bps);
                },
              ),
          ]),
          const SizedBox(height: 4),
          Text(
              'Clusters: calm and turbulent stretches alternate, so several poor years in a row are more likely than with independent draws. '
              'Inflation variability changes the real return in the years it hits. Both are assumptions, not forecasts.',
              style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 10),
          Text('Spending found for this chance of success',
              style: Theme.of(context).textTheme.labelLarge),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final pct in _targets)
              ChoiceChip(
                label: Text('$pct%'),
                selected: pct == _targetPct,
                onSelected: (_) {
                  setState(() {
                    _target = pct;
                    _result = null;
                  });
                  _remember('mc_target_pct', pct);
                },
              ),
          ]),
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
              onPressed: _running ? null : _simulate,
              icon: _running
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.casino_outlined),
              label: Text(_running ? 'Simulating…' : 'Run simulation'),
            ),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(_error!),
          ],
          if (r != null) ..._results(context, r),
        ],
      ),
    );
  }

  List<Widget> _results(BuildContext context, MonteCarloResult r) {
    final input = widget.input;
    final sustainable = r.sustainableMonthlyCents;
    final labels = [for (final b in r.bands) '${b.year}'];
    return [
      const SizedBox(height: 16),
      ResponsiveGrid(minWidth: 230, maxColumns: 4, children: [
        StatCard(
            label: 'Chance the money lasts',
            value: '${r.successPct}%',
            detail:
                '${r.rating}: ${r.successes} of ${r.runs} runs reached age ${input.planToAge} at ${money(r.spendingMonthlyCents)} a month'),
        StatCard(
            label: 'Spending for ${r.targetSuccessPct}% success',
            value: sustainable == null ? 'n/a' : money(sustainable),
            detail: 'A month after tax, today\'s dollars'),
        StatCard(
            label: 'Savings at retirement',
            value: money(r.atRetirement.p50Cents),
            detail:
                'Middle outcome. Poor (10th percentile) ${money(r.atRetirement.p10Cents)}; good (90th) ${money(r.atRetirement.p90Cents)}'),
        StatCard(
            label: 'If it fails',
            value: r.medianFailureYear == null
                ? 'No failures'
                : 'Runs out ${r.medianFailureYear}',
            detail: r.failureYears.isEmpty
                ? 'Every run lasted'
                : 'Typical year the money ran out in the ${r.failureYears.length} failed runs'),
      ]),
      const SizedBox(height: 12),
      LineGraph(
        height: 220,
        xLabels: labels,
        series: [
          LineSeries('Poor markets (10th percentile)',
              [for (final b in r.bands) b.p10Cents],
              dashed: true),
          LineSeries('Middle outcome', [for (final b in r.bands) b.p50Cents]),
          LineSeries('Good markets (90th percentile)',
              [for (final b in r.bands) b.p90Cents],
              dashed: true),
        ],
      ),
      const SizedBox(height: 8),
      Text(
          'Savings in today\'s dollars. Returns are treated as independent each year with a bell-shaped spread, '
          'so real crashes and long slumps can be worse than shown. Inflation, CPP, OAS and pensions are not random.',
          style: Theme.of(context).textTheme.bodySmall),
    ];
  }
}
