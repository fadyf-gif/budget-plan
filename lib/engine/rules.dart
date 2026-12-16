/// Yearly government parameters that are not part of payroll. Amounts are
/// cents; rates are basis points. Sources are listed in references.dart.
library;

import 'tax_tables.dart';

// Education savings.
const cesgBasicRateBps = 2000;
const cesgLifetimeMaxCents = 720000;
const cesgAnnualRoomCents = 50000;
const cesgAnnualRoomBefore2007Cents = 40000;
const cesgAnnualPaymentMaxCents = 100000;
const cesgAdditionalOnCents = 50000;
const respLifetimeLimitCents = 5000000;
const clbFirstCents = 50000;
const clbYearlyCents = 10000;
const clbLifetimeMaxCents = 200000;
const clbFirstBirthYear = 2004;

/// Family income at or below which a child of a family with up to three
/// children may receive the Canada Learning Bond (July 2026 to June 2027).
const clbIncomeThresholdCents = 5852300;
const clbThresholdByChildren = {
  4: 6603600, 5: 7357700, 6: 8111700, 7: 8865800, 8: 9619800,
};

/// Additional grant rate on the first $500, by family net income. The
/// thresholds are the first two federal tax bracket limits.
int additionalCesgRateBps(int familyNetIncomeCents, int year) {
  final federal = TaxTable.forYear(year).federal;
  if (familyNetIncomeCents <= federal[0].upToCents!) return 2000;
  if (familyNetIncomeCents <= federal[1].upToCents!) return 1000;
  return 0;
}

// Registered savings.
const rrspEarnedIncomeBps = 1800;
const rrspExcessAllowanceCents = 200000;
const excessTaxMonthlyBps = 100;
const tfsaFirstYear = 2009;
const tfsaAge = 18;
const tfsaLimitsCents = {
  2009: 500000, 2010: 500000, 2011: 500000, 2012: 500000, 2013: 550000,
  2014: 550000, 2015: 1000000, 2016: 550000, 2017: 550000, 2018: 550000,
  2019: 600000, 2020: 600000, 2021: 600000, 2022: 600000, 2023: 650000,
  2024: 700000, 2025: 700000, 2026: 700000, 2027: 750000,
};

/// The latest published limit is repeated for later years.
int tfsaLimitFor(int year) => year < tfsaFirstYear
    ? 0
    : tfsaLimitsCents[year] ?? tfsaLimitsCents.values.last;

// Public pensions (today's dollars).
const cppMaxMonthlyAt65Cents = 150765;
const cppEarlyBpsPerMonth = 60;
const cppLateBpsPerMonth = 70;
const oasMonthlyAt65Cents = 76250;
const oasLateBpsPerMonth = 60;
const oasFullResidenceYears = 40;
const oasMinimumResidenceYears = 10;
const oasRecoveryThresholdCents = 9532300;

/// OAS recovery threshold by tax year (CRA indexation page: 2026 $95,323,
/// 2027 $97,801). Other years use the nearest published one.
const oasRecoveryThresholdByYear = {2026: 9532300, 2027: 9780100};
int oasRecoveryThresholdFor(int year) =>
    year <= 2026 ? 9532300 : oasRecoveryThresholdByYear[year] ?? 9780100;
const oasRecoveryRateBps = 1500;

int cppAdjustedMonthly(int at65Cents, int startAge) {
  final age = startAge.clamp(60, 70);
  final months = (age - 65) * 12;
  final rate = months < 0 ? cppEarlyBpsPerMonth : cppLateBpsPerMonth;
  return at65Cents + at65Cents * months * rate ~/ 10000;
}

int oasMonthly(int residenceYears, int startAge) {
  if (residenceYears < oasMinimumResidenceYears) return 0;
  final years = residenceYears > oasFullResidenceYears
      ? oasFullResidenceYears
      : residenceYears;
  final base = oasMonthlyAt65Cents * years ~/ oasFullResidenceYears;
  final months = (startAge.clamp(65, 70) - 65) * 12;
  return base + base * months * oasLateBpsPerMonth ~/ 10000;
}
