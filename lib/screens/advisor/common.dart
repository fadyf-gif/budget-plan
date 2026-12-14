import 'package:flutter/material.dart';

import '../../engine/advisor.dart';
import '../../engine/references.dart';
import '../../ui/widgets.dart';

/// A comparison table that scrolls sideways on narrow screens.
class DataGrid extends StatelessWidget {
  const DataGrid({required this.columns, required this.rows, super.key});

  final List<String> columns;
  final List<List<String>> rows;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, c) => SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(minWidth: c.maxWidth),
            child: DataTable(
              columnSpacing: 20,
              horizontalMargin: 4,
              dataRowMinHeight: 40,
              dataRowMaxHeight: 72,
              columns: [
                for (var i = 0; i < columns.length; i++)
                  DataColumn(label: Text(columns[i]), numeric: i > 0),
              ],
              rows: [
                for (final row in rows)
                  DataRow(cells: [
                    for (var i = 0; i < row.length; i++)
                      DataCell(ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 260),
                        child: Text(row[i],
                            textAlign:
                                i == 0 ? TextAlign.left : TextAlign.right),
                      )),
                  ]),
              ],
            ),
          ),
        ),
      );
}

/// Expandable working, assumptions and limits behind a figure.
class Details extends StatelessWidget {
  const Details(this.title, this.sections, {this.sources = const [], super.key});

  final String title;

  /// (heading, lines). Empty sections are left out.
  final List<(String, List<String>)> sections;
  final List<String> sources;

  @override
  Widget build(BuildContext context) => ExpansionTile(
        title: Text(title, style: context.text.labelLarge),
        tilePadding: EdgeInsets.zero,
        childrenPadding: const EdgeInsets.only(bottom: 8),
        expandedCrossAxisAlignment: CrossAxisAlignment.start,
        shape: const Border(),
        collapsedShape: const Border(),
        children: [
          for (final (heading, lines) in sections)
            if (lines.isNotEmpty) ...[
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(heading, style: context.text.labelMedium),
              ),
              for (final line in lines)
                Text(line, style: context.text.bodySmall),
            ],
          if (sources.isNotEmpty) ...[
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text('Sources', style: context.text.labelMedium),
            ),
            for (final r in sources.map(referenceById))
              Text('${r.title} (${r.kind.label.toLowerCase()})',
                  style: context.text.bodySmall),
          ],
        ],
      );
}

class RecommendationCard extends StatelessWidget {
  const RecommendationCard(this.item, this.year, {super.key});

  final Recommendation item;
  final int year;

  @override
  Widget build(BuildContext context) {
    final color = switch (item.severity) {
      Severity.urgent => context.colors.negative,
      Severity.important => context.scheme.tertiary,
      Severity.consider => context.scheme.primary,
    };
    final amount = item.amountCents;
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(spacing: 6, runSpacing: 4, children: [
            Pill(item.severity.label, color: color),
            Pill('Confidence: ${item.confidence.label.toLowerCase()}'),
          ]),
          const SizedBox(height: 6),
          Text(item.title,
              style: context.text.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
          if (amount != null)
            Text('${money(amount)} ${item.amountNote}'.trim(),
                style: context.text.titleSmall),
          const SizedBox(height: 6),
          Text(item.why),
          const SizedBox(height: 6),
          Text('When: ${item.when}'),
          Text('Effect: ${item.impact}'),
          Text('If you do not: ${item.ifNot}'),
          Details(
            'How this was worked out',
            [
              ('Principle', [item.principle]),
              ('Calculation', item.calculation),
              ('Tax year', ['$year rules, checked $rulesCheckedOn']),
              ('Assumptions', item.assumptions),
              ('Limits', item.limitations),
              ('Missing information', item.missing),
            ],
            sources: item.sources,
          ),
        ],
      ),
    );
  }
}

const gap = SizedBox(height: 12);

/// A rate stored in basis points, for display.
String rateText(int bps) => '${(bps / 100).toStringAsFixed(2)}%';
