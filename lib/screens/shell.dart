import 'package:flutter/material.dart';

import '../ui/scope.dart';
import 'goals.dart';
import 'household.dart';
import 'onboarding.dart';
import 'overview.dart';
import 'reports.dart';
import 'settings.dart';
import 'spending.dart';
import 'wealth.dart';

enum Section {
  overview('Overview', Icons.space_dashboard_outlined),
  household('Household', Icons.groups_outlined),
  spending('Spending', Icons.receipt_long_outlined),
  wealth('Wealth', Icons.account_balance_outlined),
  goals('Goals', Icons.flag_outlined),
  reports('Reports', Icons.insights_outlined),
  settings('Settings', Icons.settings_outlined);

  const Section(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// Shows setup on first launch, then the main navigation.
class Home extends StatelessWidget {
  const Home({super.key});

  @override
  Widget build(BuildContext context) => AppScope.store(context).data.onboarded
      ? const Shell()
      : const Onboarding();
}

class Shell extends StatefulWidget {
  const Shell({super.key});

  @override
  State<Shell> createState() => _ShellState();
}

class _ShellState extends State<Shell> {
  Section _section = Section.overview;

  void _go(Section section) => setState(() => _section = section);

  Widget get _page => switch (_section) {
        Section.overview => OverviewPage(go: _go),
        Section.household => const HouseholdPage(),
        Section.spending => const SpendingPage(),
        Section.wealth => const WealthPage(),
        Section.goals => const GoalsPage(),
        Section.reports => const ReportsPage(),
        Section.settings => const SettingsPage(),
      };

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 840;
    final body = KeyedSubtree(key: ValueKey(_section), child: _page);

    if (wide) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              // Scrolls so every destination stays reachable on short screens.
              LayoutBuilder(
                builder: (context, c) => SingleChildScrollView(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: c.maxHeight),
                    child: IntrinsicHeight(
                      child: NavigationRail(
                        extended: width >= 1200,
                        labelType: width >= 1200
                            ? NavigationRailLabelType.none
                            : NavigationRailLabelType.all,
                        selectedIndex: _section.index,
                        onDestinationSelected: (i) => _go(Section.values[i]),
                        leading: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Image.asset('assets/branding/icon.png',
                              width: 40, height: 40),
                        ),
                        destinations: [
                          for (final s in Section.values)
                            NavigationRailDestination(
                                icon: Icon(s.icon), label: Text(s.label)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }

    const primary = 5;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Row(children: [
          Image.asset('assets/branding/icon.png', width: 30, height: 30),
          const SizedBox(width: 10),
          const Text('Financial Planner'),
        ]),
        actions: [
          for (final s in [Section.reports, Section.settings])
            IconButton(
                tooltip: s.label, onPressed: () => _go(s), icon: Icon(s.icon)),
        ],
      ),
      body: SafeArea(top: false, child: body),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _section.index < primary ? _section.index : 0,
        onDestinationSelected: (i) => _go(Section.values[i]),
        destinations: [
          for (final s in Section.values.take(primary))
            NavigationDestination(icon: Icon(s.icon), label: s.label),
        ],
      ),
    );
  }
}
