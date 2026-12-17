import 'package:flutter/material.dart';

import '../engine/occurrences.dart';
import '../ui/due_review.dart';
import '../ui/lock_screen.dart';
import '../ui/scope.dart';
import '../ui/widgets.dart';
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

class _ShellState extends State<Shell> with WidgetsBindingObserver {
  Section _section = Section.overview;
  bool _asking = false;
  String _asked = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _checkDue());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _checkDue();
  }

  /// On launch and on return to the app: add any occurrences that have
  /// come due, then offer the review. Asked once for each set of items.
  Future<void> _checkDue() async {
    if (!mounted || _asking) return;
    final store = AppScope.store(context);
    _asking = true;
    try {
      await store.generateDue();
      if (!mounted) return;
      final groups = groupDue(store.data, store.today);
      final key = [
        for (final o in [
          ...groups.overdueIncome,
          ...groups.overdueExpenses,
          ...groups.dueToday,
        ])
          o.id
      ].join(',');
      if (groups.count == 0 || key == _asked) return;
      _asked = key;
      final navigator = Navigator.of(context, rootNavigator: true);
      final review = await showDialog<bool>(
        context: context,
        useRootNavigator: true,
        builder: (context) => AlertDialog(
          title: const Text('Scheduled items are due'),
          content: Text(
              '${groups.count} ${groups.count == 1 ? 'item needs' : 'items need'} your confirmation. Nothing changes in your accounts until you confirm it.'),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Remind me later')),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Review now')),
          ],
        ),
      );
      if (review == true && mounted) {
        await navigator.push(
            MaterialPageRoute<void>(builder: (_) => const DueReviewPage()));
      }
    } catch (_) {
      // Checking must never stop the app from opening.
    } finally {
      _asking = false;
    }
  }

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
                        // The rail is dark now, so anything sitting on it
                        // has to be told to draw in the light colour.
                        trailing: IconTheme(
                          data: IconThemeData(color: context.colors.onFeature),
                          child: const LockButton(),
                        ),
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
              // The rail's own edge separates it from the page; a rule on
              // top of that would be a second line doing the same job.
              const SizedBox(width: 1),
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
          const Flexible(
            child: Text('Financial Planner',
                maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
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
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
              top: BorderSide(color: Theme.of(context).dividerColor)),
        ),
        child: NavigationBar(
        selectedIndex: Section.primary.contains(_section)
            ? Section.primary.indexOf(_section)
            : 0,
        onDestinationSelected: (i) => _go(Section.primary[i]),
          destinations: [
            for (final s in Section.primary)
              NavigationDestination(icon: Icon(s.icon), label: s.short),
          ],
        ),
      ),
    );
  }
}
