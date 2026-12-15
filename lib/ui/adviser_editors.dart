/// Forms for the facts only the Financial Advisor needs.
library;

import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/iterable.dart';
import '../data/models.dart';
import '../core/money.dart';
import '../engine/payroll.dart';
import '../engine/registered_room.dart';
import '../engine/schedule.dart';
import 'editors.dart';
import 'forms.dart';
import 'scope.dart';
import 'widgets.dart';

Future<void> _saveForm(
  BuildContext context, {
  required String table,
  required String title,
  required List<Field> fields,
  DbRow? existing,
  DbRow defaults = const {},
  DbRow extra = const {},
  String? intro,
  String? Function(DbRow values)? validate,
}) async {
  final store = AppScope.store(context);
  final values = await showRecordForm(context,
      title: title,
      fields: fields,
      initial: existing ?? defaults,
      intro: intro,
      validate: validate);
  if (values == null || !context.mounted) return;
  await trySave(
      context,
      () => store.save(table, {
            if (existing != null) 'id': existing['id'],
            ...values,
            ...extra,
          }));
}

Future<void> editMortgage(BuildContext context, Account account) {
  final current = AppScope.store(context)
      .data
      .mortgages
      .where((m) => m.accountId == account.id)
      .firstOrNull;
  return _saveForm(
    context,
    table: 'mortgages',
    title: 'Mortgage details',
    existing: current?.row,
    defaults: {'rate_type': 'fixed', 'frequency': 'monthly'},
    extra: {'account_id': account.id},
    intro:
        'Copy these from your latest mortgage statement. The balance owing is kept on the ${account.name} record.',
    fields: const [
      Field('rate_bps', 'Interest rate', FieldType.decimal,
          suffix: '%', required: true, max: 3000, example: '4.89'),
      Field('rate_type', 'Rate type', FieldType.choice,
          required: true,
          why: 'Fixed rates are compounded half-yearly by law.',
          options: [('fixed', 'Fixed'), ('variable', 'Variable')]),
      Field('remaining_months', 'Months left in the amortization',
          FieldType.whole,
          required: true, min: 1, max: 480, example: '276'),
      Field('frequency', 'Payment frequency', FieldType.choice,
          required: true,
          options: [
            ('monthly', 'Monthly'),
            ('semimonthly', 'Twice a month'),
            ('biweekly', 'Every two weeks'),
            ('acceleratedBiweekly', 'Accelerated every two weeks'),
            ('weekly', 'Weekly'),
            ('acceleratedWeekly', 'Accelerated weekly'),
          ]),
      Field('payment_cents', 'Regular payment', FieldType.money,
          why: 'Calculated if left blank. Exclude property tax.'),
      Field('renewal_date', 'Term renewal date', FieldType.date),
      Field('original_cents', 'Original amount borrowed', FieldType.money),
      Field('original_months', 'Original amortization in months',
          FieldType.whole, min: 1, max: 480),
      Field('lump_privilege_bps', 'Yearly lump-sum privilege',
          FieldType.decimal,
          suffix: '%',
          why: 'Share of the original amount you may prepay each year.',
          max: 10000),
      Field('increase_privilege_bps', 'Payment increase privilege',
          FieldType.decimal,
          suffix: '%', max: 20000),
      Field('extra_cents', 'Extra you add to each payment', FieldType.money,
          empty: 0),
      Field('lump_cents', 'Yearly lump-sum prepayment', FieldType.money,
          empty: 0),
      Field('insurance_cents', 'Default insurance premium (if any)',
          FieldType.money),
      Field('penalty_cents', 'Penalty quoted to break the mortgage',
          FieldType.money),
    ],
  );
}

Future<void> editTaxPosition(BuildContext from, Member member) async {
  // The reminder that opened this disappears once saved, so dialogs that
  // follow need a context that stays.
  final context = Navigator.of(from, rootNavigator: true).context;
  final store = AppScope.store(context);
  final data = store.data;
  final year = store.today.year;
  final current = data.position(member.id, year);
  final carried = carriedInto(data.position(member.id, year - 1),
      recordedCents: data.rrspRecorded(member.id, year - 1));
  final values = await showRecordForm(
    context,
    title: '${member.name}: RRSP and TFSA, $year',
    initial: current?.row ??
        {if (carried != null) 'rrsp_undeducted_cents': carried},
    intro:
        'RRSP figures are on the latest Notice of Assessment. TFSA room is in CRA My Account. Leave anything unknown blank.',
    fields: const [
      Field('rrsp_limit_cents', 'RRSP deduction limit for this year',
          FieldType.money),
      Field('rrsp_contributed_cents', 'RRSP contributed so far this year',
          FieldType.money,
          empty: 0, why: 'Including contributions taken from pay.'),
      Field('rrsp_undeducted_cents', 'Earlier contributions not yet deducted',
          FieldType.money,
          empty: 0),
      Field('rrsp_claim_cents', 'Amount you plan to deduct this year',
          FieldType.money,
          why: 'Deductions can be saved for a later year.'),
      Field('pension_adjustment_cents', 'Pension adjustment (T4 box 52)',
          FieldType.money),
      Field('next_income_cents', 'Expected income next year', FieldType.money,
          why: 'Helps decide whether to deduct now or later.'),
      Field('tfsa_room_cents', 'TFSA room on January 1 (CRA figure)',
          FieldType.money,
          allowNegative: true),
      Field('tfsa_history_complete',
          'My TFSA contributions and withdrawals here are complete',
          FieldType.toggle,
          empty: 0,
          why:
              'Only needed without a CRA figure. Assumes you lived in Canada every year since 18.'),
    ],
  );
  if (values == null || !context.mounted) return;
  final saved = await trySave(
      context,
      () => store.save('tax_positions', {
            if (current != null) 'id': current.id,
            ...values,
            'member_id': member.id,
            'year': year,
            'confirmed_on': isoDate(store.today),
          }));
  if (saved && context.mounted) await _reviewYear(context, member);
}

/// Shows what the new figures mean and asks before the plan follows them.
Future<void> _reviewYear(BuildContext context, Member member) async {
  final store = AppScope.store(context);
  final data = store.data;
  final year = store.today.year;
  final record = data.position(member.id, year);
  final position = rrspPosition(record,
      recordedCents: data.rrspRecorded(member.id, year));
  final tfsa = tfsaRoom(
      year: year,
      moves: data.tfsaMoves.where((x) => x.memberId == member.id),
      positions: data.positions.where((x) => x.memberId == member.id),
      birthYear: member.birthYear);
  if (position == null && tfsa.roomCents == null) return;
  final input = data.payFor(member, year).input;
  final lines = <String>[
    if (position != null) ...[
      'RRSP room left: ${formatMoney(position.roomCents)}. Contributions use room even when the deduction waits.',
      'Deduction planned: ${formatMoney(position.claimCents)}; carried forward: ${formatMoney(position.carryForwardCents)}.',
      if (input != null && position.claimCents > 0)
        'Estimated tax saved by deducting it now: ${formatMoney(rrspSaving(input, position.claimCents, year))} (about ${marginalRateBps(input, year) / 100}% on the next dollar).',
      if (input != null &&
          position.claimCents > 0 &&
          record?.nextIncomeCents != null)
        'Waiting until ${year + 1}: about ${formatMoney(rrspSaving(PayInput(employmentCents: record!.nextIncomeCents!), position.claimCents, year + 1))}.',
    ],
    if (tfsa.roomCents != null)
      'TFSA room left: ${formatMoney(tfsa.roomCents!)}.',
  ];
  final apply = await confirm(context,
      title: 'Update the $year plan with these figures?',
      message:
          '${lines.join('\n\n')}\n\nUpdating sets the room on ${member.name}\'s RRSP and TFSA accounts, which warns when planned saving exceeds it.',
      action: 'Update plan');
  if (!apply || !context.mounted) return;
  await trySave(context, () async {
    for (final a in data.openAccounts.where((a) => a.ownerId == member.id)) {
      final room = a.kind == AccountKind.rrsp
          ? position?.roomCents
          : a.kind == AccountKind.tfsa
              ? tfsa.roomCents
              : null;
      if (room != null) {
        await store.save(
            'accounts', {'id': a.id, 'room_cents': room < 0 ? 0 : room});
      }
    }
    if (record != null && position != null) {
      await store.save('tax_positions',
          {'id': record.id, 'rrsp_claim_cents': position.claimCents});
    }
  });
}

/// What was actually deducted on a past year's return.
Future<void> editDeducted(BuildContext from, Member member, int year) async {
  // The reminder that opened this disappears once saved, so dialogs that
  // follow need a context that stays.
  final context = Navigator.of(from, rootNavigator: true).context;
  final store = AppScope.store(context);
  final current = store.data.position(member.id, year);
  final values = await showRecordForm(
    context,
    title: '${member.name}: $year RRSP deduction',
    initial: current?.row ?? const {},
    intro: 'From the $year tax return or Notice of Assessment.',
    fields: const [
      Field('rrsp_deducted_cents', 'RRSP deduction claimed', FieldType.money,
          required: true, empty: 0),
    ],
  );
  if (values == null || !context.mounted) return;
  await trySave(
      context,
      () => store.save('tax_positions', {
            if (current != null) 'id': current.id,
            ...values,
            'member_id': member.id,
            'year': year,
          }));
  if (!context.mounted) return;
  // Carry the rest into this year's figures when they are already entered.
  final now = store.data.position(member.id, store.today.year);
  final carried = carriedInto(store.data.position(member.id, year),
      recordedCents: store.data.rrspRecorded(member.id, year));
  if (now != null &&
      year == store.today.year - 1 &&
      carried != null &&
      carried != now.rrspUndeductedCents &&
      await confirm(context,
          title: 'Update the carry-forward?',
          message:
              'This year shows ${formatMoney(now.rrspUndeductedCents)} not yet deducted. From last year it works out to ${formatMoney(carried)}.',
          action: 'Update') &&
      context.mounted) {
    await trySave(
        context,
        () => store.save('tax_positions',
            {'id': now.id, 'rrsp_undeducted_cents': carried}));
  }
}

Future<void> editRrspMove(BuildContext context, Member member,
    [RrspMove? move]) async {
  final store = AppScope.store(context);
  final accounts = [
    for (final a in store.data.openAccounts)
      if (a.kind == AccountKind.rrsp && a.ownerId == member.id)
        (a.id as Object, a.name),
  ];
  await _saveForm(
    context,
    table: 'rrsp_moves',
    title: '${member.name}: RRSP contribution',
    existing: move?.row,
    defaults: {'occurred_on': isoDate(store.today)},
    extra: {'member_id': member.id},
    validate: (v) => (v['amount_cents'] as int? ?? 0) <= 0
        ? 'Enter an amount above zero.'
        : null,
    fields: [
      const Field('amount_cents', 'Amount', FieldType.money,
          required: true, empty: 0),
      const Field('occurred_on', 'Date', FieldType.date, required: true),
      if (accounts.isNotEmpty)
        Field('account_id', 'Account (optional)', FieldType.choice,
            options: accounts),
      const Field('notes', 'Notes (optional)', FieldType.text),
    ],
  );
}

Future<void> editTfsaMove(BuildContext context, Member member,
        [TfsaMove? move]) =>
    _saveForm(
      context,
      table: 'tfsa_moves',
      title: '${member.name}: TFSA transaction',
      existing: move?.row,
      defaults: {
        'kind': 'contribution',
        'occurred_on': isoDate(AppScope.store(context).today),
      },
      extra: {'member_id': member.id},
      validate: (v) => (v['amount_cents'] as int? ?? 0) <= 0
          ? 'Enter an amount above zero.'
          : null,
      fields: const [
        Field('kind', 'Type', FieldType.choice, required: true, options: [
          ('contribution', 'Contribution'),
          ('withdrawal', 'Withdrawal'),
        ]),
        Field('amount_cents', 'Amount', FieldType.money,
            required: true, empty: 0),
        Field('occurred_on', 'Date', FieldType.date, required: true),
      ],
    );

Future<void> editRespYear(BuildContext context, Member child,
    {RespYear? record, int? year}) {
  final data = AppScope.store(context).data;
  final now = AppScope.store(context).today.year;
  final start = child.birthYear ?? now - 17;
  final existing = record ??
      data.respYears
          .where((r) => r.memberId == child.id && r.year == (year ?? now))
          .firstOrNull;
  return _saveForm(
    context,
    table: 'resp_years',
    title: '${child.name}: RESP history',
    existing: existing?.row,
    defaults: {'year': year ?? now},
    extra: {'member_id': child.id},
    intro:
        'From your RESP statements. Enter zero for a year you know had no contribution.',
    validate: (v) {
      final y = v['year']! as int;
      final clash = data.respYears.any((r) =>
          r.memberId == child.id && r.year == y && r.id != existing?.id);
      return clash ? 'That year is already entered. Edit it instead.' : null;
    },
    fields: [
      Field('year', 'Calendar year', FieldType.whole,
          required: true, min: start, max: now),
      const Field('contribution_cents', 'Your contributions that year',
          FieldType.money,
          required: true, empty: 0),
      const Field('basic_cents', 'Basic grant paid (optional)',
          FieldType.money,
          why: 'Estimated at 20% if blank.'),
      const Field('additional_cents', 'Additional grant paid',
          FieldType.money,
          empty: 0),
      const Field('clb_cents', 'Canada Learning Bond paid', FieldType.money,
          empty: 0),
      const Field('withdrawal_cents', 'Withdrawn for the child that year',
          FieldType.money,
          empty: 0),
    ],
  );
}

/// Any insurance policy. The premium counts as spending; the coverage is
/// protection and never an asset.
Future<void> editPolicy(BuildContext context,
    {Member? member, Policy? policy, String kind = 'life'}) {
  final data = AppScope.store(context).data;
  final people = [for (final m in data.members) (m.id as Object, m.name)];
  final accounts = [
    for (final a in data.openAccounts)
      if (a.kind.isCashLike || a.kind == AccountKind.creditCard)
        (a.id as Object, a.name),
  ];
  final assets = [
    for (final a in data.openAccounts)
      if (a.kind == AccountKind.property || a.kind == AccountKind.vehicle)
        (a.id as Object, a.name),
  ];
  final bills = [
    for (final r in data.recurring)
      if (!r.archived && r.category == 'Insurance') (r.id as Object, r.name),
  ];
  bool personal(DbRow v) =>
      const {'life', 'disability', 'critical'}.contains(v['kind']);
  return _saveForm(
    context,
    table: 'policies',
    title: policy == null ? 'Add an insurance policy' : 'Edit ${policy.title}',
    existing: policy?.row,
    defaults: {
      'kind': kind,
      'member_id': member?.id,
      'frequency': 'monthly',
    },
    validate: (v) => personal(v) && v['member_id'] == null
        ? 'Choose who is insured.'
        : null,
    fields: [
      Field('kind', 'Type', FieldType.choice,
          required: true,
          options: [for (final k in PolicyKind.values) (k.name, k.label)]),
      const Field('label', 'Name (optional)', FieldType.text,
          example: 'Term life through work'),
      if (people.isNotEmpty)
        Field('member_id', 'Insured person', FieldType.choice,
            options: people, why: 'Not set for home or car cover.'),
      const Field('coverage_cents', 'Coverage amount', FieldType.money,
          empty: 0,
          why:
              'For disability, the monthly benefit. Coverage is not counted as money you have.'),
      const Field('premium_cents', 'Premium each time', FieldType.money,
          empty: 0),
      Field('frequency', 'How often the premium is paid', FieldType.choice,
          required: true,
          empty: 'monthly',
          options: [
            for (final f in Frequency.values)
              if (f != Frequency.custom) (f.name, f.label),
          ]),
      if (bills.isNotEmpty)
        Field('recurring_id', 'Already entered as a bill', FieldType.choice,
            options: bills,
            why: 'Choose the bill so the premium is counted once.'),
      if (accounts.isNotEmpty)
        Field('account_id', 'Paid from', FieldType.choice, options: accounts),
      if (assets.isNotEmpty)
        Field('asset_id', 'What is insured', FieldType.choice,
            options: assets,
            visible: (v) => v['kind'] == 'home' || v['kind'] == 'auto'),
      const Field('renewal_date', 'Renewal date', FieldType.date),
      const Field('expiry_date', 'Expiry date', FieldType.date,
          why: 'Leave blank for cover that does not end.'),
      Field('beneficiary', 'Beneficiary', FieldType.text, visible: personal),
      const Field('notes', 'Notes (optional)', FieldType.text),
    ],
  );
}

/// Retirement and pension facts for one adult, and study plans for a child.
Future<void> editAdviserProfile(BuildContext context, Member member) {
  final child = member.role == MemberRole.dependant;
  return _saveForm(
    context,
    table: 'members',
    title: child ? '${member.name}: education plans' : '${member.name}: retirement',
    existing: member.row,
    fields: child
        ? const [
            Field('birth_date', 'Date of birth', FieldType.date),
            Field('has_sin', 'Has a Social Insurance Number', FieldType.toggle,
                empty: 0,
                why:
                    'An RESP grant needs one. The number itself is not stored.'),
            Field('edu_start_year', 'Expected start of studies (year)',
                FieldType.whole,
                min: 2000, max: 2100, why: 'Age 18 is assumed if blank.'),
            Field('edu_cost_cents', 'Yearly cost in today\'s dollars',
                FieldType.money,
                why: 'Your own estimate. No cost is assumed.'),
            Field('edu_years', 'Years of study', FieldType.whole,
                min: 1, max: 10, example: '4'),
          ]
        : const [
            Field('birth_date', 'Date of birth', FieldType.date),
            Field('retirement_age', 'Planned retirement age', FieldType.whole,
                min: 30, max: 90, why: '65 is assumed if blank.'),
            Field('cpp_monthly_cents', 'CPP estimate at 65, a month',
                FieldType.money,
                why:
                    'From My Service Canada Account. CPP is left out if blank.'),
            Field('cpp_start_age', 'Age to start CPP', FieldType.whole,
                min: 60, max: 70),
            Field('oas_years', 'Years in Canada after 18, by the OAS start',
                FieldType.whole,
                min: 0, max: 60, why: '40 gives a full pension.'),
            Field('oas_start_age', 'Age to start OAS', FieldType.whole,
                min: 65, max: 70),
            Field('pension_annual_cents',
                'Workplace pension a year, in today\'s dollars',
                FieldType.money),
            Field('match_pct_bps', 'Employer matches up to this share of pay',
                FieldType.decimal,
                suffix: '%', empty: 0, max: 5000),
            Field('match_rate_bps', 'Employer adds this much per dollar',
                FieldType.decimal,
                suffix: '%',
                empty: 0,
                example: '100 for dollar for dollar',
                max: 30000),
          ],
  );
}

class _Setting {
  const _Setting(this.key, this.field);
  final String key;
  final Field field;
}

const _assumptions = [
  _Setting(
      'family_net_income_cents',
      Field('family_net_income_cents', 'Family net income (tax return)',
          FieldType.money,
          why:
              'Line 23600 of both partners. Sets additional grant and Learning Bond eligibility.')),
  _Setting(
      'retirement_spending_cents',
      Field('retirement_spending_cents',
          'Monthly spending wanted in retirement', FieldType.money,
          why:
              'After tax, in today\'s dollars, without a mortgage. Estimated from today if blank.')),
  _Setting(
      'risk_reaction',
      Field('risk_reaction', 'If your investments fell 30%, you would',
          FieldType.choice,
          options: [
            ('sell', 'Sell to stop the loss'),
            ('worry', 'Worry and pause investing'),
            ('hold', 'Hold and wait'),
            ('buy', 'Keep buying'),
          ])),
  _Setting(
      'emergency_months',
      Field('emergency_months', 'Emergency savings target in months',
          FieldType.whole,
          min: 1, max: 24, why: 'A suggestion is used if blank.')),
  _Setting(
      'surplus_preference',
      Field('surplus_preference', 'Money left over should go to',
          FieldType.choice,
          options: [
            ('mortgage', 'The mortgage'),
            ('split', 'Half mortgage, half investing'),
            ('invest', 'Investing'),
          ])),
  _Setting(
      'plan_to_age',
      Field('plan_to_age', 'Plan retirement money to age', FieldType.whole,
          min: 75, max: 110, why: '95 is used if blank.')),
  _Setting(
      'refund_emergency_pct',
      Field('refund_emergency_pct', 'Tax refund to emergency savings',
          FieldType.whole,
          suffix: '%', min: 0, max: 100)),
  _Setting(
      'refund_goal_pct',
      Field('refund_goal_pct', 'Tax refund to another goal', FieldType.whole,
          suffix: '%',
          min: 0,
          max: 100,
          why: 'The rest goes to the TFSA, within its room.')),
];

/// Household-wide answers. Blank means "use the stated default".
Future<void> editAssumptions(BuildContext context) async {
  final store = AppScope.store(context);
  final settings = store.data.settings;
  Object? current(String key) {
    final text = settings[key];
    if (text == null) return null;
    if (key == 'risk_reaction' || key == 'surplus_preference') return text;
    return int.tryParse(text);
  }

  final values = await showRecordForm(
    context,
    title: 'Planning answers',
    initial: {for (final s in _assumptions) s.key: current(s.key)},
    fields: [for (final s in _assumptions) s.field],
    validate: (v) => (v['refund_emergency_pct'] as int? ?? 0) +
                (v['refund_goal_pct'] as int? ?? 0) >
            100
        ? 'The refund shares add up to more than 100%.'
        : null,
  );
  if (values == null || !context.mounted) return;
  await trySave(context, () async {
    for (final s in _assumptions) {
      final value = values[s.key]?.toString();
      if (value != settings[s.key]) {
        await store.setSetting(s.key, value);
      }
    }
  });
}
