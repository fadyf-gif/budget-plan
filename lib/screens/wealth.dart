import 'package:flutter/material.dart';

import '../core/dates.dart';
import '../core/iterable.dart';
import '../data/models.dart';
import '../engine/household.dart';
import '../engine/registered.dart';
import '../engine/tax_tables.dart';
import '../ui/adviser_editors.dart';
import '../ui/breakdown.dart';
import '../ui/contribution_tracker.dart';
import '../ui/editors.dart';
import '../ui/scope.dart';
import '../ui/widgets.dart';

class WealthPage extends StatefulWidget {
  const WealthPage({super.key});

  @override
  State<WealthPage> createState() => _WealthPageState();
}

class _WealthPageState extends State<WealthPage> {
  bool _archived = false;
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final visible = data.accounts
        .where((a) =>
            (_archived || !a.archived) &&
            matches(_search, [
              a.name,
              a.kind.label,
              a.make,
              a.model,
              a.notes,
              for (final m in data.ownersOf(a)) m.name,
            ]))
        .toList();
    final table = TaxTable.forYear(store.today.year);
    Widget group(String title, bool Function(AccountKind) match, String empty,
        AccountKind kind) {
      final list = visible.where((a) => match(a.kind)).toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(2, 14, 2, 8),
            child: Row(children: [
              Expanded(
                  child: Text(title,
                      style: context.text.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700))),
              TextButton.icon(
                onPressed: () => editAccount(context, kind: kind),
                icon: const Icon(Icons.add),
                label: const Text('Add'),
              ),
            ]),
          ),
          if (list.isEmpty)
            Panel(
                child: Missing(
                    _search.isEmpty ? empty : 'Nothing matches that search.')),
          ResponsiveGrid(
            minWidth: 360,
            children: [for (final a in list) AccountCard(a)],
          ),
        ],
      );
    }

    return PageBody(
      title: 'Wealth',
      subtitle: 'Accounts, registered savings, property and debts',
      actions: [
        FilledButton.icon(
          onPressed: () => editAccount(context),
          icon: const Icon(Icons.add),
          label: const Text('Add account or debt'),
        ),
      ],
      children: [
        ResponsiveGrid(
          minWidth: 165,
          maxColumns: 4,
          children: [
            StatCard(label: 'Assets', value: money(data.assetsCents())),
            StatCard(label: 'Debts', value: money(data.liabilitiesCents())),
            StatCard(label: 'Net worth', value: money(data.netWorthCents())),
            StatCard(
                label: 'Registered savings',
                value: money(data.registeredCents)),
          ],
        ),
        if (data.openAccounts.isNotEmpty) ...[
          const SizedBox(height: 12),
          const NetWorthBreakdownPanel(),
        ],
        if (data.accounts.length > 1) ...[
          const SizedBox(height: 8),
          SearchBox(onChanged: (v) => setState(() => _search = v)),
        ],
        group(
            'Registered savings',
            (k) => k.isRegistered,
            'Add RRSP, TFSA, RESP or FHSA accounts for each person. ${table.year} limits: TFSA ${money(table.tfsaLimit)}, RRSP up to ${money(table.rrspLimit)} (your own room may differ).',
            AccountKind.tfsa),
        group(
            'Other assets',
            (k) => !k.isRegistered && !k.isLiability,
            'Add chequing, savings, investments and property.',
            AccountKind.chequing),
        group('Debts', (k) => k.isLiability,
            'Add your mortgage balance, loans and cards.', AccountKind.creditCard),
        if (data.accounts.any((a) => a.archived))
          SwitchListTile(
            title: const Text('Show archived accounts'),
            value: _archived,
            onChanged: (v) => setState(() => _archived = v),
          ),
      ],
    );
  }
}

class AccountCard extends StatelessWidget {
  const AccountCard(this.account, {super.key});
  final Account account;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final a = account;
    final balance = data.balanceOf(a);
    final owners = data.ownersOf(a);
    final children = a.kind == AccountKind.resp
        ? data.beneficiariesOf(a)
        : const <Member>[];
    final secured = data.account(a.securedById);
    final physical =
        a.kind == AccountKind.property || a.kind == AccountKind.vehicle;
    final described = [
      if (a.modelYear != null) '${a.modelYear}',
      a.make,
      a.model,
    ].where((s) => s.isNotEmpty).join(' ');
    return Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          RecordTile(
            title: a.name,
            tags: [
              a.kind.label,
              if (a.archived) 'Archived',
              if (a.salaryMemberId != null)
                'Pay: ${data.member(a.salaryMemberId)?.name ?? ''}',
            ],
            subtitle: [
              if (described.isNotEmpty) described,
              if (owners.isNotEmpty)
                '${owners.length == 1 ? 'Owner' : 'Owners'}: ${owners.map((m) => m.name).join(', ')}',
              if (children.isNotEmpty)
                'For: ${children.map((m) => m.name).join(', ')}',
              if (a.familyPlan) 'Family plan',
              if (secured != null) 'Secured on ${secured.name}',
              if (a.maturityDate != null)
                'Matures ${niceDate(a.maturityDate!)}',
              if (a.allocation.isNotEmpty) a.allocation,
              if (a.notes.isNotEmpty) a.notes,
            ].join(' · '),
            amount: '${a.kind.isLiability ? 'Owed ' : ''}${exactMoney(balance)}',
            onEdit: () => editAccount(context, account: a),
            onDelete: () => deleteAccount(context, a),
            menu: {
              'Update balance': () => updateBalance(context, a),
              a.archived ? 'Restore' : 'Archive': () => trySave(context, () async {
                    await store.save('accounts',
                        {'id': a.id, 'archived': a.archived ? 0 : 1});
                  }),
              'History': () => showHistory(context, 'accounts', a.id, a.name),
            },
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: () => updateBalance(context, a),
              child: const Text('Update balance'),
            ),
          ),
          if (a.kind.isInvestment && !a.archived) ..._investment(context),
          if (physical && !a.archived) ..._asset(context),
        ],
      ),
    );
  }

  List<Widget> _asset(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final a = account;
    final home = a.kind == AccountKind.property;
    final holding = data.assetSummary(a, store.today);
    final unlinked = home ? data.unlinkedMortgages : const <Account>[];
    return [
      const Divider(),
      Fact(home ? 'Market value' : 'Value today', money(holding.valueCents)),
      for (final d in holding.debts) ...[
        Fact('Owed: ${d.name}', money(data.balanceOf(d))),
        ..._terms(context, d),
      ],
      if (holding.debts.isNotEmpty)
        Fact('Payments a month', exactMoney(holding.monthlyPaymentCents)),
      Fact(home ? 'Home equity' : 'Vehicle equity',
          money(holding.equityCents),
          strong: true),
      if (holding.debts.isNotEmpty && holding.valueCents > 0)
        Fact('Borrowed against its value',
            '${(holding.owedCents * 100 / holding.valueCents).round()}%'),
      if (holding.expenses.isNotEmpty) ...[
        const SizedBox(height: 6),
        for (final o in holding.expenses)
          Fact(o.name, '${exactMoney(o.annualCents ~/ 12)} a month'),
        Fact('Running costs a month',
            exactMoney(holding.monthlyExpenseCents),
            strong: true),
      ],
      Wrap(spacing: 8, children: [
        if (holding.debts.isEmpty)
          TextButton(
            onPressed: () => editAccount(context,
                kind: home ? AccountKind.mortgage : AccountKind.loan,
                securedById: a.id),
            child: Text(home ? 'Add mortgage' : 'Add loan'),
          ),
        for (final m in unlinked)
          TextButton(
            onPressed: () => trySave(
                context,
                () => store.save(
                    'accounts', {'id': m.id, 'secured_by_id': a.id})),
            child: Text('Link ${m.name} to this home'),
          ),
        TextButton(
          onPressed: () => editRecurring(context,
              category: home ? 'Property tax' : 'Insurance',
              name: '',
              assetId: a.id),
          child: const Text('Add running cost'),
        ),
      ]),
    ];
  }

  /// Rate, renewal and payment details of one loan on a home or vehicle.
  List<Widget> _terms(BuildContext context, Account debt) {
    final data = AppScope.store(context).data;
    final profile =
        data.mortgages.where((m) => m.accountId == debt.id).firstOrNull;
    final rate = profile?.rateBps ?? debt.rateBps;
    return [
      if (rate != null) Fact('Interest rate', '${rate / 100}%'),
      if (profile?.renewalDate != null)
        Fact('Renewal date', niceDate(profile!.renewalDate!)),
      if (debt.maturityDate != null)
        Fact('Paid off by', niceDate(debt.maturityDate!)),
      if (debt.kind == AccountKind.mortgage)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            onPressed: () => editMortgage(context, debt),
            child: Text(profile == null
                ? 'Add rate, payment and renewal'
                : 'Mortgage details'),
          ),
        ),
    ];
  }

  List<Widget> _investment(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final a = account;
    final year = store.today.year;
    final owner = data.member(a.ownerId);
    final pay = owner != null && data.earners.any((m) => m.id == owner.id)
        ? data.payFor(owner, year)
        : null;
    final (_, horizon) = data.horizonFor(a, year);
    final projection = data.projectAccount(a, store.today);
    final rate = (a.returnBps ?? defaultReturnBps) / 100;
    final yearly = a.annualContributionCents;

    // A person's estimated saving is split between their accounts of a kind.
    int share(int totalSaving, int totalContribution) => totalContribution == 0
        ? 0
        : (totalSaving * yearly / totalContribution).round();

    final notes = <String>[];
    final facts = <Widget>[Fact('Contributions a year', money(yearly))];

    if (a.kind == AccountKind.rrsp || a.kind == AccountKind.fhsa) {
      final rrsp = a.kind == AccountKind.rrsp;
      if (pay?.estimate == null) {
        notes.add(
            'Set an owner with a complete Ontario income to estimate the tax deduction.');
      } else {
        facts.add(Fact('Estimated tax deduction', money(yearly)));
        facts.add(Fact(
            'Estimated tax savings',
            money(rrsp
                ? share(pay!.rrspSavingsCents,
                    pay.payrollRrspCents + pay.personalRrspCents)
                : share(pay!.fhsaSavingsCents, pay.fhsaCents))));
        notes.add(
            'Savings depend on your marginal rate and room; they are not an automatic refund.');
      }
    }
    if (a.kind == AccountKind.tfsa) {
      notes.add('TFSA contributions are not tax deductible. Growth is tax free.');
    }
    if (a.roomCents != null) {
      facts.add(Fact('Contribution room you entered', money(a.roomCents!)));
      if (yearly > a.roomCents!) {
        notes.add(
            'Planned contributions exceed that room by ${money(yearly - a.roomCents!)}.');
      }
    } else if (a.kind != AccountKind.resp && a.kind.isRegistered) {
      notes.add('Contribution room not supplied, so it is not checked.');
    }
    if (a.kind == AccountKind.fhsa && yearly > fhsaAnnualLimit && a.roomCents == null) {
      notes.add('The usual FHSA annual limit is ${money(fhsaAnnualLimit)}.');
    }
    if (a.kind == AccountKind.resp) {
      final grant = data.grantFor(a, year);
      facts.add(Fact('Estimated education grant this year',
          grant.cents == null ? 'Not enough information' : money(grant.cents!)));
      notes.add(grant.note);
    }

    facts.add(Fact(
        a.kind == AccountKind.tfsa
            ? 'Projected tax-free value'
            : 'Projected value',
        money(projection.futureValueCents),
        strong: true));
    notes.add(
        'Projection $horizon at $rate% a year${a.returnBps == null ? ' (assumed; edit the account to change it)' : ''}${a.feeBps > 0 ? ', less ${a.feeBps / 100}% fees' : ''}. Not guaranteed.');

    return [
      const Divider(),
      ...facts,
      const SizedBox(height: 6),
      for (final n in notes) Text(n, style: context.text.bodySmall),
      ContributionTracker(account: a),
    ];
  }
}
