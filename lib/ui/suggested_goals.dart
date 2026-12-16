import 'package:flutter/material.dart';

import '../data/models.dart';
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
    final proposed = [...data.proposedGoals]
      ..sort((a, b) => a.priority.compareTo(b.priority));
    final dismissed = data.allGoals
        .where((g) => g.suggestionState == 'dismissed' && !g.archived)
        .toList();
    if (proposed.isEmpty && dismissed.isEmpty) return const SizedBox.shrink();

    Future<void> move(Goal g, int by) => store.save('goals', {
          'id': g.id,
          'priority': (g.priority + by).clamp(1, 5),
        });

    return Panel(
      title: 'Suggested goals',
      note:
          'Proposed from what you have entered. They count in your plan only once you accept them, and you can change, postpone or remove any of them. Priority 1 is most important; it is a starting point, not a rule.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final g in proposed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(children: [
                    Expanded(
                      child: Text(g.name,
                          style: context.text.titleMedium
                              ?.copyWith(fontWeight: FontWeight.w700)),
                    ),
                    Chip(
                      label: Text(g.suggestionState == 'postponed'
                          ? 'Postponed'
                          : 'Priority ${g.priority}'),
                      visualDensity: VisualDensity.compact,
                    ),
                  ]),
                  Text(
                      'Target ${money(g.targetCents)}, saved ${money(g.savedCents)}'
                      '${g.plannedCents != null && g.plannedCents! > 0 ? ', planned ${money(g.plannedCents!)} a month' : ''}',
                      style: context.text.bodyMedium),
                  const SizedBox(height: 2),
                  Text(g.notes, style: context.text.bodySmall),
                  const SizedBox(height: 6),
                  Wrap(spacing: 8, runSpacing: 4, children: [
                    FilledButton(
                        onPressed: () =>
                            store.setSuggestionState(g.id, 'active'),
                        child: const Text('Accept')),
                    OutlinedButton(
                        onPressed: () => editGoal(context, goal: g),
                        child: const Text('Edit')),
                    OutlinedButton(
                        onPressed: () => store.setSuggestionState(
                            g.id,
                            g.suggestionState == 'postponed'
                                ? 'suggested'
                                : 'postponed'),
                        child: Text(g.suggestionState == 'postponed'
                            ? 'Bring back'
                            : 'Postpone')),
                    TextButton(
                        onPressed: () =>
                            store.setSuggestionState(g.id, 'dismissed'),
                        child: const Text('Remove')),
                    IconButton(
                        tooltip: 'More important',
                        onPressed: g.priority > 1 ? () => move(g, -1) : null,
                        icon: const Icon(Icons.arrow_upward)),
                    IconButton(
                        tooltip: 'Less important',
                        onPressed: g.priority < 5 ? () => move(g, 1) : null,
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
                for (final g in dismissed)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(g.name),
                    trailing: TextButton(
                        onPressed: () =>
                            store.setSuggestionState(g.id, 'suggested'),
                        child: const Text('Restore')),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}
