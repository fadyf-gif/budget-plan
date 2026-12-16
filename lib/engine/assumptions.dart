/// The government and market figures the app plans with, and what is known
/// about how current they are.
///
/// Every figure here is written into the app as a compiled default, taken
/// from the source named beside it. That default goes stale: CRA indexes most
/// amounts every November, and the app has no internet connection to notice.
/// So each figure is also a record the household can review, correct, mark
/// verified against the official page, and see the history of.
///
/// Nothing here guesses. A figure whose year has passed is reported as out of
/// date rather than quietly presented as current.
library;

import '../core/dates.dart';
import 'benefits.dart';
import 'household.dart' show HouseholdData, defaultReturnBps;
import 'monte_carlo.dart' show equityVolatilityBps;
import 'portfolio.dart' show inflationBps;
import 'rules.dart';
import 'tax_tables.dart';

/// How a value is written and read back.
enum AssumptionUnit {
  /// Cents, shown as money.
  money,

  /// Basis points, shown as a percentage.
  rate,

  /// A plain count, such as a year or a number of years.
  whole,

  /// Figures the app cannot safely take as free text, such as a whole set of
  /// tax brackets. These are reviewed and sourced here, but changed only by
  /// updating the app.
  table,
}

/// Whether the household has checked this figure against its source.
enum AssumptionStatus {
  /// Shipped with the app and not yet checked on this device.
  unverified('Not checked', 'Shipped with the app; nobody has checked it here'),

  /// Checked against the official page named in the record.
  verified('Checked', 'Checked against the source recorded with it'),

  /// Known to be behind: the household saw a newer figure but has not
  /// entered it.
  outdated('Out of date', 'Known to be behind the published figure'),

  /// Worked out by applying this year's indexation factor to the last
  /// figure the government published. A reasonable number to plan with, but
  /// not a published one, and it is never shown as though it were.
  extrapolated('Indexed estimate',
      'Indexed from the last published figure, not published by the government');

  const AssumptionStatus(this.label, this.meaning);
  final String label;
  final String meaning;

  static AssumptionStatus parse(String? text) => AssumptionStatus.values
      .firstWhere((s) => s.name == text, orElse: () => AssumptionStatus.unverified);
}

/// One reviewable figure.
class AssumptionSpec {
  const AssumptionSpec({
    required this.key,
    required this.label,
    required this.unit,
    required this.defaultValue,
    required this.effectiveYear,
    required this.affects,
    required this.source,
    this.guidance,
    this.appliesToCalculations = false,
    this.defaultStatus = AssumptionStatus.unverified,
  });

  final String key;
  final String label;
  final AssumptionUnit unit;

  /// The figure compiled into this build.
  final int defaultValue;

  /// The tax or benefit year the figure belongs to. 0 means it is not tied to
  /// a year, such as a long-term return assumption.
  final int effectiveYear;

  /// What goes wrong if it is out of date.
  final String affects;

  /// Where the household can check it, as plain text they can read on the
  /// official site. No link is opened by the app.
  final String source;

  /// How to tell whether it has changed.
  final String? guidance;

  /// True when a figure entered here is what the app plans with.
  ///
  /// The planning assumptions — inflation, return, volatility — are read
  /// straight from this record. The statutory figures are not: the tax engine
  /// holds whole tables that are cross-checked against an independent
  /// reference, and taking one number out of a household's hands into the
  /// middle of that would break the checking. A figure recorded against one
  /// of those is kept, shown and warned about, and takes effect when the app
  /// is updated.
  final bool appliesToCalculations;

  /// What this figure is until the household checks it. Most are simply
  /// unverified; the ones the app indexed itself start as extrapolated.
  final AssumptionStatus defaultStatus;

  /// A figure can be written down for any entry except a whole table.
  bool get editable => unit != AssumptionUnit.table;
}

/// The year the figures in this build were taken from their sources.
const assumptionsPublishedYear = 2027;

/// Every figure the household can review. Ordered as it is shown.
List<AssumptionSpec> assumptionCatalogue() {
  final latest = TaxTable.forYear(assumptionsPublishedYear);
  return [
    AssumptionSpec(
      key: 'federal_brackets',
      label: 'Federal tax brackets and rates',
      unit: AssumptionUnit.table,
      defaultValue: latest.federal.first.upToCents ?? 0,
      effectiveYear: assumptionsPublishedYear,
      affects: 'Every income tax figure in the app.',
      source: 'CRA, "Canadian income tax rates for individuals".',
      guidance: 'CRA publishes the indexed brackets each November for the '
          'year that follows. The first bracket top is shown here; the whole '
          'set is changed by updating the app.',
    ),
    AssumptionSpec(
      key: 'ontario_brackets',
      label: 'Ontario tax brackets, rates, surtax and reduction',
      unit: AssumptionUnit.table,
      defaultValue: latest.ontario.first.upToCents ?? 0,
      effectiveYear: assumptionsPublishedYear,
      affects: 'Every Ontario tax figure, including the tax reduction that '
          'decides the best pension split.',
      source: 'CRA, "Ontario tax rates for individuals"; Ontario Health '
          'Premium table.',
      guidance: 'Changed by updating the app.',
    ),
    AssumptionSpec(
      key: 'federal_basic_amount',
      label: 'Federal basic personal amount',
      unit: AssumptionUnit.money,
      defaultValue: latest.federalBpaMax,
      effectiveYear: assumptionsPublishedYear,
      affects: 'Income tax on every household member.',
      source: 'CRA, "Basic personal amount".',
      guidance: 'Indexed each year, and reduced for high incomes.',
    ),
    AssumptionSpec(
      key: 'ontario_basic_amount',
      label: 'Ontario basic personal amount',
      unit: AssumptionUnit.money,
      defaultValue: latest.ontarioBpa,
      effectiveYear: assumptionsPublishedYear,
      affects: 'Ontario tax on every household member.',
      source: 'CRA, "Ontario tax rates for individuals".',
    ),
    AssumptionSpec(
      key: 'cpp_ympe',
      label: 'CPP earnings ceiling (YMPE)',
      unit: AssumptionUnit.money,
      defaultValue: latest.ympe,
      effectiveYear: assumptionsPublishedYear,
      affects: 'CPP contributions deducted from pay, and take-home pay.',
      source: 'CRA, "CPP contribution rates, maximums and exemptions".',
      guidance: 'Published each November with the second ceiling.',
    ),
    AssumptionSpec(
      key: 'cpp_yampe',
      label: 'Second CPP earnings ceiling (YAMPE)',
      unit: AssumptionUnit.money,
      defaultValue: latest.yampe,
      effectiveYear: assumptionsPublishedYear,
      affects: 'Second CPP contributions on higher pay.',
      source: 'CRA, "CPP contribution rates, maximums and exemptions".',
    ),
    AssumptionSpec(
      key: 'cpp_max_monthly',
      label: 'Maximum CPP at 65, a month',
      unit: AssumptionUnit.money,
      defaultValue: cppMaxMonthlyAt65Cents,
      effectiveYear: assumptionsPublishedYear,
      affects: 'Retirement income when a CPP estimate has not been entered.',
      source: 'Service Canada, "CPP payment amounts".',
      guidance: 'This is the maximum, not your own entitlement. Enter your '
          'own estimate from My Service Canada Account instead wherever you '
          'can; the app says when it is using the maximum.',
    ),
    AssumptionSpec(
      key: 'oas_monthly',
      label: 'Full OAS at 65 to 74, a month',
      unit: AssumptionUnit.money,
      defaultValue: oasMonthlyAt65Cents,
      effectiveYear: assumptionsPublishedYear,
      affects: 'Retirement income and OAS recovery tax.',
      source: 'Service Canada, "OAS payment amounts", revised quarterly.',
      guidance: 'This one changes four times a year, more often than any '
          'other figure here. The 10% increase from age 75 is not modelled.',
    ),
    AssumptionSpec(
      key: 'oas_recovery_threshold',
      label: 'OAS recovery tax threshold',
      unit: AssumptionUnit.money,
      defaultValue: oasRecoveryThresholdFor(assumptionsPublishedYear),
      effectiveYear: assumptionsPublishedYear,
      affects: 'How much OAS a higher-income retiree keeps, and the best '
          'order to draw accounts in.',
      source: 'CRA, "Old Age Security pension recovery tax".',
    ),
    AssumptionSpec(
      key: 'rrsp_limit',
      label: 'RRSP contribution limit',
      unit: AssumptionUnit.money,
      defaultValue: latest.rrspLimit,
      effectiveYear: assumptionsPublishedYear,
      affects: 'Contribution room, over-contribution warnings and advice.',
      source: 'CRA, "MP, DB, RRSP, DPSP, ALDA, TFSA limits".',
    ),
    AssumptionSpec(
      key: 'tfsa_limit',
      label: 'TFSA contribution limit',
      unit: AssumptionUnit.money,
      defaultValue: latest.tfsaLimit,
      effectiveYear: assumptionsPublishedYear,
      affects: 'TFSA room and where savings are directed.',
      source: 'CRA, "TFSA contribution room".',
    ),
    AssumptionSpec(
      key: 'cesg_lifetime',
      label: 'CESG lifetime maximum a child',
      unit: AssumptionUnit.money,
      defaultValue: cesgLifetimeMaxCents,
      effectiveYear: 0,
      affects: 'RESP targets and the suggested RESP goal.',
      source: 'Canada Education Savings Programs, grant rules.',
      guidance: 'This has not changed since 2007, so it needs reviewing less '
          'often than the indexed amounts.',
    ),
    AssumptionSpec(
      key: 'age_amount',
      label: 'Federal age amount (65 and over)',
      unit: AssumptionUnit.money,
      defaultValue: latest.federalAgeAmount,
      effectiveYear: assumptionsPublishedYear,
      defaultStatus: AssumptionStatus.extrapolated,
      affects: 'Income tax for everyone 65 or older, and the best order to '
          'draw retirement accounts in.',
      source: 'CRA line 30100. The published 2025 amount was \$9,028, '
          'reduced by 15% of net income above \$45,522.',
      guidance: 'The figure here was worked out by indexing the published '
          '2025 amount, because no published figure for this year could be '
          'found offline. Replace it with the published one when you have it.',
    ),
    AssumptionSpec(
      key: 'pension_income_amount',
      label: 'Pension income amount',
      unit: AssumptionUnit.money,
      defaultValue: federalPensionAmountCents,
      effectiveYear: 0,
      affects: 'Income tax on a workplace pension, and on RRIF payments '
          'from 65.',
      source: 'CRA line 31400: the lesser of \$2,000 and eligible pension '
          'income. Not indexed.',
      guidance: 'This has been \$2,000 for many years. Ontario has its own, '
          'smaller amount, which the app indexes alongside it.',
    ),
    AssumptionSpec(
      key: 'ccb_maximum',
      label: 'Canada Child Benefit, maximum for a child under 6',
      unit: AssumptionUnit.money,
      defaultValue: ccbUnderSixCents,
      effectiveYear: ccbPeriodStartYear,
      affects: 'The estimated child benefit, and the household cash flow '
          'that rests on it.',
      source: 'CRA, "Canada child benefit - How much you can get", '
          '$ccbPeriodLabel.',
      guidance: 'CCB runs July to June and changes every July. The amount '
          'for a child aged 6 to 17, the income thresholds and the reduction '
          'rates change with it; they are updated together in an app update.',
    ),
    AssumptionSpec(
      key: 'mortgage_rate',
      label: 'Mortgage rate assumed at renewal',
      unit: AssumptionUnit.rate,
      defaultValue: 0,
      effectiveYear: 0,
      affects: 'What a mortgage is projected to cost after its current term '
          'ends.',
      source: 'Your lender, or a published posted rate.',
      guidance: 'The app does not assume a renewal rate of its own: it keeps '
          'the rate recorded against each mortgage. Record the rate you '
          'expect on each mortgage rather than here, and review it when a '
          'term is close to ending.',
    ),
    AssumptionSpec(
      key: 'rrif_factors',
      label: 'RRIF minimum withdrawal factors',
      unit: AssumptionUnit.table,
      defaultValue: 0,
      effectiveYear: 0,
      affects: 'Forced withdrawals and the tax on them from age 71.',
      source: 'Income Tax Regulations, schedule of prescribed factors.',
      guidance: 'Set in regulation and rarely changed. Changed by updating '
          'the app.',
    ),
    AssumptionSpec(
      key: 'inflation',
      appliesToCalculations: true,
      label: 'Inflation assumed for projections',
      unit: AssumptionUnit.rate,
      defaultValue: inflationBps,
      effectiveYear: 0,
      affects: 'Every projection in today\'s dollars, and sustainable '
          'spending.',
      source: 'FP Canada Projection Assumption Guidelines, published each '
          'April.',
      guidance: 'A planning assumption, not a measurement. Review it when '
          'the guidelines are republished.',
    ),
    AssumptionSpec(
      key: 'return',
      appliesToCalculations: true,
      label: 'Long-term return assumed, after fees',
      unit: AssumptionUnit.rate,
      defaultValue: defaultReturnBps,
      effectiveYear: 0,
      affects: 'Retirement projections, goal funding and Monte Carlo runs.',
      source: 'FP Canada Projection Assumption Guidelines, published each '
          'April.',
      guidance: 'A planning assumption. The app does not promise this return '
          'and the Monte Carlo panel varies it deliberately.',
    ),
    AssumptionSpec(
      key: 'volatility',
      appliesToCalculations: true,
      label: 'Yearly volatility assumed for shares',
      unit: AssumptionUnit.rate,
      defaultValue: equityVolatilityBps,
      effectiveYear: 0,
      affects: 'The spread of Monte Carlo results and the chance of success.',
      source: 'Long-run standard deviation of a broad equity index.',
      guidance: 'A planning assumption, not a forecast.',
    ),
  ];
}

/// A figure as it stands on this device: the record if the household has
/// touched it, otherwise the compiled default.
class Assumption {
  const Assumption({
    required this.spec,
    required this.valueCents,
    required this.effectiveYear,
    required this.status,
    this.source,
    this.reviewedOn,
    this.nextReviewOn,
    this.note,
    this.edited = false,
  });

  final AssumptionSpec spec;

  /// Cents, basis points or a plain number, by [AssumptionSpec.unit].
  final int valueCents;
  final int effectiveYear;
  final AssumptionStatus status;

  /// What the household wrote down about where they checked it.
  final String? source;
  final DateTime? reviewedOn;
  final DateTime? nextReviewOn;
  final String? note;

  /// True when the value differs from the one compiled into the app.
  final bool edited;

  /// The household wrote down a newer figure, but this one is built into the
  /// app's tables and will not be used until the app is updated.
  bool get recordedButNotUsed => edited && !spec.appliesToCalculations;

  String get key => spec.key;

  /// Due when its next review date has arrived, or when it has never been
  /// reviewed at all.
  bool dueOn(DateTime today) {
    final next = nextReviewOn;
    if (next == null) return status == AssumptionStatus.unverified;
    return !next.isAfter(today);
  }

  /// A figure for a year that has already passed is being reused for the
  /// current one, which is how an app with no internet connection goes wrong.
  bool behindFor(int year) => effectiveYear > 0 && effectiveYear < year;

  /// Everything wrong with this figure right now, in plain words.
  List<String> problems(DateTime today, int year) => [
        if (recordedButNotUsed)
          '${spec.label}: you recorded '
              '${valueCents != spec.defaultValue ? 'a different figure' : 'a change'}, '
              'but the app still plans with the one built into it. Update the '
              'app to use yours.',
        if (behindFor(year))
          '${spec.label}: the app is using the $effectiveYear figure for '
              '$year. Indexed amounts usually rise, so tax is probably '
              'overstated and room understated.',
        if (status == AssumptionStatus.outdated)
          '${spec.label}: marked out of date and not yet corrected.',
        if (status == AssumptionStatus.unverified && behindFor(year))
          '${spec.label}: never checked against its source on this device.',
      ];
}

/// How often a figure should be looked at again, unless the household says
/// otherwise.
const defaultReviewMonths = 12;

/// The next review date for a figure reviewed today.
DateTime nextReview(DateTime reviewedOn, int months) =>
    addMonths(reviewedOn, months);

/// The figures whose review date has arrived, for the reminder on the
/// dashboard. A figure the household has acknowledged is not here again until
/// the review interval has passed, which is what keeps the reminder from
/// nagging. A figure that is genuinely behind still warns beside the numbers
/// it affects, through [staleWarnings].
List<Assumption> dueForReview(Iterable<Assumption> all, DateTime today) =>
    [for (final a in all) if (a.dueOn(today)) a];

/// The figures that need attention, most serious first: out of date for the
/// planning year before merely due for a look.
List<Assumption> needingReview(
    Iterable<Assumption> all, DateTime today, int year) {
  final due = [
    for (final a in all)
      if (a.dueOn(today) || a.behindFor(year) ||
          a.status == AssumptionStatus.outdated)
        a,
  ];
  due.sort((a, b) {
    int rank(Assumption x) {
      if (x.behindFor(year)) return 0;
      if (x.status == AssumptionStatus.outdated) return 1;
      return 2;
    }

    final byRank = rank(a).compareTo(rank(b));
    if (byRank != 0) return byRank;
    return a.spec.key.compareTo(b.spec.key);
  });
  return due;
}

/// The figures as they stand on this device: the household's review records
/// laid over the figures compiled into the app.
List<Assumption> assumptionsFor(HouseholdData data) {
  final rows = {
    for (final r in data.assumptionRows) r['key']! as String: r,
  };
  return [
    for (final spec in assumptionCatalogue()) _merge(spec, rows[spec.key]),
  ];
}

Assumption _merge(AssumptionSpec spec, Map<String, Object?>? row) {
  final stored = row?['value_cents'] as int?;
  return Assumption(
    spec: spec,
    valueCents: stored ?? spec.defaultValue,
    effectiveYear: (row?['effective_year'] as int?) ?? spec.effectiveYear,
    status: row == null
        ? spec.defaultStatus
        : AssumptionStatus.parse(row['status'] as String?),
    source: row?['source'] as String?,
    reviewedOn: parseDate(row?['reviewed_on'] as String?),
    nextReviewOn: parseDate(row?['next_review_on'] as String?),
    note: row?['note'] as String?,
    edited: stored != null && stored != spec.defaultValue,
  );
}

/// Warnings to show beside any figure the app has worked out, when the
/// figures behind it may be out of date. Empty when everything is current.
List<String> staleWarnings(HouseholdData data, DateTime today, int year) => [
      for (final a in assumptionsFor(data)) ...a.problems(today, year),
    ];
