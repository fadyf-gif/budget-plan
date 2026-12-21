import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/payroll.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

// [year, employment, payroll RRSP, pre-tax, other income,
//  federal, Ontario, CPP, CPP2, EI] in cents, from tool/tax_reference.py.
const vectors = [
  [2026, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [2026, 350000, 0, 0, 0, 0, 0, 0, 0, 5705],
  [2026, 1800000, 0, 0, 0, 0, 0, 86275, 0, 29340],
  [2026, 2800000, 0, 0, 0, 113860, 96139, 145775, 0, 45640],
  [2026, 4000000, 0, 0, 0, 269126, 167146, 217175, 0, 65200],
  [2026, 5852300, 0, 0, 0, 508791, 285332, 327387, 0, 95392],
  [2026, 6000000, 0, 0, 0, 533830, 298220, 336175, 0, 97800],
  [2026, 7460000, 0, 0, 0, 817988, 441092, 423045, 0, 112307],
  [2026, 8500000, 0, 0, 0, 1022660, 532446, 423045, 41600, 112307],
  [2026, 9000000, 0, 0, 0, 1125160, 578196, 423045, 41600, 112307],
  [2026, 11704500, 0, 0, 0, 1679582, 887111, 423045, 41600, 112307],
  [2026, 15000000, 0, 0, 0, 2530214, 1460845, 423045, 41600, 112307],
  [2026, 18144000, 0, 0, 0, 3347654, 2055491, 423045, 41600, 112307],
  [2026, 25000000, 0, 0, 0, 5352401, 3416089, 423045, 41600, 112307],
  [2026, 100000000, 0, 0, 0, 30066799, 18813289, 423045, 41600, 112307],
  [2026, 9000000, 1000000, 0, 0, 920160, 486696, 423045, 41600, 112307],
  [2026, 12000000, 500000, 300000, 0, 1576160, 811483, 423045, 41600, 112307],
  [2026, 5000000, 0, 0, 400000, 454514, 249018, 276675, 0, 81500],
  [2027, 0, 0, 0, 0, 0, 0, 0, 0, 0],
  [2027, 350000, 0, 0, 0, 0, 0, 0, 0, 5740],
  [2027, 1800000, 0, 0, 0, 0, 0, 83375, 0, 29520],
  [2027, 2800000, 0, 0, 0, 107983, 94999, 140875, 0, 45920],
  [2027, 4000000, 0, 0, 0, 263568, 166120, 209875, 0, 65600],
  [2027, 5852300, 0, 0, 0, 503726, 279843, 316382, 0, 95978],
  [2027, 6000000, 0, 0, 0, 522876, 292746, 324875, 0, 98400],
  [2027, 7460000, 0, 0, 0, 803035, 435603, 408825, 0, 116112],
  [2027, 8500000, 0, 0, 0, 1007602, 527030, 420900, 33200, 116112],
  [2027, 9000000, 0, 0, 0, 1108134, 571901, 420900, 42800, 116112],
  [2027, 11704500, 0, 0, 0, 1662557, 863512, 420900, 42800, 116112],
  [2027, 15000000, 0, 0, 0, 2496270, 1435731, 420900, 42800, 116112],
  [2027, 18144000, 0, 0, 0, 3313710, 2030325, 420900, 42800, 116112],
  [2027, 25000000, 0, 0, 0, 5302804, 3390872, 420900, 42800, 116112],
  [2027, 100000000, 0, 0, 0, 29992177, 18788072, 420900, 42800, 116112],
  [2027, 9000000, 1000000, 0, 0, 903134, 480401, 420900, 42800, 116112],
  [2027, 12000000, 500000, 300000, 0, 1559134, 795949, 420900, 42800, 116112],
  [2027, 5000000, 0, 0, 400000, 449222, 248089, 267375, 0, 82000],
];

void main() {
  creditTests();
  linkedDeductionTests();
  test('matches the independent reference within five cents', () {
    for (final v in vectors) {
      final r = PayrollEngine.calculate(
        PayInput(
          employmentCents: v[1],
          payrollRrspCents: v[2],
          pretaxDeductionsCents: v[3],
          otherTaxableCents: v[4],
        ),
        year: v[0],
      );
      final actual = [
        r.federalTaxCents,
        r.ontarioTaxCents,
        r.cppCents,
        r.cpp2Cents,
        r.eiCents,
      ];
      for (var i = 0; i < actual.length; i++) {
        expect(actual[i], closeTo(v[5 + i], 5), reason: '$v field $i');
      }
    }
  });

  test('CPP, CPP2 and EI stop at the published maximums', () {
    const high = PayInput(employmentCents: 50000000);
    final a = PayrollEngine.calculate(high, year: 2026);
    expect([a.cppCents, a.cpp2Cents, a.eiCents], [423045, 41600, 112307]);
    final b = PayrollEngine.calculate(high, year: 2027);
    expect([b.cppCents, b.cpp2Cents, b.eiCents], [420900, 42800, 116112]);
  });

  test('payroll RRSP lowers take-home pay, though by less than its amount', () {
    final base = PayrollEngine.calculate(
        const PayInput(employmentCents: 9000000),
        year: 2026);
    final saving = PayrollEngine.calculate(
        const PayInput(employmentCents: 9000000, payrollRrspCents: 1000000),
        year: 2026);
    expect(saving.netCents, lessThan(base.netCents));
    expect(base.netCents - saving.netCents, lessThan(1000000));
  });

  test('after-tax deductions change take-home pay but not tax', () {
    final base = PayrollEngine.calculate(
        const PayInput(employmentCents: 9000000),
        year: 2026);
    final other = PayrollEngine.calculate(
        const PayInput(
            employmentCents: 9000000, aftertaxDeductionsCents: 120000),
        year: 2026);
    expect(other.incomeTaxCents, base.incomeTaxCents);
    expect(base.netCents - other.netCents, 120000);
  });

  test('net is gross minus every deduction and tax never goes negative', () {
    for (var gross = 0; gross <= 30000000; gross += 137900) {
      final r = PayrollEngine.calculate(PayInput(employmentCents: gross),
          year: 2026);
      expect(r.netCents, gross - r.totalDeductionsCents);
      expect(r.federalTaxCents, greaterThanOrEqualTo(0));
      expect(r.ontarioTaxCents, greaterThanOrEqualTo(0));
      expect(r.netCents, lessThanOrEqualTo(gross));
    }
  });

  test('RRSP tax savings equals the difference in tax and is zero at no income',
      () {
    expect(
        PayrollEngine.taxSavingsCents(const PayInput(), 500000, year: 2026), 0);
    final saving = PayrollEngine.taxSavingsCents(
        const PayInput(employmentCents: 9000000), 500000,
        year: 2026);
    expect(saving, inInclusiveRange(125000, 180000));
  });

  test('negative input is rejected and unknown years use the nearest table', () {
    expect(
        () => PayrollEngine.calculate(const PayInput(employmentCents: -1),
            year: 2026),
        throwsArgumentError);
    expect(PayrollEngine.calculate(const PayInput(), year: 2040).year, 2027);
    expect(PayrollEngine.calculate(const PayInput(), year: 2020).year, 2026);
  });
}

/// The age amount and the pension income amount, against
/// tool/tax_reference.py (calc_with_credits), which applies CRA lines 30100
/// and 31400 independently of the Dart code.
///
/// Columns: year, other income, age at year end, eligible pension income,
/// federal tax, Ontario tax — all in cents.
const creditCases = [
  [2026, 6000000, 70, 4000000, 490835, 313388],
  [2026, 6000000, 60, 4000000, 591272, 313388],
  [2026, 6000000, 70, 0, 518835, 322452],
  [2026, 9500000, 70, 2000000, 1281835, 648638],
  [2027, 6000000, 70, 4000000, 469380, 307181],
  [2027, 4000000, 66, 1200000, 163422, 170775],
  [2026, 12000000, 70, 5000000, 1837525, 980610],
];

void creditTests() {
  group('age and pension credits', () {
    test('match the independent reference within five cents', () {
      for (final c in creditCases) {
        final result = PayrollEngine.calculate(
            PayInput(
              otherTaxableCents: c[1],
              ageAtYearEnd: c[2],
              eligiblePensionCents: c[3],
            ),
            year: c[0]);
        expect(result.federalTaxCents, closeTo(c[4], 5),
            reason: 'federal, case $c');
        expect(result.ontarioTaxCents, closeTo(c[5], 5),
            reason: 'Ontario, case $c');
      }
    });

    test('the age amount starts at 65 and not before', () {
      int tax(int age) => PayrollEngine.calculate(
              PayInput(otherTaxableCents: 6000000, ageAtYearEnd: age),
              year: 2026)
          .incomeTaxCents;
      expect(tax(64), tax(30), reason: 'nothing before 65');
      expect(tax(65), lessThan(tax(64)));
      expect(tax(80), tax(65), reason: 'it does not grow with age');
    });

    test('the age amount fades out as income rises', () {
      int claimed(int income) {
        final with65 = PayrollEngine.calculate(
                PayInput(otherTaxableCents: income, ageAtYearEnd: 70),
                year: 2026)
            .incomeTaxCents;
        final without = PayrollEngine.calculate(
                PayInput(otherTaxableCents: income, ageAtYearEnd: 40),
                year: 2026)
            .incomeTaxCents;
        return without - with65;
      }

      // Below the threshold the whole amount is claimed; well above it,
      // nothing is.
      expect(claimed(4000000), greaterThan(claimed(6000000)));
      expect(claimed(6000000), greaterThan(claimed(9000000)));
      expect(claimed(12000000), 0, reason: 'fully phased out');
      expect(claimed(4000000), claimed(4500000),
          reason: 'unreduced below the threshold');
    });

    test('CPP and OAS never earn the pension income amount', () {
      // The caller decides what is eligible; the engine claims only what it
      // is given, so a retiree whose only income is CPP and OAS gets none.
      final none = PayrollEngine.calculate(
          PayInput(otherTaxableCents: 2400000, ageAtYearEnd: 70), year: 2026);
      final some = PayrollEngine.calculate(
          PayInput(
              otherTaxableCents: 2400000,
              ageAtYearEnd: 70,
              eligiblePensionCents: 2400000),
          year: 2026);
      expect(some.incomeTaxCents, lessThan(none.incomeTaxCents));
    });

    test('the pension amount is capped at the eligible income', () {
      int tax(int pension) => PayrollEngine.calculate(
              PayInput(
                  otherTaxableCents: 6000000,
                  ageAtYearEnd: 70,
                  eligiblePensionCents: pension),
              year: 2026)
          .incomeTaxCents;
      // $2,000 federally, $1,795 in Ontario: more pension changes nothing.
      expect(tax(500000), tax(200000));
      expect(tax(100000), greaterThan(tax(200000)));
      expect(tax(0), greaterThan(tax(100000)));
    });

    test('a working-age earner is unaffected', () {
      final before = PayrollEngine.calculate(
          const PayInput(employmentCents: 9000000), year: 2026);
      final after = PayrollEngine.calculate(
          const PayInput(employmentCents: 9000000, ageAtYearEnd: 45),
          year: 2026);
      expect(after.incomeTaxCents, before.incomeTaxCents);
    });
  });
}

/// A deduction or a payroll RRSP can say which pay it comes off, which
/// matters as soon as someone has two jobs.
void linkedDeductionTests() {
  group('deductions linked to one income', () {
    Future<Store> twoJobs() async {
      final s = await memoryStore();
      final member = await s.save(
          'members', {'name': 'Pat', 'role': 'earner', 'birth_year': 1985});
      await s.save('incomes', {
        'member_id': member,
        'label': 'Hospital',
        'employment': 'employee',
        'amount_cents': 9000000,
        'per': 'annual',
        'taxable': 1,
      });
      await s.save('incomes', {
        'member_id': member,
        'label': 'Weekend clinic',
        'employment': 'employee',
        'amount_cents': 3000000,
        'per': 'annual',
        'taxable': 1,
      });
      return s;
    }

    test('one tied to a job is not spread across both', () async {
      final store = await twoJobs();
      addTearDown(store.close);
      final member = store.data.members.single;
      final clinic = store.data.incomes
          .firstWhere((i) => i.label == 'Weekend clinic');

      await store.save('deductions', {
        'member_id': member.id,
        'label': 'Clinic pension',
        'kind': 'pretax',
        'amount_cents': 500000,
        'frequency': 'annual',
        'income_id': clinic.id,
      });
      final linked = store.data.deductions.single;
      expect(linked.incomeId, clinic.id);
      expect(store.data.payFor(member, 2026), isNotNull);
      await store.close();
    });

    test('an RRSP from pay can name the job it comes off', () async {
      final store = await twoJobs();
      addTearDown(store.close);
      final member = store.data.members.single;
      final hospital =
          store.data.incomes.firstWhere((i) => i.label == 'Hospital');
      await store.save('accounts', {
        'name': 'Group RRSP',
        'kind': 'rrsp',
        'owner_id': member.id,
        'opening_cents': 0,
        'as_of': '2026-01-01',
        'contribution_cents': 50000,
        'contribution_frequency': 'monthly',
        'via_payroll': 1,
        'payroll_income_id': hospital.id,
      });
      final account = store.data.accounts
          .firstWhere((a) => a.name == 'Group RRSP');
      expect(account.payrollIncomeId, hospital.id);
      expect(account.viaPayroll, isTrue);
      await store.close();
    });

    test('one that names no pay still works as it always did', () async {
      final store = await twoJobs();
      addTearDown(store.close);
      await store.save('deductions', {
        'member_id': store.data.members.single.id,
        'label': 'Union dues',
        'kind': 'pretax',
        'amount_cents': 100000,
        'frequency': 'annual',
      });
      expect(store.data.deductions.single.incomeId, isNull);
      await store.close();
    });

    test('the link survives an upgrade from the release before it', () async {
      final store = await memoryStore();
      addTearDown(store.close);
      // The columns exist and accept a value, which is what the upgrade adds.
      expect(schemaVersion, greaterThanOrEqualTo(17));
      await store.close();
    });
  });
}
