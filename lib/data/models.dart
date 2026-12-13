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
  int? get birthYear => _int(row['birth_year']);
  int? get supportedById => _int(row['supported_by_id']);
  String get province => _str(row['province'], 'ON');
  int? get retirementAge => _int(row['retirement_age']);
}

class Income {
  Income(this.row);
  final DbRow row;
  int get id => row['id']! as int;
  int get memberId => row['member_id']! as int;
  String get label => _str(row['label']);

  /// employee, self_employed, pension or other
  String get employment => _str(row['employment'], 'employee');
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
}

enum AccountKind {
  chequing('Chequing', false),
  savings('Savings', false),
  cash('Cash', false),
  tfsa('TFSA', false),
  rrsp('RRSP', false),
  resp('RESP', false),
  fhsa('FHSA', false),
  investment('Other investment', false),
  property('Home or property', false),
  vehicle('Vehicle', false),
  otherAsset('Other asset', false),
  creditCard('Credit card', true),
  lineOfCredit('Line of credit', true),
  loan('Loan', true),
  mortgage('Mortgage balance', true),
  otherLiability('Other debt', true);

  const AccountKind(this.label, this.isLiability);
  final String label;
  final bool isLiability;

  bool get isRegistered =>
      this == tfsa || this == rrsp || this == resp || this == fhsa;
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
  int? get returnBps => _int(row['return_bps']);
  int get feeBps => _int(row['fee_bps']) ?? 0;
  int? get roomCents => _int(row['room_cents']);
  int? get grantReceivedCents => _int(row['grant_received_cents']);
  DateTime? get openedOn => parseDate(row['opened_on'] as String?);
  String get allocation => _str(row['allocation']);
  bool get archived => _bool(row['archived']);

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

  int get annual => annualCents(amountCents, frequency, every: every, unit: unit);

  bool activeOn(DateTime day) =>
      !paused &&
      !archived &&
      (startDate == null || !startDate!.isAfter(day)) &&
      (endDate == null || !endDate!.isBefore(day));

  List<DateTime> datesBetween(DateTime from, DateTime to) {
    final anchor = paymentDate ?? startDate;
    if (anchor == null || paused || archived) return const [];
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
}
