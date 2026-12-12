import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_theme.dart';
import 'screens/accounts_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/goals_screen.dart';
import 'screens/household_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/transactions_screen.dart';

class BudgetPlannerApp extends StatefulWidget {
  const BudgetPlannerApp({super.key});

  @override
  State<BudgetPlannerApp> createState() => _BudgetPlannerAppState();
}

class _BudgetPlannerAppState extends State<BudgetPlannerApp> {
  BudgetPalette _palette = BudgetPalette.sage;
  ThemeMode _themeMode = ThemeMode.light;
  bool _ready = false;

  @override
  void initState() {
    super.initState();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    final paletteName = prefs.getString('palette') ?? 'sage';
    final modeName = prefs.getString('themeMode') ?? 'light';

    if (!mounted) return;
    setState(() {
      _palette = BudgetPalette.values.firstWhere(
        (item) => item.name == paletteName,
        orElse: () => BudgetPalette.sage,
      );
      _themeMode = ThemeMode.values.firstWhere(
        (item) => item.name == modeName,
        orElse: () => ThemeMode.light,
      );
      _ready = true;
    });
  }

  Future<void> _setPalette(BudgetPalette palette) async {
    setState(() => _palette = palette);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('palette', palette.name);
  }

  Future<void> _setThemeMode(ThemeMode mode) async {
    setState(() => _themeMode = mode);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('themeMode', mode.name);
  }

  @override
  Widget build(BuildContext context) {
    if (!_ready) {
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: BudgetTheme.light(_palette),
        home: const Scaffold(
          body: Center(child: CircularProgressIndicator()),
        ),
      );
    }

    return MaterialApp(
      title: 'Financial Planner',
      debugShowCheckedModeBanner: false,
      theme: BudgetTheme.light(_palette),
      darkTheme: BudgetTheme.dark(_palette),
      themeMode: _themeMode,
      home: AppShell(
        palette: _palette,
        themeMode: _themeMode,
        onPaletteChanged: _setPalette,
        onThemeModeChanged: _setThemeMode,
      ),
    );
  }
}

class AppShell extends StatefulWidget {
  const AppShell({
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
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _selectedIndex = 0;
  late final List<Widget?> _pages;

  @override
  void initState() {
    super.initState();
    _pages = List<Widget?>.filled(6, null);
    _pages[0] = DashboardScreen(onManageHousehold: () => _selectPage(1));
  }

  Widget _createPage(int index) {
    switch (index) {
      case 0:
        return DashboardScreen(onManageHousehold: () => _selectPage(1));
      case 1:
        return const HouseholdScreen();
      case 2:
        return const TransactionsScreen();
      case 3:
        return const AccountsScreen();
      case 4:
        return const GoalsScreen();
      case 5:
        return SettingsScreen(
          palette: widget.palette,
          themeMode: widget.themeMode,
          onPaletteChanged: widget.onPaletteChanged,
          onThemeModeChanged: widget.onThemeModeChanged,
        );
      default:
        throw RangeError.index(index, _pages);
    }
  }

  void _selectPage(int index) {
    setState(() {
      _selectedIndex = index;
      _pages[index] ??= _createPage(index);
    });
  }

  static const _destinations = <_Destination>[
    _Destination('Overview', Icons.space_dashboard_outlined,
        Icons.space_dashboard),
    _Destination('Household', Icons.people_outline, Icons.people),
    _Destination('Transactions', Icons.receipt_long_outlined, Icons.receipt_long),
    _Destination('Accounts', Icons.account_balance_wallet_outlined, Icons.account_balance_wallet),
    _Destination('Goals', Icons.flag_outlined, Icons.flag),
    _Destination('Settings', Icons.tune_outlined, Icons.tune),
  ];

  @override
  Widget build(BuildContext context) {
    // Settings is rebuilt with the latest theme selection; other pages remain cached.
    if (_pages.length > 5 && _pages[5] != null) {
      _pages[5] = _createPage(5);
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final desktop = constraints.maxWidth >= 850;
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                if (desktop)
                  NavigationRail(
                    extended: constraints.maxWidth >= 1100,
                    selectedIndex: _selectedIndex,
                    onDestinationSelected: _selectPage,
                    leading: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 20, 12, 28),
                      child: _BrandMark(expanded: constraints.maxWidth >= 1100),
                    ),
                    destinations: _destinations
                        .map((item) => NavigationRailDestination(
                              icon: Icon(item.icon),
                              selectedIcon: Icon(item.selectedIcon),
                              label: Text(item.label),
                            ))
                        .toList(),
                  ),
                Expanded(
                  child: IndexedStack(
                    index: _selectedIndex,
                    children: List<Widget>.generate(
                      _pages.length,
                      (index) => _pages[index] ?? const SizedBox.shrink(),
                    ),
                  ),
                ),
              ],
            ),
          ),
          bottomNavigationBar: desktop
              ? null
              : NavigationBar(
                  selectedIndex: _selectedIndex,
                  onDestinationSelected: _selectPage,
                  destinations: _destinations
                      .map((item) => NavigationDestination(
                            icon: Icon(item.icon),
                            selectedIcon: Icon(item.selectedIcon),
                            label: item.label,
                          ))
                      .toList(),
                ),
        );
      },
    );
  }
}

class _Destination {
  const _Destination(this.label, this.icon, this.selectedIcon);
  final String label;
  final IconData icon;
  final IconData selectedIcon;
}

class _BrandMark extends StatelessWidget {
  const _BrandMark({required this.expanded});

  final bool expanded;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.primary;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14),
          ),
          alignment: Alignment.center,
          child: const Text(
            r'$',
            style: TextStyle(
              color: Colors.white,
              fontSize: 27,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        if (expanded) ...[
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              'Financial Planner',
              maxLines: 1,
              style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
            ),
          ),
        ],
      ],
    );
  }
}
