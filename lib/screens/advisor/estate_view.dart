/// Estate estimate and checklist for one adult.
library;


import 'package:flutter/material.dart';

import '../../data/models.dart';
import '../../engine/estate.dart';
import '../../engine/planning.dart';
import '../../ui/scope.dart';
import '../../ui/widgets.dart';
import 'common.dart';

class EstateView extends StatefulWidget {
  const EstateView(this.p, {super.key});
  final Planning p;

  @override
  State<EstateView> createState() => _EstateViewState();
}

class _EstateViewState extends State<EstateView> {
  int? _memberId;

  @override
  Widget build(BuildContext context) {
    final p = widget.p;
    final adults = p.adults.toList();
    if (adults.isEmpty) {
      return const Panel(
          child: Missing('Add an adult to estimate an estate.'));
    }
    final member = adults.firstWhere((m) => m.id == _memberId,
        orElse: () => adults.first);
    final store = AppScope.store(context);
    final settings = p.data.settings;
    bool flag(String key) => settings[key] == '1';
    int number(String key, int fallback) => p.data.intSetting(key) ?? fallback;
    final gainPct = number('estate_gain_pct', 30);
    final expenses = number('estate_expenses_cents', 1500000);

    Passing passingOf(Account a, {required bool joint}) {
      final saved = settings['estate_pass_${a.id}'];
      for (final v in Passing.values) {
        if (v.name == saved) return v;
      }
      return joint ? Passing.spouse : Passing.estate;
    }

    final assets = <EstateAsset>[];
    final owned = <(Account, int, bool)>[];
    var mortgage = 0;
    var otherDebts = 0;
    Account? biggestProperty;
    for (final a in p.data.openAccounts) {
      final owners = p.data.ownersOf(a);
      if (!owners.any((o) => o.id == member.id)) continue;
      final joint = owners.length > 1;
      final share = p.data.balanceOf(a) ~/ owners.length;
      if (a.kind.isLiability) {
        if (a.kind == AccountKind.mortgage) {
          mortgage += share;
        } else {
          otherDebts += share;
        }
        continue;
      }
      if (share <= 0 || a.kind == AccountKind.resp) continue;
      owned.add((a, share, joint));
      if (a.kind == AccountKind.property &&
          (biggestProperty == null ||
              share > p.data.balanceOf(biggestProperty))) {
        biggestProperty = a;
      }
    }
    final needsBeneficiary = <String>[];
    for (final (a, share, joint) in owned) {
      final passing = passingOf(a, joint: joint);
      final kind = switch (a.kind) {
        AccountKind.rrsp ||
        AccountKind.rrif ||
        AccountKind.fhsa =>
          EstateAssetKind.rrsp,
        AccountKind.tfsa => EstateAssetKind.tfsa,
        AccountKind.investment => EstateAssetKind.nonRegistered,
        AccountKind.property => a.id == biggestProperty?.id
            ? EstateAssetKind.home
            : EstateAssetKind.otherProperty,
        AccountKind.chequing ||
        AccountKind.savings ||
        AccountKind.cash =>
          EstateAssetKind.cash,
        _ => EstateAssetKind.other,
      };
      final hasGain = kind == EstateAssetKind.nonRegistered ||
          kind == EstateAssetKind.otherProperty;
      assets.add(EstateAsset(
        label: a.name,
        kind: kind,
        valueCents: share,
        passing: passing,
        gainCents: hasGain ? share * gainPct ~/ 100 : 0,
      ));
      if ((kind == EstateAssetKind.rrsp || kind == EstateAssetKind.tfsa) &&
          passing == Passing.estate) {
        needsBeneficiary.add(a.name);
      }
    }
    final spouseNames = [
      for (final m in p.data.members)
        if (m.id != member.id && m.role != MemberRole.dependant)
          m.name.trim().toLowerCase(),
    ];
    final noBeneficiaryPolicies = <String>[];
    for (final pol in p.data.policies) {
      if (pol.memberId != member.id ||
          pol.kind != 'life' ||
          pol.expiredOn(p.today)) {
        continue;
      }
      final named = pol.beneficiary.trim();
      if (named.isEmpty) noBeneficiaryPolicies.add(pol.title);
      assets.add(EstateAsset(
        label: pol.title,
        kind: EstateAssetKind.lifeInsurance,
        valueCents: pol.coverageCents,
        passing: named.isEmpty
            ? Passing.estate
            : spouseNames.contains(named.toLowerCase())
                ? Passing.spouse
                : Passing.otherDirect,
      ));
    }

    final result = estimateEstate(EstateInput(
      year: p.year,
      assets: assets,
      mortgageOnHomeCents: mortgage,
      otherDebtsCents: otherDebts,
      finalExpensesCents: expenses,
    ));
    final hasDependants =
        p.data.members.any((m) => m.role == MemberRole.dependant);
    final checklist = estateChecklist(
      hasWill: flag('estate_will'),
      hasPowerOfAttorneyProperty: flag('estate_poa_property'),
      hasPowerOfAttorneyPersonalCare: flag('estate_poa_care'),
      hasDependants: hasDependants,
      hasGuardianNamed: flag('estate_guardian'),
      registeredWithoutBeneficiary: needsBeneficiary,
      policiesWithoutBeneficiary: noBeneficiaryPolicies,
      liquidityShortfallCents: result.liquidityShortfallCents,
    );

    Widget toggle(String key, String label) => SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(label),
          value: flag(key),
          onChanged: (v) => store.setSetting(key, v ? '1' : '0'),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (adults.length > 1) ...[
          Wrap(spacing: 8, children: [
            for (final m in adults)
              ChoiceChip(
                label: Text(m.name),
                selected: m.id == member.id,
                onSelected: (_) => setState(() => _memberId = m.id),
              ),
          ]),
          gap,
        ],
        ResponsiveGrid(minWidth: 230, maxColumns: 4, children: [
          StatCard(
              label: 'Everything ${member.name} owns',
              value: money(result.grossCents),
              detail: 'Joint accounts are split evenly'),
          StatCard(
              label: 'Tax caused by death',
              value: money(result.incomeTaxCents),
              detail: 'Final return: RRSP/RRIF and half of gains'),
          StatCard(
              label: 'Probate (Ontario)',
              value: money(result.probateCents),
              detail: 'On ${money(result.probateValueCents)} through the will'),
          StatCard(
              label: 'Left for heirs',
              value: money(result.netToHeirsCents),
              detail: result.liquidityShortfallCents > 0
                  ? 'Cash short by ${money(result.liquidityShortfallCents)}'
                  : 'Cash covers tax and costs'),
        ]),
        gap,
        Panel(
          title: 'From everything owned to what heirs receive',
          child: Column(children: [
            for (final (label, amount) in result.lines)
              Fact(label, money(amount), strong: label == 'Left for heirs'),
          ]),
        ),
        gap,
        Panel(
          title: 'Where each asset goes',
          note:
              'Name a beneficiary on RRSPs, TFSAs and insurance to keep them out of probate. Leaving RRSP or investments to a spouse defers tax.',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final (a, share, joint) in owned)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(
                      child: Text('${a.name} · ${money(share)}'
                          '${joint ? ' (joint share)' : ''}')),
                  DropdownButton<Passing>(
                    value: passingOf(a, joint: joint),
                    items: [
                      for (final v in Passing.values)
                        DropdownMenuItem(value: v, child: Text(v.label)),
                    ],
                    onChanged: (v) => store.setSetting(
                        'estate_pass_${a.id}', v?.name),
                  ),
                ]),
              ),
            if (owned.isEmpty) const Text('No accounts are recorded for this person.'),
            const SizedBox(height: 8),
            Text('Unrealised gain on investments and other property',
                style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final pct in const [0, 15, 30, 50, 70])
                ChoiceChip(
                  label: Text('$pct%'),
                  selected: pct == gainPct,
                  onSelected: (_) =>
                      store.setSetting('estate_gain_pct', '$pct'),
                ),
            ]),
            const SizedBox(height: 8),
            Text('Funeral, legal and executor costs',
                style: Theme.of(context).textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(spacing: 8, children: [
              for (final dollars in const [10000, 15000, 25000, 40000])
                ChoiceChip(
                  label: Text(money(dollars * 100)),
                  selected: dollars * 100 == expenses,
                  onSelected: (_) => store.setSetting(
                      'estate_expenses_cents', '${dollars * 100}'),
                ),
            ]),
          ]),
        ),
        gap,
        Panel(
          title: 'Documents and decisions',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            toggle('estate_will', 'I have a current will'),
            toggle('estate_poa_property', 'I have a power of attorney for property'),
            toggle('estate_poa_care', 'I have a power of attorney for personal care'),
            if (hasDependants)
              toggle('estate_guardian', 'My will names a guardian for the children'),
          ]),
        ),
        gap,
        Panel(
          title: 'Checklist',
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final item in checklist)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                  item.status == ChecklistStatus.ok
                      ? Icons.check_circle_outline
                      : Icons.error_outline,
                  color: item.status == ChecklistStatus.ok
                      ? Theme.of(context).colorScheme.primary
                      : Theme.of(context).colorScheme.error,
                ),
                title: Text(item.title),
                subtitle: Text(item.detail),
              ),
          ]),
        ),
        const SizedBox(height: 8),
        Text(
            'Planning estimate for Ontario, not legal or tax advice. It assumes the principal residence exemption, no other credits and that '
            'investments are sold at death. Ask a lawyer about your will and an accountant about the final return.',
            style: Theme.of(context).textTheme.bodySmall),
      ],
    );
  }
}
