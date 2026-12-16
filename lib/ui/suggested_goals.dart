import 'package:flutter/material.dart';

import '../data/models.dart';
import '../engine/goal_suggestions.dart';
import '../engine/planning.dart';
import 'editors.dart';
import 'scope.dart';
import 'widgets.dart';

/// Goals proposed from the household's records. Nothing counts in a plan
/// until it is accepted, and every goal can be edited, postponed, dismissed
/// or moved up or down.
class SuggestedGoalsPanel extends StatefulWidget {
  const SuggestedGoalsPanel({super.key});

  @override
  State<SuggestedGoalsPanel> createState() => _SuggestedGoalsPanelState();
}

class _SuggestedGoalsPanelState extends State<SuggestedGoalsPanel> {
  bool _synced = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_synced) return;
    _synced = true;
    final store = AppScope.store(context);
    // After the first frame, so records are not changed while building.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) store.syncSuggestedGoals();
    });
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final data = store.data;
    final live = suggestGoals(Planning(data, store.today));
    final rows = {
      for (final g in data.allGoals)
        if (g.suggestionKey != null) g.suggestionKey!: g
    };
    // Open suggestions: not yet decided, or postponed.
    final open = <(GoalSuggestion, Goal?)>[
      for (final s in live)
        if (rows[s.key] == null ||
            rows[s.key]!.suggestionState == 'suggested' ||
            rows[s.key]!.suggestionState == 'postponed')
          (s, rows[s.key]),
    ]..sort((a, b) => (a.$2?.priority ?? a.$1.priority)
        .compareTo(b.$2?.priority ?? b.$1.priority));
    final dismissed = [
      for (final s in live)
        if (rows[s.key]?.suggestionState == 'dismissed') (s, rows[s.key]!),
    ];
    if (open.isEmpty && dismissed.isEmpty) return const SizedBox.shrink();

    Future<void> move(GoalSuggestion s, Goal? g, int by) async {
      final id = g?.id ?? await store.adoptSuggestion(s, 'suggested');
      final current = (g?.priority ?? s.priority) + by;
      await store.save('goals', {'id': id, 'priority': current.clamp(1, 5)});
    }

    return Panel(
      title: 'Suggested goals',
      note:
          'Proposed from what you have entered. They count in your plan only once you accept them, and you can change, postpone or remove any of them. Priority 1 is most important; it is a starting point, not a rule.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (s, g) in open)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(g?.name ?? s.name,
                          style: context.text.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    Chip(
                      label: Text(g?.suggestionState == 'postponed'
                          ? 'Postponed'
                          : 'Priority ${g?.priority ?? s.priority}'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ]),
                  Text(
                      'Target ${money(g?.targetCents ?? s.targetCents)}, saved ${money(g?.savedCents ?? s.savedCents)}'
                      '${(g?.plannedCents ?? s.plannedMonthlyCents ?? 0) > 0 ? ', planned ${money(g?.plannedCents ?? s.plannedMonthlyCents!)} a month' : ''}',
                      style: context.text.bodyMedium),
                  const SizedBox(height: 2),
                  Text(s.notes, style: context.text.bodySmall),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    FilledButton(
                        onPressed: () => store.adoptSuggestion(s, 'active'),
                        child: const Text('Accept')),
                    OutlinedButton(
                        onPressed: () async {
                          final id = g?.id ??
                              await store.adoptSuggestion(s, 'suggested');
                          if (!context.mounted) return;
                          final goal = store.data.allGoals
                              .firstWhere((x) => x.id == id);
                          await editGoal(context, goal: goal);
                        },
                        child: const Text('Edit')),
                    OutlinedButton(
                        onPressed: () => store.adoptSuggestion(
                            s,
                            g?.suggestionState == 'postponed'
                                ? 'suggested'
                                : 'postponed'),
                        child: Text(g?.suggestionState == 'postponed'
                            ? 'Bring back'
                            : 'Postpone')),
                    TextButton(
                        onPressed: () => store.adoptSuggestion(s, 'dismissed'),
                        child: const Text('Remove')),
                    IconButton(
                        tooltip: 'More important',
                        onPressed: (g?.priority ?? s.priority) > 1
                            ? () => move(s, g, -1)
                            : null,
                        icon: const Icon(Icons.arrow_upward)),
                    IconButton(
                        tooltip: 'Less important',
                        onPressed: (g?.priority ?? s.priority) < 5
                            ? () => move(s, g, 1)
                            : null,
                        icon: const Icon(Icons.arrow_downward)),
                  ]),
                ],
              ),
            ),
          if (dismissed.isNotEmpty)
            ExpansionTile(
              tilePadding: EdgeInsets.zero,
              title: Text('Removed suggestions (${dismissed.length})'),
              children: [
                for (final (s, g) in dismissed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(g.name),
                    trailing: TextButton(
                        onPressed: () => store.adoptSuggestion(s, 'suggested'),
                        child: const Text('Restore')),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
