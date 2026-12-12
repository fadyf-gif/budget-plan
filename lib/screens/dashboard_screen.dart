import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';

class DashboardScreen extends StatelessWidget {
  const DashboardScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Your overview'),
        actions: [
          IconButton(
            tooltip: 'Notifications',
            onPressed: () {},
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1250),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'A clearer view of your money.',
                  style: theme.textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.8,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'Your household finances at a glance',
                  style: theme.textTheme.bodyLarge?.copyWith(
                    color: colors.onSurface.withValues(alpha: 0.62),
                  ),
                ),
                const SizedBox(height: 24),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(24),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(24),
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        colors.primary,
                        Color.lerp(colors.primary, colors.secondary, 0.45)!,
                      ],
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'ILLUSTRATIVE MONTHLY CASH FLOW',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.82),
                          letterSpacing: 1.1,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 10),
                      const Text(
                        r'$4,250',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 38,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -1,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Income remaining after recorded expenses',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                      const SizedBox(height: 22),
                      const Row(
                        children: [
                          Expanded(
                            child: _HeroMetric(
                              label: 'Income',
                              value: r'$12,450',
                              icon: Icons.south_west_rounded,
                            ),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: _HeroMetric(
                              label: 'Expenses',
                              value: r'$8,200',
                              icon: Icons.north_east_rounded,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth > 650;
                    final cards = const [
                      _SummaryCard(
                        title: 'Savings rate',
                        value: '34.1%',
                        subtitle: 'Illustrative monthly figure',
                        icon: Icons.savings_outlined,
                        change: '+2.4%',
                      ),
                      _SummaryCard(
                        title: 'Active goals',
                        value: '2',
                        subtitle: 'Across your household',
                        icon: Icons.flag_outlined,
                        change: 'In progress',
                      ),
                      _SummaryCard(
                        title: 'Budget used',
                        value: '68%',
                        subtitle: 'Of planned monthly spending',
                        icon: Icons.pie_chart_outline_rounded,
                        change: 'On track',
                      ),
                    ];
                    if (wide) {
                      return Row(
                        children: [
                          for (var i = 0; i < cards.length; i++) ...[
                            Expanded(child: cards[i]),
                            if (i != cards.length - 1)
                              const SizedBox(width: 12),
                          ],
                        ],
                      );
                    }
                    return Column(
                      children: cards
                          .map((card) => Padding(
                                padding: const EdgeInsets.only(bottom: 12),
                                child: card,
                              ))
                          .toList(),
                    );
                  },
                ),
                const SizedBox(height: 22),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth > 760;
                    final spending = _Panel(
                      title: 'Where your money goes',
                      subtitle: 'Example monthly spending by category',
                      child: SizedBox(
                        height: 230,
                        child: Row(
                          children: [
                            Expanded(
                              flex: 5,
                              child: PieChart(
                                PieChartData(
                                  centerSpaceRadius: 48,
                                  sectionsSpace: 3,
                                  sections: [
                                    _slice(35, const Color(0xFF527D61)),
                                    _slice(18, const Color(0xFFC6A76B)),
                                    _slice(15, const Color(0xFF7199A5)),
                                    _slice(12, const Color(0xFFB98A76)),
                                    _slice(10, const Color(0xFF8B83A8)),
                                    _slice(10, const Color(0xFF9DA69A)),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 10),
                            const Expanded(
                              flex: 4,
                              child: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  _LegendDot('Housing', '35%', Color(0xFF527D61)),
                                  _LegendDot('Groceries', '18%', Color(0xFFC6A76B)),
                                  _LegendDot('Transport', '15%', Color(0xFF7199A5)),
                                  _LegendDot('Family', '12%', Color(0xFFB98A76)),
                                  _LegendDot('Shopping', '10%', Color(0xFF8B83A8)),
                                  _LegendDot('Other', '10%', Color(0xFF9DA69A)),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                    final trends = _Panel(
                      title: 'Income vs. expenses',
                      subtitle: 'Illustrative six-month comparison',
                      child: SizedBox(
                        height: 230,
                        child: BarChart(
                          BarChartData(
                            maxY: 15,
                            minY: 0,
                            gridData: const FlGridData(show: false),
                            borderData: FlBorderData(show: false),
                            titlesData: FlTitlesData(
                              topTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              rightTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              leftTitles: const AxisTitles(
                                sideTitles: SideTitles(showTitles: false),
                              ),
                              bottomTitles: AxisTitles(
                                sideTitles: SideTitles(
                                  showTitles: true,
                                  getTitlesWidget: (value, meta) {
                                    const months = ['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
                                    final index = value.toInt();
                                    if (index < 0 || index >= months.length) {
                                      return const SizedBox.shrink();
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.only(top: 8),
                                      child: Text(
                                        months[index],
                                        style: theme.textTheme.labelSmall,
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),
                            barGroups: [
                              _bar(0, 12.0, 8.0),
                              _bar(1, 12.5, 8.4),
                              _bar(2, 12.2, 8.1),
                              _bar(3, 12.8, 8.6),
                              _bar(4, 12.4, 8.3),
                              _bar(5, 12.45, 8.2),
                            ],
                          ),
                        ),
                      ),
                    );
                    if (wide) {
                      return Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(child: spending),
                          const SizedBox(width: 16),
                          Expanded(child: trends),
                        ],
                      );
                    }
                    return Column(
                      children: [
                        spending,
                        const SizedBox(height: 16),
                        trends,
                      ],
                    );
                  },
                ),
                const SizedBox(height: 22),
                _Panel(
                  title: 'Financial goals',
                  subtitle: 'Example progress — connect real goals in the Goals section',
                  child: const Column(
                    children: [
                      _GoalProgress(
                        title: 'Emergency fund',
                        saved: r'$12,000',
                        target: r'$30,000',
                        progress: 0.40,
                      ),
                      SizedBox(height: 18),
                      _GoalProgress(
                        title: 'Family vacation',
                        saved: r'$1,500',
                        target: r'$3,000',
                        progress: 0.50,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Demo figures only. No real transactions or account balances have been entered.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurface.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static PieChartSectionData _slice(double value, Color color) =>
      PieChartSectionData(value: value, color: color, radius: 24, showTitle: false);

  static BarChartGroupData _bar(int x, double income, double expenses) =>
      BarChartGroupData(
        x: x,
        barsSpace: 5,
        barRods: [
          BarChartRodData(
            toY: income,
            color: const Color(0xFF527D61),
            width: 8,
            borderRadius: BorderRadius.circular(4),
          ),
          BarChartRodData(
            toY: expenses,
            color: const Color(0xFFC6A76B),
            width: 8,
            borderRadius: BorderRadius.circular(4),
          ),
        ],
      );
}

class _HeroMetric extends StatelessWidget {
  const _HeroMetric({required this.label, required this.value, required this.icon});

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Row(
        children: [
          Icon(icon, color: Colors.white, size: 19),
          const SizedBox(width: 9),
          Flexible(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(color: Colors.white70, fontSize: 11)),
                const SizedBox(height: 3),
                Text(value, maxLines: 1, style: const TextStyle(
                  color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16,
                )),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  const _SummaryCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.change,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final String change;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: theme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(17),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Icon(icon, color: theme.colorScheme.primary),
              const Spacer(),
              Text(change, style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.primary, fontWeight: FontWeight.w700,
              )),
            ]),
            const SizedBox(height: 15),
            Text(value, style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 3),
            Text(title, style: theme.textTheme.titleSmall),
            const SizedBox(height: 3),
            Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.58),
            )),
          ],
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.subtitle, required this.child});

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: theme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            Text(subtitle, style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.58),
            )),
            const SizedBox(height: 18),
            child,
          ],
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot(this.label, this.value, this.color);

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Container(width: 9, height: 9, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 8),
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodySmall)),
          Text(value, style: Theme.of(context).textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}

class _GoalProgress extends StatelessWidget {
  const _GoalProgress({
    required this.title,
    required this.saved,
    required this.target,
    required this.progress,
  });

  final String title;
  final String saved;
  final String target;
  final double progress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Expanded(child: Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700))),
          Text('$saved / $target', style: theme.textTheme.labelMedium?.copyWith(fontWeight: FontWeight.w700)),
        ]),
        const SizedBox(height: 9),
        ClipRRect(
          borderRadius: BorderRadius.circular(20),
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: progress),
            duration: const Duration(milliseconds: 850),
            curve: Curves.easeOutCubic,
            builder: (context, value, _) => LinearProgressIndicator(
              value: value,
              minHeight: 9,
              backgroundColor: theme.colorScheme.primary.withValues(alpha: 0.12),
            ),
          ),
        ),
      ],
    );
  }
}
