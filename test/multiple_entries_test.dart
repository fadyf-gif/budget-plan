/// Any number of every kind of record: created, edited, archived and added up
/// once each, and carried across the upgrade from the previous release.
library;

import 'dart:convert';
import 'dart:io';

import 'package:budget_plan/engine/schedule.dart';
import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/models.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/planning.dart';
import 'package:budget_plan/engine/protection.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

Future<int> account(Store s, String name, AccountKind kind, int cents,
        [Map<String, Object?> more = const {}]) =>
    s.save('accounts', {
      'name': name,
      'kind': kind.name,
      'opening_cents': cents,
      'as_of': '2026-01-01',
      ...more,
    });

Future<int> person(Store s, String name, {String role = 'earner'}) =>
    s.save('members', {'name': name, 'role': role});

Future<int> bill(Store s, String name, String category, int cents,
        [Map<String, Object?> more = const {}]) =>
    s.save('recurring', {
      'name': name,
      'category': category,
      'amount_cents': cents,
      ...more,
    });

int recurringAnnual(Store s) => s.data
    .obligations(s.today)
    .fold<int>(0, (sum, o) => sum + o.annualCents);

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('three of every kind of asset and debt, each counted once', () async {
    final s = await memoryStore();
    final ids = <AccountKind, List<int>>{};
    var assets = 0;
    var debts = 0;
    var value = 100000;
    for (final kind in AccountKind.values) {
      for (var n = 1; n <= 3; n++) {
        value += 1000;
        ids.putIfAbsent(kind, () => []).add(
            await account(s, '${kind.name} $n', kind, value));
        if (kind.isLiability) {
          debts += value;
        } else {
          assets += value;
        }
      }
    }
    expect(s.data.accounts, hasLength(AccountKind.values.length * 3));
    expect(s.data.assetsCents(), assets);
    expect(s.data.liabilitiesCents(), debts);
    expect(s.data.netWorthCents(), assets - debts);

    // Editing one leaves its neighbours alone.
    final [first, second, third] = ids[AccountKind.property]!;
    final before = s.data.balanceOf(s.data.account(first)!);
    await s.save('accounts', {'id': second, 'name': 'Cottage'});
    await s.setBalance(s.data.account(second)!, 500000);
    expect(s.data.balanceOf(s.data.account(first)!), before);
    expect(s.data.account(second)!.name, 'Cottage');
    expect(s.data.account(third)!.name, 'property 3');

    // Archiving removes it from totals and keeps the record.
    final total = s.data.assetsCents();
    final archived = s.data.balanceOf(s.data.account(third)!);
    await s.archive('accounts', third);
    expect(s.data.assetsCents(), total - archived);
    expect(s.data.account(third), isNotNull);
    await s.archive('accounts', third, archived: false);
    expect(s.data.assetsCents(), total);
    await s.close();
  });

  test('a home and a vehicle show equity without double counting', () async {
    final s = await memoryStore();
    final home = await account(s, 'House', AccountKind.property, 80000000);
    final car = await account(s, 'Van', AccountKind.vehicle, 3000000,
        {'make': 'Toyota', 'model': 'Sienna', 'model_year': 2022});
    await account(s, 'Mortgage', AccountKind.mortgage, 50000000,
        {'secured_by_id': home});
    await account(s, 'Home line', AccountKind.lineOfCredit, 1000000,
        {'secured_by_id': home});
    await account(
        s, 'Van loan', AccountKind.loan, 1200000, {'secured_by_id': car});
    expect(s.data.equityOf(s.data.account(home)!), 29000000);
    expect(s.data.equityOf(s.data.account(car)!), 1800000);
    expect(s.data.netWorthCents(), 29000000 + 1800000);
    expect(s.data.account(car)!.modelYear, 2022);
    await s.close();
  });

  test('several people, incomes and jobs add up and edit separately', () async {
    final s = await memoryStore();
    final people = [
      for (final name in ['Ana', 'Ben', 'Cara']) await person(s, name)
    ];
    var gross = 0;
    for (final (i, member) in people.indexed) {
      for (final (label, employment, cents) in [
        ('Day job', 'employee', 4000000 + i * 100000),
        ('Weekend job', 'employee', 1000000),
        ('Rental unit', 'other', 1200000),
      ]) {
        gross += cents;
        await s.save('incomes', {
          'member_id': member,
          'label': label,
          'employment': employment,
          'amount_cents': cents,
        });
      }
    }
    int totalGross() =>
        s.data.pay(2026).fold<int>(0, (sum, p) => sum + p.grossCents);
    expect(s.data.incomes, hasLength(9));
    expect(totalGross(), gross);

    final one = s.data.incomes.first;
    await s.save('incomes', {'id': one.id, 'amount_cents': 5000000});
    expect(totalGross(), gross - one.amountCents + 5000000);
    await s.archive('incomes', one.id);
    expect(totalGross(), gross - one.amountCents);
    expect(s.data.allIncomes, hasLength(9));

    // Archiving a person leaves their records but drops them from figures.
    final before = totalGross();
    final theirs = s.data.incomes
        .where((i) => i.memberId == people.last)
        .fold<int>(0, (sum, i) => sum + i.amountCents);
    await expectLater(s.delete('members', people.last), throwsStateError);
    await s.archive('members', people.last);
    expect(s.data.members, hasLength(2));
    expect(totalGross(), before - theirs);
    expect(s.data.member(people.last)!.name, 'Cara');
    await s.close();
  });

  test('several estimates, bills and goals are separate records', () async {
    final s = await memoryStore();
    final kid = await person(s, 'Kai', role: 'dependant');
    await s.setBudget('Groceries', 80000);
    await s.save('budgets', {
      'category': 'Groceries',
      'name': 'School lunches',
      'monthly_cents': 6000,
      'member_id': kid,
    });
    await s.save('budgets',
        {'category': 'Groceries', 'name': 'Bulk shop', 'monthly_cents': 9000});
    await s.setBudget('Groceries', 85000);
    expect(s.data.budgets, hasLength(3));
    expect(s.data.plannedByCategory(s.today)['Groceries'], 100000);

    for (var n = 1; n <= 3; n++) {
      await bill(s, 'Utility $n', 'Utilities', 1000 * n);
      await bill(s, 'Stream $n', 'Subscriptions', 500 * n);
      await s.save('goals', {
        'name': 'Goal $n',
        'kind': 'short',
        'target_cents': 100000 * n,
        'target_date': '2027-06-15',
      });
    }
    expect(recurringAnnual(s), (6000 + 3000) * 12);
    final second = s.data.goals[1];
    await s.save('goals', {'id': second.id, 'target_cents': 999900});
    expect(s.data.goals.map((g) => g.targetCents), [100000, 999900, 300000]);
    await s.archive('goals', second.id);
    expect(s.data.goals, hasLength(2));
    expect(s.data.allGoals, hasLength(3));
    await s.close();
  });

  test('each commitment is counted once however it was recorded', () async {
    final s = await memoryStore();
    final bank = await account(s, 'Chequing', AccountKind.chequing, 100000);
    final home = await account(s, 'Home loan', AccountKind.mortgage, 40000000);
    final rental =
        await account(s, 'Rental loan', AccountKind.mortgage, 20000000);
    for (final id in [home, rental]) {
      await s.save('mortgages', {
        'account_id': id,
        'remaining_months': 240,
        'rate_bps': 500,
        'payment_cents': id == home ? 250000 : 130000,
      });
    }
    await account(s, 'Visa', AccountKind.creditCard, 200000,
        {'min_payment_cents': 6000});
    final car = await account(s, 'Car loan', AccountKind.loan, 900000,
        {'min_payment_cents': 40000});
    await account(s, 'Student loan', AccountKind.studentLoan, 700000,
        {'min_payment_cents': 15000});

    // Nothing entered as a bill: the profiles and minimum payments count.
    const all = 250000 + 130000 + 6000 + 40000 + 15000;
    expect(recurringAnnual(s), all * 12);

    // One unlinked mortgage bill stands for one mortgage, not both.
    await bill(s, 'Mortgage payment', 'Mortgage', 260000);
    expect(recurringAnnual(s), (all - 250000 + 260000) * 12);

    // A bill linked to the car loan replaces only that minimum payment.
    await bill(s, 'Car', 'Car payments', 45000, {'debt_account_id': car});
    expect(recurringAnnual(s), (all - 250000 + 260000 - 40000 + 45000) * 12);

    // A premium counts once, whether or not it is also a bill.
    final base = recurringAnnual(s);
    final premiumBill = await bill(s, 'Car cover', 'Insurance', 12000);
    await s.save('policies', {
      'kind': 'auto',
      'premium_cents': 12000,
      'recurring_id': premiumBill,
    });
    expect(recurringAnnual(s), base + 144000);
    await s.save('policies', {
      'kind': 'home',
      'premium_cents': 120000,
      'frequency': 'annual',
      'account_id': bank,
    });
    expect(recurringAnnual(s), base + 144000 + 120000);
    await s.save('policies', {
      'kind': 'health',
      'premium_cents': 5000,
      'expiry_date': '2026-01-01',
    });
    expect(recurringAnnual(s), base + 144000 + 120000);

    // The same figure drives cash flow, categories and the adviser.
    final flow = s.data.cashFlow(s.today);
    expect(flow.recurringCents, monthlyFromAnnual(recurringAnnual(s)));
    final planned = s.data.plannedByCategory(s.today);
    expect(planned['Mortgage'], 260000 + 130000);
    expect(planned['Insurance'], 12000 + 10000);
    final spending = Planning(s.data, s.today).spending;
    expect(spending.mortgageCents, 390000);
    expect(spending.debtCents, 6000 + 45000 + 15000);
    await s.close();
  });

  test('coverage is protection, never money the household has', () async {
    final s = await memoryStore();
    final alex = await person(s, 'Alex');
    await s.save('incomes',
        {'member_id': alex, 'label': 'Salary', 'amount_cents': 9000000});
    await account(s, 'Chequing', AccountKind.chequing, 100000);
    for (final (kind, cents) in [
      ('life', 25000000),
      ('life', 10000000),
      ('critical', 5000000),
    ]) {
      await s.save('policies', {
        'member_id': alex,
        'kind': kind,
        'coverage_cents': cents,
        'premium_cents': 2000,
      });
    }
    expect(s.data.netWorthCents(), 100000);
    var need = protectionNeeds(Planning(s.data, s.today)).single;
    expect(need.lifeCoverCents, 35000000);
    await s.archive('policies', s.data.policies.first.id);
    need = protectionNeeds(Planning(s.data, s.today)).single;
    expect(need.lifeCoverCents, 10000000);
    await s.close();
  });

  test('joint owners are kept, replaced and backed up', () async {
    final s = await memoryStore();
    final a = await person(s, 'Ana');
    final b = await person(s, 'Ben');
    final c = await person(s, 'Cara');
    final joint = await account(
        s, 'Joint', AccountKind.savings, 100000, {'owner_id': a});
    await s.setJointOwners(joint, [a, b, c]);
    expect(s.data.ownersOf(s.data.account(joint)!).map((m) => m.name),
        ['Ana', 'Ben', 'Cara']);
    await s.setJointOwners(joint, [c]);
    expect(s.data.ownersOf(s.data.account(joint)!).map((m) => m.name),
        ['Ana', 'Cara']);
    expect(s.data.netWorthCents(), 100000);

    final backup = await s.exportBackup();
    await s.eraseAll();
    await s.restoreBackup(backup);
    expect(s.data.accountOwners, hasLength(1));

    // A backup from the previous release has no such table.
    final old = jsonDecode(backup) as Map<String, dynamic>;
    old['version'] = 3;
    (old['tables'] as Map).remove('account_owners');
    await s.restoreBackup(jsonEncode(old));
    expect(s.data.accountOwners, isEmpty);
    expect(s.data.members, hasLength(3));
    await s.close();
  });

  test('upgrades the previous release without losing records', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v3');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 3, onCreate: (db, _) => createSchemaVersion3(db)));
    await old.insert('members', {'id': 4, 'name': 'Alex', 'role': 'earner'});
    await old.insert('incomes',
        {'member_id': 4, 'label': 'Salary', 'amount_cents': 8000000});
    await old.insert('accounts', {
      'id': 9,
      'name': 'Chequing',
      'kind': 'chequing',
      'owner_id': 4,
      'opening_cents': 250000,
      'as_of': '2026-01-01',
    });
    await old.insert('entries', {
      'account_id': 9,
      'entry_type': 'expense',
      'amount_cents': 5000,
      'description': 'Food',
      'category': 'Groceries',
      'occurred_on': '2026-03-01',
    });
    await old.insert('budgets', {
      'id': 5,
      'category': 'Groceries',
      'monthly_cents': 90000,
      'is_estimate': 0,
    });
    await old.insert('policies', {
      'id': 6,
      'member_id': 4,
      'kind': 'life',
      'coverage_cents': 1000000,
      'label': 'Work plan',
    });
    await old.close();

    var store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v3-backup').existsSync(), isTrue);
    expect(store.data.budgets.single.id, 5);
    expect(store.data.budgets.single.monthlyCents, 90000);
    expect(store.data.budgets.single.isEstimate, isFalse);
    final policy = store.data.policies.single;
    expect((policy.id, policy.title, policy.coverageCents, policy.premiumCents),
        (6, 'Work plan', 1000000, 0));
    expect(store.data.netWorthCents(), 245000);
    expect(store.data.entries, hasLength(1));
    await store.save(
        'budgets', {'category': 'Groceries', 'name': 'Extra', 'monthly_cents': 1});
    await store.close();

    // The database itself refuses to drop history, even without the app.
    final raw = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(singleInstance: false));
    await raw.execute('PRAGMA foreign_keys = ON');
    await expectLater(raw.delete('members', where: 'id = 4'),
        throwsA(isA<DatabaseException>()));
    await expectLater(raw.delete('accounts', where: 'id = 9'),
        throwsA(isA<DatabaseException>()));
    expect(await raw.query('entries'), hasLength(1));
    await raw.close();

    store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(store.data.budgets, hasLength(2));
    await store.close();
    await folder.delete(recursive: true);
  });

  testWidgets('add a vehicle with its loan, policies and estimates on screen',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    await pumpApp(tester, store);

    await goTo(tester, 'Wealth');
    await tapOn(tester, find.text('Add account or debt'));
    await tapOn(tester, find.byKey(const ValueKey('kind-chequing')));
    await tester.tap(find.text('Vehicle').last);
    await tester.pumpAndSettle();
    await fill(tester, 'name', 'Family van');
    await fill(tester, 'opening_cents', '30000');
    await fill(tester, 'loan_balance_cents', '12000');
    await fill(tester, 'loan_payment_cents', '450');
    await tapOn(tester, find.text('Save'));
    final van = store.data.accounts.firstWhere((a) => a.name == 'Family van');
    expect(store.data.debtsSecuredBy(van.id).single.name, 'Family van loan');
    expect(store.data.equityOf(van), 1800000);

    // Editing again changes that loan instead of adding another.
    await tapOn(tester, find.byTooltip('Edit Family van'));
    await fill(tester, 'loan_balance_cents', '10000');
    await tapOn(tester, find.text('Save'));
    expect(store.data.debtsSecuredBy(van.id), hasLength(1));
    expect(store.data.equityOf(store.data.account(van.id)!), 2000000);
    expect(tester.takeException(), isNull);

    await goTo(tester, 'Spending');
    await tapOn(tester, find.text('Insurance'));
    await tapOn(tester, find.widgetWithText(FilledButton, 'Add'));
    await fill(tester, 'label', 'Term life');
    await tapOn(tester, find.byKey(const ValueKey('member_id-null')));
    await tester.tap(find.text('Alex').last);
    await tester.pumpAndSettle();
    await fill(tester, 'coverage_cents', '500000');
    await fill(tester, 'premium_cents', '35');
    await tapOn(tester, find.text('Save'));
    expect(store.data.policies.single.premiumCents, 3500);
    expect(find.text('Term life'), findsOneWidget);

    await tapOn(tester, find.text('Everyday'));
    await tapOn(tester, find.text('Add another'));
    await fill(tester, 'name', 'Bulk shop');
    await fill(tester, 'monthly_cents', '75');
    await tapOn(tester, find.text('Save'));
    expect(store.data.budgets.where((b) => b.category == 'Groceries'),
        hasLength(2));

    await goTo(tester, 'Goals');
    await tapOn(tester, find.byTooltip('More for Emergency fund'));
    await tapOn(tester, find.text('Archive'));
    expect(store.data.goals.map((g) => g.name), isNot(contains('Emergency fund')));
    expect(store.data.allGoals, hasLength(2));
    expect(tester.takeException(), isNull);
    await store.close();
  });

  for (final size in const [Size(412, 870), Size(800, 1280)]) {
    testWidgets('the new lists fit ${size.width.round()} wide', (tester) async {
      useSize(tester, size);
      final store = await memoryStore();
      await seed(store);
      await store.save('policies', {
        'member_id': store.data.members.first.id,
        'kind': 'disability',
        'label': 'Long-term disability through a very long employer plan name',
        'coverage_cents': 400000,
        'premium_cents': 4200,
        'renewal_date': '2027-01-01',
        'beneficiary': 'Household',
      });
      await pumpApp(tester, store);
      await tapOn(
          tester,
          find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text('Spending')));
      for (final tab in ['Insurance', 'Everyday', 'Bills']) {
        await tapOn(tester, find.text(tab));
        expect(tester.takeException(), isNull, reason: tab);
      }
      await store.close();
    });
  }
}
