import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../engine/assumptions.dart';
import '../engine/insights.dart';
import '../services/export.dart';
import '../ui/assumptions_view.dart';
import '../ui/scope.dart';
import '../ui/widgets.dart';
import 'overview.dart';

Future<void> saveFile(
    BuildContext context, String name, Future<Uint8List> Function() build) async {
  final files = AppScope.filesOf(context);
  try {
    final saved = await files.save(name, await build());
    if (saved && context.mounted) toast(context, 'Saved $name');
  } catch (e) {
    if (context.mounted) toast(context, 'Could not save: $e');
  }
}

List<Widget> exportButtons(BuildContext context) {
  final store = AppScope.store(context);
  final date = isoDate(store.today);
  Future<Uint8List> text(String value) async =>
      Uint8List.fromList(utf8.encode('﻿$value'));
  return [
    OutlinedButton.icon(
      onPressed: () => saveFile(context, 'summary-$date.pdf',
          () => summaryPdf(store.data, store.today)),
      icon: const Icon(Icons.picture_as_pdf_outlined),
      label: const Text('PDF summary'),
    ),
    OutlinedButton.icon(
      onPressed: () => saveFile(context, 'transactions-$date.csv',
          () => text(transactionsCsv(store.data))),
      icon: const Icon(Icons.table_view_outlined),
      label: const Text('Transactions CSV'),
    ),
    OutlinedButton.icon(
      onPressed: () => saveFile(context, 'spending-plan-$date.csv',
          () => text(recurringCsv(store.data))),
      icon: const Icon(Icons.table_view_outlined),
      label: const Text('Spending plan CSV'),
    ),
  ];
}

class ReportsPage extends StatelessWidget {
  const ReportsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final today = store.today;
    final insights = buildInsights(data, today);
    final flow = data.cashFlow(today);
    final months = [
      for (var i = 5; i >= 0; i--) addMonths(monthStart(today), -i),
    ];
    final history = data.netWorthHistory(today);
    final dueFigures = dueForReview(assumptionsFor(data), today);
    final assumptions = <String>[
      for (final p in data.pay(today.year))
        if (p.netCents != null)
          '${p.member.name}: take-home pay is ${p.source.name}.'
        else
          '${p.member.name}: take-home pay is missing.',
      if (data.budgets.any((b) => b.isEstimate))
        '${data.budgets.where((b) => b.isEstimate).length} everyday spending amounts are estimates.',
      if (data.openAccounts.any((a) => a.kind.isInvestment && a.returnBps == null))
        'Accounts without a chosen return are projected at 5%.',
    ];
    return PageBody(
      title: 'Reports',
      actions: exportButtons(context),
      children: [
        Panel(
          title: 'Insights',
          child: insights.isEmpty
              ? const Missing(
                  'Add income, bills and spending to generate insights.')
              : Column(children: [for (final i in insights) InsightRow(i)]),
        ),
        const SizedBox(height: 12),
        ResponsiveGrid(
          minWidth: 420,
          maxColumns: 2,
          children: [
            Panel(
              title: 'Recorded money in and out',
              note: 'Last six months of transactions',
              child: data.entries.isEmpty
                  ? const Missing('No transactions recorded yet.')
                  : Column(children: [
                      for (final month in months)
                        Builder(builder: (context) {
                          var inflow = 0, outflow = 0;
                          for (final e in data.entries) {
                            if (e.date.year != month.year ||
                                e.date.month != month.month) {
                              continue;
                            }
                            if (e.type == 'income') inflow += e.amountCents;
                            if (e.type == 'expense') outflow += e.amountCents;
                          }
                          return Fact(shortMonth(month),
                              'in ${money(inflow)} · out ${money(outflow)}');
                        }),
                    ]),
            ),
            Panel(
              title: 'Net worth by month',
              child: history.isEmpty
                  ? const Missing('Add accounts to start a history.')
                  : Column(children: [
                      for (final h in history.reversed)
                        Fact(shortMonth(h.$1), money(h.$2)),
                    ]),
            ),
            Panel(
              title: 'The year ahead',
              note: 'If income and spending stay as planned',
              child: !flow.incomeComplete
                  ? const Missing('Complete income to project the year.')
                  : Column(children: [
                      Fact('Take-home pay', money(flow.netMonthlyCents * 12)),
                      Fact('Planned expenses', money(flow.expensesCents * 12)),
                      Fact('Planned saving from pay',
                          money(flow.savingsCents * 12)),
                      Fact('Left unassigned', money(flow.unallocatedCents * 12),
                          strong: true),
                    ]),
            ),
            Panel(
              title: 'Government and market figures',
              note: 'Checked on this device, not looked up.',
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (dueFigures.isNotEmpty)
                      Text(
                          '${dueFigures.length} '
                          '${dueFigures.length == 1 ? 'figure is' : 'figures are'} '
                          'due for a look.',
                          style: context.text.bodyMedium),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(Icons.fact_check_outlined),
                      title: const Text('Financial assumptions'),
                      subtitle: const Text(
                          'Every tax, benefit and market figure the app '
                          'plans with, where it came from and when it was '
                          'last checked.'),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                              builder: (_) => const AssumptionsPage())),
                    ),
                  ]),
            ),
            Panel(
              title: 'Assumptions in use',
              child: assumptions.isEmpty
                  ? const Missing('Nothing has been assumed.')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final a in assumptions)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 4),
                            child: Text(a),
                          ),
                      ],
                    ),
            ),
          ],
        ),
      ],
    );
  }
}
