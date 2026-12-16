import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/models.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/goal_suggestions.dart';
import 'package:budget_plan/engine/planning.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

Future<Store> couple() async {
  final s = await memoryStore();
  await seed(s);
  await seedPlanning(s);
  return s;
}

List<GoalSuggestion> suggestions(Store s) =>
    suggestGoals(Planning(s.data, s.today));

Goal? byKey(Store s, String key) =>
    s.data.allGoals.where((g) => g.suggestionKey == key).firstOrNull;

void main() {
  test('a couple with a mortgage and a child gets all three core goals',
      () async {
    final s = await couple();
    addTearDown(s.close);
    final list = suggestions(s);
    final mortgage = list.firstWhere((g) => g.key.startsWith('mortgage-'));
    expect(mortgage.name, 'Pay Off Mortgage');
    final account = s.data.accounts.firstWhere((a) => a.name == 'Mortgage');
    expect(mortgage.linkedAccountId, account.id);
    expect(mortgage.targetCents, greaterThan(0));
    expect(mortgage.targetDate, isNotNull);

    final robin = s.data.members.firstWhere((m) => m.name == 'Robin');
    final resp = list.firstWhere((g) => g.key == 'resp-${robin.id}');
    expect(resp.linkedAccountId,
        s.data.accounts.firstWhere((a) => a.name == 'Robin RESP').id);
    expect(resp.savedCents, 650000);
    expect(resp.assumptions.join(' '), contains('confirmed'));

    // One retirement goal for each adult, each with their own figures.
    final retirement = list.where((g) => g.key.startsWith('retirement-')).toList();
    expect(retirement.length, 2);
    expect(retirement.map((g) => g.name).toSet(), {'Retirement: Alex', 'Retirement: Sam'});
    expect(retirement[0].savedCents, isNot(retirement[1].savedCents));
  });

  test('no mortgage, no child: neither goal is proposed', () async {
    final s = await memoryStore();
    addTearDown(s.close);
    await s.save('members', {'name': 'Alex', 'role': 'earner', 'birth_year': 1988});
    await s.save('incomes', {
      'member_id': s.data.members.single.id,
      'label': 'Salary',
      'amount_cents': 9000000
    });
    final list = suggestions(s);
    expect(list.any((g) => g.key.startsWith('mortgage-')), isFalse);
    expect(list.any((g) => g.key.startsWith('resp-')), isFalse);
  });

  test('syncing twice creates no duplicates and nothing is active yet',
      () async {
    final s = await couple();
    addTearDown(s.close);
    final first = await s.syncSuggestedGoals();
    expect(first, greaterThan(0));
    final count = s.data.allGoals.length;
    expect(await s.syncSuggestedGoals(), 0);
    expect(s.data.allGoals.length, count);
    // Proposed goals do not count in plans until accepted.
    expect(s.data.goals.where((g) => g.suggestionKey != null), isEmpty);
    expect(s.data.proposedGoals, isNotEmpty);
    final key = suggestions(s).first.key;
    await s.setSuggestionState(byKey(s, key)!.id, 'active');
    expect(s.data.goals.map((g) => g.suggestionKey), contains(key));
  });

  test('an edited goal is never overwritten by a later update', () async {
    final s = await couple();
    addTearDown(s.close);
    await s.syncSuggestedGoals();
    final key = suggestions(s).firstWhere((g) => g.key.startsWith('mortgage-')).key;
    final goal = byKey(s, key)!;
    await s.save('goals', {'id': goal.id, 'target_cents': 1234500, 'name': 'My payoff'});
    expect(byKey(s, key)!.customized, isTrue);
    // The mortgage balance changes; the household's edits stay.
    final account = s.data.accounts.firstWhere((a) => a.name == 'Mortgage');
    await s.save('accounts', {'id': account.id, 'opening_cents': 30000000});
    await s.syncSuggestedGoals();
    final after = byKey(s, key)!;
    expect(after.name, 'My payoff');
    expect(after.targetCents, 1234500);
  });

  test('an untouched goal follows the records', () async {
    final s = await couple();
    addTearDown(s.close);
    await s.syncSuggestedGoals();
    final key = suggestions(s).firstWhere((g) => g.key.startsWith('mortgage-')).key;
    final before = byKey(s, key)!.targetCents;
    final account = s.data.accounts.firstWhere((a) => a.name == 'Mortgage');
    await s.save('accounts', {'id': account.id, 'opening_cents': 30000000});
    await s.syncSuggestedGoals();
    expect(byKey(s, key)!.targetCents, lessThan(before));
  });

  test('a removed suggestion is not proposed again, and can be restored',
      () async {
    final s = await couple();
    addTearDown(s.close);
    await s.syncSuggestedGoals();
    final robin = s.data.members.firstWhere((m) => m.name == 'Robin');
    final goal = byKey(s, 'resp-${robin.id}')!;
    await s.setSuggestionState(goal.id, 'dismissed');
    await s.syncSuggestedGoals();
    expect(byKey(s, 'resp-${robin.id}')!.suggestionState, 'dismissed');
    expect(s.data.proposedGoals.any((g) => g.id == goal.id), isFalse);
    await s.setSuggestionState(goal.id, 'suggested');
    expect(s.data.proposedGoals.any((g) => g.id == goal.id), isTrue);
  });

  test('priority can be changed and is kept', () async {
    final s = await couple();
    addTearDown(s.close);
    await s.syncSuggestedGoals();
    final g = s.data.proposedGoals.last;
    await s.save('goals', {'id': g.id, 'priority': 1});
    await s.syncSuggestedGoals();
    expect(s.data.allGoals.firstWhere((x) => x.id == g.id).priority, 1);
  });

  test('high-interest debt is first and blocks registered-room goals', () async {
    final s = await couple();
    addTearDown(s.close);
    await s.save('accounts', {
      'name': 'Visa',
      'kind': 'creditCard',
      'opening_cents': 800000,
      'as_of': '2026-01-01',
      'rate_bps': 1999,
    });
    final list = suggestions(s);
    expect(list.first.priority, 1);
    expect(list.first.name, 'Pay off Visa');
    expect(list.any((g) => g.key.startsWith('tfsa-')), isFalse);
  });

  test('goals survive a backup and restore', () async {
    final s = await couple();
    addTearDown(s.close);
    await s.syncSuggestedGoals();
    final keys = s.data.allGoals.map((g) => g.suggestionKey).toSet();
    final text = await s.exportBackup();
    await s.restoreBackup(text);
    expect(s.data.allGoals.map((g) => g.suggestionKey).toSet(), keys);
  });

  test('upgrading from schema 13 adds goal suggestion columns, keeping goals',
      () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfiNoIsolate.openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    await createSchemaVersion11(db);
    await upgradeToVersion12(db);
    await upgradeToVersion13(db);
    await db.insert('goals', {'name': 'Trip', 'kind': 'short', 'target_cents': 100000});
    await upgradeToVersion14(db);
    final row = (await db.query('goals')).single;
    expect(row['name'], 'Trip');
    expect(row['suggestion_key'], isNull);
    expect(row['customized'], 0);
  });
}
