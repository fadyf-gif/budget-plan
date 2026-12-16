import 'package:flutter/material.dart';

import '../core/money.dart';
import 'motion.dart';
import 'theme.dart';

extension ThemeShortcuts on BuildContext {
  TextTheme get text => Theme.of(this).textTheme;
  ColorScheme get scheme => Theme.of(this).colorScheme;
  AppColors get colors => Theme.of(this).extension<AppColors>()!;
}

String money(int cents) => formatMoney(cents, showCents: false);
String exactMoney(int cents) => formatMoney(cents);

/// A scrolling page with a heading, centred on wide screens.
class PageBody extends StatelessWidget {
  const PageBody({
    required this.title,
    required this.children,
    this.subtitle,
    this.actions = const [],
    super.key,
  });

  final String title;
  final String? subtitle;
  final List<Widget> actions;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final edge = wide ? 24.0 : 14.0;
    return Scrollbar(
      child: SingleChildScrollView(
        primary: true,
        padding: EdgeInsets.fromLTRB(edge, 16, edge, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1280),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Reveal(
                  child: Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(title, style: context.text.headlineMedium),
                          if (subtitle != null) ...[
                            const SizedBox(height: 2),
                            Text(subtitle!,
                                style: context.text.bodyMedium
                                    ?.copyWith(color: context.colors.muted)),
                          ],
                        ],
                      ),
                      if (actions.isNotEmpty)
                        Wrap(spacing: 8, runSpacing: 8, children: actions),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                // Each section arrives just after the one above it.
                ...revealed(children, from: 1),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Equal-width columns that fold to one on narrow screens.
class ResponsiveGrid extends StatelessWidget {
  const ResponsiveGrid({
    required this.children,
    this.minWidth = 360,
    this.maxColumns = 3,
    this.gap = 12,
    super.key,
  });

  final List<Widget> children;
  final double minWidth;
  final int maxColumns;
  final double gap;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) {
          var columns = ((constraints.maxWidth + gap) / (minWidth + gap)).floor();
          columns = columns.clamp(1, maxColumns);
          final width =
              (constraints.maxWidth - gap * (columns - 1)) / columns - 0.01;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final child in children) SizedBox(width: width, child: child),
            ],
          );
        },
      );
}

class Panel extends StatelessWidget {
  const Panel({this.title, this.note, this.action, required this.child, super.key});

  final String? title;
  final String? note;
  final Widget? action;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    // The shadow sits outside the card so the card itself stays a Material:
    // anything inside, a ListTile above all, needs one to paint its ink on.
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(colors.radius),
        boxShadow: [
          // One soft shadow, close to the surface. Depth, not drama.
          BoxShadow(
            color: colors.feature.withValues(alpha: 0.05),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null || action != null)
                Row(
                  children: [
                    Expanded(
                      child: Text(title ?? '', style: context.text.titleMedium),
                    ),
                    if (action != null) action!,
                  ],
                ),
              if (note != null) ...[
                if (title != null) const SizedBox(height: 2),
                Text(note!, style: context.text.bodySmall),
              ],
              if (title != null || note != null) const SizedBox(height: 14),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard(
      {required this.label, required this.value, this.detail, this.color, super.key});

  final String label;
  final String value;
  final String? detail;
  final Color? color;

  @override
  Widget build(BuildContext context) => Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label.toUpperCase(), style: context.text.labelMedium),
              const SizedBox(height: 6),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(value,
                    style: context.text.headlineSmall?.copyWith(
                        color: color, fontFeatures: tabularFigures)),
              ),
              if (detail != null)
                Text(detail!,
                    style: context.text.bodySmall
                        ?.copyWith(color: context.scheme.onSurfaceVariant)),
            ],
          ),
        ),
      );
}

/// A filter box for a list of records.
class SearchBox extends StatelessWidget {
  const SearchBox({required this.onChanged, this.label = 'Search', super.key});

  final ValueChanged<String> onChanged;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search), labelText: label),
          onChanged: onChanged,
        ),
      );
}

/// True when any of [fields] contains [query], ignoring case.
bool matches(String query, Iterable<String?> fields) =>
    query.trim().isEmpty ||
    fields.any((f) =>
        f != null && f.toLowerCase().contains(query.trim().toLowerCase()));

/// Explains what is missing and offers the way to fix it.
class Missing extends StatelessWidget {
  const Missing(this.message, {this.actionLabel, this.onAction, super.key});

  final String message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(message,
                style: context.text.bodyMedium
                    ?.copyWith(color: context.scheme.onSurfaceVariant)),
            if (onAction != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton(
                    onPressed: onAction, child: Text(actionLabel!)),
              ),
          ],
        ),
      );
}

/// A label and value on one line, wrapping when space is tight.
class Fact extends StatelessWidget {
  const Fact(this.label, this.value, {this.strong = false, super.key});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final style = strong
        ? context.text.bodyMedium?.copyWith(fontWeight: FontWeight.w700)
        : context.text.bodyMedium;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(flex: 3, child: Text(label, style: style)),
          const SizedBox(width: 12),
          Expanded(
              flex: 2,
              child: Text(value, style: style, textAlign: TextAlign.right)),
        ],
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.label, {this.color, super.key});

  final String label;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.scheme.primary;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Text(label, style: context.text.labelSmall),
    );
  }
}

/// One stored record with visible Edit and Delete actions.
class RecordTile extends StatelessWidget {
  const RecordTile({
    required this.title,
    required this.onEdit,
    required this.onDelete,
    this.subtitle,
    this.amount,
    this.tags = const [],
    this.menu = const {},
    super.key,
  });

  final String title;
  final String? subtitle;
  final String? amount;
  final List<String> tags;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final Map<String, VoidCallback> menu;

  @override
  Widget build(BuildContext context) {
    final details = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(title,
                style: context.text.bodyLarge
                    ?.copyWith(fontWeight: FontWeight.w600)),
            for (final tag in tags) Pill(tag),
          ],
        ),
        if (subtitle != null)
          Text(subtitle!,
              style: context.text.bodySmall
                  ?.copyWith(color: context.scheme.onSurfaceVariant)),
        if (amount != null)
          Text(amount!,
              style: context.text.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w700)),
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          Expanded(child: details),
          IconButton(
              tooltip: 'Edit $title',
              onPressed: onEdit,
              icon: const Icon(Icons.edit_outlined)),
          IconButton(
              tooltip: 'Delete $title',
              onPressed: onDelete,
              icon: const Icon(Icons.delete_outline)),
          if (menu.isNotEmpty)
            PopupMenuButton<String>(
              tooltip: 'More for $title',
              onSelected: (key) => menu[key]!(),
              itemBuilder: (_) => [
                for (final key in menu.keys)
                  PopupMenuItem(value: key, child: Text(key)),
              ],
            ),
        ],
      ),
    );
  }
}

Future<bool> confirm(
  BuildContext context, {
  required String title,
  required String message,
  String action = 'Delete',
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action)),
        ],
      ),
    ) ??
    false;

void toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}
