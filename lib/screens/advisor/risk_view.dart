/// Investment risk: where the household's portfolio stands, the range of
/// outcomes, the cost of fees, and a checker for a pasted return history.
library;

import 'package:flutter/material.dart';

import '../../engine/monte_carlo.dart';
import '../../engine/planning.dart';
import '../../data/models.dart';
import '../../engine/portfolio.dart';
import '../../engine/risk.dart';
import '../../ui/widgets.dart';
import 'common.dart';

class InvestmentRiskView extends StatefulWidget {
  const InvestmentRiskView(this.p, {super.key});
  final Planning p;

  @override
  State<InvestmentRiskView> createState() => _InvestmentRiskViewState();
}

class _InvestmentRiskViewState extends State<InvestmentRiskView> {
  final _history = TextEditingController();
  bool _prices = false;
  int _periods = 1;
  int _years = 20;
  String? _error;
  ReturnStats? _stats;

  @override
  void dispose() {
    _history.dispose();
    super.dispose();
  }

  void _analyze() {
    try {
      final series = parseReturnSeries(_history.text,
          periodsPerYear: _periods, prices: _prices);
      final stats = analyzeReturns(series, riskFreeBps: cashReturnBps);
      setState(() {
        _stats = stats;
        _error = null;
      });
    } on FormatException catch (e) {
      setState(() {
        _stats = null;
        _error = e.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    var total = 0;
    var equityWeighted = 0.0;
    var returnWeighted = 0.0;
    var feeWeighted = 0.0;
    var monthly = 0;
    var assumed = false;
    for (final a in p.data.openAccounts) {
      if (!a.kind.isInvestment || a.kind == AccountKind.resp) continue;
      final balance = p.data.balanceOf(a);
      if (balance <= 0) continue;
      final parsed = Holding.parse(a.holding);
      if (parsed == null) assumed = true;
      final holding = parsed ?? Holding.xeqt;
      total += balance;
      equityWeighted += balance * holding.equityPct;
      returnWeighted += balance * (a.returnBps ?? holding.netBps());
      feeWeighted += balance * (a.feeBps > 0 ? a.feeBps : holding.feeBps);
      monthly += a.annualContributionCents ~/ 12;
    }
    if (total == 0) {
      return const Panel(
          child: Missing(
              'Add investment accounts (RRSP, TFSA or other) with balances to see their risk.'));
    }
    final equity = (equityWeighted / total).round();
    final returnBps = (returnWeighted / total).round();
    final feeBps = (feeWeighted / total).round();
    final vol = portfolioVolatilityBps(equity);
    final ranges = riskRanges(
        startCents: total, returnBps: returnBps, volatilityBps: vol);
    final grossBps = returnBps + feeBps;
    final fees = {feeBps, 100, 225}.toList()..sort();
    final drag = feeDrag(
        startCents: total,
        monthlyContributionCents: monthly,
        years: _years,
        grossReturnBps: grossBps,
        feesBps: fees);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ResponsiveGrid(minWidth: 230, maxColumns: 4, children: [
          StatCard(label: 'Invested', value: money(total)),
          StatCard(label: 'Equity share', value: '$equity%'),
          StatCard(
              label: 'Typical yearly swing',
              value: rateText(vol),
              detail: 'Assumed volatility for this mix'),
          StatCard(
              label: 'Fees you pay',
              value: rateText(feeBps),
              detail: 'Weighted average, after the account\'s own fees'),
        ]),
        if (assumed) ...[
          const SizedBox(height: 8),
          const Text(
              'Accounts without a chosen holding are treated as XEQT, the preferred long-term investment.'),
        ],
        gap,
        Panel(
          title: 'Range of outcomes with no new money',
          note:
              'Median grows at ${rateText(returnBps)} a year. The low and high columns are the 5th and 95th percentile with ${rateText(vol)} volatility (an assumption).',
          child: DataGrid(
            columns: const ['Years', 'Poor (5%)', 'Middle', 'Good (95%)'],
            rows: [
              for (final r in ranges)
                [
                  '${r.years}',
                  money(r.lowCents),
                  money(r.medianCents),
                  money(r.highCents),
                ],
            ],
          ),
        ),
        gap,
        Panel(
          title: 'What fees cost',
          note:
              'Same gross return of ${rateText(grossBps)}, with today\'s balance and ${money(monthly)} saved a month.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Wrap(spacing: 8, children: [
              for (final y in [10, 20, 30])
                ChoiceChip(
                  label: Text('$y years'),
                  selected: y == _years,
                  onSelected: (_) => setState(() => _years = y),
                ),
            ]),
            const SizedBox(height: 8),
            DataGrid(
              columns: const ['Fee a year', 'Value', 'Lost to fees'],
              rows: [
                for (final o in drag)
                  [
                    rateText(o.feeBps) +
                        (o.feeBps == feeBps ? ' (yours)' : ''),
                    money(o.finalCents),
                    o.lostCents == 0 ? '—' : money(o.lostCents),
                  ],
              ],
            ),
          ]),
        ),
        gap,
        Panel(
          title: 'Check a return history',
          note:
              'Paste returns or prices from a fund\'s published history, one per line (a date, then the value, is fine). The statistics describe that history only.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: _history,
              minLines: 4,
              maxLines: 8,
              decoration: const InputDecoration(
                  hintText: '2021,18.2\n2022,-9.4\n2023,15.1'),
            ),
            const SizedBox(height: 8),
            Wrap(spacing: 8, runSpacing: 8, children: [
              ChoiceChip(
                  label: const Text('Returns in %'),
                  selected: !_prices,
                  onSelected: (_) => setState(() => _prices = false)),
              ChoiceChip(
                  label: const Text('Prices or index levels'),
                  selected: _prices,
                  onSelected: (_) => setState(() => _prices = true)),
              for (final (label, n) in const [
                ('Yearly', 1),
                ('Quarterly', 4),
                ('Monthly', 12),
                ('Weekly', 52)
              ])
                ChoiceChip(
                    label: Text(label),
                    selected: _periods == n,
                    onSelected: (_) => setState(() => _periods = n)),
            ]),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: FilledButton(
                  onPressed: _analyze, child: const Text('Analyze')),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
            if (_stats != null) ..._statsFacts(_stats!),
          ]),
        ),
      ],
    );
  }

  List<Widget> _statsFacts(ReturnStats s) => [
        const SizedBox(height: 12),
        Fact('Periods', '${s.periods} (${s.years.toStringAsFixed(1)} years)'),
        Fact('Total return', rateText(s.totalReturnBps)),
        Fact('Compound annual return', rateText(s.cagrBps)),
        Fact('Average yearly return', rateText(s.meanAnnualBps)),
        Fact('Volatility (yearly)', rateText(s.volatilityBps)),
        Fact('Worst fall from a peak', rateText(s.maxDrawdownBps)),
        Fact('Best period', rateText(s.bestPeriodBps)),
        Fact('Worst period', rateText(s.worstPeriodBps)),
        Fact('Periods with a loss', '${s.negativePct}%'),
        Fact('Return per unit of risk (Sharpe)',
            s.sharpe == null ? 'n/a' : s.sharpe!.toStringAsFixed(2)),
        Fact('\$10,000 grew to', money(s.growthOf10000Cents)),
        Text(
            'Sharpe uses a ${rateText(cashReturnBps)} cash return as the risk-free rate.',
            style: Theme.of(context).textTheme.bodySmall),
      ];
}
