import 'package:flutter/material.dart';

import '../../engine/planning.dart';
import '../../ui/adviser_editors.dart';
import '../../ui/scope.dart';
import '../../ui/widgets.dart';
import 'commitments.dart';
import 'actions_view.dart';
import 'estate_view.dart';
import 'overview.dart';
import 'risk_view.dart';
import 'tax_plan_view.dart';
import 'tax.dart';

enum AdvisorView {
  summary('Summary'),
  actions('Actions'),
  plan('Monthly plan'),
  next('Next dollar'),
  whatIf('What if'),
  retirement('Retirement'),
  education('Education'),
  mortgage('Mortgage'),
  tax('RRSP and TFSA'),
  protection('Protection'),
  estate('Estate'),
  investing('Investment risk'),
  taxPlan('Tax planning'),
  sources('Sources');

  const AdvisorView(this.label);
  final String label;
}

class AdvisorPage extends StatefulWidget {
  const AdvisorPage({super.key});

  @override
  State<AdvisorPage> createState() => _AdvisorPageState();
}

class _AdvisorPageState extends State<AdvisorPage> {
  AdvisorView _view = AdvisorView.summary;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final p = Planning.of(store.data, store.today);
    return PageBody(
      title: 'Financial Advisor',
      subtitle:
          'Educational planning from your own records. It is not licensed advice and nothing is guaranteed.',
      actions: [
        OutlinedButton.icon(
          onPressed: () => editAssumptions(context),
          icon: const Icon(Icons.tune),
          label: const Text('Planning answers'),
        ),
      ],
      children: [
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final v in AdvisorView.values)
            ChoiceChip(
              label: Text(v.label),
              selected: v == _view,
              onSelected: (_) => setState(() => _view = v),
            ),
        ]),
        const SizedBox(height: 16),
        KeyedSubtree(
          key: ValueKey(_view),
          child: switch (_view) {
            AdvisorView.summary => SummaryView(p),
            AdvisorView.actions => ActionsView(p),
            AdvisorView.plan => PlanView(p),
            AdvisorView.next => NextDollarView(p),
            AdvisorView.whatIf => ScenarioView(p),
            AdvisorView.retirement => RetirementView(p),
            AdvisorView.education => EducationView(p),
            AdvisorView.mortgage => MortgageSection(p),
            AdvisorView.tax => TaxView(p),
            AdvisorView.protection => ProtectionView(p),
            AdvisorView.estate => EstateView(p),
            AdvisorView.investing => InvestmentRiskView(p),
            AdvisorView.taxPlan => TaxPlanView(p),
            AdvisorView.sources => const SourcesView(),
          },
        ),
      ],
    );
  }
}
