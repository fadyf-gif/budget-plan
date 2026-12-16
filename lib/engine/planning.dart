/// Turns stored records into the inputs of each planning engine, and keeps
/// note of what is missing or assumed.
library;

import 'dart:math' as math;

import '../core/money.dart';
import '../data/models.dart';
import 'allocation.dart';
import 'assumptions.dart';
import 'benefits.dart';
import 'schedule.dart' as schedule;
import 'household.dart';
import 'mortgage.dart';
import 'portfolio.dart';
import 'registered_room.dart';
import 'resp.dart';
import 'retirement.dart';
import 'tax_tables.dart';

const essentialFixed = {
  'Mortgage', 'Rent', 'Property tax', 'Utilities', 'Internet', 'Mobile phones',
  'Insurance', 'Fuel', 'Childcare', 'School',
};
const debtCategories = {'Car payments', 'Loan payments', 'Credit cards'};
const essentialVariable = {
  'Groceries', 'Medical', 'Transportation', 'Household purchases',
  "Children's expenses",
};

/// Debt at or above this rate is treated as high-interest (app rule).
const highInterestBps = 800;

class Spending {
  const Spending({
    required this.essentialCents,
    required this.mortgageCents,
    required this.debtCents,
    required this.discretionaryCents,
  });

  /// Monthly.
  final int essentialCents;
  final int mortgageCents;
  final int debtCents;
  final int discretionaryCents;

  int get coreCents => essentialCents + mortgageCents + debtCents;
  int get totalCents => coreCents + discretionaryCents;
}

class MortgageView {
  const MortgageView(this.account, this.mortgage, this.balanceCents,
      this.result, this.monthlyCents);
  final Account account;
  final Mortgage mortgage;
  final int balanceCents;
  final MortgageResult result;
  final int monthlyCents;
}

class Child {
  const Child(this.member, this.status, this.balanceCents,
      this.yearlyContributionCents);
  final Member member;
  final RespStatus status;
  final int balanceCents;

  /// Currently planned RESP contributions per year.
  final int yearlyContributionCents;
}

class Debt {
  const Debt(this.account, this.balanceCents);
  final Account account;
  final int balanceCents;
  int? get rateBps => account.rateBps;
  bool get highInterest =>
      account.kind != AccountKind.mortgage &&
      (rateBps ??
              (account.kind == AccountKind.creditCard ? highInterestBps : 0)) >=
          highInterestBps;
}

/// Everything the adviser reads, worked out once for [today].
class Planning {
  Planning(this.data, this.today) {
    _build();
  }

  static final _cache = Expando<Planning>();

  /// Reuses the work already done for these records on this day.
  static Planning of(HouseholdData data, DateTime today) {
    final found = _cache[data];
    if (found != null && found.today == today) return found;
    return _cache[data] = Planning(data, today);
  }

  final HouseholdData data;
  final DateTime today;
  int get year => today.year;

  late final CashFlow flow;
  late final List<MemberPay> pays;
  late final Spending spending;
  late final int liquidCents;
  late final int emergencyTargetMonths;
  late final bool stableIncome;
  late final List<Debt> debts;
  late final List<MortgageView> mortgages;
  late final List<Child> children;
  late final RetirementInput? retirement;
  late final bool spendingTargetEstimated;
  late final RiskProfile risk;

  /// The Canada Child Benefit the household would receive on the records
  /// they have entered, or null when no child under 18 is recorded. An
  /// estimate, never a promise: see [estimateCcb].
  late final CcbEstimate? ccbEstimate = _ccb();

  /// The benefit the household has actually recorded, from their CRA notice.
  late final int ccbRecordedAnnualCents = data.incomes
      .where((i) => i.type == IncomeType.ccb && i.activeOn(today))
      .fold<int>(
          0, (sum, i) => sum + schedule.annualCents(i.amountCents, i.per));

  CcbEstimate? _ccb() {
    final ages = <BenefitChild>[];
    for (final m in data.children) {
      final born = m.birthYear;
      if (born == null) continue;
      final age = year - born;
      if (age >= 0 && age < 18) ages.add(BenefitChild(age: age));
    }
    if (ages.isEmpty) return null;
    return estimateCcb(
        children: ages, afniCents: familyNetIncomeCents ?? 0);
  }

  late final RetirementResult? projection =
      retirement == null ? null : projectRetirement(retirement!);
  late final int? extraForRetirement =
      retirement == null ? null : requiredExtraMonthly(retirement!);
  late final Allocation? allocation = buildAllocation(this);
  final List<String> missing = [];
  final List<String> assumptions = [];

  /// Figures behind this plan that may be out of date: a tax year with no
  /// published table in this build, or a reviewable figure that is overdue.
  /// Shown beside the numbers rather than left for the household to discover.
  final List<String> staleFigures = [];

  int get netMonthly => flow.netMonthlyCents;

  /// Months of core expenses held in cash, in tenths.
  int get emergencyMonthsTenths => spending.coreCents <= 0
      ? 0
      : math.min(999, liquidCents * 10 ~/ spending.coreCents);

  int get emergencyTargetCents => spending.coreCents * emergencyTargetMonths;

  bool get highInterestDebt =>
      debts.any((d) => d.highInterest && d.balanceCents > 0);

  Iterable<Member> get adults => data.members.where(isAdult);

  int? get familyNetIncomeCents => data.intSetting('family_net_income_cents');

  void _build() {
    final borrowed = TaxTable.borrowedNoteFor(year);
    if (borrowed != null) {
      staleFigures.add(borrowed);
      assumptions.add(borrowed);
    }
    for (final problem in staleWarnings(data, today, year)) {
      staleFigures.add(problem);
    }
    flow = data.cashFlow(today);
    pays = data.pay(year);
    spending = _spending();
    liquidCents = data.openAccounts
        .where((a) => a.kind.isCashLike)
        .fold(0, (s, a) => s + math.max(0, data.balanceOf(a)));

    final variableIncome = data.incomes.any((i) => i.lowCents != null) ||
        data.incomes.any((i) =>
            i.temporary ||
            i.type == IncomeType.selfEmployed ||
            i.type == IncomeType.rental ||
            i.type == IncomeType.other);
    stableIncome = !variableIncome;
    final earners = data.earners.length;
    final dependants =
        data.members.where((m) => m.role == MemberRole.dependant).length;
    final chosen = data.intSetting('emergency_months');
    emergencyTargetMonths = chosen ??
        (variableIncome || (earners < 2 && dependants > 0) ? 6 : 3);
    assumptions.add(chosen == null
        ? 'Emergency target: $emergencyTargetMonths months of core expenses (app rule: 6 with variable income or one earner with dependants, otherwise 3).'
        : 'Emergency target: $chosen months, as you chose.');

    debts = [
      for (final a in data.openAccounts)
        if (a.kind.isLiability && data.balanceOf(a) > 0)
          Debt(a, data.balanceOf(a)),
    ];
    for (final d in debts) {
      if (d.account.kind != AccountKind.mortgage && d.rateBps == null) {
        missing.add('Interest rate for ${d.account.name}.');
      }
    }

    mortgages = [
      for (final (a, m) in data.openMortgages)
        MortgageView(
          a,
          m,
          data.balanceOf(a),
          mortgageResult(m, data.balanceOf(a)),
          annualMortgagePayment(m, data.balanceOf(a)) ~/ 12,
        ),
    ];
    if (mortgages.isEmpty &&
        debts.any((d) => d.account.kind == AccountKind.mortgage)) {
      missing.add('Mortgage rate, payment and amortization.');
    }

    children = _children();
    retirement = _retirement();

    final yearsLeft = retirement?.yearsToRetirement ?? 99;
    risk = assessRisk(
      reaction: data.settings['risk_reaction'],
      yearsToRetirement: yearsLeft,
      emergencyMonthsTenths: emergencyMonthsTenths,
      stableIncome: stableIncome,
      highInterestDebt: highInterestDebt,
    );
    if (risk.tolerance == null) {
      missing.add('How you would react to a market fall (risk tolerance).');
    }
    if (!flow.incomeComplete) {
      missing.add('Take-home pay for every income earner.');
    }
    if (flow.expensesCents == 0) {
      missing.add('Regular bills and everyday spending.');
    }
  }

  Spending _spending() {
    var essential = 0;
    var mortgage = 0;
    var debt = 0;
    var other = 0;
    for (final o in data.obligations(today)) {
      if (o.category == 'Mortgage') {
        mortgage += o.annualCents;
      } else if (debtCategories.contains(o.category)) {
        debt += o.annualCents;
      } else if (essentialFixed.contains(o.category)) {
        essential += o.annualCents;
      } else {
        other += o.annualCents;
      }
    }
    essential ~/= 12;
    mortgage ~/= 12;
    debt ~/= 12;
    other ~/= 12;
    for (final b in data.budgets) {
      if (essentialVariable.contains(b.category)) {
        essential += b.monthlyCents;
      } else {
        other += b.monthlyCents;
      }
    }
    return Spending(
      essentialCents: essential,
      mortgageCents: mortgage,
      debtCents: debt,
      discretionaryCents: other,
    );
  }

  List<Child> _children() {
    final kids = data.children;
    final result = <Child>[];
    for (final m in kids) {
      final born = m.birthYear;
      if (born == null) {
        missing.add('Birth date of ${m.name}.');
        continue;
      }
      final accounts = data.resps
          .where((a) => data.beneficiariesOf(a).any((c) => c.id == m.id))
          .toList();
      int? opened;
      final openedSetting = data.intSetting('resp_opened_${m.id}');
      if (openedSetting != null) opened = openedSetting;
      final status = respStatus(
        birthYear: born,
        year: year,
        records: data.respYears.where((r) => r.memberId == m.id),
        openedYear: opened,
        familyNetIncomeCents: familyNetIncomeCents,
        children: kids.length,
      );
      if (status.missingYears.isNotEmpty) {
        missing.add(
            'RESP history for ${m.name}: ${_yearList(status.missingYears)}.');
      }
      result.add(Child(
        m,
        status,
        accounts.fold(
            0, (s, a) => s + data.respShare(a, m.id, data.balanceOf(a))),
        data.respYearlyFor(m.id),
      ));
    }
    if (kids.isNotEmpty && familyNetIncomeCents == null) {
      missing.add(
          'Family net income from your tax returns (for additional grant and Learning Bond).');
    }
    return result;
  }

  RetirementInput? _retirement() {
    final adults = this.adults.toList();
    final people = <Retiree>[];
    var rrsp = 0;
    var other = 0;
    var unassigned = 0;
    var yearlyRrsp = 0;
    var yearlyOther = 0;

    for (final a in data.openAccounts.where(_isRetirement)) {
      final balance = math.max(0, data.balanceOf(a));
      if (a.kind == AccountKind.rrsp || a.kind == AccountKind.rrif) {
        rrsp += balance;
        yearlyRrsp += a.annualContributionCents;
      } else {
        other += balance;
        yearlyOther += a.annualContributionCents;
      }
      if (a.ownerId == null) unassigned += a.annualContributionCents;
    }

    for (final m in adults) {
      final born = m.birthYear;
      if (born == null) {
        missing.add('Birth year of ${m.name}.');
        continue;
      }
      var yearly = data.openAccounts
          .where((a) => a.ownerId == m.id && _isRetirement(a))
          .fold<int>(0, (s, a) => s + a.annualContributionCents);
      yearly += unassigned ~/ adults.length;
      yearly += matchFor(m).received;
      yearlyRrsp += matchFor(m).received;
      if (m.cppMonthlyCents == null) {
        missing.add(
            'CPP estimate for ${m.name} (My Service Canada Account). It is left out until entered.');
      }
      if (m.oasYears == null) {
        missing.add(
            'Years of Canadian residence for ${m.name}, for OAS. It is left out until entered.');
      }
      people.add(Retiree(
        name: m.name,
        age: year - born,
        retireAge: m.retirementAge ?? 65,
        monthlySavingCents: yearly ~/ 12,
        cppAt65MonthlyCents: m.cppMonthlyCents,
        cppStartAge: m.cppStartAge,
        oasStartAge: m.oasStartAge,
        oasYears: m.oasYears,
        pensionAnnualCents: m.pensionAnnualCents ?? 0,
      ));
    }
    if (people.isEmpty) return null;

    final chosen = data.intSetting('retirement_spending_cents');
    var target = chosen ?? 0;
    spendingTargetEstimated = chosen == null;
    if (chosen == null) {
      const excluded = {'Mortgage', 'Childcare', 'School', "Children's expenses"};
      final planned = data.plannedByCategory(today);
      target = planned.entries
          .where((e) => !excluded.contains(e.key))
          .fold(0, (s, e) => s + e.value);
      if (target == 0) return null;
      assumptions.add(
          'Retirement spending: today\'s spending without mortgage and children\'s costs (${formatMoney(target, showCents: false)} a month). Set your own target to replace this estimate.');
    }

    final (bps: nominal, :assumedXeqt) = retirementReturn(data);
    final inflation = data.assumed('inflation', inflationBps);
    if (assumedXeqt) {
      assumptions.add(
          'Accounts without a stated investment are assumed to hold XEQT, your preferred investment.');
    }
    var mortgageAnnual = 0;
    var mortgageYears = 0;
    for (final m in mortgages) {
      mortgageAnnual += m.monthlyCents * 12;
      mortgageYears =
          math.max(mortgageYears, (m.result.months / 12).ceil());
    }
    final planTo = data.intSetting('plan_to_age') ?? 95;
    assumptions.addAll([
      'Inflation ${_percent(inflation)} a year; long-term return ${_percent(nominal)} a year after fees (FP Canada 2026 guidelines, or your own figure from Financial assumptions).',
      'Money is planned to last until the youngest adult is $planTo.',
      'Retirement tax ignores the age and pension credits, so it is a little high. TFSA and non-registered withdrawals are treated as tax-free.',
    ]);
    return RetirementInput(
      year: year,
      people: people,
      rrspCents: rrsp,
      otherSavingsCents: other,
      spendingMonthlyCents: target,
      nominalReturnBps: nominal,
      inflation: inflation,
      planToAge: planTo,
      mortgageAnnualCents: mortgageAnnual,
      mortgageYears: mortgageYears,
      savingRrspShare: yearlyRrsp + yearlyOther == 0
          ? null
          : yearlyRrsp / (yearlyRrsp + yearlyOther),
    );
  }

  /// Employer matching: what is available a year, what the member currently
  /// collects and what it would cost to collect the rest.
  ({int available, int received, int shortfallContribution}) matchFor(
      Member m) {
    if (m.matchPctBps <= 0 || m.matchRateBps <= 0) {
      return (available: 0, received: 0, shortfallContribution: 0);
    }
    final pay = data.payFor(m, today.year);
    final eligible = mulDivRound(pay.grossCents, m.matchPctBps, 10000);
    final contributing = math.min(eligible, pay.payrollRrspCents);
    return (
      available: mulDivRound(eligible, m.matchRateBps, 10000),
      received: mulDivRound(contributing, m.matchRateBps, 10000),
      shortfallContribution: eligible - contributing,
    );
  }

  /// RRSP and TFSA room for one person.
  RrspPosition? rrsp(Member m) {
    final scheduled = data.openAccounts
        .where((a) => a.ownerId == m.id && a.kind == AccountKind.rrsp)
        .fold<int>(0, (s, a) => s + a.annualContributionCents);
    return rrspPosition(data.position(m.id, year),
        recordedCents: data.rrspRecorded(m.id, year),
        scheduledCents: math.min(
            scheduled,
            data.position(m.id, year)?.rrspContributedCents ?? scheduled));
  }

  TfsaRoom tfsa(Member m) => tfsaRoom(
        year: year,
        moves: data.tfsaMoves.where((x) => x.memberId == m.id),
        positions: data.positions.where((x) => x.memberId == m.id),
        birthYear: m.birthYear,
      );
}

bool _isRetirement(Account a) =>
    a.kind == AccountKind.rrsp ||
    a.kind == AccountKind.rrif ||
    a.kind == AccountKind.tfsa ||
    a.kind == AccountKind.fhsa ||
    a.kind == AccountKind.investment;

/// The yearly return after fees expected of retirement savings, weighted by
/// what each account holds and receives.
({int bps, bool assumedXeqt}) retirementReturn(HouseholdData data) {
  var weighted = 0.0;
  var weight = 0;
  var assumedXeqt = false;
  for (final a in data.openAccounts.where(_isRetirement)) {
    final holding = Holding.parse(a.holding);
    if (holding == null && a.returnBps == null) assumedXeqt = true;
    final net = a.returnBps != null
        ? a.returnBps! - a.feeBps
        : (holding ?? Holding.xeqt).netBps() - a.feeBps;
    final w =
        math.max(0, data.balanceOf(a)) + a.annualContributionCents;
    weighted += net * w.toDouble();
    weight += w;
  }
  return weight == 0
      ? (bps: Holding.xeqt.netBps(), assumedXeqt: true)
      : (bps: (weighted / weight).round(), assumedXeqt: assumedXeqt);
}

String _percent(int bps) => '${(bps / 100).toStringAsFixed(1)}%';

String _yearList(List<int> years) => years.length > 4
    ? '${years.first} to ${years.last} (${years.length} years)'
    : years.join(', ');
