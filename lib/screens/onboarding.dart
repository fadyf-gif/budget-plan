import 'package:flutter/material.dart';

import '../data/models.dart';
import '../engine/goal_suggestions.dart';
import '../engine/mortgage.dart';
import '../engine/planning.dart';
import '../ui/adviser_editors.dart';
import '../ui/editors.dart';
import '../ui/scope.dart';
import '../ui/widgets.dart';
import '../ui/suggested_goals.dart';
import 'goals.dart';
import 'household.dart';
import 'settings.dart';
import 'spending.dart';
import 'wealth.dart';

class _Step {
  const _Step(this.title, this.why, this.build);
  final String title;
  final String why;
  final List<Widget> Function(BuildContext context) build;
}

/// Guided setup. Every answer is saved as it is given, so it can be skipped,
/// left and resumed, and nothing is asked twice.
class Onboarding extends StatefulWidget {
  const Onboarding({super.key});

  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  int _index = 0;

  late final List<_Step> _steps = [
    _Step('Your household',
        'A few short questions build your overview. Skip anything and add it later.',
        _welcome),
    _Step('Who is in it?',
        'Add each person, and say who earns an income and who depends on someone.',
        _members),
    _Step('Income',
        'Pay is used to estimate tax, CPP, EI and take-home pay for each earner.',
        _income),
    _Step('Savings and debts',
        'Balances give you net worth; contributions shape your cash flow.',
        _accounts),
    _Step('Your home',
        'Housing is usually the largest cost. Only questions that apply are shown.',
        _housing),
    _Step('Regular bills', 'These repeat, so you only enter them once.', _bills),
    _Step('Everyday spending',
        'Rough monthly amounts are enough. No need to record every purchase.',
        (_) => const [EverydayEstimates()]),
    _Step('Planning ahead',
        'These shape the Financial Advisor. Every one can be skipped.',
        _planning),
    _Step('Goals',
        'Goals are proposed from what you entered. Accept, change, postpone or remove each one.',
        _goals),
    _Step('Review',
        'Check what the planner knows. Anything missing can be added later from the same screens.',
        _review),
  ];

  bool _restored = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_restored) return;
    _restored = true;
    // Resume where the household left off.
    final saved = int.tryParse(
        AppScope.store(context).data.settings['onboarding_step'] ?? '');
    if (saved != null && saved >= 0 && saved < _steps.length) _index = saved;
  }

  void _go(int index) {
    setState(() => _index = index);
    AppScope.store(context).setSetting('onboarding_step', '$index');
  }

  List<Widget> _review(BuildContext context) {
    final store = AppScope.store(context);
    final p = Planning(store.data, store.today);
    final data = store.data;
    final adults = data.members.where((m) => m.role != MemberRole.dependant);
    final decided = {
      for (final g in data.allGoals)
        if (g.suggestionKey != null &&
            (g.suggestionState == 'active' || g.suggestionState == 'dismissed'))
          g.suggestionKey
    };
    final openProposals =
        suggestGoals(p).where((s) => !decided.contains(s.key)).toList();
    final lines = <String>[
      '${data.members.length} ${data.members.length == 1 ? 'person' : 'people'}: ${adults.length} ${adults.length == 1 ? 'adult' : 'adults'}, ${data.members.length - adults.length} dependant ${data.members.length - adults.length == 1 ? 'child' : 'children'}.',
      '${data.incomes.length} ${data.incomes.length == 1 ? 'income' : 'incomes'}, ${data.openAccounts.length} ${data.openAccounts.length == 1 ? 'account' : 'accounts'} and debts, ${data.recurring.length} regular ${data.recurring.length == 1 ? 'bill' : 'bills'}.',
      '${p.mortgages.length} ${p.mortgages.length == 1 ? 'mortgage' : 'mortgages'}.',
      '${data.goals.length} active ${data.goals.length == 1 ? 'goal' : 'goals'}, ${openProposals.length} suggested ${openProposals.length == 1 ? 'goal' : 'goals'} waiting for your decision.',
    ];
    return [
      Panel(
        title: 'What the planner has',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final l in lines) Text('• $l')],
        ),
      ),
      const SizedBox(height: 12),
      Panel(
        title: p.missing.isEmpty ? 'Nothing important is missing' : 'Still missing',
        note: 'Nothing here is guessed. Figures that need it are left out or marked until you add it. You can edit any of this later without starting again.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [for (final m in p.missing) Text('• $m')],
        ),
      ),
    ];
  }

  /// Only the questions that apply to this household.
  List<Widget> _planning(BuildContext context) {
    final data = AppScope.store(context).data;
    final children =
        data.members.where((m) => m.role == MemberRole.dependant).toList();
    final adults =
        data.members.where((m) => m.role != MemberRole.dependant).toList();
    final mortgages = data.openAccounts
        .where((a) => a.kind == AccountKind.mortgage)
        .toList();
    Widget buttons(String title, String why, List<(String, VoidCallback)> all) =>
        Panel(
          title: title,
          note: why,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(spacing: 8, runSpacing: 8, children: [
              for (final (label, open) in all)
                OutlinedButton(onPressed: open, child: Text(label)),
            ]),
          ),
        );
    return [
      buttons(
          'Your priorities',
          'Retirement spending, comfort with risk and, with children, family income.',
          [('Answer planning questions', () => editAssumptions(context))]),
      if (adults.isNotEmpty) ...[
        const SizedBox(height: 12),
        buttons(
            'Retirement and pensions',
            'CPP estimate, workplace pension and employer matching change the projection.',
            [for (final m in adults) (m.name, () => editAdviserProfile(context, m))]),
        const SizedBox(height: 12),
        buttons(
            'RRSP and TFSA room',
            'From your Notice of Assessment. Needed before any contribution is suggested.',
            [for (final m in adults) (m.name, () => editTaxPosition(context, m))]),
      ],
      if (children.isNotEmpty) ...[
        const SizedBox(height: 12),
        buttons(
            'Children\'s education',
            'RESP history decides how much grant can still be collected.',
            [for (final m in children) (m.name, () => editRespYear(context, m))]),
      ],
      if (mortgages.isNotEmpty) ...[
        const SizedBox(height: 12),
        buttons('Mortgage', 'Rate, amortization and renewal date.',
            [for (final a in mortgages) (a.name, () => editMortgage(context, a))]),
      ],
    ];
  }

  List<Widget> _welcome(BuildContext context) {
    final data = AppScope.store(context).data;
    final named = data.settings['household_name'];
    return [
      Panel(
        title: 'What should we call your household?',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (named != null) Text(named, style: context.text.headlineSmall),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => renameHousehold(context),
              child: Text(named == null ? 'Name it' : 'Change'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Panel(
        title: 'Already have a backup?',
        child: Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton(
            onPressed: () => restoreFromFile(context),
            child: const Text('Restore from file'),
          ),
        ),
      ),
    ];
  }

  List<Widget> _members(BuildContext context) {
    final data = AppScope.store(context).data;
    return [
      Panel(
        child: Column(
          children: [
            if (data.members.isEmpty)
              const Missing('No one added yet.'),
            for (final m in data.members)
              RecordTile(
                title: m.name,
                tags: [m.role.label],
                subtitle:
                    m.birthYear == null ? null : 'Born ${m.birthYear}',
                onEdit: () => editMember(context, member: m),
                onDelete: () => deleteRecord(context, 'members', m.id, m.name,
                    consequence: 'Their income is deleted too.'),
              ),
            Wrap(spacing: 8, runSpacing: 8, children: [
              FilledButton.icon(
                onPressed: () => editMember(context),
                icon: const Icon(Icons.add),
                label: const Text('Income earner'),
              ),
              OutlinedButton.icon(
                onPressed: () =>
                    editMember(context, role: MemberRole.dependant),
                icon: const Icon(Icons.add),
                label: const Text('Financial dependant'),
              ),
            ]),
          ],
        ),
      ),
    ];
  }

  List<Widget> _income(BuildContext context) {
    final store = AppScope.store(context);
    final earners = store.data.earners;
    return [
      if (earners.isEmpty)
        const Panel(
            child: Missing(
                'No income earners yet. Go back and add one, or skip this.')),
      ResponsiveGrid(
        minWidth: 420,
        maxColumns: 2,
        children: [for (final m in earners) MemberCard(m, store.today.year)],
      ),
    ];
  }

  List<Widget> _accounts(BuildContext context) {
    final data = AppScope.store(context).data;
    return [
      Panel(
        note: 'Add what you have: chequing, savings, RRSP, TFSA, RESP, FHSA, your home, mortgage and loans.',
        child: Align(
          alignment: Alignment.centerLeft,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final k in [
              AccountKind.chequing,
              AccountKind.tfsa,
              AccountKind.rrsp,
              AccountKind.resp,
              AccountKind.fhsa,
              AccountKind.property,
              AccountKind.mortgage,
              AccountKind.creditCard,
            ])
              ActionChip(
                avatar: const Icon(Icons.add, size: 18),
                label: Text(k.label),
                onPressed: () => editAccount(context, kind: k),
              ),
          ]),
        ),
      ),
      const SizedBox(height: 12),
      ResponsiveGrid(children: [for (final a in data.accounts) AccountCard(a)]),
    ];
  }

  List<Widget> _housing(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final answer = data.settings['housing'];
    final wanted = switch (answer) {
      'rent' => ['Rent', 'Utilities', 'Insurance'],
      'mortgage' => ['Mortgage', 'Property tax', 'Utilities', 'Insurance'],
      'own' => ['Property tax', 'Utilities', 'Insurance'],
      'other' => ['Utilities'],
      _ => const <String>[],
    };
    // A mortgage already recorded carries its own payment, so asking for it
    // again as a bill would be the same thing entered twice.
    final mortgageAccounts = data.openAccounts
        .where((a) => a.kind == AccountKind.mortgage)
        .toList();
    final asked = [
      for (final c in wanted)
        if (!(c == 'Mortgage' && mortgageAccounts.isNotEmpty)) c,
    ];
    final shown = data.recurring.where((r) => wanted.contains(r.category));
    return [
      Panel(
        title: 'Do you rent or own?',
        child: Align(
          alignment: Alignment.centerLeft,
          child: Wrap(spacing: 8, runSpacing: 8, children: [
            for (final (key, label) in const [
              ('rent', 'We rent'),
              ('mortgage', 'We own, with a mortgage'),
              ('own', 'We own, no mortgage'),
              ('other', 'Something else'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: answer == key,
                onSelected: (_) => store.setSetting('housing', key),
              ),
          ]),
        ),
      ),
      if (answer == 'mortgage') ...[
        const SizedBox(height: 12),
        _mortgagePanel(context, mortgageAccounts),
      ],
      if (asked.isNotEmpty) ...[
        const SizedBox(height: 12),
        _categoryPicker(context, asked),
        for (final r in shown) RecurringTile(r),
      ],
    ];
  }

  /// The mortgage, entered once: balance and terms together, with the
  /// payment read back from them rather than asked for a second time.
  Widget _mortgagePanel(BuildContext context, List<Account> accounts) {
    final store = AppScope.store(context);
    final data = store.data;
    if (accounts.isEmpty) {
      return Panel(
        title: 'Your mortgage',
        note: 'Add it once, with the balance and the terms together. The '
            'payment, the interest and the payoff date all come from it, so '
            'you will not be asked for them again.',
        child: Align(
          alignment: Alignment.centerLeft,
          child: FilledButton.icon(
            onPressed: () =>
                editAccount(context, kind: AccountKind.mortgage),
            icon: const Icon(Icons.add),
            label: const Text('Add the mortgage'),
          ),
        ),
      );
    }
    return Panel(
      title: accounts.length == 1 ? 'Your mortgage' : 'Your mortgages',
      note: 'Taken from the mortgage itself, so it is recorded in one place.',
      child: Column(children: [
        for (final a in accounts)
          Builder(builder: (context) {
            final terms = data.mortgageFor(a.id);
            final owing = data.balanceOf(a).abs();
            return ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(a.name),
              subtitle: Text(terms == null
                  ? '${money(owing)} owing. The rate and amortization are '
                      'still needed before the payment can be worked out.'
                  : '${money(owing)} owing at ${terms.rateBps / 100}%. '
                      'Payment ${money(annualMortgagePayment(terms, owing) ~/ 12)} '
                      'a month.'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => editMortgage(context, a),
            );
          }),
      ]),
    );
  }

  Widget _categoryPicker(BuildContext context, List<String> categories) {
    final data = AppScope.store(context).data;
    return Panel(
      note: 'Tap what applies and enter the amount. Tap a kind again to add '
          'another — two car payments and three policies are each recorded '
          'separately, not added together.',
      child: Align(
        alignment: Alignment.centerLeft,
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in categories)
            Builder(builder: (context) {
              final recorded =
                  data.recurring.where((r) => r.category == c).length;
              return ActionChip(
                avatar: Icon(recorded == 0 ? Icons.add : Icons.add_circle,
                    size: 18),
                // Always starts a new one. Changing one already recorded is
                // done by tapping it in the list underneath, so nothing is
                // overwritten by accident.
                label: Text(recorded == 0 ? c : '$c ($recorded)'),
                onPressed: () => editRecurring(context, category: c),
              );
            }),
        ]),
      ),
    );
  }

  List<Widget> _bills(BuildContext context) {
    final data = AppScope.store(context).data;
    const housing = {'Mortgage', 'Rent', 'Property tax'};
    return [
      _categoryPicker(context,
          recurringCategories.where((c) => !housing.contains(c)).toList()),
      const SizedBox(height: 12),
      for (final r in data.recurring) RecurringTile(r),
    ];
  }

  List<Widget> _goals(BuildContext context) {
    final data = AppScope.store(context).data;
    return [
      const SuggestedGoalsPanel(),
      const SizedBox(height: 12),
      Panel(
        child: Wrap(spacing: 8, runSpacing: 8, children: [
          FilledButton.icon(
            onPressed: () => editGoal(context),
            icon: const Icon(Icons.add),
            label: const Text('Savings goal'),
          ),
          OutlinedButton.icon(
            onPressed: () => editGoal(context, long: true),
            icon: const Icon(Icons.add),
            label: const Text('Investment goal'),
          ),
        ]),
      ),
      const SizedBox(height: 12),
      ResponsiveGrid(children: [
        for (final g in data.goals)
          g.longTerm ? InvestmentGoalCard(g) : SavingsGoalCard(g),
      ]),
    ];
  }

  Future<void> _finish() async {
    final store = AppScope.store(context);
    await store.syncSuggestedGoals();
    await store.setSetting('onboarded', '1');
  }

  @override
  Widget build(BuildContext context) {
    // Depend on the store so lists refresh after each save.
    AppScope.store(context);
    final step = _steps[_index];
    final last = _index == _steps.length - 1;
    return Scaffold(
      appBar: AppBar(
        // The wording stays exactly as it was; only its weight changes.
        title: Text('Step ${_index + 1} of ${_steps.length}',
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
                letterSpacing: 1.1,
                color: Theme.of(context).colorScheme.onSurface)),
        actions: [
          TextButton(onPressed: _finish, child: const Text('Finish later')),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(4),
          child: LinearProgressIndicator(
              value: (_index + 1) / _steps.length, minHeight: 3),
        ),
      ),
      body: SafeArea(
        child: PageBody(
          key: ValueKey(_index),
          title: step.title,
          subtitle: step.why,
          children: step.build(context),
        ),
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surface,
          border: Border(top: BorderSide(color: context.colors.hairline)),
        ),
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Row(
              children: [
                if (_index > 0)
                  OutlinedButton(
                      onPressed: () => _go(_index - 1),
                      child: const Text('Back')),
                const Spacer(),
                if (!last)
                  TextButton(
                      onPressed: () => _go(_index + 1),
                      child: const Text('Skip')),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: last ? _finish : () => _go(_index + 1),
                  child: Text(last ? 'See my overview' : 'Next'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
