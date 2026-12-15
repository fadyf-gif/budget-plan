import 'package:flutter/material.dart';

import '../ui/lock_screen.dart';
import '../ui/scope.dart';
import 'advisor/advisor_page.dart';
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
  advisor('Financial Advisor', Icons.psychology_alt_outlined, short: 'Advisor'),
  household('Household', Icons.groups_outlined),
  spending('Spending', Icons.receipt_long_outlined),
  wealth('Wealth', Icons.account_balance_outlined),
  goals('Goals', Icons.flag_outlined),
  reports('Reports', Icons.insights_outlined),
  settings('Settings', Icons.settings_outlined);

  const Section(this.label, this.icon, {String? short}) : _short = short;
  final String label;
  final IconData icon;
  final String? _short;

  /// For the narrow bottom bar.
  String get short => _short ?? label;

  /// Sections in the bottom bar; the rest sit in the app bar on narrow screens.
  static const primary = [overview, advisor, spending, wealth, goals];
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
        Section.advisor => const AdvisorPage(),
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
                        trailing: const LockButton(),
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

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 14,
        title: Row(children: [
          Image.asset('assets/branding/icon.png', width: 30, height: 30),
          const SizedBox(width: 10),
          const Text('Financial Planner'),
        ]),
        actions: [
          const LockButton(),
          for (final s in Section.values)
            if (!Section.primary.contains(s))
            IconButton(
                tooltip: s.label, onPressed: () => _go(s), icon: Icon(s.icon)),
        ],
      ),
      body: SafeArea(top: false, child: body),
      bottomNavigationBar: NavigationBar(
        selectedIndex: Section.primary.contains(_section)
            ? Section.primary.indexOf(_section)
            : 0,
        onDestinationSelected: (i) => _go(Section.primary[i]),
        destinations: [
          for (final s in Section.primary)
            NavigationDestination(icon: Icon(s.icon), label: s.short),
        ],
      ),
    );
  }
}
