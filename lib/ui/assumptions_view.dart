/// The figures the app plans with, and what is known about how current they
/// are.
///
/// Everything here is kept on the device. The app never looks anything up, so
/// a household that wants a figure to be right has to check it against the
/// official page and record what they found. This screen is where that
/// happens, and where the app admits what it is unsure about.
library;

import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../data/models.dart';
import '../engine/assumptions.dart';
import 'editors.dart';
import 'forms.dart';
import 'scope.dart';
import 'widgets.dart';

String assumptionValueText(Assumption a) => switch (a.spec.unit) {
      AssumptionUnit.money => formatMoney(a.valueCents, showCents: false),
      AssumptionUnit.rate => '${(a.valueCents / 100).toStringAsFixed(2)}%',
      AssumptionUnit.whole => '${a.valueCents}',
      AssumptionUnit.table =>
        a.spec.key == 'rrif_factors' ? 'Set in regulation' : 'See the app',
    };

class AssumptionsPage extends StatelessWidget {
  const AssumptionsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final today = store.today;
    final year = today.year;
    final all = assumptionsFor(store.data);
    final due = needingReview(all, today, year);
    final months = store.data.intSetting('assumption_review_months') ??
        defaultReviewMonths;

    return Scaffold(
      appBar: AppBar(title: const Text('Financial assumptions')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Every figure below was copied from the source named with it '
              'when this version was built. The app has no internet '
              'connection, so it cannot tell when one changes. Check a figure '
              'against its source, then record what you found here.',
              style: context.text.bodyMedium,
            ),
            const SizedBox(height: 12),
            Panel(
              title: 'Review every',
              child: Row(children: [
                for (final m in const [6, 12, 24])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(m == 12 ? '1 year' : '$m months'),
                      selected: m == months,
                      onSelected: (_) =>
                          store.setSetting('assumption_review_months', '$m'),
                    ),
                  ),
              ]),
            ),
            const SizedBox(height: 12),
            if (due.isNotEmpty) ...[
              Panel(
                title: 'Worth a look (${due.length})',
                note: 'Nothing changes until you record a review.',
                child: Column(children: [
                  for (final a in due) _Tile(a, year: year, today: today),
                ]),
              ),
              const SizedBox(height: 12),
            ],
            Panel(
              title: 'All figures (${all.length})',
              child: Column(children: [
                for (final a in all) _Tile(a, year: year, today: today),
              ]),
            ),
            const SizedBox(height: 12),
            const Panel(
              title: 'What can be changed here',
              child: Missing(
                  'Single figures can be corrected on this screen and the app '
                  'plans with what you enter. Whole tables — the full set of '
                  'tax brackets, and the RRIF minimum factors — are reviewed '
                  'and sourced here but changed only by updating the app, '
                  'because a mistyped bracket would quietly change every tax '
                  'figure. Their review state still warns you when they are '
                  'behind.'),
            ),
          ],
        ),
      ),
    );
  }
}

class _Tile extends StatelessWidget {
  const _Tile(this.assumption, {required this.year, required this.today});
  final Assumption assumption;
  final int year;
  final DateTime today;

  @override
  Widget build(BuildContext context) {
    final a = assumption;
    final problems = a.problems(today, year);
    final reviewed = a.reviewedOn;
    return ListTile(
      contentPadding: EdgeInsets.zero,
      isThreeLine: true,
      leading: Icon(problems.isEmpty
          ? (a.status == AssumptionStatus.verified
              ? Icons.verified_outlined
              : Icons.help_outline)
          : Icons.warning_amber_outlined),
      title: Text('${a.spec.label}: ${assumptionValueText(a)}'
          '${a.effectiveYear > 0 ? ' (${a.effectiveYear})' : ''}'),
      subtitle: Text([
        a.status.label,
        if (reviewed != null)
          'checked ${isoDate(reviewed)}'
        else
          'never checked here',
        if (a.nextReviewOn != null) 'next ${isoDate(a.nextReviewOn!)}',
        if (a.edited) 'your figure',
      ].join(' · ')),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => showAssumptionSheet(context, a),
    );
  }
}

/// Everything known about one figure, with the two things a household can do
/// about it: record a review, or put it off.
Future<void> showAssumptionSheet(BuildContext context, Assumption a) async {
  final store = AppScope.store(context);
  final history = await store.assumptionHistory(a.key);
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.7,
      maxChildSize: 0.95,
      builder: (_, controller) => ListView(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        children: [
          Text(a.spec.label, style: context.text.titleMedium),
          const SizedBox(height: 8),
          _line(context, 'This build uses', assumptionValueText(a)),
          if (a.effectiveYear > 0)
            _line(context, 'Applies to', '${a.effectiveYear}'),
          _line(context, 'Status', '${a.status.label} — ${a.status.meaning}'),
          _line(context, 'Last checked here',
              a.reviewedOn == null ? 'Never' : isoDate(a.reviewedOn!)),
          _line(context, 'Next review',
              a.nextReviewOn == null ? 'Not set' : isoDate(a.nextReviewOn!)),
          _line(context, 'Affects', a.spec.affects),
          _line(context, 'Source', a.source ?? a.spec.source),
          if (a.spec.guidance != null)
            _line(context, 'How to tell', a.spec.guidance!),
          if (a.note != null && a.note!.isNotEmpty)
            _line(context, 'Your note', a.note!),
          const SizedBox(height: 12),
          if (history.isNotEmpty) ...[
            Text('What it was before', style: context.text.titleSmall),
            for (final row in history)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(_historyValue(a, row)),
                subtitle: Text([
                  'recorded ${row['recorded_on']}',
                  if (row['source'] != null) '${row['source']}',
                ].join(' · ')),
              ),
            const SizedBox(height: 12),
          ],
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
              onPressed: () async {
                Navigator.of(sheet).pop();
                await recordAssumptionReview(context, a);
              },
              child: const Text('Record a review'),
            ),
            OutlinedButton(
              onPressed: () async {
                Navigator.of(sheet).pop();
                await trySave(context, () => store.postponeAssumption(a.key));
              },
              child: const Text('Remind me next month'),
            ),
          ]),
        ],
      ),
    ),
  );
}

String _historyValue(Assumption a, DbRow row) {
  final value = row['value_cents'] as int?;
  final year = row['effective_year'] as int?;
  final text = value == null
      ? 'No figure recorded'
      : switch (a.spec.unit) {
          AssumptionUnit.money => formatMoney(value, showCents: false),
          AssumptionUnit.rate => '${(value / 100).toStringAsFixed(2)}%',
          _ => '$value',
        };
  return '$text${year != null && year > 0 ? ' ($year)' : ''}'
      '${row['status'] != null ? ' — ${AssumptionStatus.parse(row['status'] as String?).label}' : ''}';
}

Widget _line(BuildContext context, String label, String value) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: context.text.labelMedium),
          Text(value, style: context.text.bodyMedium),
        ],
      ),
    );

/// Records what the household found when they checked a figure.
Future<void> recordAssumptionReview(
    BuildContext context, Assumption a) async {
  final store = AppScope.store(context);
  final editable = a.spec.editable;
  final values = await showRecordForm(
    context,
    title: a.spec.label,
    intro: editable
        ? 'Enter the figure shown on the official page. Leaving it as it is '
            'records that you checked and it had not changed.'
        : 'This figure is a whole table and is changed by updating the app. '
            'Recording a review here keeps the date, the source and the '
            'warnings right.',
    initial: {
      if (editable) 'value': a.valueCents,
      'effective_year': a.effectiveYear > 0 ? a.effectiveYear : null,
      'source': a.source ?? a.spec.source,
      'status': a.status.name,
      'note': a.note,
    },
    fields: [
      if (editable)
        Field(
            'value',
            'Figure on the official page',
            a.spec.unit == AssumptionUnit.rate
                ? FieldType.decimal
                : a.spec.unit == AssumptionUnit.money
                    ? FieldType.money
                    : FieldType.whole,
            why: a.spec.affects,
            suffix: a.spec.unit == AssumptionUnit.rate ? '%' : null),
      Field('effective_year', 'Year it applies to', FieldType.whole,
          min: 2000, max: 2100, why: 'Leave blank if it is not tied to a year.'),
      Field('source', 'Where you checked', FieldType.text,
          why: 'The page or document, in your own words.'),
      Field('status', 'What you found', FieldType.choice, options: const [
        ('verified', 'Checked: the app matches the source'),
        ('outdated', 'The source is newer than this figure'),
        ('unverified', 'Not checked yet'),
      ]),
      Field('note', 'Note', FieldType.text),
    ],
  );
  if (values == null || !context.mounted) return;
  await trySave(context, () async {
    await store.reviewAssumption(
      a.key,
      valueCents: editable ? values['value'] as int? : null,
      effectiveYear: values['effective_year'] as int?,
      source: values['source']?.toString(),
      status: AssumptionStatus.parse(values['status']?.toString()),
      note: values['note']?.toString(),
    );
  });
}
