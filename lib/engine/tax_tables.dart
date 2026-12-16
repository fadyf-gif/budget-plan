/// Versioned Canadian payroll parameters. Amounts are cents, rates are parts
/// per million. Every figure comes from the Canada Revenue Agency documents
/// listed in [TaxTable.sources]; see docs/TAX_SOURCES.md.
library;

class Bracket {
  const Bracket(this.upToCents, this.ratePpm);

  /// Upper bound of the bracket; null means no upper bound.
  final int? upToCents;
  final int ratePpm;
}

/// The federal pension income amount: $2,000, and not indexed, so it is the
/// same in every year the app covers (CRA line 31400).
const federalPensionAmountCents = 200000;

class TaxTable {
  const TaxTable({
    required this.year,
    required this.federal,
    required this.federalBpaMax,
    required this.federalBpaMin,
    required this.federalBpaPhaseStart,
    required this.federalBpaPhaseEnd,
    required this.employmentAmount,
    required this.ontario,
    required this.ontarioBpa,
    required this.surtaxFirst,
    required this.surtaxSecond,
    required this.ontarioReduction,
    required this.ympe,
    required this.cppExemption,
    required this.cppRatePpm,
    required this.cppBaseRatePpm,
    required this.cppMax,
    required this.yampe,
    required this.cpp2RatePpm,
    required this.cpp2Max,
    required this.eiMaxEarnings,
    required this.eiRatePpm,
    required this.eiMax,
    required this.tfsaLimit,
    required this.rrspLimit,
    required this.sources,
    required this.federalAgeAmount,
    required this.federalAgeThreshold,
    required this.ontarioPensionAmount,
    this.creditsArePublished = false,
  });

  final int year;
  final List<Bracket> federal;
  final int federalBpaMax;
  final int federalBpaMin;
  final int federalBpaPhaseStart;
  final int federalBpaPhaseEnd;
  final int employmentAmount;
  final List<Bracket> ontario;
  final int ontarioBpa;
  final int surtaxFirst;
  final int surtaxSecond;
  final int ontarioReduction;
  final int ympe;
  final int cppExemption;
  final int cppRatePpm;
  final int cppBaseRatePpm;
  final int cppMax;
  final int yampe;
  final int cpp2RatePpm;
  final int cpp2Max;
  final int eiMaxEarnings;
  final int eiRatePpm;
  final int eiMax;
  final int tfsaLimit;
  final int rrspLimit;

  /// Age amount for someone 65 or older by the end of the year, reduced by
  /// 15% of net income above [federalAgeThreshold] (CRA line 30100).
  final int federalAgeAmount;
  final int federalAgeThreshold;

  /// Ontario's pension income amount (line 58360). The federal one is a flat
  /// $2,000 and is not indexed, so it lives in [federalPensionAmountCents].
  final int ontarioPensionAmount;

  /// False when the credit amounts above were worked out by applying this
  /// year's indexation factor to the last published figures, rather than
  /// taken from a CRA publication. An indexed estimate is never presented as
  /// a published figure: the Financial assumptions screen says which it is.
  final bool creditsArePublished;
  final List<String> sources;

  static const _t4127 =
      'https://www.canada.ca/en/revenue-agency/services/forms-publications/payroll/t4127-payroll-deductions-formulas/t4127-jan/t4127-jan-payroll-deductions-formulas-computer-programs.html';
  static const _t4032on =
      'https://www.canada.ca/en/revenue-agency/services/forms-publications/payroll/t4032-payroll-deductions-tables/t4032on-jan/t4032on-january-general-information.html';
  static const _limits =
      'https://www.canada.ca/en/revenue-agency/services/tax/registered-plans-administrators/whats-new.html';

  static const y2026 = TaxTable(
    year: 2026,
    federal: [
      Bracket(5852300, 140000),
      Bracket(11704500, 205000),
      Bracket(18144000, 260000),
      Bracket(25848200, 290000),
      Bracket(null, 330000),
    ],
    federalBpaMax: 1645200,
    federalBpaMin: 1482900,
    federalBpaPhaseStart: 18144000,
    federalBpaPhaseEnd: 25848200,
    employmentAmount: 150100,
    ontario: [
      Bracket(5389100, 50500),
      Bracket(10778500, 91500),
      Bracket(15000000, 111600),
      Bracket(22000000, 121600),
      Bracket(null, 131600),
    ],
    ontarioBpa: 1298900,
    surtaxFirst: 581800,
    surtaxSecond: 744600,
    ontarioReduction: 30000,
    ympe: 7460000,
    cppExemption: 350000,
    cppRatePpm: 59500,
    cppBaseRatePpm: 49500,
    cppMax: 423045,
    yampe: 8500000,
    cpp2RatePpm: 40000,
    cpp2Max: 41600,
    eiMaxEarnings: 6890000,
    eiRatePpm: 16300,
    eiMax: 112307,
    tfsaLimit: 700000,
    rrspLimit: 3381000,
    // Indexed from the published 2025 amounts ($9,028 on $45,522) by the
    // same 2.0% factor the 2026 brackets use. Not published figures.
    federalAgeAmount: 920900,
    federalAgeThreshold: 4643400,
    ontarioPensionAmount: 179500,
    sources: [_t4032on, _limits],
  );

  static const y2027 = TaxTable(
    year: 2027,
    federal: [
      Bracket(6004400, 140000),
      Bracket(12008800, 205000),
      Bracket(18615700, 260000),
      Bracket(26520300, 290000),
      Bracket(null, 330000),
    ],
    federalBpaMax: 1687900,
    federalBpaMin: 1521400,
    federalBpaPhaseStart: 18615700,
    federalBpaPhaseEnd: 26520300,
    employmentAmount: 154000,
    ontario: [
      Bracket(5502300, 50500),
      Bracket(11004900, 91500),
      Bracket(15000000, 111600),
      Bracket(22000000, 121600),
      Bracket(null, 131600),
    ],
    ontarioBpa: 1326100,
    surtaxFirst: 594000,
    surtaxSecond: 760300,
    ontarioReduction: 30600,
    ympe: 7670000,
    cppExemption: 350000,
    cppRatePpm: 57500,
    cppBaseRatePpm: 47500,
    cppMax: 420900,
    yampe: 8740000,
    cpp2RatePpm: 40000,
    cpp2Max: 42800,
    eiMaxEarnings: 7080000,
    eiRatePpm: 16400,
    eiMax: 116112,
    tfsaLimit: 750000,
    rrspLimit: 3539000,
    // Indexed again by the 2027 factor. Not published figures.
    federalAgeAmount: 944800,
    federalAgeThreshold: 4763900,
    ontarioPensionAmount: 183300,
    sources: [_t4127, _limits],
  );

  static const all = [y2026, y2027];

  /// The latest tax year this build has figures for. A plan for a later year
  /// reuses this table, which is why [isPublishedFor] exists.
  static int get latestPublishedYear => all.last.year;

  static int get earliestPublishedYear => all.first.year;

  /// False when [year] has no published table in this build, so the figures
  /// used for it are borrowed from another year. The app says so rather than
  /// presenting them as current.
  static bool isPublishedFor(int year) =>
      year >= all.first.year && year <= all.last.year;

  /// How the figures for [year] were chosen, in plain words, or null when the
  /// year has a table of its own.
  static String? borrowedNoteFor(int year) {
    if (isPublishedFor(year)) return null;
    if (year < all.first.year) {
      return 'Tax for $year is worked out with the ${all.first.year} brackets '
          'and credits, the earliest this app holds. Figures for $year were '
          'lower, so tax before ${all.first.year} is overstated.';
    }
    return 'Tax for $year is worked out with the $latestPublishedYear '
        'brackets and credits, the latest published when this app was built. '
        'CRA indexes most amounts every year, so tax is probably overstated '
        'and contribution room understated. Check the figures under Financial '
        'assumptions.';
  }

  /// The table for [year], or the nearest year that is available.
  ///
  /// Callers that show the result to the household should also check
  /// [borrowedNoteFor], so an older year's figures are never passed off as
  /// this year's.
  static TaxTable forYear(int year) {
    if (year <= all.first.year) return all.first;
    for (final table in all) {
      if (table.year == year) return table;
    }
    return all.last;
  }
}
