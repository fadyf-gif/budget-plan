import 'package:budget_plan/engine/estate.dart';
import 'package:budget_plan/engine/tax_planning.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('Ontario estate administration tax', () {
    test('follows the published schedule', () {
      expect(ontarioProbateTaxCents(0), 0);
      expect(ontarioProbateTaxCents(5000000), 0);
      expect(ontarioProbateTaxCents(5000100), 1500); // $50,001 -> $51,000
      expect(ontarioProbateTaxCents(10000000), 75000); // $750
      // Ontario's own example: $239,250 is taxed as $240,000 = $2,850.
      expect(ontarioProbateTaxCents(23925000), 285000);
      expect(ontarioProbateTaxCents(100000000), 1425000); // $1M = $14,250
      expect(() => ontarioProbateTaxCents(-1), throwsArgumentError);
    });
  });

  group('estate estimate', () {
    test('RRSP to the estate is taxed as income; TFSA and the home are not',
        () {
      final r = estimateEstate(const EstateInput(
        year: 2026,
        assets: [
          EstateAsset(
              label: 'RRSP', kind: EstateAssetKind.rrsp, valueCents: 20000000),
          EstateAsset(
              label: 'TFSA', kind: EstateAssetKind.tfsa, valueCents: 7000000),
          EstateAsset(
              label: 'Home', kind: EstateAssetKind.home, valueCents: 90000000),
          EstateAsset(
              label: 'Savings',
              kind: EstateAssetKind.cash,
              valueCents: 3000000),
        ],
        mortgageOnHomeCents: 30000000,
        finalExpensesCents: 1500000,
      ));
      expect(r.grossCents, 120000000);
      expect(r.taxableRegisteredCents, 20000000);
      expect(r.incomeTaxCents, incomeTaxOn(20000000, 2026));
      // Estate value 1,200,000 less the 300,000 mortgage = 900,000.
      expect(r.probateValueCents, 90000000);
      expect(r.probateCents, ontarioProbateTaxCents(90000000));
      expect(r.netToHeirsCents,
          120000000 - 30000000 - r.incomeTaxCents - r.probateCents - 1500000);
      // Lines add up from gross to the net figure.
      final sum = r.lines
          .take(r.lines.length - 1)
          .fold<int>(0, (s, l) => s + l.$2);
      expect(sum, r.netToHeirsCents);
    });

    test('naming a spouse defers tax and removes the asset from probate', () {
      const assets = [
        EstateAsset(
            label: 'RRSP',
            kind: EstateAssetKind.rrsp,
            valueCents: 30000000,
            passing: Passing.spouse),
        EstateAsset(
            label: 'Investments',
            kind: EstateAssetKind.nonRegistered,
            valueCents: 20000000,
            gainCents: 10000000,
            passing: Passing.spouse),
        EstateAsset(
            label: 'Cash', kind: EstateAssetKind.cash, valueCents: 2000000),
      ];
      final r = estimateEstate(const EstateInput(year: 2026, assets: assets));
      expect(r.incomeTaxCents, 0);
      expect(r.taxableRegisteredCents, 0);
      expect(r.taxableGainCents, 0);
      expect(r.probateValueCents, 2000000);
      expect(r.probateCents, 0);
    });

    test('capital gains are half taxable and named people avoid probate', () {
      final toEstate = estimateEstate(const EstateInput(year: 2026, assets: [
        EstateAsset(
            label: 'Investments',
            kind: EstateAssetKind.nonRegistered,
            valueCents: 50000000,
            gainCents: 20000000),
      ]));
      expect(toEstate.taxableGainCents, 10000000);
      expect(toEstate.incomeTaxCents, incomeTaxOn(10000000, 2026));
      expect(toEstate.probateCents, ontarioProbateTaxCents(50000000));
      final named = estimateEstate(const EstateInput(year: 2026, assets: [
        EstateAsset(
            label: 'Investments',
            kind: EstateAssetKind.nonRegistered,
            valueCents: 50000000,
            gainCents: 20000000,
            passing: Passing.otherDirect),
      ]));
      expect(named.probateCents, 0);
      expect(named.incomeTaxCents, toEstate.incomeTaxCents);
    });

    test('a large RRSP with little cash creates a liquidity shortfall', () {
      final r = estimateEstate(const EstateInput(year: 2026, assets: [
        EstateAsset(
            label: 'RRIF',
            kind: EstateAssetKind.rrsp,
            valueCents: 80000000,
            passing: Passing.otherDirect),
        EstateAsset(
            label: 'Savings', kind: EstateAssetKind.cash, valueCents: 1000000),
      ]));
      expect(r.incomeTaxCents, greaterThan(30000000));
      expect(r.liquidityShortfallCents,
          r.cashNeededCents - r.cashAvailableCents);
      expect(r.liquidityShortfallCents, greaterThan(0));
      final withInsurance =
          estimateEstate(const EstateInput(year: 2026, assets: [
        EstateAsset(
            label: 'RRIF',
            kind: EstateAssetKind.rrsp,
            valueCents: 80000000,
            passing: Passing.otherDirect),
        EstateAsset(
            label: 'Savings', kind: EstateAssetKind.cash, valueCents: 1000000),
        EstateAsset(
            label: 'Policy',
            kind: EstateAssetKind.lifeInsurance,
            valueCents: 60000000),
      ]));
      expect(withInsurance.liquidityShortfallCents, 0);
    });

    test('death-year income pushes the final return into a higher bracket', () {
      const rrsp = EstateAsset(
          label: 'RRSP', kind: EstateAssetKind.rrsp, valueCents: 10000000);
      final low = estimateEstate(
          const EstateInput(year: 2026, assets: [rrsp]));
      final high = estimateEstate(const EstateInput(
          year: 2026, assets: [rrsp], deathYearIncomeCents: 9000000));
      expect(high.incomeTaxCents, greaterThan(low.incomeTaxCents));
    });

    test('bad values are rejected', () {
      expect(
          () => estimateEstate(const EstateInput(year: 2026, assets: [
                EstateAsset(
                    label: 'X',
                    kind: EstateAssetKind.cash,
                    valueCents: 100,
                    gainCents: 200),
              ])),
          throwsArgumentError);
      expect(
          () => estimateEstate(const EstateInput(
              year: 2026, assets: [], finalExpensesCents: -1)),
          throwsArgumentError);
    });
  });

  group('checklist', () {
    test('flags what is missing and passes what is done', () {
      final gaps = estateChecklist(
        hasWill: false,
        hasPowerOfAttorneyProperty: true,
        hasPowerOfAttorneyPersonalCare: false,
        hasDependants: true,
        hasGuardianNamed: false,
        registeredWithoutBeneficiary: ['RRSP'],
        policiesWithoutBeneficiary: ['Term life'],
        liquidityShortfallCents: 500000,
      );
      ChecklistStatus of(String title) =>
          gaps.firstWhere((i) => i.title == title).status;
      expect(of('Will'), ChecklistStatus.gap);
      expect(of('Power of attorney for property'), ChecklistStatus.ok);
      expect(of('Power of attorney for personal care'), ChecklistStatus.gap);
      expect(of('Guardian for children'), ChecklistStatus.gap);
      expect(of('Registered accounts'), ChecklistStatus.gap);
      expect(of('Life insurance'), ChecklistStatus.gap);
      expect(of('Cash for tax and costs'), ChecklistStatus.gap);
      final clean = estateChecklist(
        hasWill: true,
        hasPowerOfAttorneyProperty: true,
        hasPowerOfAttorneyPersonalCare: true,
        hasDependants: false,
        hasGuardianNamed: false,
        registeredWithoutBeneficiary: const [],
        policiesWithoutBeneficiary: const [],
        liquidityShortfallCents: 0,
      );
      expect(clean.every((i) => i.status == ChecklistStatus.ok), isTrue);
      expect(clean.any((i) => i.title == 'Guardian for children'), isFalse);
    });
  });
}
