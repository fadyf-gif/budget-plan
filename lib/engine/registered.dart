/// Rules for registered accounts that do not depend on stored records.
library;

import '../core/money.dart';

const cesgAnnualBasic = 50000;
const cesgLifetimeMax = 720000;
const cesgMatchedContribution = 250000;
const fhsaAnnualLimit = 800000;
const fhsaLifetimeLimit = 4000000;
const respLifetimeContributionLimit = 5000000;

class GrantEstimate {
  const GrantEstimate(this.cents, this.note, {this.yearsRemaining = 0});

  /// Null when there is not enough information to estimate.
  final int? cents;
  final String note;

  /// Calendar years, including this one, in which a grant may still be paid.
  final int yearsRemaining;
}

/// Basic Canada Education Savings Grant for one beneficiary for one year.
/// Carry-forward room and income-tested additional grants are not included.
GrantEstimate basicCesg({
  required int annualContributionCents,
  required int year,
  int? beneficiaryBirthYear,
  int? grantReceivedCents,
}) {
  if (annualContributionCents < 0) {
    throw ArgumentError('Contribution cannot be negative.');
  }
  if (beneficiaryBirthYear == null) {
    return const GrantEstimate(null,
        'Add the beneficiary and their birth year to check grant eligibility.');
  }
  final age = year - beneficiaryBirthYear;
  if (age < 0 || age > 17) {
    return const GrantEstimate(
        0, 'The grant is paid only up to the year the beneficiary turns 17.');
  }
  if (age >= 16) {
    return const GrantEstimate(null,
        'At 16 and 17 the grant depends on earlier contributions, so it is not assumed. Ask your RESP provider.');
  }
  var grant = mulDivRound(
      annualContributionCents > cesgMatchedContribution
          ? cesgMatchedContribution
          : annualContributionCents,
      20,
      100);
  var note =
      '20% of the first \$2,500 contributed this year. This is a government grant, not a tax refund.';
  if (grantReceivedCents != null) {
    final left = cesgLifetimeMax - grantReceivedCents;
    if (grant > left) grant = left < 0 ? 0 : left;
  } else {
    note = '$note Assumes the \$7,200 lifetime maximum has not been reached.';
  }
  return GrantEstimate(grant, note, yearsRemaining: 18 - age);
}
