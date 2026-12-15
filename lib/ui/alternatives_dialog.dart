/// The compact "what else could this amount do" popup for a savings goal.
library;

import 'package:flutter/material.dart';

import '../data/models.dart';
import '../engine/alternatives.dart';
import 'scope.dart';
import 'widgets.dart';

Future<void> showAlternatives(BuildContext context, Goal goal) {
  final store = AppScope.store(context);
  final result =
      compareAlternatives(store.data, goal.targetCents, store.today);
  return showDialog<void>(
    context: context,
    builder: (context) {
      final mortgage = result.mortgage;
      final retirement = result.retirement;
      Widget title(String text) => Padding(
            padding: const EdgeInsets.only(top: 12, bottom: 4),
            child: Text(text, style: context.text.titleSmall),
          );
      return AlertDialog(
        title: Text('Other uses of ${money(goal.targetCents)}'),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                title('Paid once onto the mortgage'),
                if (mortgage == null)
                  Text(result.mortgageMissing!)
                else ...[
                  Fact('Interest saved (estimate)',
                      money(mortgage.interestSavedCents)),
                  Fact('Paid off sooner by',
                      _duration(mortgage.monthsSooner)),
                  Text(
                      '${mortgage.name}${mortgage.appliedCents < goal.targetCents ? ', ${money(mortgage.appliedCents)} clears it' : ''}. Same payment and rate for the rest of the loan. ${mortgage.privilegeNote}',
                      style: context.text.bodySmall),
                ],
                title('Invested once for retirement'),
                if (retirement == null)
                  Text(result.retirementMissing!)
                else ...[
                  Fact('In ${retirement.years} years (estimate)',
                      money(retirement.futureCents)),
                  Fact('In today\'s money', money(retirement.todayCents)),
                  Text(
                      'Until ${retirement.whose} plans to retire, at ${retirement.returnBps / 100}% a year after fees.',
                      style: context.text.bodySmall),
                ],
                const SizedBox(height: 12),
                Text(
                    'Estimates, not guarantees, and not advice to change your goal. Money needed soon should not be put in investments that can fall.',
                    style: context.text.bodySmall),
              ],
            ),
          ),
        ),
        actions: [
          FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close')),
        ],
      );
    },
  );
}

String _duration(int months) {
  if (months <= 0) return 'Less than a month';
  final years = months ~/ 12;
  final rest = months % 12;
  return [
    if (years > 0) '$years ${years == 1 ? 'year' : 'years'}',
    if (rest > 0) '$rest ${rest == 1 ? 'month' : 'months'}',
  ].join(', ');
}
