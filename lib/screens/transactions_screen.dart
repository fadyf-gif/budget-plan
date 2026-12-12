import 'package:flutter/material.dart';

enum _EntryType { expense, income }

class _Transaction {
  const _Transaction({
    required this.title,
    required this.category,
    required this.amount,
    required this.date,
    required this.type,
  });

  final String title;
  final String category;
  final double amount;
  final DateTime date;
  final _EntryType type;
}

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final _titleController = TextEditingController();
  final _amountController = TextEditingController();
  final List<_Transaction> _transactions = [];
  final List<String> _categories = [
    'Housing',
    'Groceries',
    'Transportation',
    'Family',
    'Dining',
    'Shopping',
    'Healthcare',
    'Entertainment',
    'Income',
    'Other',
  ];
  String _category = 'Groceries';
  _EntryType _type = _EntryType.expense;

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  void _addTransaction(BuildContext dialogContext) {
    final title = _titleController.text.trim();
    final amount = double.tryParse(_amountController.text.trim());
    if (title.isEmpty || amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a description and a valid amount.')),
      );
      return;
    }
    setState(() {
      _transactions.insert(
        0,
        _Transaction(
          title: title,
          category: _category,
          amount: amount,
          date: DateTime.now(),
          type: _type,
        ),
      );
      _titleController.clear();
      _amountController.clear();
    });
    Navigator.of(dialogContext).pop();
  }

  Future<void> _showAddDialog() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) {
          final theme = Theme.of(context);
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20,
              8,
              20,
              MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Add transaction',
                    style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 16),
                  SegmentedButton<_EntryType>(
                    segments: const [
                      ButtonSegment(
                        value: _EntryType.expense,
                        icon: Icon(Icons.north_east_rounded),
                        label: Text('Expense'),
                      ),
                      ButtonSegment(
                        value: _EntryType.income,
                        icon: Icon(Icons.south_west_rounded),
                        label: Text('Income'),
                      ),
                    ],
                    selected: {_type},
                    onSelectionChanged: (value) {
                      setDialogState(() {
                        _type = value.first;
                        _category = _type == _EntryType.income ? 'Income' : 'Groceries';
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _titleController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Description or merchant',
                      hintText: 'e.g. Weekly grocery shopping',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _amountController,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Amount',
                      prefixText: r'$ ',
                      suffixText: 'CAD',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: _category,
                    decoration: const InputDecoration(labelText: 'Category'),
                    items: _categories
                        .where((item) => _type == _EntryType.income
                            ? item == 'Income' || item == 'Other'
                            : item != 'Income')
                        .map((item) => DropdownMenuItem(value: item, child: Text(item)))
                        .toList(),
                    onChanged: (value) => setDialogState(() => _category = value ?? 'Other'),
                  ),
                  const SizedBox(height: 12),
                  const ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: Icon(Icons.account_balance_outlined),
                    title: Text('Account'),
                    subtitle: Text('Default household account · account management coming next'),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: _addTransaction,
                      icon: const Icon(Icons.check),
                      label: const Text('Save transaction'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  String _money(double amount) => r'$' + amount.toStringAsFixed(2);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Transactions')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        icon: const Icon(Icons.add),
        label: const Text('Add transaction'),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1000),
          child: _transactions.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.receipt_long_outlined, size: 52, color: colors.primary),
                        const SizedBox(height: 14),
                        Text('Your transactions will appear here',
                          style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w800),
                          textAlign: TextAlign.center),
                        const SizedBox(height: 7),
                        Text(
                          'Record household income and expenses manually. Your entries are currently temporary and will be stored permanently when the database layer is added.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: colors.onSurface.withValues(alpha: 0.62),
                          ),
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _showAddDialog,
                          icon: const Icon(Icons.add),
                          label: const Text('Add your first transaction'),
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
                  itemCount: _transactions.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (context, index) {
                    final item = _transactions[index];
                    final isIncome = item.type == _EntryType.income;
                    return Card(
                      elevation: 0,
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: (isIncome ? Colors.green : colors.primary)
                              .withValues(alpha: 0.12),
                          child: Icon(
                            isIncome ? Icons.south_west : Icons.north_east,
                            color: isIncome ? Colors.green : colors.primary,
                          ),
                        ),
                        title: Text(item.title,
                          style: const TextStyle(fontWeight: FontWeight.w700)),
                        subtitle: Text(item.category + ' · ' +
                            item.date.toLocal().toString().split(' ').first),
                        trailing: Text(
                          (isIncome ? '+' : '−') + _money(item.amount),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: isIncome ? Colors.green : colors.onSurface,
                          ),
                        ),
                        onLongPress: () => setState(() => _transactions.removeAt(index)),
                      ),
                    );
                  },
                ),
        ),
      ),
    );
  }
}
