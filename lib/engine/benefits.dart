/// Canada Child Benefit, estimated from what the household has recorded.
///
/// The app cannot know what CRA will actually pay: entitlement depends on
/// residency, custody, the children's exact birthdays and a family net income
/// figure that is only final once both returns are assessed. What this does
/// is apply the published formula to the records the household has entered,
/// so a plan is not missing several hundred dollars a month that a family
/// with young children really does receive.
///
/// An estimate from here is always presented as an estimate. Where a
/// household has entered the amount from their CRA notice, that recorded
/// figure is what the plan uses, and the estimate is only a cross-check.
library;

import 'dart:math' as math;

/// The payment period these figures belong to. CCB runs July to June and is
/// based on the family net income of the tax year before it starts.
const ccbPeriodLabel = 'July 2026 to June 2027';
const ccbBaseTaxYear = 2025;
const ccbPeriodStartYear = 2026;

/// Maximum annual benefit, in cents, for a child under 6 and for a child
/// aged 6 to 17, for [ccbPeriodLabel].
const ccbUnderSixCents = 815700;
const ccbSixToSeventeenCents = 688300;

/// Adjusted family net income at which the benefit starts to be reduced, and
/// where the second, gentler reduction rate takes over.
const ccbFirstThresholdCents = 3823700;
const ccbSecondThresholdCents = 8284700;

/// Reduction in the first income range, in basis points of income above the
/// first threshold, by number of eligible children.
const _firstRangeBps = {1: 700, 2: 1350, 3: 1900, 4: 2300};

/// In the second range: a fixed amount plus a rate on income above the
/// second threshold.
const _secondRangeFixedCents = {1: 312300, 2: 602200, 3: 847600, 4: 1026000};
const _secondRangeBps = {1: 320, 2: 570, 3: 800, 4: 950};

/// A child, as the benefit sees them.
class BenefitChild {
  const BenefitChild({required this.age, this.sharedCustody = false});

  /// Age in years at the start of the payment period.
  final int age;

  /// True when the child lives with the household about half the time, in
  /// which case CRA pays half of what it otherwise would for that child.
  final bool sharedCustody;

  bool get eligible => age >= 0 && age < 18;
}

class CcbEstimate {
  const CcbEstimate({
    required this.annualCents,
    required this.maximumCents,
    required this.reductionCents,
    required this.children,
    required this.notes,
  });

  /// What the household would receive in a year, before any provincial
  /// top-up. Never negative.
  final int annualCents;

  /// What they would receive if their income were below the first threshold.
  final int maximumCents;
  final int reductionCents;
  final int children;

  /// What the household should know about this figure.
  final List<String> notes;

  int get monthlyCents => annualCents ~/ 12;

  /// True when income has reduced the benefit to nothing.
  bool get phasedOut => annualCents == 0 && maximumCents > 0;
}

/// The benefit for [children] at [afniCents] of adjusted family net income.
///
/// [afniCents] is the family's net income for [ccbBaseTaxYear] — line 23600
/// for both partners, with the adjustments CRA makes. The app uses the
/// household's recorded family net income, and says so.
CcbEstimate estimateCcb({
  required List<BenefitChild> children,
  required int afniCents,
}) {
  if (afniCents < 0) {
    throw ArgumentError('Family net income cannot be negative.');
  }
  final eligible = [for (final c in children) if (c.eligible) c];
  if (eligible.isEmpty) {
    return const CcbEstimate(
      annualCents: 0,
      maximumCents: 0,
      reductionCents: 0,
      children: 0,
      notes: ['No children under 18 are recorded, so no benefit is estimated.'],
    );
  }

  // The maximum is worked out per child, halved where custody is shared.
  var maximum = 0;
  for (final child in eligible) {
    final full =
        child.age < 6 ? ccbUnderSixCents : ccbSixToSeventeenCents;
    maximum += child.sharedCustody ? full ~/ 2 : full;
  }

  // The reduction rate depends on how many children there are, counting a
  // shared-custody child as a child.
  final count = math.min(4, eligible.length);
  var reduction = 0;
  if (afniCents > ccbSecondThresholdCents) {
    reduction = _secondRangeFixedCents[count]! +
        (afniCents - ccbSecondThresholdCents) * _secondRangeBps[count]! ~/ 10000;
  } else if (afniCents > ccbFirstThresholdCents) {
    reduction =
        (afniCents - ccbFirstThresholdCents) * _firstRangeBps[count]! ~/ 10000;
  }
  // CRA halves the payment for a shared-custody child, which the maximum
  // above already does; the reduction applies to what is left, so it cannot
  // take more than the maximum.
  reduction = math.min(reduction, maximum);

  return CcbEstimate(
    annualCents: maximum - reduction,
    maximumCents: maximum,
    reductionCents: reduction,
    children: eligible.length,
    notes: [
      'Estimated with the $ccbPeriodLabel figures and the family net income '
          'you recorded for $ccbBaseTaxYear.',
      'The benefit is tax free and is not counted as taxable income.',
      if (eligible.any((c) => c.sharedCustody))
        'A child in shared custody is counted at half, as CRA does.',
      'Your actual payment comes from your CRA notice. Residency, custody and '
          'the exact assessed income can all change it.',
      if (afniCents == 0)
        'No family net income is recorded, so this is the maximum rather '
            'than an estimate of what you would receive.',
    ],
  );
}
