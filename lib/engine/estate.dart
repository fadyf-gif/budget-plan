/// Estate estimate for one person's death: tax on the final return, Ontario
/// estate administration tax (probate), cash needed and what is left for
/// heirs.
///
/// Rules used (planning level, not legal or tax advice):
/// - RRSP/RRIF balances are income on the final return unless they go to a
///   spouse or common-law partner, who can roll them over.
/// - Non-registered investments are treated as sold: half the gain is
///   taxable unless left to a spouse, who takes over the cost base.
/// - A principal residence is assumed to qualify for the exemption.
/// - TFSA balances are tax-free.
/// - Ontario estate administration tax: nothing on the first $50,000, then
///   $15 per $1,000 (or part) of estate value, after subtracting a mortgage
///   on Ontario real property. Other debts are not deductible. Assets that
///   pass to a named beneficiary or by joint ownership are outside the estate.
/// - Provinces other than Ontario are not estimated.
library;

import 'dart:math' as math;

import '../core/money.dart';
import 'tax_planning.dart';

enum EstateAssetKind {
  rrsp('RRSP or RRIF'),
  tfsa('TFSA'),
  nonRegistered('Non-registered investments'),
  cash('Cash and savings'),
  home('Principal residence'),
  otherProperty('Other property'),
  other('Vehicles and other assets'),
  lifeInsurance('Life insurance');

  const EstateAssetKind(this.label);
  final String label;
}

/// Where an asset goes at death.
enum Passing {
  /// Through the will; subject to probate.
  estate('Through the will'),

  /// To a spouse or partner by named beneficiary or joint ownership.
  spouse('To spouse or partner'),

  /// To someone else by named beneficiary or joint ownership.
  otherDirect('To a named person');

  const Passing(this.label);
  final String label;
}

class EstateAsset {
  const EstateAsset({
    required this.label,
    required this.kind,
    required this.valueCents,
    this.passing = Passing.estate,
    this.gainCents = 0,
  });

  final String label;
  final EstateAssetKind kind;
  final int valueCents;
  final Passing passing;

  /// Unrealised gain, for non-registered investments and other property.
  final int gainCents;
}

class EstateInput {
  const EstateInput({
    required this.year,
    required this.assets,
    this.mortgageOnHomeCents = 0,
    this.otherDebtsCents = 0,
    this.finalExpensesCents = 1500000,
    this.deathYearIncomeCents = 0,
  });

  final int year;
  final List<EstateAsset> assets;

  /// Mortgage secured on the home; reduces its value for probate.
  final int mortgageOnHomeCents;

  /// Credit cards, loans and other debts the estate must pay.
  final int otherDebtsCents;

  /// Funeral, legal and executor costs.
  final int finalExpensesCents;

  /// Income earned in the year of death before it, which sets the tax bracket.
  final int deathYearIncomeCents;
}

class EstateResult {
  const EstateResult({
    required this.grossCents,
    required this.debtsCents,
    required this.taxableRegisteredCents,
    required this.taxableGainCents,
    required this.incomeTaxCents,
    required this.probateValueCents,
    required this.probateCents,
    required this.finalExpensesCents,
    required this.cashNeededCents,
    required this.cashAvailableCents,
    required this.netToHeirsCents,
    required this.lines,
  });

  final int grossCents;
  final int debtsCents;
  final int taxableRegisteredCents;
  final int taxableGainCents;

  /// Extra income tax caused by the death.
  final int incomeTaxCents;
  final int probateValueCents;
  final int probateCents;
  final int finalExpensesCents;

  /// Tax, probate, expenses and debts the estate must pay in cash.
  final int cashNeededCents;

  /// Cash and investments in the estate that can pay them.
  final int cashAvailableCents;
  final int netToHeirsCents;

  /// (label, amount) rows that add up from gross estate to net.
  final List<(String, int)> lines;

  int get liquidityShortfallCents =>
      math.max(0, cashNeededCents - cashAvailableCents);
}

/// Ontario estate administration tax on an estate worth [valueCents].
int ontarioProbateTaxCents(int valueCents) {
  if (valueCents < 0) throw ArgumentError('Value cannot be negative.');
  const exempt = 5000000;
  if (valueCents <= exempt) return 0;
  // Rounded up to the next $1,000, then $15 for every $1,000 above $50,000.
  final rounded = ((valueCents + 99999) ~/ 100000) * 100000;
  return (rounded - exempt) ~/ 100000 * 1500;
}

EstateResult estimateEstate(EstateInput input) {
  if (input.mortgageOnHomeCents < 0 ||
      input.otherDebtsCents < 0 ||
      input.finalExpensesCents < 0 ||
      input.deathYearIncomeCents < 0) {
    throw ArgumentError('Amounts cannot be negative.');
  }
  for (final a in input.assets) {
    if (a.valueCents < 0 || a.gainCents < 0 || a.gainCents > a.valueCents) {
      throw ArgumentError('Check the value and gain of ${a.label}.');
    }
  }
  var gross = 0;
  var registered = 0;
  var gain = 0;
  var probateAssets = 0;
  var homeInEstate = 0;
  var cashAvailable = 0;
  for (final a in input.assets) {
    gross += a.valueCents;
    final spouse = a.passing == Passing.spouse;
    switch (a.kind) {
      case EstateAssetKind.rrsp:
        if (!spouse) registered += a.valueCents;
      case EstateAssetKind.nonRegistered:
      case EstateAssetKind.otherProperty:
        if (!spouse) gain += a.gainCents;
      case EstateAssetKind.home:
        if (a.passing == Passing.estate) homeInEstate += a.valueCents;
      case EstateAssetKind.tfsa:
      case EstateAssetKind.cash:
      case EstateAssetKind.other:
      case EstateAssetKind.lifeInsurance:
        break;
    }
    if (a.passing == Passing.estate) {
      probateAssets += a.valueCents;
      if (a.kind == EstateAssetKind.cash ||
          a.kind == EstateAssetKind.nonRegistered ||
          a.kind == EstateAssetKind.lifeInsurance ||
          a.kind == EstateAssetKind.tfsa) {
        cashAvailable += a.valueCents;
      }
    } else if (a.passing == Passing.otherDirect &&
        a.kind == EstateAssetKind.rrsp) {
      // The final return is the estate's to pay even when the plan goes to a
      // named person, so the estate needs the cash for it.
    }
  }
  final taxableGain = mulDivRound(gain, capitalGainsInclusionBps, 10000);
  final tax = taxOnExtra(
      input.deathYearIncomeCents, registered + taxableGain, input.year);
  final mortgage = math.min(input.mortgageOnHomeCents, homeInEstate);
  final probateValue = math.max(0, probateAssets - mortgage);
  final probate = ontarioProbateTaxCents(probateValue);
  final debts = input.mortgageOnHomeCents + input.otherDebtsCents;
  final needed = tax + probate + input.finalExpensesCents +
      input.otherDebtsCents + input.mortgageOnHomeCents;
  final net = gross - debts - tax - probate - input.finalExpensesCents;
  return EstateResult(
    grossCents: gross,
    debtsCents: debts,
    taxableRegisteredCents: registered,
    taxableGainCents: taxableGain,
    incomeTaxCents: tax,
    probateValueCents: probateValue,
    probateCents: probate,
    finalExpensesCents: input.finalExpensesCents,
    cashNeededCents: needed,
    cashAvailableCents: cashAvailable,
    netToHeirsCents: net,
    lines: [
      ('Everything owned', gross),
      ('Mortgage and other debts', -debts),
      ('Income tax caused by death', -tax),
      ('Estate administration tax (probate)', -probate),
      ('Funeral, legal and executor costs', -input.finalExpensesCents),
      ('Left for heirs', net),
    ],
  );
}

enum ChecklistStatus { ok, gap, info }

class ChecklistItem {
  const ChecklistItem(this.title, this.status, this.detail);
  final String title;
  final ChecklistStatus status;
  final String detail;
}

/// Household estate-planning checks from what has been recorded.
List<ChecklistItem> estateChecklist({
  required bool hasWill,
  required bool hasPowerOfAttorneyProperty,
  required bool hasPowerOfAttorneyPersonalCare,
  required bool hasDependants,
  required bool hasGuardianNamed,
  required List<String> registeredWithoutBeneficiary,
  required List<String> policiesWithoutBeneficiary,
  required int liquidityShortfallCents,
}) {
  ChecklistItem yes(String title, bool done, String missing, String ok) =>
      ChecklistItem(
          title, done ? ChecklistStatus.ok : ChecklistStatus.gap,
          done ? ok : missing);
  return [
    yes('Will', hasWill,
        'Without a will, Ontario law decides who inherits and who looks after young children.',
        'A will is in place. Review it after births, marriage, separation or a large change in assets.'),
    yes('Power of attorney for property', hasPowerOfAttorneyProperty,
        'If you cannot manage money because of illness, nobody you chose can pay bills or manage investments.',
        'Someone you chose can manage your money if you cannot.'),
    yes('Power of attorney for personal care', hasPowerOfAttorneyPersonalCare,
        'Nobody you chose can make health-care decisions if you cannot.',
        'Someone you chose can make health-care decisions if you cannot.'),
    if (hasDependants)
      yes('Guardian for children', hasGuardianNamed,
          'Name a guardian in your will for children under 18.',
          'A guardian is named for the children.'),
    if (registeredWithoutBeneficiary.isEmpty)
      const ChecklistItem('Registered accounts', ChecklistStatus.ok,
          'Every RRSP and TFSA with a balance has a named beneficiary or successor.')
    else
      ChecklistItem(
          'Registered accounts', ChecklistStatus.gap,
          'No beneficiary recorded for ${registeredWithoutBeneficiary.join(', ')}. A named beneficiary or successor holder can avoid probate on these.'),
    if (policiesWithoutBeneficiary.isNotEmpty)
      ChecklistItem(
          'Life insurance', ChecklistStatus.gap,
          'No beneficiary recorded on ${policiesWithoutBeneficiary.join(', ')}. Without one the money goes through the estate.'),
    if (liquidityShortfallCents > 0)
      ChecklistItem('Cash for tax and costs', ChecklistStatus.gap,
          'The estate may be short of cash by about ${formatMoney(liquidityShortfallCents, showCents: false)}; heirs could have to sell assets. Life insurance payable to the estate or kept liquid savings can cover it.')
    else
      const ChecklistItem('Cash for tax and costs', ChecklistStatus.ok,
          'The estate has enough cash and investments to pay the tax, costs and debts estimated here.'),
  ];
}
