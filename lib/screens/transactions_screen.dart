import 'package:flutter/material.dart';

import '../data/financial_database.dart';

class TransactionsScreen extends StatefulWidget {
  const TransactionsScreen({super.key});

  @override
  State<TransactionsScreen> createState() => _TransactionsScreenState();
}

class _TransactionsScreenState extends State<TransactionsScreen> {
  final _descriptionController = TextEditingController();
  final _amountController = TextEditingController();
  final _categories = const [
    'Housing', 'Groceries', 'Transportation', 'Family', 'Dining',
    'Shopping', 'Healthcare', 'Entertainment', 'Income', 'Other',
  ];

  List<FinancialAccount> _accounts = [];
  List<Map<String, Object?>> _entries = [];
  bool _loading = true;
  String _category = 'Groceries';
  String _entryType = 'expense';
  int? _accountId;
  int? _destinationAccountId;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  @override
  void dispose() {
    _descriptionController.dispose();
    _amountController.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final database = FinancialDatabase.instance;
    final results = await Future.wait([
      database.getAccounts(),
      database.getEntries(),
    ]);
    if (!mounted) return;
    final accounts = results[0] as List<FinancialAccount>;
    setState(() {
      _accounts = accounts;
      _entries = results[1] as List<Map<String, Object?>>;
      _accountId = accounts.any((item) => item.id == _accountId)
          ? _accountId
          : (accounts.isEmpty ? null : accounts.first.id);
      _destinationAccountId = accounts.length > 1
          ? accounts.firstWhere((item) => item.id != _accountId).id
          : null;
      _loading = false;
    });
  }

  String _money(int cents) {
    final amount = cents.abs() / 100;
    return (cents < 0 ? '-\$' : '\$') + amount.toStringAsFixed(2);
  }

  String _accountName(int? id) {
    for (final account in _accounts) {
      if (account.id == id) return account.name;
    }
    return 'Unknown account';
  }

  Future<void> _showAddDialog() async {
    if (_accounts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Create an account before adding transactions.')),
      );
      return;
    }
    _descriptionController.clear();
    _amountController.clear();
    _entryType = 'expense';
    _category = 'Groceries';
    _accountId = _accounts.first.id;
    _destinationAccountId = _accounts.length > 1 ? _accounts[1].id : null;

    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final isTransfer = _entryType == 'transfer';
          final availableDestinations = _accounts
              .where((account) => account.id != _accountId)
              .toList();
          return Padding(
            padding: EdgeInsets.fromLTRB(
              20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Add financial entry',
                      style: Theme.of(context).textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          )),
                  const SizedBox(height: 16),
                  SegmentedButton<String>(
                    segments: const [
                      ButtonSegment(value: 'expense', label: Text('Expense')),
                      ButtonSegment(value: 'income', label: Text('Income')),
                      ButtonSegment(value: 'transfer', label: Text('Transfer')),
                    ],
                    selected: {_entryType},
                    onSelectionChanged: (selection) {
                      setSheetState(() {
                        _entryType = selection.first;
                        _category = _entryType == 'income'
                            ? 'Income'
                            : 'Groceries';
                        if (_entryType == 'transfer' &&
                            _accounts.length < 2) {
                          _destinationAccountId = null;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    controller: _descriptionController,
                    autofocus: true,
                    decoration: const InputDecoration(
                      labelText: 'Description',
                      hintText: 'e.g. Grocery shopping or salary',
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _amountController,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'Amount',
                      prefixText: '\$ ',
                      suffixText: 'CAD',
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<int>(
                    value: _accountId,
                    decoration: InputDecoration(
                      labelText: isTransfer ? 'From account' : 'Account',
                    ),
                    items: _accounts
                        .map((account) => DropdownMenuItem(
                              value: account.id,
                              child: Text(account.name),
                            ))
                        .toList(),
                    onChanged: (value) => setSheetState(() {
                      _accountId = value;
                      if (_destinationAccountId == value) {
                        final alternatives = _accounts
                            .where((account) => account.id != value)
                            .toList();
                        _destinationAccountId =
                            alternatives.isEmpty ? null : alternatives.first.id;
                      }
                    }),
                  ),
                  if (isTransfer) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int>(
                      value: availableDestinations.any(
                              (account) => account.id == _destinationAccountId)
                          ? _destinationAccountId
                          : null,
                      decoration:
                          const InputDecoration(labelText: 'To account'),
                      items: availableDestinations
                          .map((account) => DropdownMenuItem(
                                value: account.id,
                                child: Text(account.name),
                              ))
                          .toList(),
                      onChanged: (value) =>
                          setSheetState(() => _destinationAccountId = value),
                    ),
                    if (availableDestinations.isEmpty)
                      const Padding(
                        padding: EdgeInsets.only(top: 8),
                        child: Text('Add another account to make a transfer.'),
                      ),
                  ] else ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      value: _category,
                      decoration: const InputDecoration(labelText: 'Category'),
                      items: _categories
                          .where((item) => _entryType == 'income'
                              ? item == 'Income' || item == 'Other'
                              : item != 'Income')
                          .map((item) => DropdownMenuItem(
                                value: item,
                                child: Text(item),
                              ))
                          .toList(),
                      onChanged: (value) =>
                          setSheetState(() => _category = value ?? 'Other'),
                    ),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final description = _descriptionController.text.trim();
                        final amount = double.tryParse(
                          _amountController.text.trim().replaceAll(',', ''),
                        );
                        if (description.isEmpty ||
                            amount == null ||
                            amount <= 0 ||
                            _accountId == null ||
                            (isTransfer &&
                                (_destinationAccountId == null ||
                                    _destinationAccountId == _accountId))) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(
                              content: Text('Check the description, amount and account selection.'),
                            ),
                          );
                          return;
                        }
                        await FinancialDatabase.instance.addEntry(
                          accountId: _accountId!,
                          destinationAccountId:
                              isTransfer ? _destinationAccountId : null,
                          entryType: _entryType,
                          amountCents: (amount * 100).round(),
                          description: description,
                          category: isTransfer ? 'Transfer' : _category,
                        );
                        if (context.mounted) {
                          Navigator.of(sheetContext).pop(true);
                        }
                      },
                      icon: const Icon(Icons.check),
                      label: const Text('Save entry'),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (saved == true) _refresh();
  }

  Future<void> _deleteEntry(int id) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete entry?'),
        content: const Text('This will update the affected account balances.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await FinancialDatabase.instance.deleteEntry(id);
      _refresh();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Transactions'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddDialog,
        icon: const Icon(Icons.add),
        label: const Text('Add entry'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _entries.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.receipt_long_outlined,
                            size: 52, color: colors.primary),
                        const SizedBox(height: 14),
                        Text('No financial entries yet',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            )),
                        const SizedBox(height: 7),
                        const Text(
                          'Record income, expenses and transfers between your household accounts.',
                          textAlign: TextAlign.center,
                        ),
                        const SizedBox(height: 18),
                        FilledButton.icon(
                          onPressed: _showAddDialog,
                          icon: const Icon(Icons.add),
                          label: const Text('Add first entry'),
                        ),
                      ],
                    ),
                  ),
                )
              : RefreshIndicator(
                  onRefresh: _refresh,
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
                    itemCount: _entries.length,
                    separatorBuilder: (_, __) =>
                        const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final entry = _entries[index];
                      final type = entry['entry_type'] as String;
                      final amount = entry['amount_cents'] as int;
                      final sourceId = entry['account_id'] as int;
                      final destinationId =
                          entry['destination_account_id'] as int?;
                      final date = DateTime.parse(
                        entry['occurred_at'] as String,
                      ).toLocal();
                      final isIncome = type == 'income';
                      final isTransfer = type == 'transfer';
                      final title = entry['description'] as String;
                      final subtitle = isTransfer
                          ? _accountName(sourceId) +
                              ' → ' +
                              _accountName(destinationId) +
                              ' · ' +
                              date.toString().split(' ').first
                          : (entry['category'] as String) +
                              ' · ' +
                              _accountName(sourceId) +
                              ' · ' +
                              date.toString().split(' ').first;
                      return Card(
                        elevation: 0,
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: (isIncome
                                    ? Colors.green
                                    : isTransfer
                                        ? Colors.blue
                                        : colors.primary)
                                .withValues(alpha: 0.12),
                            child: Icon(
                              isIncome
                                  ? Icons.south_west
                                  : isTransfer
                                      ? Icons.swap_horiz
                                      : Icons.north_east,
                              color: isIncome
                                  ? Colors.green
                                  : isTransfer
                                      ? Colors.blue
                                      : colors.primary,
                            ),
                          ),
                          title: Text(title,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w700)),
                          subtitle: Text(subtitle),
                          trailing: Text(
                            (isIncome ? '+' : isTransfer ? '' : '−') +
                                _money(amount),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: isIncome
                                  ? Colors.green
                                  : isTransfer
                                      ? Colors.blue
                                      : colors.onSurface,
                            ),
                          ),
                          onLongPress: () =>
                              _deleteEntry(entry['id'] as int),
                        ),
                      );
                    },
                  ),
                ),
    );
  }
}
