import 'package:flutter/material.dart';

class GoalsScreen extends StatefulWidget {
  const GoalsScreen({super.key});

  @override
  State<GoalsScreen> createState() => _GoalsScreenState();
}

class _GoalsScreenState extends State<GoalsScreen> {
  final _nameController = TextEditingController();
  final _targetController = TextEditingController();
  final _savedController = TextEditingController(text: '0');
  final _monthsController = TextEditingController(text: '12');
  String _term = 'Short-term';
  final List<_Goal> _goals = [];

  double get _target => double.tryParse(_targetController.text) ?? 0;
  double get _saved => double.tryParse(_savedController.text) ?? 0;
  int get _months => int.tryParse(_monthsController.text) ?? 0;
  double get _remaining => (_target - _saved).clamp(0, double.infinity).toDouble();
  double get _monthly => _months > 0 ? _remaining / _months : 0;

  @override
  void dispose() {
    _nameController.dispose();
    _targetController.dispose();
    _savedController.dispose();
    _monthsController.dispose();
    super.dispose();
  }

  String _cad(double value) =>
      '\$' + value.toStringAsFixed(2);

  void _refresh() => setState(() {});

  void _addGoal() {
    final name = _nameController.text.trim();
    if (name.isEmpty || _target <= 0 || _months <= 0 || _saved < 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a goal name, valid amount and saving period.')),
      );
      return;
    }
    if (_saved >= _target) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Your current savings already meet this target.')),
      );
      return;
    }
    setState(() {
      _goals.insert(0, _Goal(
        name: name,
        term: _term,
        target: _target,
        saved: _saved,
        months: _months,
      ));
      _nameController.clear();
      _targetController.clear();
      _savedController.text = '0';
      _monthsController.text = '12';
    });
    FocusScope.of(context).unfocus();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Financial goals')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1050),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
            children: [
              Text(
                'Give your money a purpose.',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800, letterSpacing: -0.7,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Set a target, choose how many months you have, and calculate the monthly amount needed.',
                style: theme.textTheme.bodyLarge?.copyWith(
                  color: colors.onSurface.withValues(alpha: 0.62),
                ),
              ),
              const SizedBox(height: 22),
              Card(
                elevation: 0,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(22),
                  side: BorderSide(color: theme.dividerColor),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Create a savings goal',
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                      const SizedBox(height: 18),
                      TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(
                          labelText: 'Goal name',
                          hintText: 'e.g. Family trip or buying a car',
                          prefixIcon: Icon(Icons.flag_outlined),
                        ),
                      ),
                      const SizedBox(height: 14),
                      DropdownButtonFormField<String>(
                        value: _term,
                        decoration: const InputDecoration(labelText: 'Goal timeframe'),
                        items: const [
                          DropdownMenuItem(value: 'Short-term', child: Text('Short-term (under 1 year)')),
                          DropdownMenuItem(value: 'Medium-term', child: Text('Medium-term (1–5 years)')),
                          DropdownMenuItem(value: 'Long-term', child: Text('Long-term (over 5 years)')),
                        ],
                        onChanged: (value) => setState(() => _term = value ?? 'Short-term'),
                      ),
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final wide = constraints.maxWidth > 600;
                          final targetField = _MoneyField(
                            controller: _targetController,
                            label: 'Target amount (CAD)',
                            onChanged: (_) => _refresh(),
                          );
                          final savedField = _MoneyField(
                            controller: _savedController,
                            label: 'Already saved (CAD)',
                            onChanged: (_) => _refresh(),
                          );
                          if (wide) {
                            return Row(children: [
                              Expanded(child: targetField),
                              const SizedBox(width: 12),
                              Expanded(child: savedField),
                            ]);
                          }
                          return Column(children: [
                            targetField,
                            const SizedBox(height: 12),
                            savedField,
                          ]);
                        },
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _monthsController,
                        keyboardType: TextInputType.number,
                        onChanged: (_) => _refresh(),
                        decoration: const InputDecoration(
                          labelText: 'How many months do you plan to save?',
                          hintText: 'e.g. 10',
                          prefixIcon: Icon(Icons.calendar_month_outlined),
                          suffixText: 'months',
                        ),
                      ),
                      const SizedBox(height: 18),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 250),
                        width: double.infinity,
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: colors.primary.withValues(alpha: 0.09),
                          borderRadius: BorderRadius.circular(17),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('REQUIRED MONTHLY CONTRIBUTION',
                              style: theme.textTheme.labelSmall?.copyWith(
                                letterSpacing: 1, fontWeight: FontWeight.w800, color: colors.primary,
                              )),
                            const SizedBox(height: 7),
                            AnimatedSwitcher(
                              duration: const Duration(milliseconds: 220),
                              child: Text(
                                _months > 0 && _target > 0 ? _cad(_monthly) : r'$0.00',
                                key: ValueKey('$_monthly-$_months-$_target-$_saved'),
                                style: theme.textTheme.headlineMedium?.copyWith(
                                  fontWeight: FontWeight.w900, color: colors.primary,
                                ),
                              ),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              _target > 0
                                  ? 'Remaining target: ' + _cad(_remaining)
                                  : 'Enter your target amount to calculate your monthly savings.',
                              style: theme.textTheme.bodySmall,
                            ),
                            if (_months <= 0)
                              Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Text('Enter a saving period greater than zero.',
                                  style: theme.textTheme.bodySmall?.copyWith(color: colors.error)),
                              ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _addGoal,
                          icon: const Icon(Icons.add),
                          label: const Text('Add financial goal'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Row(children: [
                Text('Your goals', style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                const Spacer(),
                Text(_goals.length.toString() + ' created', style: theme.textTheme.labelMedium),
              ]),
              const SizedBox(height: 12),
              if (_goals.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 20),
                  decoration: BoxDecoration(
                    border: Border.all(color: theme.dividerColor),
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Column(children: [
                    Icon(Icons.savings_outlined, size: 38, color: colors.primary),
                    const SizedBox(height: 10),
                    Text('Your goals will appear here',
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    Text('Create your first goal using the calculator above.',
                      textAlign: TextAlign.center, style: theme.textTheme.bodySmall),
                  ]),
                )
              else
                ..._goals.map((goal) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _GoalCard(goal: goal, money: _cad),
                )),
              const SizedBox(height: 10),
              Text(
                'Current version: goals are held in memory only and will reset when the app closes. Persistent storage is part of the next data-layer milestone.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurface.withValues(alpha: 0.55),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _MoneyField extends StatelessWidget {
  const _MoneyField({required this.controller, required this.label, required this.onChanged});

  final TextEditingController controller;
  final String label;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    onChanged: onChanged,
    decoration: InputDecoration(labelText: label, prefixText: r'$ '),
  );
}

class _Goal {
  const _Goal({
    required this.name, required this.term, required this.target,
    required this.saved, required this.months,
  });

  final String name;
  final String term;
  final double target;
  final double saved;
  final int months;

  double get progress => (saved / target).clamp(0, 1).toDouble();
  double get monthly => (target - saved) / months;
}

class _GoalCard extends StatelessWidget {
  const _GoalCard({required this.goal, required this.money});

  final _Goal goal;
  final String Function(double) money;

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
              Expanded(child: Text(goal.name,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
              Chip(label: Text(goal.term)),
            ]),
            const SizedBox(height: 8),
            Text(money(goal.saved) + ' saved of ' + money(goal.target),
              style: theme.textTheme.bodyMedium),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(20),
              child: LinearProgressIndicator(value: goal.progress, minHeight: 9),
            ),
            const SizedBox(height: 10),
            Text(
              (goal.progress * 100).toStringAsFixed(0) +
                  '% complete · ' + money(goal.monthly) +
                  ' per month for ' + goal.months.toString() + ' months',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}
