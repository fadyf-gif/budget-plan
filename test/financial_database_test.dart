import 'package:flutter_test/flutter_test.dart';

import 'package:budget_plan/data/financial_database.dart';

void main() {
  final database = FinancialDatabase.instance;

  setUpAll(() async {
    await database.initialize(databasePath: ':memory:');
  });

  setUp(() async {
    await database.database.delete('entries');
    await database.database.delete('accounts', where: 'id != 1');
    await database.database.update(
      'accounts',
      {'opening_balance_cents': 0, 'archived': 0},
      where: 'id = 1',
    );
  });

  tearDownAll(() async {
    await database.close();
  });

  test('income and expenses update an asset account balance', () async {
    final accountId = await database.addAccount(
      name: 'Main chequing',
      type: 'Chequing',
      accountClass: AccountClass.asset,
      openingBalanceCents: 100000,
    );

    await database.addEntry(
      accountId: accountId,
      entryType: 'income',
      amountCents: 25000,
      description: 'Paycheque',
      category: 'Income',
    );
    await database.addEntry(
      accountId: accountId,
      entryType: 'expense',
      amountCents: 5000,
      description: 'Groceries',
      category: 'Groceries',
    );

    final accounts = await database.getAccounts();
    final account = accounts.singleWhere((item) => item.id == accountId);
    expect(account.balanceCents, 120000);
  });

  test('a transfer between an asset and liability does not change net worth', () async {
    final cashId = await database.addAccount(
      name: 'Chequing',
      type: 'Chequing',
      accountClass: AccountClass.asset,
      openingBalanceCents: 100000,
    );
    final cardId = await database.addAccount(
      name: 'Credit card',
      type: 'Credit card',
      accountClass: AccountClass.liability,
      openingBalanceCents: 30000,
    );
    final before = await database.netWorthCents();

    await database.addEntry(
      accountId: cashId,
      destinationAccountId: cardId,
      entryType: 'transfer',
      amountCents: 10000,
      description: 'Card payment',
      category: 'Transfer',
    );

    final accounts = await database.getAccounts();
    expect(accounts.singleWhere((item) => item.id == cashId).balanceCents, 90000);
    expect(accounts.singleWhere((item) => item.id == cardId).balanceCents, 20000);
    expect(await database.netWorthCents(), before);
  });

  test('a credit card purchase increases the liability and reduces net worth', () async {
    final cardId = await database.addAccount(
      name: 'Credit card',
      type: 'Credit card',
      accountClass: AccountClass.liability,
      openingBalanceCents: 30000,
    );
    final before = await database.netWorthCents();

    await database.addEntry(
      accountId: cardId,
      entryType: 'expense',
      amountCents: 5000,
      description: 'Card purchase',
      category: 'Shopping',
    );

    final account = (await database.getAccounts())
        .singleWhere((item) => item.id == cardId);
    expect(account.balanceCents, 35000);
    expect(await database.netWorthCents(), before - 5000);
  });

  test('an account with transaction history cannot be archived', () async {
    final accountId = await database.addAccount(
      name: 'Savings',
      type: 'Savings',
      accountClass: AccountClass.asset,
      openingBalanceCents: 10000,
    );
    await database.addEntry(
      accountId: accountId,
      entryType: 'income',
      amountCents: 1000,
      description: 'Interest',
      category: 'Income',
    );

    expect(() => database.archiveAccount(accountId), throwsStateError);
  });

  test('transfers require two different accounts', () async {
    final accountId = await database.addAccount(
      name: 'Savings',
      type: 'Savings',
      accountClass: AccountClass.asset,
      openingBalanceCents: 10000,
    );

    expect(
      () => database.addEntry(
        accountId: accountId,
        destinationAccountId: accountId,
        entryType: 'transfer',
        amountCents: 1000,
        description: 'Invalid transfer',
        category: 'Transfer',
      ),
      throwsArgumentError,
    );
  });
}
