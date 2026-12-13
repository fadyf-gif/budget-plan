import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/dates.dart';
import '../core/money.dart';
import '../engine/household.dart';
import '../engine/insights.dart';

/// Quotes a CSV cell and stops spreadsheet programs treating text as a formula.
String csvCell(String value) {
  var text = value;
  if (text.isNotEmpty && '=+-@\t\r'.contains(text[0])) {
    if (double.tryParse(text) == null) text = "'$text";
  }
  return '"${text.replaceAll('"', '""')}"';
}

String _csv(List<List<String>> rows) =>
    '${rows.map((r) => r.map(csvCell).join(',')).join('\r\n')}\r\n';

String transactionsCsv(HouseholdData data) => _csv([
      ['Date', 'Type', 'Account', 'To account', 'Category', 'Description', 'Amount'],
      for (final e in data.entries)
        [
          isoDate(e.date),
          e.type,
          data.account(e.accountId)?.name ?? '',
          data.account(e.destinationId)?.name ?? '',
          e.category,
          e.description,
          centsToText(e.amountCents),
        ],
    ]);

String recurringCsv(HouseholdData data) => _csv([
      ['Name', 'Category', 'Amount', 'Frequency', 'Annual', 'Status'],
      for (final r in data.recurring)
        [
          r.name,
          r.category,
          centsToText(r.amountCents),
          r.frequency.label,
          centsToText(r.annual),
          r.archived ? 'archived' : (r.paused ? 'paused' : 'active'),
        ],
      for (final b in data.budgets)
        [
          b.category,
          b.category,
          centsToText(b.monthlyCents),
          'Monthly estimate',
          centsToText(b.monthlyCents * 12),
          b.isEstimate ? 'estimate' : 'confirmed',
        ],
    ]);

/// The built-in PDF fonts cover Latin-1 only.
String _latin(String text) => String.fromCharCodes(
    text.runes.map((r) => r >= 32 && r <= 255 ? r : 63));

Future<Uint8List> summaryPdf(HouseholdData data, DateTime today) async {
  final flow = data.cashFlow(today);
  final doc = pw.Document();
  String m(int c) => formatMoney(c);
  pw.Widget table(String title, List<List<String>> rows) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(height: 14),
          pw.Text(title,
              style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 4),
          pw.TableHelper.fromTextArray(
            data: [
              for (final r in rows) [for (final c in r) _latin(c)],
            ],
            cellStyle: const pw.TextStyle(fontSize: 9),
            headerStyle:
                pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold),
            headerDecoration: const pw.BoxDecoration(color: PdfColors.grey200),
          ),
        ],
      );
  final insights = buildInsights(data, today);
  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.letter,
      build: (_) => [
        pw.Text(_latin('${data.name}: financial summary'),
            style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
        pw.Text('As of ${niceDate(today)}. Pay figures are estimates unless marked confirmed.',
            style: const pw.TextStyle(fontSize: 9)),
        table('Monthly cash flow', [
          ['Item', 'Amount'],
          ['Take-home pay${flow.incomeComplete ? '' : ' (incomplete)'}', m(flow.netMonthlyCents)],
          ['Recurring payments', m(flow.recurringCents)],
          ['Everyday spending estimates', m(flow.variableCents)],
          ['Surplus', m(flow.surplusCents)],
        ]),
        table('Income', [
          ['Person', 'Gross a year', 'Take-home a year', 'Basis'],
          for (final p in data.pay(today.year))
            [
              p.member.name,
              m(p.grossCents),
              p.netCents == null ? 'Unknown' : m(p.netCents!),
              p.source.name,
            ],
        ]),
        table('Accounts and debts', [
          ['Name', 'Type', 'Balance'],
          for (final a in data.openAccounts)
            [a.name, a.kind.label, m(data.balanceOf(a))],
          ['Net worth', '', m(data.netWorthCents())],
        ]),
        if (data.goals.isNotEmpty)
          table('Goals', [
            ['Goal', 'Saved', 'Target or projection'],
            for (final g in data.goals)
              [
                g.name,
                m(g.savedCents),
                g.longTerm
                    ? '${m(data.projectGoal(g).futureValueCents)} in ${g.years} years'
                    : m(g.targetCents),
              ],
          ]),
        if (insights.isNotEmpty)
          table('Insights', [
            ['Finding', 'How it was calculated'],
            for (final i in insights) [i.title, i.explanation],
          ]),
        pw.SizedBox(height: 12),
        pw.Text(
            'Projections are scenarios, not guaranteed returns. This is not tax or investment advice.',
            style: const pw.TextStyle(fontSize: 8)),
      ],
    ),
  );
  return doc.save();
}
