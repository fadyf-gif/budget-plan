import 'dart:io';

import 'package:budget_plan/data/models.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/household.dart';
import 'package:budget_plan/engine/insights.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final today = DateTime(2026, 6, 15);

Future<Store> openStore([String path = inMemoryDatabasePath]) =>
    Store.open(factory: databaseFactoryFfi, path: path, clock: () => today);

Future<(int, int)> seed(Store s) async {
  final member = await s.save('members', {'name': 'Alex', 'role': 'earner'});
  await s.save('incomes', {
    'member_id': member,
    'label': 'Salary',
    'amount_cents': 9000000,
  });
  final bank = await s.save('accounts', {
    'name': 'Chequing',
    'kind': 'chequing',
    'opening_cents': 500000,
    'as_of': '2026-01-01',
  });
  return (member, bank);
}

void main() {
  setUpAll(sqfliteFfiInit);

  test('editing and deleting records recalculates and keeps history', () async {
    final s = await openStore();
    final (member, _) = await seed(s);
    final before = s.data.cashFlow(s.today).netMonthlyCents;

    final income = s.data.incomes.single;
    await s.save(
        'incomes', {'id': income.id, 'member_id': member, 'amount_cents': 12000000});
    expect(s.data.cashFlow(s.today).netMonthlyCents, greaterThan(before));

    await s.save('deductions', {
      'member_id': member,
      'label': 'Union dues',
      'kind': 'pretax',
      'amount_cents': 5000,
    });
    // A person with records cannot be removed from underneath them.
    await expectLater(s.delete('members', member), throwsStateError);
    expect(s.data.members, hasLength(1));
    await s.delete('incomes', income.id);
    await s.delete('deductions', s.data.deductions.single.id);
    await s.delete('members', member);
    expect(s.data.members, isEmpty);
    expect(s.data.incomes, isEmpty);
    expect(s.data.deductions, isEmpty);
    expect(s.data.accounts, hasLength(1));

    final history = await s.history(table: 'incomes', rowId: income.id);
    expect(history.map((h) => h['action']), ['deleted', 'changed', 'added']);
    await s.close();
  });

  test('balances, transfers, corrections and net worth', () async {
    final s = await openStore();
    final (_, bank) = await seed(s);
    final card = await s.save('accounts', {
      'name': 'Visa',
      'kind': 'creditCard',
      'opening_cents': 0,
      'as_of': '2026-01-01',
    });
    Future<void> entry(String type, int cents, int account, [int? to]) =>
        s.save('entries', {
          'account_id': account,
          'destination_account_id': to,
          'entry_type': type,
          'amount_cents': cents,
          'description': type,
          'category': 'Groceries',
          'occurred_on': '2026-06-10',
        });
    await entry('income', 100000, bank);
    await entry('expense', 30000, card);
    await entry('transfer', 30000, bank, card);
    expect(s.data.balanceOf(s.data.account(bank)!), 570000);
    expect(s.data.balanceOf(s.data.account(card)!), 0);
    expect(s.data.netWorthCents(), 570000);
    expect(s.data.actualByCategory(s.today), {'Groceries': 30000});
    expect(s.data.netWorthCents(on: DateTime.utc(2026, 5, 31)), 500000);

    await s.setBalance(s.data.account(bank)!, 400000);
    expect(s.data.netWorthCents(), 400000);
    final history = s.data.netWorthHistory(s.today);
    expect(history.first.$2, 500000);
    expect(history.last.$2, 400000);

    await expectLater(s.delete('accounts', card), throwsStateError);
    await s.archive('accounts', card);
    expect(s.data.entries.any((e) => e.destinationId == card), isTrue);
    expect(s.data.openAccounts.any((a) => a.id == card), isFalse);
    expect(s.data.netWorthCents(), 400000);
    await s.close();
  });

  test('database rejects invalid amounts', () async {
    final s = await openStore();
    final (_, bank) = await seed(s);
    await expectLater(
        s.save('entries', {
          'account_id': bank,
          'entry_type': 'expense',
          'amount_cents': -5,
          'description': 'bad',
          'category': 'x',
          'occurred_on': '2026-06-10',
        }),
        throwsA(isA<DatabaseException>()));
    await s.close();
  });

  test('multiple earners, members with no income and unknown pay', () async {
    final s = await openStore();
    await seed(s);
    await s.save('members', {'name': 'Kid', 'role': 'dependant'});
    final other = await s.save('members', {'name': 'Sam', 'role': 'earner'});
    var flow = s.data.cashFlow(s.today);
    expect(flow.incomeComplete, isFalse);
    expect(s.data.pay(2026), hasLength(2));

    await s.save('incomes', {
      'member_id': other,
      'label': 'Contract',
      'employment': 'self_employed',
      'amount_cents': 6000000,
    });
    expect(s.data.payFor(s.data.member(other)!, 2026).source, PaySource.missing);

    final income = s.data.incomes.firstWhere((i) => i.memberId == other);
    await s.save('incomes', {
      'id': income.id,
      'net_per_pay_cents': 200000,
      'frequency': 'biweekly',
    });
    final pay = s.data.payFor(s.data.member(other)!, 2026);
    expect(pay.source, PaySource.confirmed);
    expect(pay.netCents, 5200000);
    flow = s.data.cashFlow(s.today);
    expect(flow.incomeComplete, isTrue);
    await s.close();
  });

  test('hourly pay, payroll RRSP and savings allocation', () async {
    final s = await openStore();
    final member = await s.save('members', {'name': 'Jo', 'role': 'earner'});
    await s.save('incomes', {
      'member_id': member,
      'label': 'Wage',
      'basis': 'hourly',
      'amount_cents': 3000,
      'hours_x100': 3750,
    });
    await s.save('accounts', {
      'name': 'Group RRSP',
      'kind': 'rrsp',
      'owner_id': member,
      'as_of': '2026-01-01',
      'contribution_cents': 10000,
      'contribution_frequency': 'biweekly',
      'via_payroll': 1,
    });
    await s.save('accounts', {
      'name': 'TFSA',
      'kind': 'tfsa',
      'owner_id': member,
      'as_of': '2026-01-01',
      'contribution_cents': 20000,
    });
    final pay = s.data.payFor(s.data.member(member)!, 2026);
    expect(pay.grossCents, 5850000);
    expect(pay.payrollRrspCents, 260000);
    expect(pay.rrspSavingsCents, greaterThan(0));
    final flow = s.data.cashFlow(s.today);
    expect(flow.savingsCents, 20000);
    expect(flow.payrollSavingsCents, 21667);
    await s.close();
  });

  test('insights need complete data and show their arithmetic', () async {
    final s = await openStore();
    await seed(s);
    expect(buildInsights(s.data, s.today), isEmpty);
    await s.save('recurring', {
      'name': 'Insurance',
      'category': 'Insurance',
      'amount_cents': 120000,
      'frequency': 'annual',
      'payment_date': '2026-07-01',
    });
    final titles = buildInsights(s.data, s.today).map((i) => i.title).join('\n');
    expect(titles, contains('surplus'));
    expect(titles, contains('months of expenses'));
    expect(titles, contains(r'$100 a month'));
    expect(s.data.upcoming(s.today), hasLength(1));
    await s.close();
  });

  test('backup restores exactly and rejects bad files without loss', () async {
    final s = await openStore();
    await seed(s);
    final backup = await s.exportBackup();
    await s.eraseAll();
    expect(s.data.members, isEmpty);
    await s.restoreBackup(backup);
    expect(s.data.members.single.name, 'Alex');
    expect(s.data.netWorthCents(), 500000);
    await expectLater(s.restoreBackup('nonsense'), throwsFormatException);
    await expectLater(
        s.restoreBackup(backup.replaceFirst('"Alex"', 'null')),
        throwsA(isA<DatabaseException>()));
    expect(s.data.members.single.name, 'Alex');
    await s.close();
  });

  test('records survive closing and reopening', () async {
    final dir = await Directory.systemTemp.createTemp('fp');
    final path = '${dir.path}/data.sqlite';
    var s = await openStore(path);
    await seed(s);
    await s.setSetting('palette', 'sand');
    await s.close();
    s = await openStore(path);
    expect(s.data.members.single.name, 'Alex');
    expect(s.data.settings['palette'], 'sand');
    await s.close();
    await dir.delete(recursive: true);
  });

  test('upgrades a first-release database without losing records', () async {
    final dir = await Directory.systemTemp.createTemp('fp');
    final path = '${dir.path}/budget_planner.sqlite';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
          version: 1,
          onCreate: (db, _) async {
            await db.execute(
                'CREATE TABLE households (id INTEGER PRIMARY KEY, name TEXT, currency_code TEXT, created_at TEXT)');
            await db.execute(
                'CREATE TABLE accounts (id INTEGER PRIMARY KEY, household_id INTEGER, name TEXT, account_type TEXT, account_class TEXT, opening_balance_cents INTEGER, archived INTEGER DEFAULT 0, created_at TEXT)');
            await db.execute(
                'CREATE TABLE entries (id INTEGER PRIMARY KEY, household_id INTEGER, account_id INTEGER REFERENCES accounts(id), destination_account_id INTEGER, entry_type TEXT, amount_cents INTEGER, description TEXT, category TEXT, occurred_at TEXT, notes TEXT)');
            await db.execute(
                'CREATE TABLE goals (id INTEGER PRIMARY KEY, household_id INTEGER, name TEXT, target_cents INTEGER, saved_cents INTEGER, months INTEGER, term TEXT, created_at TEXT)');
            await db.execute(
                'CREATE INDEX idx_entries_account_date ON entries(account_id, occurred_at)');
            await db.insert('households', {'id': 1, 'name': 'The Nest'});
            await db.insert('accounts', {
              'id': 1,
              'name': 'Visa',
              'account_type': 'Credit card',
              'account_class': 'liability',
              'opening_balance_cents': 12345,
              'archived': 0,
              'created_at': '2026-02-03T10:00:00',
            });
            await db.insert('entries', {
              'id': 7,
              'account_id': 1,
              'entry_type': 'expense',
              'amount_cents': 100,
              'description': 'Coffee',
              'category': 'Restaurants',
              'occurred_at': '2026-03-04T08:00:00',
            });
          },
        ));
    await old.close();

    final s = await openStore(path);
    expect(s.data.name, 'The Nest');
    final account = s.data.accounts.single;
    expect(account.kind, AccountKind.creditCard);
    expect(s.data.balanceOf(account), 12445);
    expect(s.data.entries.single.id, 7);
    expect(File('$path.v1-backup').existsSync(), isTrue);
    await s.close();
    await dir.delete(recursive: true);
  });

  test('imports the household kept in preferences once', () async {
    final s = await openStore();
    const json =
        '{"members":[{"name":"Alex","role":"Income earner","gross":80000,"rrsp":4000,"other":0,"rrspBalance":10000,"tfsa":0,"tfsaBalance":0},'
        '{"name":"Kid","role":"Financial dependant","resp":2500,"respBalance":3000}],'
        '"payments":[{"title":"Rent","amount":2000,"category":"Housing","interval":"Monthly","recurring":true},'
        '{"title":"Food","amount":650.5,"category":"Groceries","recurring":false}]}';
    await s.importLegacyHousehold(json);
    await s.importLegacyHousehold(json);
    expect(s.data.members, hasLength(2));
    expect(s.data.incomes.single.amountCents, 8000000);
    expect(s.data.accounts.map((a) => a.kind),
        [AccountKind.rrsp, AccountKind.resp]);
    expect(s.data.recurring.single.amountCents, 200000);
    expect(s.data.budgets.single.monthlyCents, 65050);
    await s.close();
  });
}
