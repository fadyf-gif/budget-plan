/// Household retirement projection in today's dollars.
///
/// Savings grow at the real (after inflation) return and contributions are
/// assumed to keep pace with inflation. In retirement the target spending, plus
/// any mortgage still owing, is met from CPP, OAS, pensions and withdrawals.
library;

import 'dart:math' as math;

import '../data/models.dart';
import 'payroll.dart';
import 'portfolio.dart';
import 'rules.dart';

class Retiree {
  const Retiree({
    required this.name,
    required this.age,
    required this.retireAge,
    required this.monthlySavingCents,
    this.cppAt65MonthlyCents,
    this.cppStartAge = 65,
    this.oasStartAge = 65,
    this.oasYears,
    this.pensionAnnualCents = 0,
  });

  final String name;
  final int age;
  final int retireAge;

  /// Contributions to retirement savings while still working.
  final int monthlySavingCents;

  /// Null when no estimate has been entered; CPP is then left out.
  final int? cppAt65MonthlyCents;
  final int cppStartAge;
  final int oasStartAge;
  final int? oasYears;
  final int pensionAnnualCents;

  Retiree copyWith({int? retireAge, int? monthlySavingCents}) => Retiree(
        name: name,
        age: age,
        retireAge: retireAge ?? this.retireAge,
        monthlySavingCents: monthlySavingCents ?? this.monthlySavingCents,
        cppAt65MonthlyCents: cppAt65MonthlyCents,
        cppStartAge: cppStartAge,
        oasStartAge: oasStartAge,
        oasYears: oasYears,
        pensionAnnualCents: pensionAnnualCents,
      );
}

class RetirementInput {
  const RetirementInput({
    required this.year,
    required this.people,
    required this.rrspCents,
    required this.otherSavingsCents,
    required this.spendingMonthlyCents,
    required this.nominalReturnBps,
    this.inflation = inflationBps,
    this.planToAge = 95,
    this.mortgageAnnualCents = 0,
    this.mortgageYears = 0,
    this.savingRrspShare,
  });

  final int year;
  final List<Retiree> people;

  /// Balances that are taxed when withdrawn.
  final int rrspCents;

  /// TFSA and non-registered savings. Tax on gains is not modelled.
  final int otherSavingsCents;

  /// Target spending in retirement, today's dollars, without the mortgage.
  final int spendingMonthlyCents;
  final int nominalReturnBps;
  final int inflation;

  /// Age of the youngest person the money should last to.
  final int planToAge;

  /// Mortgage payments (nominal) and the years from now until it is repaid.
  final int mortgageAnnualCents;
  final int mortgageYears;

  /// Share of new saving going to RRSPs; follows existing balances when null.
  final double? savingRrspShare;

  RetirementInput copyWith({
    List<Retiree>? people,
    int? rrspCents,
    int? otherSavingsCents,
    int? spendingMonthlyCents,
    int? nominalReturnBps,
    int? inflation,
    int? planToAge,
  }) =>
      RetirementInput(
        year: year,
        people: people ?? this.people,
        rrspCents: rrspCents ?? this.rrspCents,
        otherSavingsCents: otherSavingsCents ?? this.otherSavingsCents,
        spendingMonthlyCents:
            spendingMonthlyCents ?? this.spendingMonthlyCents,
        nominalReturnBps: nominalReturnBps ?? this.nominalReturnBps,
        inflation: inflation ?? this.inflation,
        planToAge: planToAge ?? this.planToAge,
        mortgageAnnualCents: mortgageAnnualCents,
        mortgageYears: mortgageYears,
        savingRrspShare: savingRrspShare,
      );

  int get yearsToRetirement => people.isEmpty
      ? 0
      : people.map((p) => math.max(0, p.retireAge - p.age)).reduce(math.max);

  int get retirementYears => people.isEmpty
      ? 0
      : math.max(
          0,
          planToAge -
              people.map((p) => p.age).reduce(math.min) -
              yearsToRetirement);
}

class Shock {
  const Shock({
    this.dropBeforeRetirementPct = 0,
    this.oneOffCents = 0,
    this.savingCutPct = 0,
    this.savingCutYears = 0,
  });

  /// Market fall in the last year before retirement.
  final int dropBeforeRetirementPct;

  /// Unplanned cost at the start of retirement.
  final int oneOffCents;

  /// Contributions reduced by this share for the first years.
  final int savingCutPct;
  final int savingCutYears;
}

class RetirementYear {
  const RetirementYear(this.year, this.savingsCents, this.incomeCents,
      this.withdrawalCents, this.taxCents);
  final int year;

  /// Savings at the end of the year, today's dollars.
  final int savingsCents;

  /// CPP, OAS and pension during the year.
  final int incomeCents;
  final int withdrawalCents;
  final int taxCents;
}

class RetirementResult {
  const RetirementResult({
    required this.atRetirementCents,
    required this.atRetirementNominalCents,
    required this.contributionsCents,
    required this.retireYear,
    required this.guaranteedMonthlyCents,
    required this.cppMonthlyCents,
    required this.oasMonthlyCents,
    required this.sustainableMonthlyCents,
    required this.targetMonthlyCents,
    required this.depletedYear,
    required this.years,
    required this.accumulation,
    required this.oasRecoveryCents,
    required this.averageTaxRateBps,
  });

  /// Savings when the last person retires, today's dollars.
  final int atRetirementCents;
  final int atRetirementNominalCents;

  /// Future contributions, today's dollars.
  final int contributionsCents;
  final int retireYear;
  final int guaranteedMonthlyCents;
  final int cppMonthlyCents;
  final int oasMonthlyCents;

  /// Monthly after-tax spending (beyond the mortgage) that lasts to the plan
  /// age.
  final int sustainableMonthlyCents;
  final int targetMonthlyCents;

  /// First year the savings cannot cover the target, or null.
  final int? depletedYear;
  final List<RetirementYear> years;

  /// (year, savings in today's dollars) up to retirement.
  final List<(int, int)> accumulation;

  /// OAS repaid in the first full year because of income.
  final int oasRecoveryCents;
  final int averageTaxRateBps;

  int get investmentGrowthCents =>
      atRetirementCents - contributionsCents - _start;
  int get _start => accumulation.isEmpty ? 0 : accumulation.first.$2;
  int get gapMonthlyCents => sustainableMonthlyCents - targetMonthlyCents;

  String get status {
    if (targetMonthlyCents <= 0) return 'No target';
    final ratio = sustainableMonthlyCents * 100 ~/ targetMonthlyCents;
    if (ratio >= 110) return 'Ahead of target';
    if (ratio >= 100) return 'On track';
    return 'Behind target';
  }
}

class _Drawdown {
  _Drawdown(this.years, this.depletedYear, this.recovery, this.taxRate);
  final List<RetirementYear> years;
  final int? depletedYear;
  final int recovery;
  final int taxRate;
}

/// Tax on one person's retirement income. Age and pension credits are not
/// applied, so this errs on the high side.
int _incomeTax(int taxable, int year) => taxable <= 0
    ? 0
    : PayrollEngine.calculate(PayInput(otherTaxableCents: taxable), year: year)
        .incomeTaxCents;

int _recovery(int income, int oas) => income <= oasRecoveryThresholdCents
    ? 0
    : math.min(oas,
        (income - oasRecoveryThresholdCents) * oasRecoveryRateBps ~/ 10000);

_Drawdown _drawdown(
  RetirementInput input,
  double rrsp,
  double other,
  int spendingAnnual, {
  List<double>? returns,
  int Function(int taxable, int year)? taxFn,
}) {
  final tax$ = taxFn ?? _incomeTax;
  final years = <RetirementYear>[];
  int? depleted;
  var firstRecovery = 0;
  var firstTaxRate = 0;
  final rate = realReturn(input.nominalReturnBps, input.inflation);
  final from = input.yearsToRetirement;
  final count = input.retirementYears;
  final people = input.people.length;

  for (var n = 0; n < count; n++) {
    final offset = from + n;
    final yearRate = returns == null ? rate : returns[offset];
    final cppBy = <int>[];
    final oasBy = <int>[];
    var pensionTotal = 0;
    for (final p in input.people) {
      final age = p.age + offset;
      cppBy.add(p.cppAt65MonthlyCents != null && age >= p.cppStartAge
          ? cppAdjustedMonthly(p.cppAt65MonthlyCents!, p.cppStartAge) * 12
          : 0);
      oasBy.add(p.oasYears != null && age >= p.oasStartAge
          ? oasMonthly(p.oasYears!, p.oasStartAge) * 12
          : 0);
      if (age >= p.retireAge) pensionTotal += p.pensionAnnualCents;
    }
    var mortgage = 0;
    if (offset < input.mortgageYears) {
      // A fixed payment shrinks in today's dollars.
      mortgage = (input.mortgageAnnualCents /
              math.pow(1 + input.inflation / 10000, offset))
          .round();
    }
    final guaranteed = cppBy.fold<int>(0, (s, v) => s + v) +
        oasBy.fold<int>(0, (s, v) => s + v) +
        pensionTotal;
    final need = spendingAnnual + mortgage;

    final total = rrsp + other;
    final rrspShare = total <= 0 ? 0.0 : rrsp / total;
    var withdrawal = math.max(0, need - guaranteed).toDouble();
    var tax = 0;
    var recovery = 0;
    // The tax depends on the withdrawal that has to cover it.
    for (var pass = 0; pass < 8; pass++) {
      tax = 0;
      recovery = 0;
      for (var i = 0; i < people; i++) {
        // RRSP withdrawals and pensions are assumed to be split evenly.
        final taxable = cppBy[i] +
            oasBy[i] +
            (pensionTotal + withdrawal * rrspShare).round() ~/ people;
        final back = _recovery(taxable, oasBy[i]);
        recovery += back;
        tax += tax$(taxable - back, input.year) + back;
      }
      final next = math.max(0, need - guaranteed + tax).toDouble();
      if ((next - withdrawal).abs() < 100) {
        withdrawal = next;
        break;
      }
      withdrawal = next;
    }
    if (n == 0) {
      firstRecovery = recovery;
      final gross = guaranteed + withdrawal * rrspShare;
      firstTaxRate = gross <= 0 ? 0 : (tax * 10000 / gross).round();
    }

    final taken = math.min(withdrawal, math.max(0.0, total));
    if (taken + 100 < withdrawal) depleted ??= input.year + offset;
    final fromRrsp = taken * rrspShare;
    rrsp = math.max(0, rrsp - fromRrsp) * (1 + yearRate);
    other = math.max(0, other - (taken - fromRrsp)) * (1 + yearRate);
    // Surplus guaranteed income is saved.
    final surplus = guaranteed - tax - need;
    if (surplus > 0) other += surplus;
    years.add(RetirementYear(input.year + offset, (rrsp + other).round(),
        guaranteed, taken.round(), tax));
  }
  return _Drawdown(years, depleted, firstRecovery, firstTaxRate);
}

/// Set [solve] to false to skip the search for sustainable spending when only
/// [RetirementResult.depletedYear] is needed.
///
/// [returns] gives the real (after inflation) return for each year from today,
/// accumulation years first; when null the constant return from [input] is
/// used. [taxFn] replaces the exact income-tax function, for fast simulation.
RetirementResult projectRetirement(RetirementInput input,
    {Shock shock = const Shock(),
    bool solve = true,
    List<double>? returns,
    int Function(int taxable, int year)? taxFn}) {
  final rate = realReturn(input.nominalReturnBps, input.inflation);
  final horizon = input.yearsToRetirement;
  var rrsp = input.rrspCents.toDouble();
  var other = input.otherSavingsCents.toDouble();
  var contributions = 0;
  final accumulation = <(int, int)>[(input.year, (rrsp + other).round())];
  final startTotal = rrsp + other;
  final share = input.savingRrspShare ??
      (startTotal <= 0 ? 0.5 : rrsp / startTotal);

  for (var n = 0; n < horizon; n++) {
    var saving = 0;
    for (final p in input.people) {
      if (p.age + n < p.retireAge) saving += p.monthlySavingCents * 12;
    }
    if (n < shock.savingCutYears) {
      saving -= saving * shock.savingCutPct ~/ 100;
    }
    contributions += saving;
    // Contributions arrive through the year, so they earn about half of it.
    final r = returns == null ? rate : returns[n];
    rrsp = rrsp * (1 + r) + saving * share * (1 + r / 2);
    other = other * (1 + r) + saving * (1 - share) * (1 + r / 2);
    if (n == horizon - 1 && shock.dropBeforeRetirementPct > 0) {
      rrsp *= 1 - shock.dropBeforeRetirementPct / 100;
      other *= 1 - shock.dropBeforeRetirementPct / 100;
    }
    accumulation.add((input.year + n + 1, (rrsp + other).round()));
  }
  final atRetirement = (rrsp + other).round();

  if (shock.oneOffCents > 0) {
    final total = rrsp + other;
    final left = math.max(0.0, total - shock.oneOffCents);
    final scale = total <= 0 ? 0.0 : left / total;
    rrsp *= scale;
    other *= scale;
  }

  final target = input.spendingMonthlyCents * 12;
  final drawdown = _drawdown(input, rrsp, other, target,
      returns: returns, taxFn: taxFn);

  // Highest spending that does not run out.
  var low = 0;
  var high = 200000000;
  while (solve && high - low > 1000) {
    final middle = (low + high) ~/ 2;
    if (_drawdown(input, rrsp, other, middle,
            returns: returns, taxFn: taxFn)
        .depletedYear ==
        null) {
      low = middle;
    } else {
      high = middle;
    }
  }

  var cpp = 0;
  var oas = 0;
  var pension = 0;
  for (final p in input.people) {
    if (p.cppAt65MonthlyCents != null) {
      cpp += cppAdjustedMonthly(p.cppAt65MonthlyCents!, p.cppStartAge);
    }
    if (p.oasYears != null) oas += oasMonthly(p.oasYears!, p.oasStartAge);
    pension += p.pensionAnnualCents ~/ 12;
  }

  return RetirementResult(
    atRetirementCents: atRetirement,
    atRetirementNominalCents:
        (atRetirement * math.pow(1 + input.inflation / 10000, horizon))
            .round(),
    contributionsCents: contributions,
    retireYear: input.year + horizon,
    guaranteedMonthlyCents: cpp + oas + pension,
    cppMonthlyCents: cpp,
    oasMonthlyCents: oas,
    sustainableMonthlyCents: low ~/ 12,
    targetMonthlyCents: input.spendingMonthlyCents,
    depletedYear: drawdown.depletedYear,
    years: drawdown.years,
    accumulation: accumulation,
    oasRecoveryCents: drawdown.recovery,
    averageTaxRateBps: drawdown.taxRate,
  );
}

/// Extra monthly saving, shared by those still working, that reaches the
/// target. Zero when already on track; null when even a very large amount
/// would not (for example with no years left).
int? requiredExtraMonthly(RetirementInput input) {
  bool enough(int extra) =>
      projectRetirement(_withExtra(input, extra), solve: false).depletedYear ==
      null;
  if (enough(0)) return 0;
  var high = 100000;
  while (!enough(high)) {
    high *= 2;
    if (high > 50000000) return null;
  }
  var low = 0;
  while (high - low > 500) {
    final middle = (low + high) ~/ 2;
    if (enough(middle)) {
      high = middle;
    } else {
      low = middle;
    }
  }
  return high;
}

RetirementInput _withExtra(RetirementInput input, int extra) {
  final working =
      input.people.where((p) => p.retireAge > p.age).length;
  if (working == 0) {
    return input.copyWith(
        otherSavingsCents: input.otherSavingsCents + extra * 12);
  }
  return input.copyWith(people: [
    for (final p in input.people)
      p.retireAge > p.age
          ? p.copyWith(
              monthlySavingCents: p.monthlySavingCents + extra ~/ working)
          : p,
  ]);
}

/// The same household under harsher conditions.
/// Real returns for every year from today, with [bad] replacing the first
/// years of retirement. Shows how the order of returns, not just their
/// average, can break a plan.
RetirementResult _earlyBadYears(RetirementInput input, List<double> bad) {
  final rate = realReturn(input.nominalReturnBps, input.inflation);
  final length = input.yearsToRetirement + input.retirementYears + 5;
  final returns = List<double>.filled(length, rate);
  for (var i = 0; i < bad.length; i++) {
    final at = input.yearsToRetirement + i;
    if (at < length) returns[at] = bad[i];
  }
  return projectRetirement(input, returns: returns);
}

List<(String, RetirementResult)> stressTests(RetirementInput input) {
  RetirementResult run(RetirementInput i, [Shock shock = const Shock()]) =>
      projectRetirement(i, shock: shock);
  return [
    ('30% market fall just before retirement',
        run(input, const Shock(dropBeforeRetirementPct: 30))),
    ('Returns 2 points lower for good',
        run(input.copyWith(nominalReturnBps: input.nominalReturnBps - 200))),
    ('Inflation 2 points higher for good',
        run(input.copyWith(inflation: input.inflation + 200))),
    ('Saving halved for 3 years (lower income)',
        run(input, const Shock(savingCutPct: 50, savingCutYears: 3))),
    ('\$25,000 unexpected cost at retirement',
        run(input, const Shock(oneOffCents: 2500000))),
    ('Retiring 3 years earlier',
        run(input.copyWith(people: [
          for (final p in input.people)
            p.copyWith(retireAge: math.max(p.age, p.retireAge - 3)),
        ]))),
    ('Three bad years right after retiring (-15%, -10%, -5% after inflation)',
        _earlyBadYears(input, const [-0.15, -0.10, -0.05])),
    ('Living 5 years longer than planned',
        run(input.copyWith(planToAge: input.planToAge + 5))),
    ('Living and health costs 15% higher',
        run(input.copyWith(
            spendingMonthlyCents:
                input.spendingMonthlyCents * 115 ~/ 100))),
  ];
}

/// First-year monthly income from fixed withdrawal rates, for comparison.
List<(String, int)> withdrawalRates(int savingsCents) => [
      for (final rate in [3, 4, 5])
        ('$rate% a year', savingsCents * rate ~/ 100 ~/ 12),
    ];

/// Members who take part in a retirement plan.
bool isAdult(Member m) => m.role != MemberRole.dependant;
