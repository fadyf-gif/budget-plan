/// Which chequing account each earner's pay goes to.
library;

import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

Future<int> member(Store s, String name) =>
    s.save('members', {'name': name, 'role': 'earner', 'birth_year': 1990});
Future<int> job(Store s, int who, String label) => s.save('incomes', {
      'member_id': who,
      'label': label,
      'employment': 'employee',
      'amount_cents': 6000000,
      'per': 'annual',
    });
Future<int> bank(Store s, String name, {int? person, int? income, String kind = 'chequing'}) =>
    s.save('accounts', {
      'name': name,
      'kind': kind,
      'opening_cents': 0,
      'as_of': '2026-01-01',
      'salary_member_id': person,
      'salary_income_id': income,
    });

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('each earner has one salary account and it can move', () async {
    final s = await memoryStore();
    final a = await member(s, 'Ann');
    final b = await member(s, 'Ben');
    final one = await bank(s, 'Ann main', person: a);
    final two = await bank(s, 'Ben main', person: b);
    expect(s.data.salaryAccountFor(a)!.id, one);
    expect(s.data.salaryAccountFor(b)!.id, two);
    // Marking another account for Ann moves the mark.
    final three = await bank(s, 'Ann new', person: a);
    expect(s.data.salaryAccountFor(a)!.id, three);
    expect(s.data.account(one)!.salaryMemberId, isNull);
    expect(s.data.salaryAccountFor(b)!.id, two);
    await s.close();
  });

  test('a job links to one account and must be the earner\'s own', () async {
    final s = await memoryStore();
    final a = await member(s, 'Ann');
    final b = await member(s, 'Ben');
    final annJob = await job(s, a, 'Clinic');
    final benJob = await job(s, b, 'Shop');
    final x = await bank(s, 'Ann joint', person: a, income: annJob);
    expect(s.data.salaryAccountOfIncome(s.data.incomes.first)!.id, x);
    await expectLater(bank(s, 'Wrong', person: a, income: benJob),
        throwsA(anything));
    final y = await bank(s, 'Ann other', person: a, income: annJob);
    expect(s.data.account(x)!.salaryIncomeId, isNull);
    expect(s.data.salaryAccountOfIncome(s.data.incomes.first)!.id, y);
    await s.close();
  });

  test('only chequing accounts, and archiving keeps the mark intact', () async {
    final s = await memoryStore();
    final a = await member(s, 'Ann');
    final x = await bank(s, 'Ann main', person: a, income: await job(s, a, 'Clinic'));
    await s.save('accounts', {'id': x, 'name': 'Renamed'});
    expect(s.data.account(x)!.salaryIncomeId, isNotNull);
    final saver = await bank(s, 'Saver', kind: 'savings', person: a);
    expect(s.data.account(saver)!.salaryMemberId, isNull);
    await s.archive('accounts', x);
    expect(s.data.salaryAccountFor(a), isNull);
    expect(s.data.earnersWithoutSalaryAccount.map((m) => m.name), ['Ann']);
    await s.close();
  });

  test('deposits are not treated as income', () async {
    final s = await memoryStore();
    final a = await member(s, 'Ann');
    await job(s, a, 'Clinic');
    final x = await bank(s, 'Ann main', person: a);
    final before = s.data.cashFlow(s.today).netMonthlyCents;
    await s.save('entries', {
      'account_id': x,
      'entry_type': 'income',
      'amount_cents': 100000,
      'description': 'Gift',
      'category': 'Other',
      'occurred_on': '2026-06-10',
    });
    expect(s.data.cashFlow(s.today).netMonthlyCents, before);
    await s.close();
  });

  test('upgrades the ninth schema', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v9');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 9, onCreate: (db, _) => createSchemaVersion9(db)));
    await old.insert('accounts', {
      'id': 1,
      'name': 'Old',
      'kind': 'chequing',
      'opening_cents': 700,
      'as_of': '2026-01-01',
    });
    await old.close();
    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v9-backup').existsSync(), isTrue);
    expect(store.data.accounts.single.openingCents, 700);
    expect(store.data.accounts.single.salaryMemberId, isNull);
    await store.close();
    await folder.delete(recursive: true);
  });

  testWidgets('mark an account for pay on screen', (tester) async {
    useSize(tester, const Size(1280, 1000));
    final store = await memoryStore();
    await seed(store);
    final who = store.data.earners.first;
    await pumpApp(tester, store);
    await goTo(tester, 'Wealth');
    final target = store.data.openAccounts
        .firstWhere((a) => a.kind.name == 'chequing');
    await tapOn(tester, find.byTooltip('Edit ${target.name}'));
    await tapOn(tester, find.byKey(const ValueKey('salary_member_id-null')));
    await tapOn(tester, find.text(who.name).last);
    await tapOn(tester, find.text('Save'));
    expect(store.data.account(target.id)!.salaryMemberId, who.id);
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
