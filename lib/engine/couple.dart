/// Retirement withdrawals for one or two people who each own their own
/// accounts, pensions, CPP and OAS. Nothing is divided equally unless the
/// household turns on pension splitting, which is modelled on its own.
///
/// Everything is in today's dollars: balances grow at the real return and tax
/// brackets are held at the tax table for the year. Age and pension credits
/// are ignored, so tax is a little high.
library;

import 'dart:math' as math;

import '../core/money.dart';
import 'payroll.dart';
import 'tax_planning.dart';

class Spouse {
  const Spouse({
    required this.name,
    required this.age,
    required this.retireAge,
    required this.planToAge,
    this.employmentCents = 0,
    this.rrspCents = 0,
    this.rrifCents = 0,
    this.rrifConversionAge = 71,
    this.tfsaCents = 0,
    this.nonRegisteredCents = 0,
    this.nonRegisteredGainCents = 0,
    this.cppAnnualCents = 0,
    this.cppStartAge = 65,
    this.oasAnnualCents = 0,
    this.oasStartAge = 65,
    this.pensionAnnualCents = 0,
  });

  final String name;

  /// Age on January 1 of the first plan year.
  final int age;
  final int retireAge;

  /// Alive while younger than this age.
  final int planToAge;

  /// Yearly pay until [retireAge].
  final int employmentCents;
  /// An RRSP not yet converted. Withdrawals from it are ordinary income and
  /// are never eligible for pension splitting.
  final int rrspCents;

  /// A RRIF that already exists. RRIF payments are eligible for splitting
  /// from the year the holder is 65.
  final int rrifCents;

  /// Age on January 1 at which the RRSP becomes a RRIF. The latest allowed
  /// is 71 (the RRSP must be converted by the end of the year the holder
  /// turns 71, so the first minimum falls in the year they are 71 on
  /// January 1). An earlier age turns RRSP withdrawals into RRIF payments.
  final int rrifConversionAge;
  final int tfsaCents;
  final int nonRegisteredCents;
  final int nonRegisteredGainCents;

  /// Already adjusted for the start age.
  final int cppAnnualCents;
  final int cppStartAge;
  final int oasAnnualCents;
  final int oasStartAge;

  /// Workplace pension, paid from [retireAge].
  final int pensionAnnualCents;
}

class CouplePlan {
  const CouplePlan({
    required this.year,
    required this.people,
    required this.spendingCents,
    required this.realReturnBps,
    this.survivorSpendingPct = 70,
    this.pensionSurvivorPct = 60,
    this.splitPensionIncome = false,
    this.registeredRollsToSpouse = true,
    this.tfsaSuccessorSpouse = true,
    this.nonRegisteredRollsOver = true,
  });

  final int year;
  final List<Spouse> people;

  /// Household after-tax spending while everyone is alive.
  final int spendingCents;
  final int realReturnBps;

  /// Spending as a share of the above once only one person is left. An
  /// assumption the household should set; it is not a rule.
  final int survivorSpendingPct;

  /// Share of a deceased person's workplace pension the survivor keeps.
  /// Depends on the plan's terms; check the pension booklet.
  final int pensionSurvivorPct;

  /// Moves up to half of eligible pension income to the other spouse when it
  /// lowers their combined tax. Eligible: workplace pension, and RRSP/RRIF
  /// withdrawals from age 65. CPP and OAS are never split here.
  final bool splitPensionIncome;

  /// Assumption: the surviving spouse is the named beneficiary or successor
  /// annuitant of each RRSP/RRIF, so it passes to them without tax (a
  /// qualifying spousal rollover). When false the balance is treated as
  /// income on the deceased's final return and leaves the household.
  final bool registeredRollsToSpouse;

  /// Assumption: the spouse is TFSA successor holder. When false the TFSA
  /// goes to another beneficiary and leaves the household (still tax-free).
  final bool tfsaSuccessorSpouse;

  /// Assumption: non-registered investments pass to the spouse at cost
  /// (automatic rollover). When false the deceased is taxed on the gain on
  /// their final return and the survivor receives the rest.
  final bool nonRegisteredRollsOver;

  void validate() {
    if (people.isEmpty || people.length > 2) {
      throw ArgumentError('One or two people are needed.');
    }
    if (spendingCents < 0 || survivorSpendingPct < 0 || survivorSpendingPct > 100) {
      throw ArgumentError('Spending is out of range.');
    }
    for (final p in people) {
      final v = [
        p.employmentCents, p.rrspCents, p.rrifCents, p.tfsaCents, p.nonRegisteredCents,
        p.nonRegisteredGainCents, p.cppAnnualCents, p.oasAnnualCents,
        p.pensionAnnualCents,
      ];
      if (v.any((x) => x < 0) ||
          p.planToAge <= p.age ||
          p.rrifConversionAge < 55 ||
          p.rrifConversionAge > 71) {
        throw ArgumentError('${p.name}: amounts and ages are out of range.');
      }
    }
  }
}

class CoupleYear {
  const CoupleYear({
    required this.year,
    required this.alive,
    required this.ages,
    required this.rrspCents,
    required this.nonRegisteredCents,
    required this.tfsaCents,
    required this.taxCents,
    required this.oasRecoveryCents,
    required this.movedBySplitCents,
    required this.shortfallCents,
    required this.endBalanceCents,
  });
  final int year;
  final List<bool> alive;
  final List<int> ages;
  final int rrspCents;
  final int nonRegisteredCents;
  final int tfsaCents;
  final int taxCents;
  final int oasRecoveryCents;
  final int movedBySplitCents;
  final int shortfallCents;
  final int endBalanceCents;
}

class FinalReturn {
  const FinalReturn(this.name, this.year, this.taxableCents, this.taxCents);
  final String name;
  final int year;
  final int taxableCents;
  final int taxCents;
}

class CoupleOutcome {
  const CoupleOutcome({
    required this.strategy,
    required this.years,
    required this.taxByPerson,
    required this.totalTaxCents,
    required this.totalOasRecoveryCents,
    required this.shortfallYear,
    required this.endBalanceCents,
    required this.taxAtDeathCents,
    required this.finalReturns,
    required this.leftHouseholdCents,
  });
  final WithdrawalStrategy strategy;

  /// Tax owed on a deceased spouse's final return because an asset did not
  /// roll over to the survivor. Separate from the survivor's own tax.
  final List<FinalReturn> finalReturns;

  /// After-tax value that left the household to other beneficiaries.
  final int leftHouseholdCents;
  final List<CoupleYear> years;
  final List<int> taxByPerson;
  final int totalTaxCents;
  final int totalOasRecoveryCents;
  final int? shortfallYear;
  final int endBalanceCents;

  /// Tax on the last person's final return if everything left is taxed then.
  final int taxAtDeathCents;
  int get afterTaxEstateCents =>
      endBalanceCents - taxAtDeathCents + leftHouseholdCents;
  bool get lasts => shortfallYear == null;
}

/// Splits [need] across [balances] in proportion to what each holds.
List<int> _prop(int need, List<int> balances) {
  final total = balances.fold(0, (a, b) => a + b);
  if (total <= 0 || need <= 0) return List.filled(balances.length, 0);
  final take = math.min(need, total);
  final out = [for (final b in balances) mulDivRound(take, b, total)];
  // Rounding must not take more than a person has.
  for (var i = 0; i < out.length; i++) {
    out[i] = math.min(out[i], balances[i]);
  }
  return out;
}

int _sum(List<int> v) => v.fold(0, (a, b) => a + b);

/// One person's tax for a year: ordinary tax on income less the OAS
/// repayment, CPP and EI on pay, plus the repayment.
({int tax, int recovery}) _personTax({
  required int employment,
  required int other,
  required int oas,
  required int year,
  int? age,
  int eligiblePension = 0,
}) {
  final net = employment + other;
  final back = oasRecoveryOn(net, oas, year: year);
  if (net <= 0) return (tax: 0, recovery: 0);
  final pay = PayrollEngine.calculate(
      PayInput(
        employmentCents: employment,
        otherTaxableCents: other - back,
        ageAtYearEnd: age,
        eligiblePensionCents: eligiblePension,
      ),
      year: year);
  return (
    tax: pay.incomeTaxCents + pay.cppCents + pay.cpp2Cents + pay.eiCents + back,
    recovery: back,
  );
}

CoupleOutcome simulateCouple(CouplePlan plan, WithdrawalStrategy strategy) {
  plan.validate();
  final n = plan.people.length;
  final rate = plan.realReturnBps / 10000;
  final rrsp = [for (final p in plan.people) p.rrspCents];
  final rrif = [for (final p in plan.people) p.rrifCents];
  final tfsa = [for (final p in plan.people) p.tfsaCents];
  final finals = <FinalReturn>[];
  var leftHousehold = 0;
  final nonReg = [for (final p in plan.people) p.nonRegisteredCents];
  final gain = [for (final p in plan.people) p.nonRegisteredGainCents];
  final taxBy = List.filled(n, 0);
  final wasAlive = List.filled(n, true);
  final pensionBonus = List.filled(n, 0);
  var totalTax = 0, totalRecovery = 0;
  int? shortfallYear;
  final rows = <CoupleYear>[];

  for (var t = 0; t < 80; t++) {
    final year = plan.year + t;
    final ages = [for (final p in plan.people) p.age + t];
    final alive = [
      for (var i = 0; i < n; i++) ages[i] < plan.people[i].planToAge
    ];
    if (!alive.contains(true)) break;

    // A death. What passes to the survivor depends on the plan's rollover
    // assumptions; anything that does not roll over is taxed on the
    // deceased's final return.
    for (var i = 0; i < n; i++) {
      if (wasAlive[i] && !alive[i]) {
        wasAlive[i] = false;
        final heir = [for (var j = 0; j < n; j++) if (j != i && alive[j]) j];
        if (heir.isNotEmpty) {
          final h = heir.first;
          final reg = rrsp[i] + rrif[i];
          final deemedGain = plan.nonRegisteredRollsOver
              ? 0
              : mulDivRound(gain[i], capitalGainsInclusionBps, 10000);
          final taxable = (plan.registeredRollsToSpouse ? 0 : reg) + deemedGain;
          final tax = taxable <= 0 ? 0 : incomeTaxOn(taxable, year);
          if (taxable > 0) {
            finals.add(FinalReturn(plan.people[i].name, year, taxable, tax));
          }
          final regTaxed = plan.registeredRollsToSpouse ? 0 : reg;
          final taxOnReg =
              taxable == 0 ? 0 : mulDivRound(tax, regTaxed, taxable);
          final taxOnGain = tax - taxOnReg;
          if (plan.registeredRollsToSpouse) {
            rrsp[h] += rrsp[i];
            rrif[h] += rrif[i];
          } else {
            leftHousehold += reg - taxOnReg;
          }
          if (plan.tfsaSuccessorSpouse) {
            tfsa[h] += tfsa[i];
          } else {
            leftHousehold += tfsa[i];
          }
          if (plan.nonRegisteredRollsOver) {
            nonReg[h] += nonReg[i];
            gain[h] += gain[i];
          } else {
            // Deemed sold: the survivor gets the value less the tax, with
            // no gain left in it.
            nonReg[h] += math.max(0, nonReg[i] - taxOnGain);
          }
          pensionBonus[h] +=
              plan.people[i].pensionAnnualCents * plan.pensionSurvivorPct ~/ 100;
          rrsp[i] = rrif[i] = tfsa[i] = nonReg[i] = gain[i] = 0;
        }
      }
    }
    // The RRSP becomes a RRIF at the chosen age.
    for (var i = 0; i < n; i++) {
      if (alive[i] &&
          rrsp[i] > 0 &&
          ages[i] >= plan.people[i].rrifConversionAge) {
        rrif[i] += rrsp[i];
        rrsp[i] = 0;
      }
    }
    final living = alive.where((a) => a).length;

    // Fixed income for the year, by person.
    final emp = List.filled(n, 0);
    final cpp = List.filled(n, 0);
    final oas = List.filled(n, 0);
    final pension = List.filled(n, 0);
    for (var i = 0; i < n; i++) {
      if (!alive[i]) continue;
      final p = plan.people[i];
      if (ages[i] < p.retireAge) emp[i] = p.employmentCents;
      if (ages[i] >= p.cppStartAge) cpp[i] = p.cppAnnualCents;
      if (ages[i] >= p.oasStartAge) oas[i] = p.oasAnnualCents;
      if (ages[i] >= p.retireAge) pension[i] = p.pensionAnnualCents;
      pension[i] += pensionBonus[i];
    }
    final spending = living == n
        ? plan.spendingCents
        : plan.spendingCents * plan.survivorSpendingPct ~/ 100;
    final fixedGross = _sum(emp) + _sum(cpp) + _sum(oas) + _sum(pension);
    final bracketTop = lowestBracketTopCents(year);

    // The RRIF minimum is set by age on January 1 and the January balance.
    final minimum = [
      for (var i = 0; i < n; i++)
        alive[i] && rrif[i] > 0
            ? math.min(rrif[i], rrifMinimumCents(rrif[i], ages[i]))
            : 0
    ];
    // How a registered withdrawal splits between RRIF payments and RRSP
    // withdrawals: the RRIF minimum first, then the RRSP, then more RRIF.
    int rrifPart(int i, int registered) => math.min(
        math.min(registered, rrif[i]),
        math.max(minimum[i], registered - rrsp[i]));

    (List<int>, List<int>, List<int>) allocate(int want) {
      var r = List.filled(n, 0), nr = List.filled(n, 0), tf = List.filled(n, 0);
      final rr = [for (var i = 0; i < n; i++) alive[i] ? rrsp[i] + rrif[i] : 0];
      final nn = [for (var i = 0; i < n; i++) alive[i] ? nonReg[i] : 0];
      final tt = [for (var i = 0; i < n; i++) alive[i] ? tfsa[i] : 0];
      List<int> left(List<int> bal, List<int> used) =>
          [for (var i = 0; i < n; i++) bal[i] - used[i]];
      List<int> add(List<int> a, List<int> b) =>
          [for (var i = 0; i < n; i++) a[i] + b[i]];
      switch (strategy) {
        case WithdrawalStrategy.nonRegisteredFirst:
          nr = _prop(want, nn);
          r = _prop(want - _sum(nr), rr);
          tf = _prop(want - _sum(nr) - _sum(r), tt);
        case WithdrawalStrategy.rrspFirst:
          r = _prop(want, rr);
          nr = _prop(want - _sum(r), nn);
          tf = _prop(want - _sum(r) - _sum(nr), tt);
        case WithdrawalStrategy.bracketFill:
          // Each person's own RRSP up to the first bracket, after their own
          // fixed income, not the household's.
          final room = [
            for (var i = 0; i < n; i++)
              alive[i]
                  ? math.max(
                      0,
                      math.min(rr[i], bracketTop - emp[i] - cpp[i] - oas[i] - pension[i]))
                  : 0
          ];
          r = _prop(want, room);
          nr = _prop(want - _sum(r), nn);
          final more = _prop(want - _sum(r) - _sum(nr), left(rr, r));
          r = add(r, more);
          tf = _prop(want - _sum(r) - _sum(nr), tt);
        case WithdrawalStrategy.proportional:
          final total = _sum(rr) + _sum(nn) + _sum(tt);
          if (total > 0) {
            final share = math.min(1.0, want / total);
            r = [for (final b in rr) (b * share).round()];
            nr = [for (final b in nn) (b * share).round()];
            tf = [for (final b in tt) (b * share).round()];
          }
      }
      // The forced RRIF minimum comes out of that person's RRSP; trim
      // non-registered, then TFSA, to keep the total near the request.
      var extra = 0;
      for (var i = 0; i < n; i++) {
        if (r[i] < minimum[i]) {
          extra += minimum[i] - r[i];
          r[i] = minimum[i];
        }
      }
      if (extra > 0) {
        final fromN = _prop(extra, nr);
        nr = [for (var i = 0; i < n; i++) nr[i] - fromN[i]];
        final fromT = _prop(extra - _sum(fromN), tf);
        tf = [for (var i = 0; i < n; i++) tf[i] - fromT[i]];
      }
      return (r, nr, tf);
    }

    // Tax for a choice of withdrawals, with optional pension splitting.
    ({List<int> tax, List<int> recovery, int moved, List<int> realized}) taxFor(
        List<int> r, List<int> nr) {
      final realized = [
        for (var i = 0; i < n; i++)
          nonReg[i] == 0 ? 0 : mulDivRound(nr[i], gain[i], nonReg[i])
      ];
      final other = [
        for (var i = 0; i < n; i++)
          cpp[i] + oas[i] + pension[i] + r[i] +
              mulDivRound(realized[i], capitalGainsInclusionBps, 10000)
      ];
      List<int> shifted(int from, int amount) {
        final o = List<int>.of(other);
        o[from] -= amount;
        o[1 - from] += amount;
        return o;
      }

      // Income that qualifies for the pension income amount: a workplace
      // pension at any age, and RRIF payments once the holder is 65 by the
      // end of the year. RRSP withdrawals, CPP and OAS never qualify.
      final eligiblePension = [
        for (var i = 0; i < n; i++)
          pension[i] + (ages[i] + 1 >= 65 ? rrifPart(i, r[i]) : 0),
      ];
      // Split pension income qualifies in the hands of the spouse who
      // receives it, so the eligible amounts move with the income.
      List<int> shiftedEligible(int from, int amount) {
        final e = List<int>.of(eligiblePension);
        e[from] -= amount;
        e[1 - from] += amount;
        return e;
      }

      ({List<int> tax, List<int> recovery}) price(List<int> o,
          [List<int>? eligible]) {
        final elig = eligible ?? eligiblePension;
        final tax = List.filled(n, 0), rec = List.filled(n, 0);
        for (var i = 0; i < n; i++) {
          final x = _personTax(
              employment: emp[i],
              other: o[i],
              oas: oas[i],
              year: year,
              age: ages[i] + 1,
              eligiblePension: elig[i]);
          tax[i] = x.tax;
          rec[i] = x.recovery;
        }
        return (tax: tax, recovery: rec);
      }

      var best = price(other);
      var moved = 0;
      if (plan.splitPensionIncome && n == 2 && living == 2) {
        var bestTotal = _sum(best.tax);
        for (var from = 0; from < 2; from++) {
          final cap = eligiblePension[from] ~/ 2;
          for (var step = 1; step <= 10; step++) {
            final amount = cap * step ~/ 10;
            if (amount <= 0) continue;
            final trial =
                price(shifted(from, amount), shiftedEligible(from, amount));
            final total = _sum(trial.tax);
            if (total < bestTotal) {
              bestTotal = total;
              best = trial;
              moved = amount;
            }
          }
        }
      }
      return (tax: best.tax, recovery: best.recovery, moved: moved, realized: realized);
    }

    var want = math.max(0, spending - fixedGross);
    var split = allocate(want);
    var taxes = taxFor(split.$1, split.$2);
    for (var pass = 0; pass < 14; pass++) {
      final next = math.max(0, spending - fixedGross + _sum(taxes.tax));
      final done = (next - want).abs() < 100;
      want = next;
      split = allocate(want);
      taxes = taxFor(split.$1, split.$2);
      if (done) break;
    }

    final (r, nr, tf) = split;
    final withdrawn = _sum(r) + _sum(nr) + _sum(tf);
    final tax = _sum(taxes.tax);
    final cash = fixedGross + withdrawn - tax;
    final surplus = math.max(0, cash - spending);
    final shortfall = math.max(0, spending - cash);
    if (shortfall > 100) shortfallYear ??= year;

    // Update balances.
    final rSum = math.max(1, _sum(r));
    for (var i = 0; i < n; i++) {
      final fromRrif = rrifPart(i, r[i]);
      rrif[i] -= fromRrif;
      rrsp[i] -= r[i] - fromRrif;
      tfsa[i] -= tf[i];
      nonReg[i] -= nr[i];
      gain[i] = math.max(0, gain[i] - taxes.realized[i]);
      if (surplus > 0 && alive[i]) {
        nonReg[i] += _sum(r) == 0
            ? (i == alive.indexOf(true) ? surplus : 0)
            : surplus * r[i] ~/ rSum;
      }
      final growth = (nonReg[i] * rate).round();
      gain[i] += math.max(0, growth);
      rrsp[i] = (rrsp[i] * (1 + rate)).round();
      rrif[i] = (rrif[i] * (1 + rate)).round();
      tfsa[i] = (tfsa[i] * (1 + rate)).round();
      nonReg[i] = (nonReg[i] * (1 + rate)).round();
      gain[i] = math.min(gain[i], nonReg[i]);
      taxBy[i] += taxes.tax[i];
    }
    totalTax += tax;
    final rec = _sum(taxes.recovery);
    totalRecovery += rec;
    rows.add(CoupleYear(
      year: year,
      alive: alive,
      ages: ages,
      rrspCents: _sum(r),
      nonRegisteredCents: _sum(nr),
      tfsaCents: _sum(tf),
      taxCents: tax,
      oasRecoveryCents: rec,
      movedBySplitCents: taxes.moved,
      shortfallCents: shortfall > 100 ? shortfall : 0,
      endBalanceCents: _sum(rrsp) + _sum(rrif) + _sum(tfsa) + _sum(nonReg),
    ));
  }

  final endRrsp = _sum(rrsp) + _sum(rrif);
  final endGainIncluded =
      mulDivRound(_sum(gain), capitalGainsInclusionBps, 10000);
  final atDeath = endRrsp + endGainIncluded <= 0
      ? 0
      : incomeTaxOn(endRrsp + endGainIncluded, plan.year + rows.length);
  return CoupleOutcome(
    strategy: strategy,
    years: rows,
    taxByPerson: taxBy,
    totalTaxCents: totalTax,
    totalOasRecoveryCents: totalRecovery,
    shortfallYear: shortfallYear,
    endBalanceCents: endRrsp + _sum(tfsa) + _sum(nonReg),
    taxAtDeathCents: atDeath,
    finalReturns: finals,
    leftHouseholdCents: leftHousehold,
  );
}

/// Every strategy, best after-tax estate first among those that last.
List<CoupleOutcome> compareCouple(CouplePlan plan) {
  final list = [
    for (final s in WithdrawalStrategy.values) simulateCouple(plan, s)
  ];
  list.sort((a, b) {
    if (a.lasts != b.lasts) return a.lasts ? -1 : 1;
    return b.afterTaxEstateCents.compareTo(a.afterTaxEstateCents);
  });
  return list;
}
