/// The add, edit and delete behaviour for every kind of record. Screens and
/// setup share these, so a question is worded and validated in one place.
library;

import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/iterable.dart';
import '../data/models.dart';
import '../engine/household.dart';
import '../engine/schedule.dart';
import 'alternatives_dialog.dart';
import 'adviser_editors.dart';
import 'forms.dart';
import 'scope.dart';
import 'widgets.dart';

final _payFrequencies = [
  for (final f in [
    Frequency.weekly,
    Frequency.biweekly,
    Frequency.semimonthly,
    Frequency.monthly,
  ])
    (f.name, f.label),
];

final _allFrequencies = [
  for (final f in Frequency.values) (f.name, f.label),
];

const provinces = [
  ('ON', 'Ontario'), ('AB', 'Alberta'), ('BC', 'British Columbia'),
  ('MB', 'Manitoba'), ('NB', 'New Brunswick'),
  ('NL', 'Newfoundland and Labrador'), ('NS', 'Nova Scotia'),
  ('NT', 'Northwest Territories'), ('NU', 'Nunavut'),
  ('PE', 'Prince Edward Island'), ('QC', 'Quebec'), ('SK', 'Saskatchewan'),
  ('YT', 'Yukon'),
];

/// Saves and reports failures instead of losing them silently.
Future<bool> trySave(
    BuildContext context, Future<void> Function() action) async {
  try {
    await action();
    return true;
  } catch (e) {
    if (context.mounted) toast(context, 'That could not be saved: $e');
    return false;
  }
}

Future<int?> _edit(
  BuildContext context, {
  required String table,
  required String title,
  required List<Field> fields,
  required DbRow? existing,
  DbRow defaults = const {},
  DbRow Function(DbRow values)? prepare,
  String? Function(DbRow values)? validate,
  String? intro,
  DbRow extra = const {},
}) async {
  final store = AppScope.store(context);
  final values = await showRecordForm(context,
      title: title,
      fields: fields,
      initial: {...(existing ?? defaults), ...extra},
      validate: validate,
      intro: intro);
  if (values == null) return null;
  int? id;
  // Save even if the opening widget has gone, so typed answers are not lost.
  // ignore: use_build_context_synchronously
  await trySave(context, () async {
    id = await store.save(table, {
      if (existing != null) 'id': existing['id'],
      ...(prepare?.call(values) ?? values),
    });
  });
  return id;
}

/// Deletes after confirmation. A record with financial history is offered
/// for archiving instead, so nothing is lost underneath it.
Future<void> deleteRecord(
    BuildContext context, String table, int id, String what,
    {String consequence = ''}) async {
  final store = AppScope.store(context);
  final blocker = store.deleteBlocker(table, id);
  if (blocker != null) {
    final archive = await confirm(context,
        title: 'Archive $what instead?',
        message: blocker,
        action: 'Archive');
    if (archive && context.mounted) {
      await trySave(context, () => store.archive(table, id));
    }
    return;
  }
  final ok = await confirm(context,
      title: 'Delete $what?',
      message:
          'This cannot be undone. ${consequence.isEmpty ? '' : consequence}'
              .trim());
  if (ok && context.mounted) {
    await trySave(context, () => store.delete(table, id));
  }
}

Future<void> setArchived(
    BuildContext context, String table, int id, bool archived) async {
  final store = AppScope.store(context);
  await trySave(
      context, () => store.archive(table, id, archived: archived));
}

Future<void> showHistory(
    BuildContext context, String? table, int? id, String title) async {
  final rows =
      await AppScope.store(context).history(table: table, rowId: id);
  if (!context.mounted) return;
  String line(DbRow r) {
    final at = r['at'].toString().replaceFirst('T', ' ');
    final when = at.length > 16 ? at.substring(0, 16) : at;
    final what = table == null ? ' · ${r['table_name']}' : '';
    return '$when · ${r['action']}$what';
  }

  String detail(DbRow r) {
    final before = r['before_json'] as String?;
    final after = r['after_json'] as String?;
    if (before != null && after != null) {
      return 'Before: $before\nAfter: $after';
    }
    return after ?? before ?? '';
  }

  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 520,
        child: rows.isEmpty
            ? const Text('No changes have been recorded yet.')
            : ListView(
                shrinkWrap: true,
                children: [
                  for (final r in rows)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(line(r)),
                      children: [SelectableText(detail(r))],
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Close')),
      ],
    ),
  );
}

Future<int?> editMember(BuildContext context,
    {Member? member, MemberRole role = MemberRole.earner}) async {
  final store = AppScope.store(context);
  final data = store.data;
  // Anyone but a dependant can be responsible for someone.
  final supporters = [
    for (final m in data.members)
      if (m.id != member?.id && m.role != MemberRole.dependant)
        (m.id as Object, m.name),
  ];
  final supports =
      member == null ? const <Member>[] : data.dependantsOf(member);
  final values = await showRecordForm(
    context,
    title: member == null ? 'Add a household member' : 'Edit ${member.name}',
    initial: member == null
        ? {'role': role.name, 'province': 'ON'}
        : {
            ...member.row,
            'supporter_ids': [for (final m in data.supportersOf(member)) m.id],
          },
    validate: (v) {
      final duplicate = store.duplicateMember(
          {...v, if (member != null) 'id': member.id}..remove('supporter_ids'));
      if (duplicate != null) return duplicate;
      if (v['role'] == 'dependant' && supports.isNotEmpty) {
        return 'They are responsible for ${supports.map((m) => m.name).join(', ')}. A dependant cannot be responsible for a dependant.';
      }
      return null;
    },
    fields: [
      const Field('name', 'Name', FieldType.text,
          required: true,
          why: 'Used to show whose income and accounts are whose.',
          example: 'Alex'),
      Field('role', 'Role', FieldType.choice,
          required: true,
          why: 'Income earners get pay estimates.',
          options: [for (final r in MemberRole.values) (r.name, r.label)]),
      const Field('birth_year', 'Birth year', FieldType.whole,
          why:
              'Needed to check RESP grant age limits and years to retirement. Leave blank if you prefer.',
          example: '1988',
          min: 1900,
          max: 2100),
      if (supporters.isNotEmpty)
        Field('supporter_ids', 'Financially supported by', FieldType.many,
            options: supporters,
            empty: const <Object>[],
            why: 'Choose one or more people.',
            visible: (v) => v['role'] != 'earner'),
      Field('province', 'Province', FieldType.choice,
          required: true,
          empty: 'ON',
          why:
              'Where they work. Tax is estimated for Ontario only; elsewhere you enter take-home pay.',
          options: provinces,
          visible: (v) => v['role'] == 'earner'),
      Field('retirement_age', 'Planned retirement age', FieldType.whole,
          why: 'Sets how far RRSP projections run. 65 is assumed if blank.',
          example: '65',
          min: 30,
          max: 90,
          visible: (v) => v['role'] == 'earner'),
    ],
  );
  if (values == null || !context.mounted) return null;
  final row = Map<String, Object?>.of(values);
  final chosen =
      (row.remove('supporter_ids') as List? ?? const []).cast<int>();
  int? id;
  await trySave(context, () async {
    // Links are cleared first so a change of role is not refused.
    if (member != null) await store.setSupporters(member.id, const []);
    id = await store.save(
        'members', {if (member != null) 'id': member.id, ...row});
    await store.setSupporters(id!, chosen);
  });
  return id;
}

Future<int?> editIncome(BuildContext context, Member member,
    {Income? income, DbRow preset = const {}}) {
  IncomeType of(DbRow v) =>
      IncomeType.parse(v['employment']?.toString() ?? 'employee');
  bool work(DbRow v) => of(v).isWork;
  bool hourly(DbRow v) => work(v) && v['basis'] == 'hourly';
  return _edit(
    context,
    table: 'incomes',
    title: income == null ? 'Add income for ${member.name}' : 'Edit income',
    existing: income?.row,
    defaults: {
      'label': 'Employment',
      'employment': 'employee',
      'basis': 'salary',
      'per': 'annual',
      'frequency': 'biweekly',
      'taxable': 1,
      'is_estimate': 1,
      ...preset,
    },
    validate: (v) {
      final start = v['start_date'] as String?;
      final end = v['end_date'] as String?;
      if (start != null && end != null && end.compareTo(start) < 0) {
        return 'The end date is before the start date.';
      }
      return null;
    },
    prepare: (v) {
      final type = of(v);
      return {
        ...v,
        'member_id': member.id,
        // The Child Benefit is never taxed; EI benefits always are.
        if (type == IncomeType.ccb) 'taxable': 0,
        if (type == IncomeType.ei ||
            type == IncomeType.maternity ||
            type == IncomeType.parental)
          'taxable': 1,
        if (!type.isWork) 'frequency': v['per'],
        if (preset['life_event_id'] != null)
          'life_event_id': preset['life_event_id'],
      };
    },
    fields: [
      const Field('label', 'Name of this income', FieldType.text,
          required: true, example: 'Hospital pharmacy'),
      Field('employment', 'Type of income', FieldType.choice,
          required: true,
          why: 'Decides which tax and payroll deductions apply.',
          options: [for (final t in IncomeType.values) (t.code, t.label)]),
      Field('basis', 'Paid by', FieldType.choice,
          required: true,
          empty: 'salary',
          options: const [
            ('salary', 'Annual salary'),
            ('hourly', 'Hourly wage')
          ],
          visible: work),
      Field('amount_cents', 'Amount', FieldType.money,
          required: true,
          empty: 0,
          why: 'For pay: the yearly salary or the hourly rate.',
          example: '80000 or 32.50'),
      Field('per', 'The amount is per', FieldType.choice,
          required: true,
          empty: 'annual',
          options: [
            for (final f in Frequency.values)
              if (f != Frequency.custom) (f.name, f.label),
          ],
          visible: (v) => !work(v)),
      Field('hours_x100', 'Hours per week', FieldType.decimal,
          required: true,
          why: 'Turns the hourly wage into a yearly figure (52 weeks).',
          example: '37.5',
          min: 100,
          max: 16800,
          visible: hourly),
      const Field('amount_net', 'This is the amount after deductions',
          FieldType.toggle,
          empty: 0,
          why:
              'Turn on to enter what actually arrives. No tax is estimated on it.'),
      Field('taxable', 'This income is taxable', FieldType.toggle,
          empty: 1,
          visible: (v) => const {
                IncomeType.rental,
                IncomeType.government,
                IncomeType.other,
              }.contains(of(v))),
      Field('frequency', 'How often they are paid', FieldType.choice,
          required: true,
          empty: 'biweekly',
          why: 'Used for the per-paycheque figure.',
          options: _payFrequencies,
          visible: work),
      Field('bonus_cents', 'Bonuses and commissions a year', FieldType.money,
          empty: 0, why: 'Leave blank if none.', visible: work),
      Field('other_taxable_cents', 'Other taxable income a year',
          FieldType.money,
          empty: 0,
          why: 'Small extras with this job. No CPP or EI applies.',
          visible: work),
      Field('net_per_pay_cents', 'Take-home pay per paycheque (optional)',
          FieldType.money,
          why:
              'From a pay stub. When every income has this, it replaces the estimate.',
          visible: (v) => work(v) && v['amount_net'] != 1),
      const Field('start_date', 'Starts (optional)', FieldType.date),
      const Field('end_date', 'Expected to end (optional)', FieldType.date),
      const Field('temporary', 'This is temporary', FieldType.toggle,
          empty: 0),
      Field('low_cents', 'Cautious yearly figure if pay varies',
          FieldType.money,
          why:
              'Optional. Marks the income as variable and lengthens the emergency target.',
          visible: work),
      const Field('is_estimate', 'The amount is approximate',
          FieldType.toggle,
          empty: 0),
      const Field('notes', 'Notes (optional)', FieldType.text),
    ],
  );
}

/// Records a change in someone's circumstances, then offers the records that
/// usually go with it. Nothing is assumed about eligibility or amounts.
Future<void> editLifeEvent(BuildContext context, {LifeEvent? event}) async {
  final store = AppScope.store(context);
  final data = store.data;
  if (data.members.isEmpty) {
    toast(context, 'Add a household member first.');
    return;
  }
  final people = [for (final m in data.members) (m.id as Object, m.name)];
  final jobs = [
    for (final i in data.allIncomes)
      if (!i.archived && i.type.isWork)
        (i.id as Object, '${data.member(i.memberId)?.name}: ${i.label}'),
  ];
  LifeEventKind of(DbRow v) => LifeEventKind.values.firstWhere(
      (k) => k.name == v['kind'],
      orElse: () => LifeEventKind.other);
  bool reduces(DbRow v) =>
      of(v).isLeave ||
      of(v) == LifeEventKind.reducedHours ||
      of(v) == LifeEventKind.other;

  final values = await showRecordForm(
    context,
    title: event == null ? 'Add a life event' : 'Edit life event',
    initial: event?.row ??
        {
          'kind': LifeEventKind.maternity.name,
          'member_id': data.members.first.id,
          'start_date': isoDate(store.today),
          'work_pay_pct': 0,
        },
    intro:
        'This changes the figures only while it lasts. Your income records are not rewritten, and archiving the event undoes it.',
    validate: (v) {
      final end = v['end_date'] as String?;
      if (end != null && end.compareTo(v['start_date']! as String) < 0) {
        return 'The end date is before the start date.';
      }
      return null;
    },
    fields: [
      Field('kind', 'What is happening?', FieldType.choice,
          required: true,
          options: [for (final k in LifeEventKind.values) (k.name, k.label)]),
      Field('member_id', 'Household member', FieldType.choice,
          required: true, options: people),
      const Field('start_date', 'Starts', FieldType.date, required: true),
      Field('end_date', 'Expected to end', FieldType.date,
          visible: (v) =>
              of(v) != LifeEventKind.retirement && !of(v).isChild),
      Field('work_pay_pct', 'Pay still received from work, as a share of usual',
          FieldType.whole,
          suffix: '%',
          required: true,
          empty: 100,
          min: 0,
          max: 100,
          why: 'Paid leave 100, unpaid 0, anything between for partial pay.',
          visible: reduces),
      Field('topup_pct', 'Employer top-up, as a share of usual pay',
          FieldType.whole,
          suffix: '%',
          empty: 0,
          min: 0,
          max: 100,
          visible: (v) =>
              of(v) == LifeEventKind.maternity ||
              of(v) == LifeEventKind.parental),
      if (jobs.length > 1)
        Field('income_id', 'Which job (optional)', FieldType.choice,
            options: jobs, why: 'Not set means all of their work.'),
      const Field('notes', 'Impact and notes (optional)', FieldType.text),
    ],
  );
  if (values == null || !context.mounted) return;
  final row = Map<String, Object?>.of(values);
  final kind = of(row);
  // Job loss and retirement end pay from work; a new job or a child alone
  // changes none.
  if (kind == LifeEventKind.jobLoss || kind == LifeEventKind.retirement) {
    row['work_pay_pct'] = 0;
  } else if (!reduces(row)) {
    row['work_pay_pct'] = 100;
  }
  int? id;
  await trySave(context, () async {
    id = await store.save(
        'life_events', {if (event != null) 'id': event.id, ...row});
  });
  if (id == null || event != null || !context.mounted) return;
  await _followUp(context, kind, row, id!);
}

Future<void> _followUp(
    BuildContext context, LifeEventKind kind, DbRow row, int eventId) async {
  final data = AppScope.store(context).data;
  final member = data.member(row['member_id'] as int?);
  if (member == null) return;
  Future<bool> offer(String title, String message) =>
      confirm(context, title: title, message: message, action: 'Add');

  if (kind.isChild) {
    if (await offer('Add the child?',
            'Adds them as a financial dependant of the household.') &&
        context.mounted) {
      final child = await editMember(context, role: MemberRole.dependant);
      if (child != null && context.mounted) {
        final store = AppScope.store(context);
        await trySave(context,
            () => store.save('life_events', {'id': eventId, 'child_id': child}));
        if (context.mounted &&
            await offer('Plan education savings?',
                'Adds an RESP account for the child. Contributions are up to you.') &&
            context.mounted) {
          await editAccount(context, kind: AccountKind.resp);
        }
      }
    }
    if (context.mounted &&
        await offer('Add a child benefit?',
            'If you expect the Canada Child Benefit, enter the amount from your CRA notice. Nothing is assumed about eligibility or amount.') &&
        context.mounted) {
      await editIncome(context, member, preset: {
        'label': 'Canada Child Benefit',
        'employment': 'ccb',
        'per': 'monthly',
        'start_date': row['start_date'],
        'life_event_id': eventId,
      });
    }
    return;
  }

  final benefit = switch (kind) {
    LifeEventKind.maternity => IncomeType.maternity,
    LifeEventKind.parental => IncomeType.parental,
    LifeEventKind.jobLoss || LifeEventKind.unpaidLeave => IncomeType.ei,
    _ => null,
  };
  if (benefit != null) {
    if (await offer('Add ${benefit.label}?',
            'Enter the amount and dates from Service Canada if you expect to receive it. Nothing is assumed about eligibility. EI is taxable and has no CPP or EI deductions.') &&
        context.mounted) {
      await editIncome(context, member, preset: {
        'label': benefit.label,
        'employment': benefit.code,
        'per': 'biweekly',
        'temporary': 1,
        'start_date': row['start_date'],
        'end_date': row['end_date'],
        'life_event_id': eventId,
      });
    }
  } else if (kind == LifeEventKind.newJob) {
    if (await offer('Add the new pay?',
            'Set an end date on the previous job so both are not counted.') &&
        context.mounted) {
      await editIncome(context, member, preset: {
        'label': 'New job',
        'start_date': row['start_date'],
      });
    }
  }
}

Future<int?> editDeduction(BuildContext context, Member member,
    {Deduction? deduction}) {
  // Which pay it comes off. With one job there is nothing to choose, so the
  // question is not asked.
  final pays = [
    for (final i in AppScope.store(context).data.incomes)
      if (i.memberId == member.id && i.type.isWork)
        (i.id as Object, i.label.isEmpty ? i.type.label : i.label),
  ];
  return _edit(
      context,
      table: 'deductions',
      title: deduction == null ? 'Add a payroll deduction' : 'Edit deduction',
      existing: deduction?.row,
      defaults: {'kind': 'aftertax', 'frequency': 'biweekly'},
      prepare: (v) => {...v, 'member_id': member.id},
      intro:
          'RRSP contributions are not entered here. Add the RRSP account and mark it as taken from pay.',
      fields: [
        const Field('label', 'Name', FieldType.text,
            required: true, example: 'Pension plan, union dues, health plan'),
        const Field('kind', 'Tax treatment', FieldType.choice,
            required: true,
            why:
                'Before-tax deductions (pension, union dues) lower taxable income. After-tax ones only lower take-home pay.',
            options: [('pretax', 'Before tax'), ('aftertax', 'After tax')]),
        const Field('amount_cents', 'Amount', FieldType.money,
            required: true, empty: 0),
        const Field('frequency', 'How often', FieldType.choice,
            required: true,
            options: [
              ('weekly', 'Weekly'),
              ('biweekly', 'Every two weeks'),
              ('semimonthly', 'Twice a month'),
              ('monthly', 'Monthly'),
              ('annual', 'Once a year'),
            ]),
        if (pays.length > 1)
          Field('income_id', 'Comes off which pay', FieldType.choice,
              options: pays,
              why: 'It then rises and falls with that job alone. Leave it '
                  'blank if it is split across the pay as a whole.'),
      ]);
}

/// Kinds of debt that can be secured against a property or vehicle.
const _securable = {
  AccountKind.mortgage,
  AccountKind.loan,
  AccountKind.lineOfCredit,
};

Future<int?> editAccount(BuildContext context,
    {Account? account,
    AccountKind kind = AccountKind.chequing,
    int? ownerId,
    int? securedById}) async {
  final store = AppScope.store(context);
  final data = store.data;
  final people = [for (final m in data.members) (m.id as Object, m.name)];
  // Which pay a payroll contribution comes off, for a household where
  // someone has more than one job.
  final workPays = [
    for (final i in data.incomes)
      if (i.type.isWork)
        (
          i.id as Object,
          '${data.member(i.memberId)?.name ?? ''}: '
              '${i.label.isEmpty ? i.type.label : i.label}'
        ),
  ];
  final assets = [
    for (final a in data.openAccounts)
      if ((a.kind == AccountKind.property || a.kind == AccountKind.vehicle) &&
          a.id != account?.id)
        (a.id as Object, a.name),
  ];
  AccountKind of(DbRow v) => AccountKind.parse(v['kind']?.toString() ?? '');
  bool invest(DbRow v) => of(v).isInvestment;
  bool debt(DbRow v) => of(v).isLiability;
  bool vehicle(DbRow v) => of(v) == AccountKind.vehicle;

  // A vehicle's loan is its own debt record, edited here for convenience.
  // With more than one, each is edited under Debts.
  final loans =
      account == null ? <Account>[] : data.debtsSecuredBy(account.id);
  final loan = loans.length == 1 ? loans.first : null;

  final initial = account == null
      ? <String, Object?>{
          'kind': kind.name,
          'owner_id': ownerId,
          'resp_plan': 'individual',
          'secured_by_id': securedById,
          'as_of': isoDate(store.today),
          'contribution_frequency': 'monthly',
        }
      : <String, Object?>{
          ...account.row,
          'balance_now': data.balanceOf(account),
          'beneficiary_ids': [
            if (account.familyPlan)
              for (final m in data.beneficiariesOf(account)) m.id,
          ],
          'joint_owner_ids': [
            for (final m in data.ownersOf(account))
              if (m.id != account.ownerId) m.id,
          ],
          'loan_balance_cents': loan == null ? null : data.balanceOf(loan),
          'loan_payment_cents': loan?.minPaymentCents,
          'loan_rate_bps': loan?.rateBps,
          'loan_maturity': loan?.row['maturity_date'],
        };

  final values = await showRecordForm(
    context,
    title: account == null ? 'Add an account or debt' : 'Edit ${account.name}',
    initial: initial,
    validate: (v) {
      final job = v['salary_income_id'] as int?;
      final person = v['salary_member_id'] as int?;
      if (of(v) == AccountKind.chequing && job != null) {
        final income = data.incomes.where((i) => i.id == job).firstOrNull;
        if (income == null || income.memberId != person) {
          return 'That job belongs to someone else. Choose the job of the person whose pay this is.';
        }
      }
      return null;
    },
    fields: [
      Field('kind', 'Type', FieldType.choice,
          required: true,
          options: [for (final k in AccountKind.values) (k.name, k.label)]),
      const Field('name', 'Name', FieldType.text,
          required: true, example: 'Joint chequing'),
      if (account == null)
        Field('opening_cents', 'Current value (or amount owed)',
            FieldType.money,
            required: true,
            empty: 0,
            allowNegative: true,
            why: 'The starting point for net worth.')
      else
        const Field('balance_now', 'Current value (or amount owed)',
            FieldType.money,
            required: true,
            empty: 0,
            allowNegative: true,
            why:
                'Correct a mistake here. To record a change over time, use Update balance.'),
      Field('owner_id', 'Owner', FieldType.choice,
          options: people,
          why: 'Leave as not set when the whole household shares it.'),
      if (people.length > 1)
        Field('joint_owner_ids', 'Joint owners', FieldType.many,
            options: people,
            empty: const <Object>[],
            why: 'Registered accounts have one owner by law.',
            visible: (v) => !of(v).isRegistered && v['owner_id'] != null),
      Field('resp_plan', 'Plan type', FieldType.choice,
          required: true,
          empty: 'individual',
          options: const [
            ('individual', 'Individual plan (one child)'),
            ('family', 'Family plan (several children)'),
          ],
          visible: (v) => of(v) == AccountKind.resp),
      Field('beneficiary_id', 'Beneficiary', FieldType.choice,
          options: people,
          why: 'The child the RESP is for. Grants depend on their age.',
          visible: (v) =>
              of(v) == AccountKind.resp && v['resp_plan'] != 'family'),
      Field('beneficiary_ids', 'Beneficiaries', FieldType.many,
          options: people,
          empty: const <Object>[],
          why: 'Contributions are shared equally between them.',
          visible: (v) =>
              of(v) == AccountKind.resp && v['resp_plan'] == 'family'),
      Field('make', 'Make', FieldType.text, visible: vehicle),
      Field('model', 'Model', FieldType.text, visible: vehicle),
      Field('model_year', 'Model year', FieldType.whole,
          min: 1950, max: 2100, visible: vehicle),
      if (loans.length < 2) ...[
        Field('loan_balance_cents', 'Loan balance owed on it', FieldType.money,
            why:
                'Kept as a debt of its own, so it is counted once. Leave blank if paid off.',
            visible: vehicle),
        Field('loan_payment_cents', 'Monthly loan payment', FieldType.money,
            visible: vehicle),
        Field('loan_rate_bps', 'Loan interest rate', FieldType.decimal,
            suffix: '%', max: 10000, visible: vehicle),
        Field('loan_maturity', 'Loan paid off by', FieldType.date,
            visible: vehicle),
      ],
      Field('contribution_cents', 'Regular contribution', FieldType.money,
          empty: 0,
          why: 'Leave blank if you are not adding money regularly.',
          visible: (v) =>
              !debt(v) && of(v) != AccountKind.property && !vehicle(v)),
      Field('contribution_frequency', 'How often', FieldType.choice,
          required: true,
          empty: 'monthly',
          options: _allFrequencies.where((f) => f.$1 != 'custom').toList(),
          visible: (v) => (v['contribution_cents'] as int? ?? 0) > 0),
      Field('via_payroll', 'Taken from the paycheque', FieldType.toggle,
          empty: 0,
          why:
              'Group plans taken from pay lower take-home pay and tax at source.',
          visible: (v) => of(v) == AccountKind.rrsp),
      Field('payroll_income_id', 'Comes off which pay', FieldType.choice,
          options: workPays,
          why: 'It then rises and falls with that job alone. Leave it blank '
              'if it is split across the pay as a whole.',
          visible: (v) =>
              workPays.length > 1 &&
              of(v) == AccountKind.rrsp &&
              (v['via_payroll'] as int? ?? 0) == 1),
      Field('room_cents', 'Available contribution room', FieldType.money,
          why:
              'From your CRA account. Leave blank if unknown; room is never assumed.',
          visible: (v) => of(v).isRegistered && of(v) != AccountKind.resp),
      if (data.openAccounts.any((a) => a.kind.isCashLike))
        Field('funding_account_id', 'Contributions come from',
            FieldType.choice,
            options: [
              for (final a in data.openAccounts)
                if (a.kind.isCashLike) (a.id as Object, a.name),
            ],
            visible: (v) => of(v).isInvestment),
      Field('expected_grant_cents', 'Grant you expect a year (optional)',
          FieldType.money,
          why: 'Leave blank to use the estimate.',
          visible: (v) => of(v) == AccountKind.resp),
      Field('grant_received_cents', 'Education grants received so far',
          FieldType.money,
          why: 'Used to apply the \$7,200 lifetime limit.',
          visible: (v) => of(v) == AccountKind.resp),
      Field('return_bps', 'Assumed yearly return', FieldType.decimal,
          suffix: '%',
          why: 'For projections only. 5% is used and labelled if blank.',
          allowNegative: true,
          min: -5000,
          max: 5000,
          visible: invest),
      Field('fee_bps', 'Yearly fees', FieldType.decimal,
          suffix: '%',
          empty: 0,
          example: '0.25',
          max: 1000,
          visible: invest),
      Field('holding', 'What it holds', FieldType.choice,
          why:
              'XEQT is assumed for retirement projections if not set. It is all shares, so not for money needed soon.',
          options: const [
            ('xeqt', 'XEQT (100% equity)'),
            ('balanced', 'Balanced fund (about 60% equity)'),
            ('fixed', 'Bonds or GICs'),
            ('cash', 'Cash or high-interest savings'),
          ],
          visible: invest),
      Field('rate_bps', 'Interest rate', FieldType.decimal,
          suffix: '%',
          why: 'Decides how urgent repayment is.',
          max: 10000,
          visible: (v) => debt(v) && of(v) != AccountKind.mortgage),
      Field('min_payment_cents', 'Minimum monthly payment', FieldType.money,
          why: 'Used when no recurring bill covers it.',
          visible: (v) => debt(v) && of(v) != AccountKind.mortgage),
      if (assets.isNotEmpty)
        Field('secured_by_id', 'Secured against', FieldType.choice,
            options: assets,
            why:
                'The home or vehicle this debt is for. Used to show its equity.',
            visible: (v) => _securable.contains(of(v))),
      Field('maturity_date', 'Paid off or matures by', FieldType.date,
          visible: (v) => debt(v) && of(v) != AccountKind.creditCard),
      if (data.earners.isNotEmpty)
        Field('salary_member_id', 'Pay is deposited here for (optional)',
            FieldType.choice,
            options: [for (final m in data.earners) (m.id as Object, m.name)],
            why:
                'One account per earner. Choosing someone already set to another account moves it here. Other deposits are not counted as pay.',
            visible: (v) => of(v) == AccountKind.chequing),
      if (data.incomes.any((i) => i.type.isWork))
        Field('salary_income_id', 'Which job (optional)', FieldType.choice,
            options: [
              for (final i in data.incomes)
                if (i.type.isWork)
                  (
                    i.id as Object,
                    '${data.member(i.memberId)?.name ?? ''}: ${i.label}'
                  ),
            ],
            visible: (v) =>
                of(v) == AccountKind.chequing && v['salary_member_id'] != null),
      Field('allocation', 'Investment mix notes (optional)', FieldType.text,
          example: '60% stocks, 40% bonds', visible: invest),
      Field('opened_on', 'Date opened (optional)', FieldType.date,
          visible: (v) => of(v).isRegistered),
      const Field('notes', 'Notes (optional)', FieldType.text),
    ],
  );
  if (values == null || !context.mounted) return null;

  final row = Map<String, Object?>.of(values);
  final joint = (row.remove('joint_owner_ids') as List? ?? const []).cast<int>();
  final children =
      (row.remove('beneficiary_ids') as List? ?? const []).cast<int>();
  final loanBalance = row.remove('loan_balance_cents') as int?;
  final loanPayment = row.remove('loan_payment_cents') as int?;
  final loanRate = row.remove('loan_rate_bps') as int?;
  final loanMaturity = row.remove('loan_maturity') as String?;
  // The balance box edits today's balance by shifting the opening figure.
  if (account != null) {
    final wanted = row.remove('balance_now') as int? ?? 0;
    row['id'] = account.id;
    row['opening_cents'] =
        account.openingCents + wanted - data.balanceOf(account);
  } else {
    row['as_of'] = isoDate(store.today);
  }

  int? id;
  await trySave(context, () async {
    id = await store.save('accounts', row);
    await store.setJointOwners(id!, joint);
    await store.setBeneficiaries(id!, children);
    if (of(row) != AccountKind.vehicle || loans.length > 1) return;
    final terms = <String, Object?>{
      'min_payment_cents': loanPayment,
      'rate_bps': loanRate,
      'maturity_date': loanMaturity,
    };
    if (loan != null) {
      await store.save('accounts', {
        'id': loan.id,
        ...terms,
        if (loanBalance != null)
          'opening_cents':
              loan.openingCents + loanBalance - data.balanceOf(loan),
      });
    } else if (loanBalance != null && loanBalance > 0) {
      await store.save('accounts', {
        ...terms,
        'name': '${row['name']} loan',
        'kind': AccountKind.loan.name,
        'owner_id': row['owner_id'],
        'opening_cents': loanBalance,
        'as_of': isoDate(store.today),
        'secured_by_id': id,
      });
    }
  });

  // A mortgage is a balance and a set of terms, and they belong together.
  // Taking the balance here and leaving the rate, amortization and payment
  // to another screen is what led to the same mortgage being entered twice,
  // so the terms follow straight on from the balance.
  if (id != null &&
      of(row) == AccountKind.mortgage &&
      context.mounted &&
      store.data.mortgages.every((m) => m.accountId != id)) {
    final saved = store.data.account(id!);
    if (saved != null) await editMortgage(context, saved);
  }
  return id;
}

Future<void> updateBalance(BuildContext context, Account account) async {
  final store = AppScope.store(context);
  final values = await showRecordForm(
    context,
    title: 'Update ${account.name}',
    initial: {'balance': store.data.balanceOf(account)},
    fields: const [
      Field('balance', 'Balance today (or amount owed)', FieldType.money,
          required: true,
          allowNegative: true,
          why: 'The difference is recorded with today\'s date.'),
    ],
  );
  if (values == null || !context.mounted) return;
  await trySave(
      context, () => store.setBalance(account, values['balance']! as int));
}

Future<void> deleteAccount(BuildContext context, Account account) {
  final data = AppScope.store(context).data;
  return deleteRecord(context, 'accounts', account.id, account.name,
      consequence: data.mortgages.any((m) => m.accountId == account.id)
          ? 'Its mortgage details are deleted too.'
          : '');
}

Future<int?> editRecurring(BuildContext context,
    {Recurring? payment,
    String? category,
    String? name,
    int? assetId,
    bool income = false}) {
  final store = AppScope.store(context);
  final accounts = [
    for (final a in store.data.openAccounts) (a.id as Object, a.name),
  ];
  final debts = [
    for (final a in store.data.openAccounts)
      if (a.kind.isLiability) (a.id as Object, a.name),
  ];
  final assets = [
    for (final a in store.data.openAccounts)
      if (a.kind == AccountKind.property || a.kind == AccountKind.vehicle)
        (a.id as Object, a.name),
  ];
  final people = [
    for (final m in store.data.members) (m.id as Object, m.name),
  ];
  return _edit(
    context,
    table: 'recurring',
    title: payment == null
        ? (income ? 'Add recurring income' : 'Add a recurring payment')
        : 'Edit ${payment.name}',
    existing: payment?.row,
    extra: {'confirm_each': payment == null ? 1 : (payment.trackFrom != null ? 1 : 0)},
    prepare: (v) {
      final start = v['start_date'] as String?;
      final pay = v['payment_date'] as String?;
      final today = isoDate(store.today);
      final next = start ?? (pay != null && pay.compareTo(today) >= 0 ? pay : today);
      final out = Map<String, Object?>.of(v)..remove('confirm_each');
      if (v['confirm_each'] == 1) {
        out['track_from'] = payment?.row['track_from'] ?? next;
      } else {
        out['track_from'] = null;
      }
      if (payment == null) out['direction'] = income ? 'income' : 'expense';
      return out;
    },
    defaults: {
      'category': category ?? (income ? recurringIncomeTypes.first : recurringCategories.first),
      'name': name ?? category,
      'asset_id': assetId,
      'frequency': 'monthly',
      'every_unit': 'months',
    },
    validate: (v) {
      final start = v['start_date'] as String?;
      final end = v['end_date'] as String?;
      if (start != null && end != null && end.compareTo(start) < 0) {
        return 'The end date is before the start date.';
      }
      return null;
    },
    fields: [
      const Field('name', 'Name', FieldType.text,
          required: true, example: 'Hydro'),
      Field('category', 'Category', FieldType.choice,
          required: true,
          options: [
            for (final c in income
                ? [...recurringIncomeTypes, ...?(payment == null ? null : [payment.category])]
                : [...recurringCategories, ...variableCategories])
              (c, c),
          ]),
      const Field('amount_cents', 'Amount each time', FieldType.money,
          required: true,
          empty: 0,
          why:
              'For card payments, include only what is not already counted as spending.'),
      Field('frequency', 'How often', FieldType.choice,
          required: true, options: _allFrequencies),
      Field('every_n', 'Repeats every', FieldType.whole,
          required: true,
          min: 1,
          max: 1000,
          visible: (v) => v['frequency'] == 'custom'),
      Field('every_unit', 'Unit', FieldType.choice,
          required: true,
          options: [for (final u in IntervalUnit.values) (u.name, u.label)],
          visible: (v) => v['frequency'] == 'custom'),
      const Field('payment_date', 'Next or usual payment date', FieldType.date,
          why: 'Shows what is coming due.'),
      const Field('start_date', 'Start date (optional)', FieldType.date),
      const Field('end_date', 'End date (optional)', FieldType.date,
          why: 'For loans and contracts that finish.'),
      if (accounts.isNotEmpty)
        Field('account_id', income ? 'Paid into' : 'Paid from', FieldType.choice,
            options: accounts),
      if (debts.isNotEmpty)
        Field('debt_account_id', 'Which debt it pays', FieldType.choice,
            options: debts,
            why: 'Stops the same payment being counted twice.',
            visible: (v) =>
                v['category'] == 'Mortgage' ||
                debtPaymentCategories.contains(v['category'])),
      if (assets.isNotEmpty)
        Field('asset_id', 'For which home or vehicle (optional)',
            FieldType.choice,
            options: assets),
      if (people.isNotEmpty)
        Field('member_id', 'Who is responsible', FieldType.choice,
            options: people, why: 'Not set means the household shares it.'),
      const Field('variable', 'The amount changes from bill to bill',
          FieldType.toggle,
          empty: 0),
      const Field('notes', 'Notes (optional)', FieldType.text),
      Field('confirm_each', 'Ask me to confirm each time', FieldType.toggle,
          empty: 0,
          why: income
              ? 'When it is due you confirm what really arrived, and only then is the account credited.'
              : 'When it is due you confirm what you really paid, and only then is the account charged.'),
    ],
  );
}

Future<void> editBudget(BuildContext context, String category) async {
  final store = AppScope.store(context);
  final current = store.data.mainBudget(category);
  final values = await showRecordForm(
    context,
    title: category,
    initial: {
      'monthly_cents': current?.monthlyCents,
      'is_estimate': current == null || current.isEstimate ? 1 : 0,
    },
    fields: [
      Field('monthly_cents', 'About how much a month?', FieldType.money,
          required: true,
          why:
              'Your household\'s typical spending on ${category.toLowerCase()}. No need to record each purchase. The buttons are quick picks, not averages.',
          suggestions: category == 'Groceries'
              ? const [60000, 100000, 140000]
              : const [5000, 15000, 30000]),
      const Field('is_estimate', 'This is an estimate', FieldType.toggle,
          empty: 0),
    ],
  );
  if (values == null || !context.mounted) return;
  await trySave(
      context,
      () => store.setBudget(category, values['monthly_cents']! as int,
          isEstimate: values['is_estimate'] == 1));
}

/// A named estimate, or one person's share, beside the main category figure.
Future<int?> editEstimate(BuildContext context,
    {Budget? budget, String? category}) {
  final data = AppScope.store(context).data;
  final people = [for (final m in data.members) (m.id as Object, m.name)];
  return _edit(
    context,
    table: 'budgets',
    title: budget == null ? 'Add an estimate' : 'Edit ${budget.title}',
    existing: budget?.row,
    defaults: {
      'category': category ?? variableCategories.first,
      'is_estimate': 1,
    },
    fields: [
      Field('category', 'Category', FieldType.choice, required: true, options: [
        for (final c in {
          ...variableCategories,
          if (budget != null) budget.category,
        })
          (c, c),
      ]),
      const Field('name', 'Name (optional)', FieldType.text,
          example: 'School lunches',
          why: 'Tells apart several amounts in one category.'),
      const Field('monthly_cents', 'About how much a month?', FieldType.money,
          required: true, empty: 0),
      if (people.isNotEmpty)
        Field('member_id', 'Who spends it', FieldType.choice,
            options: people, why: 'Not set means the household.'),
      const Field('is_estimate', 'This is an estimate', FieldType.toggle,
          empty: 0),
      const Field('notes', 'Notes (optional)', FieldType.text),
    ],
  );
}

Future<void> editEntry(BuildContext context, {Entry? entry}) async {
  final store = AppScope.store(context);
  if (store.data.accounts.isEmpty) {
    toast(context, 'Add an account first, then record transactions.');
    return;
  }
  final accounts = [
    for (final a in store.data.accounts) (a.id as Object, a.name),
  ];
  final adjustment = entry?.type == 'adjustment';
  final categories = <String>{
    ...variableCategories,
    ...recurringCategories,
    ...incomeCategories,
    if (entry != null) entry.category,
  };
  await _edit(
    context,
    table: 'entries',
    title: entry == null ? 'Record a transaction' : 'Edit transaction',
    existing: entry?.row,
    defaults: {
      'entry_type': 'expense',
      'account_id': accounts.first.$1,
      'category': variableCategories.first,
      'occurred_on': isoDate(store.today),
    },
    validate: (v) {
      final amount = v['amount_cents']! as int;
      if (amount == 0 || (!adjustment && amount < 0)) {
        return 'Enter an amount above zero.';
      }
      if (v['entry_type'] == 'transfer' &&
          (v['destination_account_id'] == null ||
              v['destination_account_id'] == v['account_id'])) {
        return 'Choose a different account to transfer to.';
      }
      return null;
    },
    prepare: (v) => {
      ...v,
      'description': v['description'] ?? v['category'] ?? 'Transaction',
      'category': v['entry_type'] == 'transfer' ? 'Transfer' : v['category'],
    },
    fields: [
      Field('entry_type', 'Type', FieldType.choice, required: true, options: [
        if (adjustment) ('adjustment', 'Balance correction'),
        ('expense', 'Spending'),
        ('income', 'Money in'),
        ('transfer', 'Transfer or debt payment'),
      ]),
      Field('amount_cents', 'Amount', FieldType.money,
          required: true, empty: 0, allowNegative: adjustment),
      Field('account_id', 'Account', FieldType.choice,
          required: true, options: accounts),
      Field('destination_account_id', 'To account', FieldType.choice,
          options: accounts, visible: (v) => v['entry_type'] == 'transfer'),
      Field('category', 'Category', FieldType.choice,
          required: true,
          empty: 'Balance update',
          options: [
            for (final c in {...categories, if (adjustment) 'Balance update'})
              (c, c),
          ],
          visible: (v) => v['entry_type'] != 'transfer'),
      const Field('occurred_on', 'Date', FieldType.date, required: true),
      const Field('description', 'Description (optional)', FieldType.text),
      const Field('notes', 'Notes (optional)', FieldType.text),
    ],
  );
}

/// The category chosen when a goal is about clearing a debt.
const _payoffCategory = 'Debt payoff';

/// Every category that means a debt. The suggested mortgage and debt goals
/// were already filed under their own names, so a goal made either way opens
/// in the form the same way.
const _payoffCategories = {_payoffCategory, 'Mortgage', 'Debt'};

Future<int?> editGoal(BuildContext context,
    {Goal? goal, bool long = false}) async {
  final store = AppScope.store(context);
  final isLong = goal?.longTerm ?? long;
  // The button that opened the form may be gone once the goal is saved.
  final root = Navigator.of(context, rootNavigator: true).context;
  // Debts the household could aim to clear. A goal pointing at one of these
  // is a payoff: it is reached by paying the balance down, not by saving the
  // amount up, so the form asks different questions.
  final debts = [
    for (final a in store.data.openAccounts)
      if (a.kind.isLiability) (a.id as Object, a.name),
  ];
  bool paysOffDebt(DbRow v) =>
      _payoffCategories.contains(v['category'] as String?);
  final id = await _edit(
    context,
    table: 'goals',
    title: goal == null
        ? (isLong ? 'New investment goal' : 'New savings goal')
        : 'Edit ${goal.name}',
    existing: goal?.row,
    defaults: isLong
        ? {
            'category': 'Retirement',
            'frequency': 'monthly',
            'years': 20,
            'compounding': 12,
          }
        : {
            'category': 'Emergency fund',
            'frequency': 'monthly',
            'target_date': isoDate(addMonths(store.today, 12)),
            'priority': 3,
            'can_delay': 1,
          },
    prepare: (v) {
      final row = {...v, 'kind': isLong ? 'long' : 'short'};
      if (!paysOffDebt(v)) return row;
      // A payoff takes its figures from the debt: what was borrowed is the
      // target and what has been repaid is the progress, so neither is typed
      // in and neither can drift from the account.
      final debt = store.data.account(v['linked_account_id'] as int? ?? -1);
      if (debt == null) return row;
      final owing = store.data.balanceOf(debt).abs();
      final original =
          store.data.mortgageFor(debt.id)?.originalCents ?? owing;
      return {
        ...row,
        'target_cents': original,
        'saved_cents': original > owing ? original - owing : 0,
        'saving_account_id': null,
      };
    },
    validate: (v) {
      if (paysOffDebt(v) && v['linked_account_id'] == null) {
        return 'Choose which debt this clears.';
      }
      if (isLong || paysOffDebt(v)) return null;
      if ((v['target_cents'] as int? ?? 0) <= 0) {
        return 'The target must be above zero.';
      }
      return null;
    },
    fields: [
      const Field('name', 'What are you saving for?', FieldType.text,
          required: true, example: 'Summer vacation'),
      Field('category', 'Kind of goal', FieldType.choice,
          required: true,
          options: [
            for (final c in isLong
                ? ['Retirement', "Children's education", 'Long-term wealth']
                : [
                    'Emergency fund',
                    'Vacation',
                    'Car',
                    'Home renovation',
                    'Large purchase',
                    'Other'
                  ])
              (c, c),
            if (debts.isNotEmpty) (_payoffCategory, 'Pay off a debt'),
          ]),
      if (debts.isNotEmpty)
        Field('linked_account_id', 'Which debt', FieldType.choice,
            options: debts,
            why: 'The balance, the payment and the payoff date all come from '
                'the debt itself, so there is nothing to enter twice. Extra '
                'you put against it saves interest rather than earning a '
                'return.',
            visible: paysOffDebt),
      if (!isLong) ...[
        Field('target_cents', 'Target amount', FieldType.money,
            required: true, empty: 0, visible: (v) => !paysOffDebt(v)),
        Field('saved_cents', 'Already saved', FieldType.money,
            empty: 0, visible: (v) => !paysOffDebt(v)),
        Field('target_date', 'Wanted by', FieldType.date,
            required: true,
            why: 'For a debt, the date you would like it cleared by.'),
      ] else ...[
        Field('saved_cents', 'Invested so far', FieldType.money,
            empty: 0, visible: (v) => !paysOffDebt(v)),
        Field('years', 'Years until you need it', FieldType.whole,
            required: true,
            min: 1,
            max: 100,
            visible: (v) => !paysOffDebt(v)),
      ],
      if (!isLong) ...[
        const Field('priority', 'Priority', FieldType.choice,
            required: true,
            empty: 3,
            options: [
              (1, '1 · Highest'),
              (2, '2 · High'),
              (3, '3 · Normal'),
              (4, '4 · Low'),
              (5, '5 · Lowest'),
            ]),
        const Field('essential', 'This is essential', FieldType.toggle,
            empty: 0),
        const Field('can_delay', 'The date can move', FieldType.toggle,
            empty: 0),
        const Field('partial_ok', 'A smaller amount would still help',
            FieldType.toggle,
            empty: 0),
      ],
      Field('frequency', 'How often can you contribute?', FieldType.choice,
          required: true,
          options: [
            ('weekly', 'Weekly'),
            ('biweekly', 'Every two weeks'),
            ('monthly', 'Monthly'),
            if (isLong) ('annual', 'Once a year'),
          ]),
      Field('planned_cents', 'Amount you plan to put in each time',
          FieldType.money,
          why: isLong
              ? 'Drives the projection.'
              : 'Optional. Gives an expected completion date.',
          visible: (v) => !paysOffDebt(v)),
      Field('planned_cents', 'Extra against the debt each time',
          FieldType.money,
          why: 'On top of the regular payment. It shortens the debt and '
              'saves interest; it does not earn a return.',
          visible: paysOffDebt),
      if (store.data.openAccounts.any((a) => !a.kind.isLiability))
        Field('funding_account_id', 'Money comes from (optional)',
            FieldType.choice,
            options: [
              for (final a in store.data.openAccounts)
                if (a.kind.isCashLike) (a.id as Object, a.name),
            ]),
      if (store.data.openAccounts.any((a) => !a.kind.isLiability))
        Field('saving_account_id', 'Money is kept in (optional)',
            FieldType.choice,
            why: 'Confirmed contributions are moved into this account.',
            // A debt is not somewhere money is kept.
            visible: (v) => !paysOffDebt(v),
            options: [
              for (final a in store.data.openAccounts)
                if (!a.kind.isLiability) (a.id as Object, a.name),
            ]),
      const Field('notes', 'Notes (optional)', FieldType.text),
      if (!isLong)
        const Field('interest_bps', 'Interest rate (optional)',
            FieldType.decimal,
            suffix: '%',
            empty: 0,
            why: 'No interest is assumed unless you enter a rate.',
            max: 2000)
      else ...[
        const Field('return_bps', 'Assumed yearly return', FieldType.decimal,
            suffix: '%',
            why: '5% is used and labelled if blank. Returns are not guaranteed.',
            allowNegative: true,
            min: -5000,
            max: 5000),
        const Field('fee_bps', 'Yearly fees', FieldType.decimal,
            suffix: '%', empty: 0, max: 1000),
        const Field('inflation_bps', 'Inflation', FieldType.decimal,
            suffix: '%',
            empty: 0,
            example: '2',
            why: 'Optional. Shows the result in today\'s money.',
            max: 2000),
        const Field('compounding', 'Compounding', FieldType.choice,
            required: true,
            empty: 12,
            options: [(1, 'Yearly'), (2, 'Twice a year'), (4, 'Quarterly'), (12, 'Monthly'), (365, 'Daily')]),
        const Field('at_start', 'Contribute at the start of each period',
            FieldType.toggle,
            empty: 0),
      ],
    ],
  );
  if (goal == null && !isLong && id != null && root.mounted) {
    final saved = store.data.goals.where((g) => g.id == id).firstOrNull;
    if (saved != null) await showAlternatives(root, saved);
  }
  return id;
}

/// Short explanation of one person's take-home figure.
List<Widget> payExplanation(BuildContext context, MemberPay pay) {
  final e = pay.estimate;
  if (e == null) return [const Text('No tax estimate for this income.')];
  final input = e.input;
  return [
    Fact('Gross pay a year', exactMoney(e.grossCents), strong: true),
    Fact('Federal income tax', '- ${exactMoney(e.federalTaxCents)}'),
    Fact('Ontario income tax', '- ${exactMoney(e.ontarioTaxCents)}'),
    if (e.surtaxCents > 0 || e.healthPremiumCents > 0)
      Text(
          '  includes surtax ${exactMoney(e.surtaxCents)} and health premium ${exactMoney(e.healthPremiumCents)}',
          style: context.text.bodySmall),
    Fact('CPP', '- ${exactMoney(e.cppCents)}'),
    if (e.cpp2Cents > 0) Fact('CPP2', '- ${exactMoney(e.cpp2Cents)}'),
    Fact('EI', '- ${exactMoney(e.eiCents)}'),
    if (input.payrollRrspCents > 0)
      Fact('RRSP from pay', '- ${exactMoney(input.payrollRrspCents)}'),
    if (input.pretaxDeductionsCents > 0)
      Fact('Before-tax deductions',
          '- ${exactMoney(input.pretaxDeductionsCents)}'),
    if (input.aftertaxDeductionsCents > 0)
      Fact('After-tax deductions',
          '- ${exactMoney(input.aftertaxDeductionsCents)}'),
    Fact('Estimated take-home a year', exactMoney(e.netCents), strong: true),
    const SizedBox(height: 6),
    Text(
      'Uses ${e.year} CRA figures for an Ontario resident with one employer all year and basic personal amounts only. Taxable income used: ${money(e.taxableCents)}. Your pay stub will differ with other credits or benefits.',
      style: context.text.bodySmall,
    ),
  ];
}

