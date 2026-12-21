/// Typed, read-only views of database rows. Calculated values are never stored.
library;

import '../core/dates.dart';
import '../engine/schedule.dart';

typedef DbRow = Map<String, Object?>;

int? _int(Object? v) => v is int ? v : null;
String _str(Object? v, [String fallback = '']) => v is String ? v : fallback;
bool _bool(Object? v) => v == 1 || v == true;

const recurringCategories = [
  'Mortgage', 'Rent', 'Property tax', 'Utilities', 'Internet', 'Mobile phones',
  'Insurance', 'Car payments', 'Fuel', 'Childcare', 'School', 'Loan payments',
  'Credit cards', 'Subscriptions', 'Other recurring',
];

const variableCategories = [
  'Groceries', 'Restaurants', 'Entertainment', 'Outings', 'Gifts', 'Clothing',
  'Medical', 'Transportation', 'Household purchases', "Children's expenses",
  'Travel', 'Miscellaneous',
];

const incomeCategories = ['Pay', 'Benefits', 'Interest', 'Other income'];

/// What a recurring income schedule can be.
const recurringIncomeTypes = [
  'Salary', 'Rental income', 'Canada Child Benefit', 'Employment Insurance',
  'Maternity or parental benefits', 'Pension', 'Other income',
];

enum MemberRole {
  earner('Income earner'),
  dependant('Financial dependant'),
  member('Household member');

  const MemberRole(this.label);
  final String label;

  static MemberRole parse(String name) => MemberRole.values.firstWhere(
        (r) => r.name == name,
        orElse: () => MemberRole.member,
      );
}

class Member {
  Member(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  String get name => _str(row['name']);
  MemberRole get role => MemberRole.parse(_str(row['role']));
  DateTime? get birthDate => parseDate(row['birth_date'] as String?);

  /// Whether the child has a Social Insurance Number, which an RESP grant
  /// needs. The number itself is not stored.
  bool get hasSin => _bool(row['has_sin']);
  int? get birthYear => birthDate?.year ?? _int(row['birth_year']);

  /// Monthly CPP at 65 in today's dollars, from My Service Canada Account.
  int? get cppMonthlyCents => _int(row['cpp_monthly_cents']);
  int get cppStartAge => _int(row['cpp_start_age']) ?? 65;
  int get oasStartAge => _int(row['oas_start_age']) ?? 65;

  /// Years lived in Canada after 18, counted at the OAS start.
  int? get oasYears => _int(row['oas_years']);
  int? get pensionAnnualCents => _int(row['pension_annual_cents']);

  /// The employer matches contributions up to this share of salary.
  int get matchPctBps => _int(row['match_pct_bps']) ?? 0;

  /// Employer cents per employee cent, in basis points (10000 = 100%).
  int get matchRateBps => _int(row['match_rate_bps']) ?? 0;
  int? get eduStartYear => _int(row['edu_start_year']);
  int? get eduCostCents => _int(row['edu_cost_cents']);
  int get eduYears => _int(row['edu_years']) ?? 4;
  String get province => _str(row['province'], 'ON');
  int? get retirementAge => _int(row['retirement_age']);
  bool get archived => _bool(row['archived']);
}

class Income {
  Income(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get memberId => row['member_id']! as int;
  String get label => _str(row['label']);

  /// One of [IncomeType] by its stored name.
  String get employment => _str(row['employment'], 'employee');
  IncomeType get type => IncomeType.parse(employment);

  /// How often [amountCents] is received; yearly for a salary.
  Frequency get per => Frequency.parse(_str(row['per'], 'annual'));

  /// The amount is what arrives, with tax already taken off.
  bool get amountIsNet => _bool(row['amount_net']);
  bool get taxable => row['taxable'] == null || _bool(row['taxable']);
  bool get temporary => _bool(row['temporary']);
  DateTime? get startDate => parseDate(row['start_date'] as String?);
  DateTime? get endDate => parseDate(row['end_date'] as String?);
  String get notes => _str(row['notes']);
  int? get lifeEventId => _int(row['life_event_id']);

  bool activeOn(DateTime day) =>
      (startDate == null || !startDate!.isAfter(day)) &&
      (endDate == null || !endDate!.isBefore(day));
  bool get hourly => _str(row['basis']) == 'hourly';

  /// Annual salary, or the hourly wage when [hourly].
  int get amountCents => _int(row['amount_cents']) ?? 0;
  int get hoursX100 => _int(row['hours_x100']) ?? 0;
  Frequency get payFrequency => Frequency.parse(_str(row['frequency']));
  int get bonusCents => _int(row['bonus_cents']) ?? 0;
  int get otherTaxableCents => _int(row['other_taxable_cents']) ?? 0;

  /// Take-home pay per paycheque as read from a pay stub.
  int? get netPerPayCents => _int(row['net_per_pay_cents']);
  bool get isEstimate => _bool(row['is_estimate']);

  /// A cautious yearly figure for income that varies.
  int? get lowCents => _int(row['low_cents']);
  bool get archived => _bool(row['archived']);
}

enum IncomeType {
  employee('employee', 'Employment'),
  selfEmployed('self_employed', 'Self-employment'),
  rental('rental', 'Rental income'),
  ccb('ccb', 'Canada Child Benefit'),
  ei('ei', 'Employment Insurance'),
  maternity('maternity', 'EI maternity benefit'),
  parental('parental', 'EI parental benefit'),
  government('government', 'Other government benefit'),
  pension('pension', 'Pension'),
  other('other', 'Other income');

  const IncomeType(this.code, this.label);
  final String code;
  final String label;

  /// Pay for work, which a leave or job loss reduces.
  bool get isWork => this == employee || this == selfEmployed;
  bool get isBenefit =>
      this == ccb ||
      this == ei ||
      this == maternity ||
      this == parental ||
      this == government;

  static IncomeType parse(String code) => IncomeType.values
      .firstWhere((t) => t.code == code, orElse: () => IncomeType.other);
}

enum LifeEventKind {
  newborn('Newborn child'),
  adoption('Adoption'),
  maternity('Maternity leave'),
  parental('Parental leave'),
  unpaidLeave('Unpaid leave'),
  reducedHours('Reduced hours'),
  jobLoss('Job loss'),
  newJob('New job'),
  retirement('Retirement'),
  other('Other');

  const LifeEventKind(this.label);
  final String label;

  bool get isChild => this == newborn || this == adoption;
  bool get isLeave =>
      this == maternity || this == parental || this == unpaidLeave;
}

/// A dated change to one person's circumstances. It never rewrites their
/// records: while it is in effect their pay from work is scaled, and removing
/// it restores what was there before.
class LifeEvent {
  LifeEvent(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  LifeEventKind get kind => LifeEventKind.values.firstWhere(
      (k) => k.name == _str(row['kind']),
      orElse: () => LifeEventKind.other);
  int get memberId => row['member_id']! as int;
  int? get childId => _int(row['child_id']);

  /// The one job affected; null means all of their work.
  int? get incomeId => _int(row['income_id']);
  DateTime get start =>
      parseDate(row['start_date'] as String?) ?? DateTime.utc(2000);
  DateTime? get end => parseDate(row['end_date'] as String?);

  /// Share of regular pay the work itself still pays.
  int get workPayPct => _int(row['work_pay_pct']) ?? 100;
  int get topupPct => _int(row['topup_pct']) ?? 0;

  /// Regular pay plus any employer top-up, never above the usual pay.
  int get payPct =>
      workPayPct + topupPct > 100 ? 100 : workPayPct + topupPct;
  String get notes => _str(row['notes']);
  bool get archived => _bool(row['archived']);

  bool activeOn(DateTime day) =>
      !start.isAfter(day) && (end == null || !end!.isBefore(day));
}

class Deduction {
  Deduction(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get memberId => row['member_id']! as int;
  String get label => _str(row['label']);
  bool get pretax => _str(row['kind']) == 'pretax';
  int get amountCents => _int(row['amount_cents']) ?? 0;
  Frequency get frequency => Frequency.parse(_str(row['frequency']));
  bool get archived => _bool(row['archived']);

  /// The income this comes off, when the household said which. Null means it
  /// is taken across whatever work pay the person has.
  int? get incomeId => _int(row['income_id']);
}

enum AccountKind {
  chequing('Chequing', false),
  savings('Savings', false),
  cash('Cash', false),
  tfsa('TFSA', false),
  rrsp('RRSP', false),
  rrif('RRIF', false),
  resp('RESP', false),
  fhsa('FHSA', false),
  investment('Other investment', false),
  property('Home or property', false),
  vehicle('Vehicle', false),
  otherAsset('Other asset', false),
  creditCard('Credit card', true),
  lineOfCredit('Line of credit', true),
  loan('Personal or car loan', true),
  studentLoan('Student loan', true),
  mortgage('Mortgage balance', true),
  otherLiability('Other debt', true);

  const AccountKind(this.label, this.isLiability);
  final String label;
  final bool isLiability;

  bool get isRegistered =>
      this == tfsa ||
      this == rrsp ||
      this == rrif ||
      this == resp ||
      this == fhsa;
  bool get isInvestment => isRegistered || this == investment;
  bool get isCashLike => this == chequing || this == savings || this == cash;

  static AccountKind parse(String name) => AccountKind.values.firstWhere(
        (k) => k.name == name,
        orElse: () => AccountKind.otherAsset,
      );
}

class Account {
  Account(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  String get name => _str(row['name']);
  AccountKind get kind => AccountKind.parse(_str(row['kind']));
  int? get ownerId => _int(row['owner_id']);
  int? get beneficiaryId => _int(row['beneficiary_id']);
  int get openingCents => _int(row['opening_cents']) ?? 0;

  /// The date the opening balance applies to.
  DateTime get asOf =>
      parseDate(row['as_of'] as String?) ?? DateTime.utc(2000);
  int get contributionCents => _int(row['contribution_cents']) ?? 0;
  Frequency get contributionFrequency =>
      Frequency.parse(_str(row['contribution_frequency']));
  bool get viaPayroll => _bool(row['via_payroll']);

  /// For an account taken from pay: which income it comes off, when the
  /// household said which.
  int? get payrollIncomeId => _int(row['payroll_income_id']);
  int? get returnBps => _int(row['return_bps']);
  int get feeBps => _int(row['fee_bps']) ?? 0;
  int? get roomCents => _int(row['room_cents']);
  int? get grantReceivedCents => _int(row['grant_received_cents']);
  DateTime? get openedOn => parseDate(row['opened_on'] as String?);
  String get allocation => _str(row['allocation']);
  bool get archived => _bool(row['archived']);

  /// Interest rate on a debt.
  int? get rateBps => _int(row['rate_bps']);
  int? get minPaymentCents => _int(row['min_payment_cents']);

  /// The earner whose pay is deposited here, and which of their incomes.
  int? get salaryMemberId => _int(row['salary_member_id']);
  int? get salaryIncomeId => _int(row['salary_income_id']);

  /// Since when planned contributions are being tracked.
  DateTime? get planStart => parseDate(row['plan_start'] as String?);

  /// An RESP for several children.
  bool get familyPlan => _str(row['resp_plan']) == 'family';
  int? get fundingAccountId => _int(row['funding_account_id']);

  /// The household's own figure for the yearly RESP grant, replacing the
  /// estimate.
  int? get expectedGrantCents => _int(row['expected_grant_cents']);

  /// The property or vehicle this debt is secured against.
  int? get securedById => _int(row['secured_by_id']);
  DateTime? get maturityDate => parseDate(row['maturity_date'] as String?);
  String get notes => _str(row['notes']);
  String get make => _str(row['make']);
  String get model => _str(row['model']);
  int? get modelYear => _int(row['model_year']);

  /// What the money is invested in: xeqt, balanced, fixed or cash.
  String get holding => _str(row['holding']);

  int get annualContributionCents =>
      annualCents(contributionCents, contributionFrequency);
}

class Recurring {
  Recurring(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  String get name => _str(row['name']);
  String get category => _str(row['category'], 'Other recurring');
  int get amountCents => _int(row['amount_cents']) ?? 0;
  Frequency get frequency => Frequency.parse(_str(row['frequency']));
  int get every => _int(row['every_n']) ?? 1;
  IntervalUnit get unit => IntervalUnit.parse(row['every_unit'] as String?);
  DateTime? get paymentDate => parseDate(row['payment_date'] as String?);
  DateTime? get startDate => parseDate(row['start_date'] as String?);
  DateTime? get endDate => parseDate(row['end_date'] as String?);
  int? get accountId => _int(row['account_id']);
  bool get variable => _bool(row['variable']);
  bool get paused => _bool(row['paused']);
  bool get archived => _bool(row['archived']);
  bool get cancelled => _bool(row['cancelled']);
  bool get isIncome => _str(row['direction']) == 'income';

  /// The first day confirmations are asked for; null when not confirmed.
  DateTime? get trackFrom => parseDate(row['track_from'] as String?);
  DateTime? get generatedThrough =>
      parseDate(row['generated_through'] as String?);

  /// The debt this payment pays down.
  int? get debtAccountId => _int(row['debt_account_id']);

  /// The property or vehicle this expense belongs to.
  int? get assetId => _int(row['asset_id']);

  /// Who is responsible; null when the household shares it.
  int? get memberId => _int(row['member_id']);
  String get notes => _str(row['notes']);

  int get annual => annualCents(amountCents, frequency, every: every, unit: unit);

  bool activeOn(DateTime day) =>
      !paused &&
      !archived &&
      !cancelled &&
      (startDate == null || !startDate!.isAfter(day)) &&
      (endDate == null || !endDate!.isBefore(day));

  List<DateTime> datesBetween(DateTime from, DateTime to) {
    final anchor = paymentDate ?? startDate;
    if (anchor == null || paused || archived || cancelled) return const [];
    return occurrences(
      anchor: anchor,
      frequency: frequency,
      from: from,
      to: to,
      start: startDate,
      end: endDate,
      every: every,
      unit: unit,
    );
  }
}

class Budget {
  Budget(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  String get category => _str(row['category']);
  int get monthlyCents => _int(row['monthly_cents']) ?? 0;
  bool get isEstimate => _bool(row['is_estimate']);
  String get name => _str(row['name']);
  int? get memberId => _int(row['member_id']);
  bool get archived => _bool(row['archived']);
  String get title => name.isEmpty ? category : name;
}

class Entry {
  Entry(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get accountId => row['account_id']! as int;
  int? get destinationId => _int(row['destination_account_id']);

  /// income, expense, transfer or adjustment (a balance correction).
  String get type => _str(row['entry_type']);
  int get amountCents => _int(row['amount_cents']) ?? 0;
  String get description => _str(row['description']);
  String get category => _str(row['category']);
  DateTime get date =>
      parseDate(row['occurred_on'] as String?) ?? DateTime.utc(2000);
  bool get voided => _bool(row['voided']);
  DateTime? get voidedOn => parseDate(row['voided_on'] as String?);

  /// The scheduled occurrence this transaction confirmed, if any.
  int? get occurrenceId => _int(row['occurrence_id']);
}

/// One due date of a recurring schedule, waiting for the household to say
/// what really happened.
class Occurrence {
  Occurrence(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get recurringId => row['recurring_id']! as int;
  DateTime get due =>
      parseDate(row['due_on'] as String?) ?? DateTime.utc(2000);
  int get expectedCents => _int(row['expected_cents']) ?? 0;
  String get status => _str(row['status'], 'pending');
  bool get pending => status == 'pending';
  DateTime? get remindOn => parseDate(row['remind_on'] as String?);
  int? get entryId => _int(row['entry_id']);
}

/// Money actually set aside for one interval of a goal or investment plan.
class Contribution {
  Contribution(this.row);
  final DbRow row;
  int get id => row['id']! as int;

  /// Null for an account's own regular contribution.
  int? get goalId => _int(row['goal_id']);

  /// The account the money went into.
  int get accountId => row['account_id']! as int;
  int? get fromAccountId => _int(row['from_account_id']);
  DateTime get periodStart =>
      parseDate(row['period_start'] as String?) ?? DateTime.utc(2000);
  int get plannedCents => _int(row['planned_cents']) ?? 0;
  int get actualCents => _int(row['actual_cents']) ?? 0;
  DateTime get date =>
      parseDate(row['occurred_on'] as String?) ?? DateTime.utc(2000);
  int? get entryId => _int(row['entry_id']);
  int? get reversalEntryId => _int(row['reversal_entry_id']);
  bool get createdEntry => _bool(row['created_entry']);
  bool get done => _str(row['status']) == 'done';
}

class Goal {
  Goal(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  String get name => _str(row['name']);
  bool get longTerm => _str(row['kind']) == 'long';
  String get category => _str(row['category']);
  int get targetCents => _int(row['target_cents']) ?? 0;
  int get savedCents => _int(row['saved_cents']) ?? 0;

  int? get fundingAccountId => _int(row['funding_account_id']);
  int? get savingAccountId => _int(row['saving_account_id']);
  DateTime? get planStart => parseDate(row['plan_start'] as String?);
  DateTime? get targetDate => parseDate(row['target_date'] as String?);
  Frequency get frequency => Frequency.parse(_str(row['frequency']));

  /// The amount the household intends to put in each period.
  int? get plannedCents => _int(row['planned_cents']);
  int get interestBps => _int(row['interest_bps']) ?? 0;
  int get years => _int(row['years']) ?? 20;
  int? get returnBps => _int(row['return_bps']);
  int get feeBps => _int(row['fee_bps']) ?? 0;
  int get inflationBps => _int(row['inflation_bps']) ?? 0;
  int get compoundsPerYear => _int(row['compounding']) ?? 12;
  bool get contributeAtStart => _bool(row['at_start']);

  /// 1 is most important.
  int get priority => _int(row['priority']) ?? 3;

  /// Set for goals the app proposed from the household's records.
  String? get suggestionKey => row['suggestion_key'] as String?;

  /// suggested, active, postponed or dismissed; null for goals the
  /// household created themselves.
  String? get suggestionState => row['suggestion_state'] as String?;

  /// True once the household has edited the goal, so it is never
  /// overwritten by a later update.
  bool get customized => _bool(row['customized']);
  int? get linkedAccountId => _int(row['linked_account_id']);
  int? get linkedMemberId => _int(row['linked_member_id']);

  /// Proposed or postponed goals do not count in any plan until accepted.
  bool get pending =>
      suggestionState == 'suggested' ||
      suggestionState == 'postponed' ||
      suggestionState == 'dismissed';
  bool get essential => _bool(row['essential']);
  bool get canDelay => row['can_delay'] == null || _bool(row['can_delay']);
  bool get partialOk => _bool(row['partial_ok']);
  bool get archived => _bool(row['archived']);
  String get notes => _str(row['notes']);
}

class Mortgage {
  Mortgage(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get accountId => row['account_id']! as int;
  int? get originalCents => _int(row['original_cents']);
  int? get originalMonths => _int(row['original_months']);
  int get remainingMonths => _int(row['remaining_months']) ?? 300;
  int get rateBps => _int(row['rate_bps']) ?? 0;
  bool get variableRate => _str(row['rate_type']) == 'variable';
  String get frequency => _str(row['frequency'], 'monthly');

  /// The lender's regular payment; calculated when not entered.
  int? get paymentCents => _int(row['payment_cents']);
  DateTime? get renewalDate => parseDate(row['renewal_date'] as String?);
  int? get lumpPrivilegeBps => _int(row['lump_privilege_bps']);
  int? get increasePrivilegeBps => _int(row['increase_privilege_bps']);
  int get extraCents => _int(row['extra_cents']) ?? 0;
  int get lumpCents => _int(row['lump_cents']) ?? 0;
  int? get insuranceCents => _int(row['insurance_cents']);
  int? get penaltyCents => _int(row['penalty_cents']);
}

/// One person's registered-account position for a tax year, as read from the
/// Notice of Assessment and CRA My Account.
class TaxPosition {
  TaxPosition(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get memberId => row['member_id']! as int;
  int get year => row['year']! as int;

  /// "RRSP deduction limit" for [year].
  int? get rrspLimitCents => _int(row['rrsp_limit_cents']);

  /// Contributed during [year].
  int get rrspContributedCents => _int(row['rrsp_contributed_cents']) ?? 0;

  /// Contributed in earlier years and not yet deducted.
  int get rrspUndeductedCents => _int(row['rrsp_undeducted_cents']) ?? 0;

  /// The deduction the person intends to claim for [year].
  int? get rrspClaimCents => _int(row['rrsp_claim_cents']);
  int? get pensionAdjustmentCents => _int(row['pension_adjustment_cents']);
  int? get nextIncomeCents => _int(row['next_income_cents']);

  /// TFSA room on January 1 of [year] according to the CRA.
  int? get tfsaRoomCents => _int(row['tfsa_room_cents']);
  bool get tfsaHistoryComplete => _bool(row['tfsa_history_complete']);

  /// When these figures were last entered from CRA documents.
  DateTime? get confirmedOn => parseDate(row['confirmed_on'] as String?);

  /// The deduction actually claimed on this year's return.
  int? get rrspDeductedCents => _int(row['rrsp_deducted_cents']);
}

/// One RRSP contribution.
class RrspMove {
  RrspMove(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get memberId => row['member_id']! as int;
  DateTime get date =>
      parseDate(row['occurred_on'] as String?) ?? DateTime.utc(2000);
  int get amountCents => _int(row['amount_cents']) ?? 0;
  String get notes => _str(row['notes']);
}

/// Money taken from an RRSP under the Home Buyers' Plan.
class HbpPlan {
  HbpPlan(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get memberId => row['member_id']! as int;
  int get withdrawalYear => _int(row['withdrawal_year']) ?? 0;
  int get withdrawalCents => _int(row['withdrawal_cents']) ?? 0;

  /// Set only when CRA confirms a different year.
  int? get firstRepaymentOverride => _int(row['first_repayment_year']);
  int? get craYear => _int(row['cra_year']);

  /// What CRA says is still to repay at the start of [craYear].
  int? get craBalanceCents => _int(row['cra_balance_cents']);
  int? get craMinimumCents => _int(row['cra_minimum_cents']);
  String get notes => _str(row['notes']);
  bool get archived => _bool(row['archived']);
}

/// All or part of one RRSP contribution designated as an HBP repayment.
class HbpRepayment {
  HbpRepayment(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get planId => row['plan_id']! as int;
  int get moveId => row['rrsp_move_id']! as int;
  int get year => _int(row['repayment_year']) ?? 0;
  int get amountCents => _int(row['amount_cents']) ?? 0;
}

class TfsaMove {
  TfsaMove(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get memberId => row['member_id']! as int;
  DateTime get date =>
      parseDate(row['occurred_on'] as String?) ?? DateTime.utc(2009);
  bool get withdrawal => _str(row['kind']) == 'withdrawal';
  int get amountCents => _int(row['amount_cents']) ?? 0;
}

/// One beneficiary's RESP activity in one calendar year.
class RespYear {
  RespYear(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get memberId => row['member_id']! as int;
  int get year => row['year']! as int;
  int get contributionCents => _int(row['contribution_cents']) ?? 0;

  /// Basic grant actually paid; null when not checked.
  int? get basicCents => _int(row['basic_cents']);
  int get additionalCents => _int(row['additional_cents']) ?? 0;
  int get clbCents => _int(row['clb_cents']) ?? 0;

  /// Taken out of the plan for the child that year.
  int get withdrawalCents => _int(row['withdrawal_cents']) ?? 0;
}

enum PolicyKind {
  life('Life insurance'),
  disability('Disability (monthly benefit)'),
  critical('Critical illness'),
  home('Home insurance'),
  auto('Auto insurance'),
  health('Health and dental'),
  other('Other insurance');

  const PolicyKind(this.label);
  final String label;
}

/// One insurance policy. Its coverage is protection, never an asset.
class Policy {
  Policy(this.row);
  final DbRow row;
  int get id => row['id']! as int;

  /// The insured person; null for household policies such as home insurance.
  int? get memberId => _int(row['member_id']);

  /// life, disability (yearly benefit), critical, home, auto, health or other.
  String get kind => _str(row['kind']);
  PolicyKind get type => PolicyKind.values.firstWhere((k) => k.name == kind,
      orElse: () => PolicyKind.other);
  int get coverageCents => _int(row['coverage_cents']) ?? 0;
  String get label => _str(row['label']);
  String get title => label.isEmpty ? type.label : label;
  int get premiumCents => _int(row['premium_cents']) ?? 0;
  Frequency get frequency => Frequency.parse(_str(row['frequency']));
  DateTime? get renewalDate => parseDate(row['renewal_date'] as String?);
  DateTime? get expiryDate => parseDate(row['expiry_date'] as String?);
  String get beneficiary => _str(row['beneficiary']);
  String get notes => _str(row['notes']);
  int? get accountId => _int(row['account_id']);
  int? get assetId => _int(row['asset_id']);

  /// The recurring bill that already records this premium, if any.
  int? get recurringId => _int(row['recurring_id']);
  bool get archived => _bool(row['archived']);
  int get annualPremiumCents => annualCents(premiumCents, frequency);
  bool expiredOn(DateTime day) =>
      expiryDate != null && expiryDate!.isBefore(day);
}

/// One child of a family RESP.
class RespBeneficiary {
  RespBeneficiary(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get accountId => row['account_id']! as int;
  int get memberId => row['member_id']! as int;
}

/// One person responsible for one dependant.
class Supporter {
  Supporter(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get dependantId => row['dependant_id']! as int;
  int get supporterId => row['supporter_id']! as int;
}

/// A joint owner of an account, besides its main owner.
class AccountOwner {
  AccountOwner(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get accountId => row['account_id']! as int;
  int get memberId => row['member_id']! as int;
}


enum ActionStatus {
  open('open', 'To do'),
  inProgress('in_progress', 'In progress'),
  done('done', 'Done'),
  dismissed('dismissed', 'Dismissed');

  const ActionStatus(this.dbName, this.label);
  final String dbName;
  final String label;

  bool get isLive => this == open || this == inProgress;

  static ActionStatus parse(String name) => ActionStatus.values.firstWhere(
        (s) => s.dbName == name,
        orElse: () => ActionStatus.open,
      );
}

/// A recommendation the household chose to act on.
class ActionItem {
  ActionItem(this.row);
  final DbRow row;
  int get id => row['id']! as int;

  /// The recommendation this came from.
  String get recKey => _str(row['rec_key']);
  String get title => _str(row['title']);
  String get detail => _str(row['detail']);
  int? get amountCents => _int(row['amount_cents']);
  ActionStatus get status => ActionStatus.parse(_str(row['status']));
  DateTime? get dueOn => parseDate(row['due_on'] as String?);
  DateTime? get createdOn => parseDate(row['created_on'] as String?);
  DateTime? get completedOn => parseDate(row['completed_on'] as String?);
  String get note => _str(row['note']);

  bool get live => status.isLive;
  bool overdueOn(DateTime day) {
    final due = dueOn;
    if (!live || due == null) return false;
    return DateTime(due.year, due.month, due.day)
        .isBefore(DateTime(day.year, day.month, day.day));
  }
}
