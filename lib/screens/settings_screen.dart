import 'package:flutter/material.dart';

import '../app_theme.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    required this.palette,
    required this.themeMode,
    required this.onPaletteChanged,
    required this.onThemeModeChanged,
    super.key,
  });

  final BudgetPalette palette;
  final ThemeMode themeMode;
  final ValueChanged<BudgetPalette> onPaletteChanged;
  final ValueChanged<ThemeMode> onThemeModeChanged;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 900),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              Text(
                'Make it feel like yours.',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.7,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Choose the visual style and appearance that work best for you.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onSurface.withValues(alpha: 0.62),
                ),
              ),
              const SizedBox(height: 24),
              Text('Choose a theme',
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              ...BudgetPalette.values.map((item) => Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: _ThemeOption(
                  palette: item,
                  selected: palette == item,
                  onTap: () => onPaletteChanged(item),
                ),
              )),
              const SizedBox(height: 16),
              Text('Appearance mode',
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
              const SizedBox(height: 12),
              SegmentedButton<ThemeMode>(
                segments: const [
                  ButtonSegment(
                    value: ThemeMode.light,
                    icon: Icon(Icons.light_mode_outlined),
                    label: Text('Light'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.dark,
                    icon: Icon(Icons.dark_mode_outlined),
                    label: Text('Dark'),
                  ),
                  ButtonSegment(
                    value: ThemeMode.system,
                    icon: Icon(Icons.settings_suggest_outlined),
                    label: Text('System'),
                  ),
                ],
                selected: {themeMode},
                onSelectionChanged: (selection) => onThemeModeChanged(selection.first),
              ),
              const SizedBox(height: 26),
              const Card(
                elevation: 0,
                child: ListTile(
                  leading: Icon(Icons.shield_outlined),
                  title: Text('Your financial data'),
                  subtitle: Text(
                    'Local-first storage and backup controls will be added with the database layer.',
                  ),
                ),
              ),
              const Card(
                elevation: 0,
                child: ListTile(
                  leading: Icon(Icons.info_outline),
                  title: Text('Budget Planner'),
                  subtitle: Text('Foundation build · Version 0.1.0'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.palette,
    required this.selected,
    required this.onTap,
  });

  final BudgetPalette palette;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    late final List<Color> swatches;

    switch (palette) {
      case BudgetPalette.sage:
        swatches = const [
          Color(0xFFF2F0E7),
          Color(0xFF244A3B),
          Color(0xFF527D61),
          Color(0xFFC6A76B),
        ];
        break;
      case BudgetPalette.midnight:
        swatches = const [
          Color(0xFF101C30),
          Color(0xFF1B2B43),
          Color(0xFF62C5AE),
          Color(0xFFB6DAD0),
        ];
        break;
      case BudgetPalette.sand:
        swatches = const [
          Color(0xFFF5EDE1),
          Color(0xFF714B39),
          Color(0xFFB96F52),
          Color(0xFF7B8060),
        ];
        break;
    }

    return Material(
      color: colors.surface,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? colors.primary : colors.outlineVariant,
              width: selected ? 2 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 88,
                height: 64,
                decoration: BoxDecoration(
                  color: swatches[0],
                  borderRadius: BorderRadius.circular(12),
                ),
                padding: const EdgeInsets.all(8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      height: 9,
                      width: 48,
                      decoration: BoxDecoration(
                        color: swatches[1],
                        borderRadius: BorderRadius.circular(5),
                      ),
                    ),
                    const Spacer(),
                    Row(
                      children: [
                        for (final color in swatches.skip(2))
                          Container(
                            margin: const EdgeInsets.only(right: 5),
                            width: 15,
                            height: 15,
                            decoration: BoxDecoration(
                              color: color,
                              shape: BoxShape.circle,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 15),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      palette.label,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(palette.description, style: Theme.of(context).textTheme.bodySmall),
                  ],
                ),
              ),
              if (selected)
                Icon(Icons.check_circle, color: colors.primary)
              else
                Icon(Icons.circle_outlined, color: colors.outline),
            ],
          ),
        ),
      ),
    );
  }
}
