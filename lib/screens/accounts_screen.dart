import 'package:flutter/material.dart';

import '../data/financial_database.dart';

class AccountsScreen extends StatefulWidget {
  const AccountsScreen({super.key});

  @override
  State<AccountsScreen> createState() => _AccountsScreenState();
}

class _AccountsScreenState extends State<AccountsScreen> {
  bool _loading = true;
  List<FinancialAccount> _accounts = [];

  static const _assetTypes = [
    'Chequing',
    'Savings',
    'Cash',
    'Investment',
    'Other asset',
  ];
  static const _liabilityTypes = [
    'Credit card',
    'Line of credit',
    'Personal loan',
    'Mortgage',
    'Other liability',
  ];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final accounts = await FinancialDatabase.instance.getAccounts();
    if (!mounted) return;
    setState(() {
      _accounts = accounts;
      _loading = false;
    });
  }

  String _money(int cents) {
    final value = cents.abs() / 100;
    return (cents < 0 ? '-\$' : '\$') + value.toStringAsFixed(2);
  }

  Future<void> _showAddAccount() async {
    final nameController = TextEditingController();
    final balanceController = TextEditingController(text: '0.00');
    var accountClass = AccountClass.asset;
    var accountType = _assetTypes.first;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) => Padding(
          padding: EdgeInsets.fromLTRB(
            20, 8, 20, MediaQuery.of(context).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Add account', style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 16),
                TextField(
                  controller: nameController,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'Account name',
                    hintText: 'e.g. Main chequing or Visa',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<AccountClass>(
                  value: accountClass,
                  decoration: const InputDecoration(labelText: 'Account class'),
                  items: const [
                    DropdownMenuItem(
                      value: AccountClass.asset,
                      child: Text('Asset — money you own'),
                    ),
                    DropdownMenuItem(
                      value: AccountClass.liability,
                      child: Text('Liability — money you owe'),
                    ),
                  ],
                  onChanged: (value) {
                    setSheetState(() {
                      accountClass = value ?? AccountClass.asset;
                      accountType = accountClass == AccountClass.asset
                          ? _assetTypes.first
                          : _liabilityTypes.first;
                    });
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  value: accountType,
                  decoration: const InputDecoration(labelText: 'Account type'),
                  items: (accountClass == AccountClass.asset
                          ? _assetTypes
                          : _liabilityTypes)
                      .map((type) => DropdownMenuItem(
                            value: type,
                            child: Text(type),
                          ))
                      .toList(),
                  onChanged: (value) =>
                      setSheetState(() => accountType = value ?? accountType),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: balanceController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Opening balance',
                    prefixText: '\$ ',
                    suffixText: 'CAD',
                    helperText: 'For liabilities, enter the amount currently owed.',
                  ),
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () async {
                      final amount = double.tryParse(
                        balanceController.text.trim().replaceAll(',', ''),
                      );
                      if (nameController.text.trim().isEmpty ||
                          amount == null ||
                          amount < 0) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Enter a name and a valid opening balance.'),
                          ),
                        );
                        return;
                      }
                      await FinancialDatabase.instance.addAccount(
                        name: nameController.text,
                        type: accountType,
                        accountClass: accountClass,
                        openingBalanceCents: (amount * 100).round(),
                      );
                      if (context.mounted) Navigator.of(sheetContext).pop(true);
                    },
                    icon: const Icon(Icons.add),
                    label: const Text('Save account'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    nameController.dispose();
    balanceController.dispose();
    if (saved == true) _refresh();
  }

  Future<void> _archive(FinancialAccount account) async {
    try {
      await FinancialDatabase.instance.archiveAccount(account.id);
      await _refresh();
    } on StateError catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final assets = _accounts
        .where((account) => !account.isLiability)
        .fold<int>(0, (sum, account) => sum + account.balanceCents);
    final liabilities = _accounts
        .where((account) => account.isLiability)
        .fold<int>(0, (sum, account) => sum + account.balanceCents);
    final netWorth = assets - liabilities;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Accounts'),
        actions: [
          IconButton(
            tooltip: 'Add account',
            onPressed: _showAddAccount,
            icon: const Icon(Icons.add),
          ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddAccount,
        icon: const Icon(Icons.add),
        label: const Text('Add account'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: _refresh,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
                children: [
                  Text(
                    'Your household balance sheet',
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Track what you own and what you owe across every account.',
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 18),
                  Card(
                    elevation: 0,
                    child: Padding(
                      padding: const EdgeInsets.all(18),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('ESTIMATED NET WORTH',
                              style: theme.textTheme.labelMedium),
                          const SizedBox(height: 6),
                          Text(
                            _money(netWorth),
                            style: theme.textTheme.headlineMedium?.copyWith(
                              fontWeight: FontWeight.w900,
                            ),
                          ),
                          const SizedBox(height: 14),
                          Row(
                            children: [
                              Expanded(
                                child: _BalanceSummary(
                                  label: 'Assets',
                                  value: _money(assets),
                                  color: Colors.green,
                                ),
                              ),
                              Expanded(
                                child: _BalanceSummary(
                                  label: 'Liabilities',
                                  value: _money(liabilities),
                                  color: theme.colorScheme.error,
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 22),
                  Row(
                    children: [
                      Text('All accounts',
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          )),
                      const Spacer(),
                      Text(_accounts.length.toString() + ' active'),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_accounts.isEmpty)
                    const Card(
                      child: Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('No accounts yet. Add an account to get started.'),
                      ),
                    )
                  else
                    ..._accounts.map((account) => Card(
                          elevation: 0,
                          margin: const EdgeInsets.only(bottom: 9),
                          child: ListTile(
                            leading: CircleAvatar(
                              child: Icon(_iconFor(account.type)),
                            ),
                            title: Text(account.name,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700)),
                            subtitle: Text(
                              account.type +
                                  (account.isLiability
                                      ? ' · Liability'
                                      : ' · Asset'),
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  _money(account.balanceCents),
                                  style: theme.textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  onSelected: (value) {
                                    if (value == 'archive') _archive(account);
                                  },
                                  itemBuilder: (context) => const [
                                    PopupMenuItem(
                                      value: 'archive',
                                      child: Text('Archive account'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        )),
                  const SizedBox(height: 12),
                  Text(
                    'Balances are calculated from opening balances and recorded entries. Transfers will be added to the transaction workflow next.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
    );
  }

  IconData _iconFor(String type) {
    switch (type) {
      case 'Chequing':
        return Icons.account_balance_outlined;
      case 'Savings':
        return Icons.savings_outlined;
      case 'Cash':
        return Icons.payments_outlined;
      case 'Investment':
        return Icons.trending_up;
      case 'Credit card':
        return Icons.credit_card_outlined;
      case 'Mortgage':
      case 'Personal loan':
      case 'Line of credit':
        return Icons.request_quote_outlined;
      default:
        return Icons.account_balance_wallet_outlined;
    }
  }
}

class _BalanceSummary extends StatelessWidget {
  const _BalanceSummary({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Theme.of(context).textTheme.bodySmall),
          const SizedBox(height: 3),
          Text(
            value,
            style: Theme.of(context).textTheme.titleMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
          ),
        ],
      );
}
