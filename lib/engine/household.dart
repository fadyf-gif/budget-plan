/// Every household figure shown in the app is derived here from source
/// records.
library;

import '../core/dates.dart';
import '../core/iterable.dart';
import '../core/money.dart';
import '../data/models.dart';
import 'investments.dart';
import 'mortgage.dart';
import 'payroll.dart';
import 'registered.dart';
import 'schedule.dart';
import 'tax_tables.dart';

/// Return assumed when the household has not chosen one. Always labelled.
const defaultReturnBps = 500;
const defaultRetirementAge = 65;

enum PaySource { estimated, confirmed, missing }

class MemberPay {
  const MemberPay({
    required this.member,
    required this.source,
    required this.grossCents,
    required this.netCents,
    required this.payFrequency,
    required this.payrollRrspCents,
    required this.personalRrspCents,
    required this.fhsaCents,
    required this.rrspSavingsCents,
    required this.fhsaSavingsCents,
    required this.notes,
    this.benefitNetCents = 0,
    this.estimate,
    this.input,
  });

  /// The part of [netCents] that comes from benefits rather than work or
  /// investments.
  final int benefitNetCents;

  final Member member;
  final PaySource source;
  final int grossCents;

  /// Annual take-home pay; null when it cannot be worked out.
  final int? netCents;
  final Frequency payFrequency;
  final int payrollRrspCents;
  final int personalRrspCents;
  final int fhsaCents;

  /// Estimated tax saved by all RRSP contributions.
  final int rrspSavingsCents;
  final int fhsaSavingsCents;
  final List<String> notes;
  final PayResult? estimate;
  final PayInput? input;

  int? get perPayCents => netCents == null
      ? null
      : mulDivRound(netCents!, 1,
          payFrequency.perYear == 0 ? 26 : payFrequency.perYear);
}

class CashFlow {
  const CashFlow({
    required this.grossMonthlyCents,
    required this.netMonthlyCents,
    required this.recurringCents,
    required this.variableCents,
    required this.savingsCents,
    required this.payrollSavingsCents,
    required this.incomeComplete,
  });

  final int grossMonthlyCents;
  final int netMonthlyCents;
  final int recurringCents;
  final int variableCents;

  /// Planned contributions paid from take-home pay.
  final int savingsCents;

  /// Contributions already taken off the paycheque.
  final int payrollSavingsCents;

  /// False when at least one earner's take-home pay is unknown.
  final bool incomeComplete;

  int get expensesCents => recurringCents + variableCents;
  int get surplusCents => netMonthlyCents - expensesCents;
  int get unallocatedCents => surplusCents - savingsCents;
}

/// A regular payment the household is committed to, however it was recorded.
class Obligation {
  const Obligation(this.name, this.category, this.annualCents, this.source,
      {this.debtId, this.assetId});

  /// The debt this payment pays down.
  final int? debtId;

  /// The property or vehicle this payment belongs to.
  final int? assetId;
  final String name;
  final String category;
  final int annualCents;

  /// bill, premium, mortgage or minimum.
  final String source;
}

/// What the household owns and owes, each record counted once. The equity
/// figures are another view of the same records, not additional money.
class NetWorthBreakdown {
  const NetWorthBreakdown({
    required this.cashCents,
    required this.investmentCents,
    required this.registeredCents,
    required this.propertyCents,
    required this.vehicleCents,
    required this.otherAssetCents,
    required this.mortgageCents,
    required this.otherDebtCents,
    required this.homeDebtCents,
    required this.vehicleDebtCents,
  });

  final int cashCents;
  final int investmentCents;
  final int registeredCents;
  final int propertyCents;
  final int vehicleCents;
  final int otherAssetCents;
  final int mortgageCents;
  final int otherDebtCents;

  /// Every mortgage, plus other debts secured on a property.
  final int homeDebtCents;
  final int vehicleDebtCents;

  int get assetsCents =>
      cashCents +
      investmentCents +
      registeredCents +
      propertyCents +
      vehicleCents +
      otherAssetCents;
  int get liabilitiesCents => mortgageCents + otherDebtCents;
  int get netWorthCents => assetsCents - liabilitiesCents;
  int get homeEquityCents => propertyCents - homeDebtCents;
  int get vehicleEquityCents => vehicleCents - vehicleDebtCents;
}

/// One home or vehicle with everything recorded against it.
class AssetSummary {
  const AssetSummary({
    required this.asset,
    required this.valueCents,
    required this.debts,
    required this.owedCents,
    required this.monthlyPaymentCents,
    required this.expenses,
  });

  final Account asset;
  final int valueCents;
  final List<Account> debts;
  final int owedCents;
  final int monthlyPaymentCents;

  /// Running costs tagged to it, without the loan payments.
  final List<Obligation> expenses;

  int get equityCents => valueCents - owedCents;
  int get monthlyExpenseCents =>
      expenses.fold<int>(0, (s, o) => s + o.annualCents) ~/ 12;
}

const debtPaymentCategories = {'Car payments', 'Loan payments', 'Credit cards'};

class HouseholdData {
  HouseholdData({
    required this.settings,
    this.assumptionValues = const {},
    this.assumptionRows = const [],
    required List<Member> members,
    required List<Income> incomes,
    required List<Deduction> deductions,
    required this.accounts,
    required this.recurring,
    required List<Budget> budgets,
    required this.entries,
    this.contributions = const [],
    this.recurringIncome = const [],
    this.occurrences = const [],
    this.voidedEntries = const [],
    required List<Goal> goals,
    this.accountOwners = const [],
    this.mortgages = const [],
    this.positions = const [],
    this.tfsaMoves = const [],
    this.rrspMoves = const [],
    this.hbpPlans = const [],
    this.actions = const [],
    this.hbpRepayments = const [],
    this.respYears = const [],
    List<Policy> policies = const [],
    this.lifeEvents = const [],
    this.supporters = const [],
    this.respBeneficiaries = const [],
    this.asOf,
  })  : allMembers = members,
        allIncomes = incomes,
        allDeductions = deductions,
        allBudgets = budgets,
        allGoals = goals,
        allPolicies = policies;

  factory HouseholdData.empty() => HouseholdData(
        settings: const {},
        members: const [],
        incomes: const [],
        deductions: const [],
        accounts: const [],
        recurring: const [],
        budgets: const [],
        entries: const [],
        goals: const [],
      );

  final Map<String, String> settings;
  final List<Account> accounts;
  final List<AccountOwner> accountOwners;
  final List<Recurring> recurring;
  final List<Entry> entries;

  /// Schedules for money coming in. Planning still uses [incomes]; these are
  /// for confirming what actually arrived.
  final List<Recurring> recurringIncome;
  final List<Occurrence> occurrences;

  /// Reversed transactions, kept for the record and left out of every total.
  final List<Entry> voidedEntries;
  final List<Mortgage> mortgages;
  final List<TaxPosition> positions;
  final List<TfsaMove> tfsaMoves;
  final List<RrspMove> rrspMoves;
  final List<HbpPlan> hbpPlans;
  final List<ActionItem> actions;
  final List<HbpRepayment> hbpRepayments;

  /// RRSP contributions recorded for one person in one calendar year.
  /// Deductible contributions only: money designated as an HBP repayment is
  /// not an RRSP deduction, so it is left out here.
  int rrspRecorded(int memberId, int year) => rrspMoves
      .where((m) => m.memberId == memberId && m.date.year == year)
      .fold(0, (s, m) => s + m.amountCents - hbpDesignated(m.id));

  /// How much of one RRSP contribution is designated as HBP repayment.
  int hbpDesignated(int moveId) => hbpRepayments
      .where((r) => r.moveId == moveId)
      .fold(0, (s, r) => s + r.amountCents);
  final List<RespYear> respYears;

  /// Everything stored, archived records included.
  final List<Member> allMembers;
  final List<Income> allIncomes;
  final List<Deduction> allDeductions;
  final List<Budget> allBudgets;
  final List<Goal> allGoals;
  final List<Contribution> contributions;
  final List<Policy> allPolicies;
  final List<LifeEvent> lifeEvents;
  final List<Supporter> supporters;
  final List<RespBeneficiary> respBeneficiaries;

  /// The children an RESP is for.
  List<Member> beneficiariesOf(Account account) => [
        if (account.familyPlan)
          for (final link in respBeneficiaries)
            if (link.accountId == account.id)
              if (member(link.memberId) case final m? when !m.archived) m,
        if (!account.familyPlan)
          if (member(account.beneficiaryId) case final m?) m,
      ];

  /// How much of [cents] in an RESP counts for one child. A family plan is
  /// shared equally, with the odd cents going to the first children.
  int respShare(Account account, int memberId, int cents) {
    final children = beneficiariesOf(account);
    final place = children.indexWhere((m) => m.id == memberId);
    if (place < 0) return 0;
    return cents ~/ children.length + (place < cents % children.length ? 1 : 0);
  }

  Iterable<Account> get resps =>
      openAccounts.where((a) => a.kind == AccountKind.resp);

  /// Planned yearly RESP contributions for one child, across every plan.
  int respYearlyFor(int memberId) => resps.fold(
      0, (s, a) => s + respShare(a, memberId, a.annualContributionCents));

  /// The people responsible for [member].
  List<Member> supportersOf(Member member) => [
        for (final link in supporters)
          if (link.dependantId == member.id)
            if (this.member(link.supporterId) case final m? when !m.archived) m,
      ];

  /// The dependants [member] is responsible for.
  List<Member> dependantsOf(Member member) => [
        for (final link in supporters)
          if (link.supporterId == member.id)
            if (this.member(link.dependantId) case final m? when !m.archived) m,
      ];

  /// The day incomes and life events are judged on. Null ignores dates.
  final DateTime? asOf;

  /// The same records seen on another day.
  HouseholdData at(DateTime day, {int? withoutEvent}) => HouseholdData(
        asOf: day,
        settings: settings,
        members: allMembers,
        incomes: withoutEvent == null
            ? allIncomes
            : allIncomes
                .where((i) => i.lifeEventId != withoutEvent)
                .toList(),
        deductions: allDeductions,
        accounts: accounts,
        accountOwners: accountOwners,
        recurring: recurring,
        budgets: allBudgets,
        entries: entries,
        goals: allGoals,
        contributions: contributions,
        recurringIncome: recurringIncome,
        occurrences: occurrences,
        voidedEntries: voidedEntries,
        mortgages: mortgages,
        positions: positions,
        tfsaMoves: tfsaMoves,
        rrspMoves: rrspMoves,
        hbpPlans: hbpPlans,
        actions: actions,
        hbpRepayments: hbpRepayments,
        respYears: respYears,
        policies: allPolicies,
        supporters: supporters,
        respBeneficiaries: respBeneficiaries,
        lifeEvents: withoutEvent == null
            ? lifeEvents
            : lifeEvents.where((e) => e.id != withoutEvent).toList(),
      );

  /// The share of their regular pay [income] still brings in.
  int workPayPct(Income income) {
    final day = asOf;
    if (day == null || !income.type.isWork) return 100;
    var pct = 100;
    for (final e in lifeEvents) {
      if (e.archived ||
          e.memberId != income.memberId ||
          !e.activeOn(day) ||
          (e.incomeId != null && e.incomeId != income.id)) {
        continue;
      }
      // A job that starts with or after the event is not the one it affects.
      if (income.startDate != null && !income.startDate!.isBefore(e.start)) {
        continue;
      }
      if (e.payPct < pct) pct = e.payPct;
    }
    return pct;
  }

  /// Monthly cash flow with and without one event, on the day it matters.
  (CashFlow, CashFlow) eventImpact(LifeEvent event, DateTime today) {
    final day = event.start.isAfter(today) ? event.start : today;
    return (
      at(day, withoutEvent: event.id).cashFlow(day),
      at(day).cashFlow(day),
    );
  }

  /// The records that count: archived ones are left out of every calculation.
  late final List<Member> members =
      allMembers.where((m) => !m.archived).toList();
  late final Set<int> _activeIds = {for (final m in members) m.id};
  late final List<Income> incomes = allIncomes
      .where((i) =>
          !i.archived &&
          _activeIds.contains(i.memberId) &&
          (asOf == null || i.activeOn(asOf!)))
      .toList();
  late final List<Deduction> deductions = allDeductions
      .where((d) => !d.archived && _activeIds.contains(d.memberId))
      .toList();
  late final List<Budget> budgets =
      allBudgets.where((b) => !b.archived).toList();
  late final List<Goal> goals =
      allGoals.where((g) => !g.archived && !g.pending).toList();

  /// Goals the app has proposed that the household has not yet accepted.
  late final List<Goal> proposedGoals = allGoals
      .where((g) =>
          !g.archived &&
          (g.suggestionState == 'suggested' ||
              g.suggestionState == 'postponed'))
      .toList();
  late final List<Policy> policies =
      allPolicies.where((p) => !p.archived).toList();

  /// The estimate the category's "Set amount" control edits.
  Budget? mainBudget(String category) => budgets
      .where((b) =>
          b.category == category && b.name.isEmpty && b.memberId == null)
      .firstOrNull;

  /// The main owner followed by any joint owners.
  List<Member> ownersOf(Account account) => [
        if (member(account.ownerId) case final m?) m,
        for (final link in accountOwners)
          if (link.accountId == account.id && link.memberId != account.ownerId)
            if (member(link.memberId) case final m?) m,
      ];

  /// Debts secured against a property or vehicle.
  List<Account> debtsSecuredBy(int assetId) => [
        for (final a in openAccounts)
          if (a.kind.isLiability && a.securedById == assetId) a,
      ];

  /// An asset's value less the debts secured against it. Those debts are the
  /// same records counted in liabilities, so nothing is subtracted twice from
  /// net worth.
  int equityOf(Account asset) => debtsSecuredBy(asset.id)
      .fold(balanceOf(asset), (s, d) => s - balanceOf(d));

  NetWorthBreakdown netWorthBreakdown() {
    var cash = 0, investments = 0, registered = 0, property = 0;
    var vehicles = 0, other = 0, mortgageDebt = 0, otherDebt = 0;
    var homeDebt = 0, vehicleDebt = 0;
    for (final a in openAccounts) {
      final balance = balanceOf(a);
      final kind = a.kind;
      if (kind.isLiability) {
        final securedOn = account(a.securedById)?.kind;
        if (kind == AccountKind.mortgage) {
          mortgageDebt += balance;
        } else {
          otherDebt += balance;
        }
        if (securedOn == AccountKind.vehicle) {
          vehicleDebt += balance;
        } else if (securedOn == AccountKind.property ||
            kind == AccountKind.mortgage) {
          homeDebt += balance;
        }
      } else if (kind.isCashLike) {
        cash += balance;
      } else if (kind.isRegistered) {
        registered += balance;
      } else if (kind == AccountKind.investment) {
        investments += balance;
      } else if (kind == AccountKind.property) {
        property += balance;
      } else if (kind == AccountKind.vehicle) {
        vehicles += balance;
      } else {
        other += balance;
      }
    }
    return NetWorthBreakdown(
      cashCents: cash,
      investmentCents: investments,
      registeredCents: registered,
      propertyCents: property,
      vehicleCents: vehicles,
      otherAssetCents: other,
      mortgageCents: mortgageDebt,
      otherDebtCents: otherDebt,
      homeDebtCents: homeDebt,
      vehicleDebtCents: vehicleDebt,
    );
  }

  /// A property or vehicle with its loans, payments and running costs.
  AssetSummary assetSummary(Account asset, DateTime today) {
    final debts = debtsSecuredBy(asset.id);
    final ids = {for (final d in debts) d.id};
    final committed = obligations(today);
    return AssetSummary(
      asset: asset,
      valueCents: balanceOf(asset),
      debts: debts,
      owedCents: debts.fold(0, (s, d) => s + balanceOf(d)),
      monthlyPaymentCents: committed
              .where((o) => ids.contains(o.debtId))
              .fold<int>(0, (s, o) => s + o.annualCents) ~/
          12,
      expenses: [
        for (final o in committed)
          if (o.assetId == asset.id && o.debtId == null) o,
      ],
    );
  }

  /// Mortgages not yet tied to a property, so no single home shows them.
  List<Account> get unlinkedMortgages => [
        for (final a in openAccounts)
          if (a.kind == AccountKind.mortgage &&
              account(a.securedById) == null &&
              balanceOf(a) > 0)
            a,
      ];

  int? intSetting(String key) => int.tryParse(settings[key] ?? '');

  /// Figures the household has corrected or confirmed, by assumption key.
  /// Empty on a device where nothing has been reviewed, which is why every
  /// read goes through [assumed] with the figure compiled into the app.
  final Map<String, int> assumptionValues;

  /// The review records themselves, for the screen that shows them.
  final List<DbRow> assumptionRows;

  /// The figure to plan with: the household's own if they entered one,
  /// otherwise the one this build shipped with.
  int assumed(String key, int shipped) => assumptionValues[key] ?? shipped;

  TaxPosition? position(int memberId, int year) => positions
      .where((p) => p.memberId == memberId && p.year == year)
      .firstOrNull;

  List<Member> get children => members
      .where((m) =>
          m.role == MemberRole.dependant &&
          (m.birthYear != null || respYears.any((r) => r.memberId == m.id)))
      .toList();

  /// The mortgage profile whose debt is still open, if any.
  List<(Account, Mortgage)> get openMortgages => [
        for (final m in mortgages)
          if (account(m.accountId) case final a? when !a.archived) (a, m),
      ];

  String get name => settings['household_name'] ?? 'Your household';
  bool get onboarded => settings['onboarded'] == '1';

  /// Looks a person up even when archived, so history keeps its names.
  Member? member(int? id) => allMembers.where((m) => m.id == id).firstOrNull;
  Account? account(int? id) => accounts.where((a) => a.id == id).firstOrNull;

  List<Member> get earners => members
      .where((m) =>
          m.role == MemberRole.earner || incomes.any((i) => i.memberId == m.id))
      .toList();

  /// The account where [memberId]'s pay is deposited, if one is marked.
  Account? salaryAccountFor(int memberId) => openAccounts
      .where((a) => a.salaryMemberId == memberId)
      .firstOrNull;

  /// The account an income's pay goes to: its own designation, otherwise the
  /// earner's main salary account.
  Account? salaryAccountOfIncome(Income income) =>
      openAccounts.where((a) => a.salaryIncomeId == income.id).firstOrNull ??
      openAccounts
          .where((a) =>
              a.salaryMemberId == income.memberId && a.salaryIncomeId == null)
          .firstOrNull;

  /// Earners with a work income but no account marked for their pay.
  List<Member> get earnersWithoutSalaryAccount => [
        for (final m in members)
          if (incomes.any((i) => i.memberId == m.id && i.type.isWork) &&
              salaryAccountFor(m.id) == null)
            m
      ];

  List<Account> get openAccounts =>
      accounts.where((a) => !a.archived).toList();

  /// Balance at the end of [on], or the latest balance when omitted. For debts
  /// this is the amount owed.
  int balanceOf(Account account, {DateTime? on}) {
    var balance = account.openingCents;
    final sign = account.kind.isLiability ? -1 : 1;
    for (final e in entries) {
      if (on != null && e.date.isAfter(on)) continue;
      if (e.accountId == account.id) {
        switch (e.type) {
          case 'income':
            balance += sign * e.amountCents;
          case 'adjustment':
            balance += e.amountCents;
          default:
            balance -= sign * e.amountCents;
        }
      }
      if (e.type == 'transfer' && e.destinationId == account.id) {
        balance += sign * e.amountCents;
      }
    }
    return balance;
  }

  int assetsCents({DateTime? on}) => _total(false, on);
  int liabilitiesCents({DateTime? on}) => _total(true, on);
  int netWorthCents({DateTime? on}) =>
      assetsCents(on: on) - liabilitiesCents(on: on);

  int _total(bool liability, DateTime? on) {
    var total = 0;
    for (final a in openAccounts) {
      if (a.kind.isLiability != liability) continue;
      if (on != null && a.asOf.isAfter(on)) continue;
      total += balanceOf(a, on: on);
    }
    return total;
  }

  int get registeredCents => openAccounts
      .where((a) => a.kind.isRegistered)
      .fold(0, (s, a) => s + balanceOf(a));

  /// Month-end net worth for up to [months] months, starting with the first
  /// month that has data.
  List<(DateTime, int)> netWorthHistory(DateTime today, {int months = 12}) {
    if (openAccounts.isEmpty) return const [];
    var first = openAccounts.first.asOf;
    for (final a in openAccounts) {
      if (a.asOf.isBefore(first)) first = a.asOf;
    }
    final result = <(DateTime, int)>[];
    for (var i = months - 1; i >= 0; i--) {
      final month = addMonths(monthStart(today), -i);
      final end = i == 0 ? today : monthEnd(month);
      if (end.isBefore(first)) continue;
      result.add((month, netWorthCents(on: end)));
    }
    return result;
  }

  MemberPay payFor(Member member, int year) {
    final own = incomes.where((i) => i.memberId == member.id).toList();
    final notes = <String>[];
    var employment = 0;
    var other = 0;
    var selfEmployed = false;
    // Amounts already after tax, or not taxed at all, go straight to net.
    var settled = 0;
    var settledBenefits = 0;
    var taxedBenefits = 0;
    var fullWork = 0;
    var paidWork = 0;
    for (final i in own) {
      final base = i.hourly
          ? mulDivRound(i.amountCents, i.hoursX100 * 52, 100)
          : annualCents(i.amountCents, i.per);
      final pct = workPayPct(i);
      final full = base + i.bonusCents + i.otherTaxableCents;
      final paid = mulDivRound(full, pct, 100);
      if (i.type.isWork) {
        fullWork += full;
        paidWork += paid;
      }
      if (i.amountIsNet || !i.taxable) {
        settled += paid;
        if (i.type.isBenefit) settledBenefits += paid;
      } else if (i.type == IncomeType.employee) {
        employment += mulDivRound(base + i.bonusCents, pct, 100);
        other += mulDivRound(i.otherTaxableCents, pct, 100);
      } else {
        other += paid;
        if (i.type.isBenefit) taxedBenefits += paid;
        if (i.type == IncomeType.selfEmployed && paid > 0) selfEmployed = true;
      }
    }
    // Payroll deductions and workplace savings shrink with the pay.
    int withPay(int yearly) =>
        fullWork == 0 ? yearly : mulDivRound(yearly, paidWork, fullWork);

    // A deduction tied to one income shrinks with that income alone. Someone
    // with two jobs has a pension deducted from one of them, and spreading
    // it across both would misstate the tax on each.
    int withIncome(int yearly, int? incomeId) {
      if (incomeId == null) return withPay(yearly);
      final source = own.where((i) => i.id == incomeId).firstOrNull;
      // The income it named is gone or belongs to someone else: fall back to
      // the person's pay as a whole rather than dropping the deduction.
      if (source == null) return withPay(yearly);
      return mulDivRound(yearly, workPayPct(source), 100);
    }

    var payrollRrsp = 0;
    var personalRrsp = 0;
    var fhsa = 0;
    int? rrspRoom;
    int? fhsaRoom;
    for (final a in openAccounts.where((a) => a.ownerId == member.id)) {
      if (a.kind == AccountKind.rrsp) {
        if (a.viaPayroll) {
          payrollRrsp +=
              withIncome(a.annualContributionCents, a.payrollIncomeId);
        } else {
          personalRrsp += a.annualContributionCents;
        }
        // Room belongs to the person, so take the figure once.
        rrspRoom ??= a.roomCents;
      } else if (a.kind == AccountKind.fhsa) {
        fhsa += a.annualContributionCents;
        fhsaRoom ??= a.roomCents;
      }
    }

    var pretax = 0;
    var aftertax = 0;
    for (final d in deductions.where((d) => d.memberId == member.id)) {
      final yearly =
          withIncome(annualCents(d.amountCents, d.frequency), d.incomeId);
      if (d.pretax) {
        pretax += yearly;
      } else {
        aftertax += yearly;
      }
    }

    final taxed = own
        .where((i) => !i.amountIsNet && i.taxable && workPayPct(i) > 0)
        .toList();
    final gross = employment + other + settled;
    final frequency = own.isEmpty
        ? Frequency.biweekly
        : (own.where((i) => i.type.isWork).firstOrNull ?? own.first)
            .payFrequency;
    final input = PayInput(
      employmentCents: employment,
      otherTaxableCents: other,
      payrollRrspCents: payrollRrsp,
      pretaxDeductionsCents: pretax,
      aftertaxDeductionsCents: aftertax,
    );

    final confirmed = taxed.isNotEmpty &&
        taxed.every((i) => i.netPerPayCents != null && workPayPct(i) == 100);
    final supported = member.province == PayrollEngine.supportedProvince;
    PayResult? estimate;
    if (supported && !selfEmployed && employment + other > 0) {
      estimate = PayrollEngine.calculate(input, year: year);
    }

    PaySource source;
    int? net;
    if (confirmed) {
      source = PaySource.confirmed;
      net = settled +
          taxed.fold<int>(
              0,
              (s, i) =>
                  s + annualCents(i.netPerPayCents!, i.payFrequency));
    } else if (estimate != null) {
      source = PaySource.estimated;
      net = estimate.netCents + settled;
    } else if (taxed.isEmpty && own.isNotEmpty) {
      // Nothing left to work out tax on.
      source = own.any((i) => i.isEstimate)
          ? PaySource.estimated
          : PaySource.confirmed;
      net = settled;
    } else {
      source = PaySource.missing;
      if (own.isEmpty) {
        notes.add('Add an income for ${member.name}.');
      } else if (selfEmployed) {
        notes.add(
            'Self-employment tax is not estimated. Enter the take-home amount.');
      } else if (!supported) {
        notes.add(
            'Tax is estimated for Ontario only. Enter take-home pay from a pay stub.');
      } else {
        notes.add('Enter a salary or wage for ${member.name}.');
      }
    }
    if (own.any((i) => workPayPct(i) < 100)) {
      notes.add(
          'A life event reduces pay from work now. Figures show the current rate as a yearly amount, so the tax estimate is approximate.');
    }

    // Benefits left after their share of the tax.
    var benefitNet = settledBenefits;
    if (taxedBenefits > 0 && net != null) {
      benefitNet += estimate == null
          ? taxedBenefits
          : estimate.netCents -
              PayrollEngine.calculate(
                      PayInput(
                        employmentCents: employment,
                        otherTaxableCents: other - taxedBenefits,
                        payrollRrspCents: payrollRrsp,
                        pretaxDeductionsCents: pretax,
                        aftertaxDeductionsCents: aftertax,
                      ),
                      year: year)
                  .netCents;
    }

    var rrspDeductible = payrollRrsp + personalRrsp;
    if (rrspRoom != null && rrspDeductible > rrspRoom) {
      notes.add(
          'Planned RRSP contributions exceed the available room by ${formatMoney(rrspDeductible - rrspRoom)}.');
      rrspDeductible = rrspRoom;
    }
    final limit = TaxTable.forYear(year).rrspLimit;
    if (rrspRoom == null && rrspDeductible > limit) {
      notes.add(
          'RRSP contributions are above the ${formatMoney(limit, showCents: false)} dollar limit for $year. Check your room.');
    }
    var fhsaDeductible = fhsa;
    final fhsaCap = fhsaRoom ?? fhsaAnnualLimit;
    if (fhsaDeductible > fhsaCap) {
      notes.add(
          'Planned FHSA contributions exceed ${formatMoney(fhsaCap)} of room.');
      fhsaDeductible = fhsaCap;
    }

    var rrspSavings = 0;
    var fhsaSavings = 0;
    if (estimate != null) {
      final noRrsp = PayInput(
        employmentCents: employment,
        otherTaxableCents: other,
        pretaxDeductionsCents: pretax,
        aftertaxDeductionsCents: aftertax,
      );
      rrspSavings =
          PayrollEngine.taxSavingsCents(noRrsp, rrspDeductible, year: year);
      final both = PayrollEngine.taxSavingsCents(
          noRrsp, rrspDeductible + fhsaDeductible,
          year: year);
      fhsaSavings = both - rrspSavings;
    }

    return MemberPay(
      member: member,
      source: source,
      grossCents: gross,
      netCents: net,
      payFrequency: frequency,
      payrollRrspCents: payrollRrsp,
      personalRrspCents: personalRrsp,
      fhsaCents: fhsa,
      rrspSavingsCents: rrspSavings,
      fhsaSavingsCents: fhsaSavings,
      notes: notes,
      benefitNetCents: benefitNet,
      estimate: estimate,
      input: input,
    );
  }

  List<MemberPay> pay(int year) =>
      earners.map((m) => payFor(m, year)).toList();

  Iterable<Recurring> activeRecurring(DateTime day) =>
      recurring.where((r) => r.activeOn(day));

  CashFlow cashFlow(DateTime today) {
    if (asOf != null && asOf != today) return at(today).cashFlow(today);
    final pays = pay(today.year);
    var gross = 0;
    var net = 0;
    var payroll = 0;
    var complete = pays.isNotEmpty;
    for (final p in pays) {
      gross += p.grossCents;
      payroll += p.payrollRrspCents;
      if (p.netCents == null) {
        complete = false;
      } else {
        net += p.netCents!;
      }
    }
    final fixed =
        obligations(today).fold<int>(0, (s, o) => s + o.annualCents);
    final variable = budgets.fold<int>(0, (s, b) => s + b.monthlyCents);
    final savings = openAccounts
        .where((a) => !(a.viaPayroll && a.kind == AccountKind.rrsp))
        .fold<int>(0, (s, a) => s + a.annualContributionCents);
    return CashFlow(
      grossMonthlyCents: monthlyFromAnnual(gross),
      netMonthlyCents: monthlyFromAnnual(net),
      recurringCents: monthlyFromAnnual(fixed),
      variableCents: variable,
      savingsCents: monthlyFromAnnual(savings),
      payrollSavingsCents: monthlyFromAnnual(payroll),
      incomeComplete: complete,
    );
  }

  /// Every committed payment, each counted once. Cash flow, spending by
  /// category and the adviser all read this list.
  ///
  /// * Active recurring bills.
  /// * Insurance premiums that no bill already records.
  /// * For each debt still owed: nothing if a bill pays it, otherwise the
  ///   mortgage payment or the minimum payment recorded on the debt.
  ///
  /// A bill linked to a debt covers that debt. A mortgage or debt bill with no
  /// link covers one otherwise uncovered debt of its kind.
  List<Obligation> obligations(DateTime today) {
    final bills = activeRecurring(today).toList();
    final billIds = {for (final r in recurring) r.id};
    final premiums = [
      for (final p in policies)
        if (p.premiumCents > 0 &&
            !p.expiredOn(today) &&
            !billIds.contains(p.recurringId))
          Obligation(p.title, 'Insurance', p.annualPremiumCents, 'premium',
              assetId: p.assetId),
    ];

    final owed = [
      for (final a in openAccounts)
        if (a.kind.isLiability && balanceOf(a) > 0) a,
    ];
    final linked = {for (final r in bills) r.debtAccountId};
    final uncovered = owed.where((a) => !linked.contains(a.id)).toList();
    final paysFor = <int, int>{
      for (final r in bills)
        if (r.debtAccountId != null) r.id: r.debtAccountId!,
    };
    void cover(Recurring bill, bool Function(Account) preferred,
        bool Function(Account) allowed) {
      final match = uncovered.where((a) => preferred(a) && allowed(a)).firstOrNull ??
          uncovered.where(allowed).firstOrNull;
      if (match != null) {
        uncovered.remove(match);
        paysFor[bill.id] = match.id;
      }
    }

    for (final r in bills.where((r) => r.debtAccountId == null)) {
      if (r.category == 'Mortgage') {
        cover(r, (a) => true, (a) => a.kind == AccountKind.mortgage);
      } else if (debtPaymentCategories.contains(r.category)) {
        cover(
            r,
            (a) => switch (r.category) {
                  'Credit cards' => a.kind == AccountKind.creditCard,
                  'Car payments' =>
                    account(a.securedById)?.kind == AccountKind.vehicle,
                  _ => a.kind == AccountKind.loan,
                },
            (a) => a.kind != AccountKind.mortgage);
      }
    }

    final result = [
      for (final r in bills)
        Obligation(r.name, r.category, r.annual, 'bill',
            debtId: paysFor[r.id], assetId: r.assetId),
      ...premiums,
    ];
    for (final a in uncovered) {
      if (a.kind == AccountKind.mortgage) {
        final profile = mortgages.where((m) => m.accountId == a.id).firstOrNull;
        if (profile != null) {
          result.add(Obligation(a.name, 'Mortgage',
              annualMortgagePayment(profile, balanceOf(a)), 'mortgage',
              debtId: a.id));
        }
      } else if ((a.minPaymentCents ?? 0) > 0) {
        result.add(Obligation(
            a.name,
            a.kind == AccountKind.creditCard ? 'Credit cards' : 'Loan payments',
            a.minPaymentCents! * 12,
            'minimum',
            debtId: a.id));
      }
    }
    return result;
  }

  /// Planned monthly spending by category (commitments plus estimates).
  Map<String, int> plannedByCategory(DateTime today) {
    final annual = <String, int>{};
    for (final o in obligations(today)) {
      annual[o.category] = (annual[o.category] ?? 0) + o.annualCents;
    }
    final result = {
      for (final e in annual.entries) e.key: monthlyFromAnnual(e.value),
    };
    for (final b in budgets) {
      result[b.category] = (result[b.category] ?? 0) + b.monthlyCents;
    }
    return result;
  }

  /// Spending actually recorded in the month containing [month].
  Map<String, int> actualByCategory(DateTime month) {
    final result = <String, int>{};
    for (final e in entries) {
      if (e.type != 'expense' ||
          e.date.year != month.year ||
          e.date.month != month.month) {
        continue;
      }
      result[e.category] = (result[e.category] ?? 0) + e.amountCents;
    }
    return result;
  }

  /// Recurring payments due in the next [days] days.
  List<(DateTime, Recurring)> upcoming(DateTime today, {int days = 30}) {
    final to = today.add(Duration(days: days));
    final result = <(DateTime, Recurring)>[
      for (final r in recurring)
        for (final d in r.datesBetween(today, to)) (d, r),
    ];
    result.sort((a, b) => a.$1.compareTo(b.$1));
    return result;
  }

  /// The basic grant this account's planned contributions would earn in
  /// [year]. The limit is per child, across all of the child's plans.
  GrantEstimate grantFor(Account account, int year) {
    final children = beneficiariesOf(account);
    if (children.isEmpty) {
      return basicCesg(
          annualContributionCents: account.annualContributionCents,
          year: year);
    }
    var cents = 0;
    var years = 0;
    var shared = account.familyPlan;
    GrantEstimate? last;
    for (final child in children) {
      final total = respYearlyFor(child.id);
      final own =
          respShare(account, child.id, account.annualContributionCents);
      final whole = basicCesg(
        annualContributionCents: total,
        year: year,
        beneficiaryBirthYear: child.birthYear,
        grantReceivedCents:
            account.familyPlan ? null : account.grantReceivedCents,
      );
      if (whole.cents == null) return whole;
      if (total != own) shared = true;
      cents += total == 0 ? 0 : mulDivRound(whole.cents!, own, total);
      if (whole.yearsRemaining > years) years = whole.yearsRemaining;
      last = whole;
    }
    return GrantEstimate(
      cents,
      shared
          ? '${last!.note} Worked out per child and shared between plans by contribution.'
          : last!.note,
      yearsRemaining: years,
    );
  }

  /// Years to project an account and why that horizon was chosen.
  (int, String) horizonFor(Account account, int year) {
    var owner = member(account.kind == AccountKind.resp
        ? (account.familyPlan ? null : account.beneficiaryId)
        : account.ownerId);
    // A family plan runs until its youngest child is ready for school.
    if (account.kind == AccountKind.resp && account.familyPlan) {
      for (final child in beneficiariesOf(account)) {
        final born = child.birthYear;
        if (born != null && born > (owner?.birthYear ?? 0)) owner = child;
      }
    }
    final born = owner?.birthYear;
    if (account.kind == AccountKind.rrsp && born != null) {
      final age = owner!.retirementAge ?? defaultRetirementAge;
      final years = born + age - year;
      if (years >= 1) return (years, 'to age $age');
    }
    if (account.kind == AccountKind.resp && born != null) {
      final years = born + 18 - year;
      if (years >= 1) return (years, 'to age 18');
    }
    return (10, 'over an assumed 10 years');
  }

  Projection projectAccount(Account account, DateTime today) {
    final (years, _) = horizonFor(account, today.year);
    final grant = account.kind == AccountKind.resp
        ? grantFor(account, today.year)
        : null;
    final balance = balanceOf(account);
    final perYear = account.contributionFrequency.perYear;
    return project(
      startCents: balance < 0 ? 0 : balance,
      contributionCents: account.contributionCents,
      contributionsPerYear: perYear == 0 ? 12 : perYear,
      returnBps: account.returnBps ?? assumed('return', defaultReturnBps),
      feeBps: account.feeBps,
      years: years > 100 ? 100 : years,
      extraAnnualCents: grant?.cents ?? 0,
      extraYears: grant?.yearsRemaining ?? 0,
    );
  }

  Projection projectGoal(Goal goal, {int? returnBps}) {
    final perYear = goal.frequency.perYear;
    return project(
      startCents: goal.savedCents,
      contributionCents: goal.plannedCents ?? 0,
      contributionsPerYear: perYear == 0 ? 12 : perYear,
      returnBps:
          returnBps ?? goal.returnBps ?? assumed('return', defaultReturnBps),
      feeBps: goal.feeBps,
      inflationBps: goal.inflationBps,
      compoundsPerYear: goal.compoundsPerYear,
      contributeAtStart: goal.contributeAtStart,
      years: goal.years.clamp(1, 100),
    );
  }

  /// A goal that clears a debt rather than building savings.
  ///
  /// The test is the account it is linked to: nobody saves up a mortgage, so
  /// a goal pointing at a liability is a payoff and is worked out by paying
  /// the debt down, not by accumulating a sum at a rate of return.
  bool isPayoffGoal(Goal goal) {
    final id = goal.linkedAccountId;
    if (id == null) return false;
    return account(id)?.kind.isLiability ?? false;
  }

  /// What is still owed on a payoff goal, and how far it has come.
  ///
  /// Progress is principal repaid, so a mortgage three quarters paid reads
  /// as three quarters done rather than as nothing saved. Where the original
  /// amount was never recorded there is nothing to measure against, and the
  /// plan says so by reporting no progress rather than inventing some.
  PayoffPlan? payoffFor(Goal goal, DateTime today) {
    final id = goal.linkedAccountId;
    if (id == null) return null;
    final debt = account(id);
    if (debt == null || !debt.kind.isLiability) return null;
    final owing = balanceOf(debt).abs();
    final details = mortgageFor(debt.id);
    final original = details?.originalCents ?? goal.targetCents;
    final repaid = original > owing ? original - owing : 0;

    MortgageResult? schedule;
    if (details != null && owing > 0) {
      schedule = mortgageResult(details, owing);
    }
    final monthsLeft = schedule == null || !schedule.paidOff
        ? null
        : (schedule.payments * 12 / schedule.perYear).ceil();
    return PayoffPlan(
      owingCents: owing,
      originalCents: original,
      repaidCents: repaid,
      percentDone: original <= 0 ? 0 : (repaid * 100 / original).floor(),
      monthlyPaymentCents:
          details == null ? 0 : annualMortgagePayment(details, owing) ~/ 12,
      clearedOn: monthsLeft == null ? null : addMonths(today, monthsLeft),
      monthsLeft: monthsLeft,
      interestLeftCents: schedule?.totalInterestCents ?? 0,
    );
  }

  /// The recorded terms for a debt account, when there are any.
  Mortgage? mortgageFor(int accountId) =>
      mortgages.where((m) => m.accountId == accountId).firstOrNull;

  /// What a goal takes out of a month, whether it is savings or a debt
  /// being cleared. A payoff has no savings plan to price, so the extra the
  /// household said they would put against it is what it costs them.
  int monthlyCommitmentFor(Goal goal, DateTime today) {
    final plan = planFor(goal, today);
    if (plan != null) return plan.monthlyCents;
    final planned = goal.plannedCents ?? 0;
    final perYear = goal.frequency.perYear == 0 ? 12 : goal.frequency.perYear;
    return planned * perYear ~/ 12;
  }

  SavingsPlan? planFor(Goal goal, DateTime today) {
    final date = goal.targetDate;
    // A payoff is measured by payoffFor; a savings plan would price it as a
    // sum to accumulate, which is the wrong question entirely.
    if (isPayoffGoal(goal)) return null;
    if (goal.longTerm || date == null || goal.targetCents <= 0) return null;
    return savingsPlan(
      targetCents: goal.targetCents,
      savedCents: goal.savedCents,
      today: today,
      targetDate: date,
      frequency: goal.frequency,
      plannedCents: goal.plannedCents,
      interestBps: goal.interestBps,
    );
  }
}
