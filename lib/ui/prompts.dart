import 'package:flutter/material.dart';

import '../engine/registered_prompts.dart';
import 'adviser_editors.dart';
import 'scope.dart';
import 'widgets.dart';

/// RRSP and TFSA items needing attention, each with the way to settle it.
class RegisteredPrompts extends StatelessWidget {
  const RegisteredPrompts({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.store(context);
    final prompts = registeredPrompts(store.data, store.today);
    if (prompts.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Panel(
        title: 'Registered savings to check',
        child: Column(
          children: [
            for (final p in prompts)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: Icon(
                    p.urgent ? Icons.error_outline : Icons.event_note_outlined,
                    color: p.urgent ? context.colors.negative : null),
                title: Text(p.title),
                subtitle: Text(p.detail),
                trailing: switch (p.kind) {
                  PromptKind.newYear || PromptKind.missingFigures => TextButton(
                      onPressed: () => editTaxPosition(context, p.member),
                      child: const Text('Enter figures')),
                  PromptKind.reconcile => TextButton(
                      onPressed: () =>
                          editDeducted(context, p.member, p.year),
                      child: const Text('Record')),
                  _ => null,
                },
              ),
          ],
        ),
      ),
    );
  }
}
