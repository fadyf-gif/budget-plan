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
  handMadePayoffTests();
  loanPayoffTests();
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

  GoalSuggestion find(Store s, String prefix) =>
      suggestions(s).firstWhere((g) => g.key.startsWith(prefix));

  test('nothing is saved until the household acts, and never twice', () async {
    final s = await couple();
    addTearDown(s.close);
    expect(await s.syncSuggestedGoals(), 0);
    expect(s.data.allGoals.where((g) => g.suggestionKey != null), isEmpty);
    final m = find(s, 'mortgage-');
    final id1 = await s.adoptSuggestion(m, 'active');
    final id2 = await s.adoptSuggestion(m, 'active');
    expect(id2, id1);
    expect(s.data.allGoals.where((g) => g.suggestionKey == m.key), hasLength(1));
    expect(s.data.goals.map((g) => g.suggestionKey), contains(m.key));
  });

  test('a suggested or postponed goal does not count in plans', () async {
    final s = await couple();
    addTearDown(s.close);
    final r = find(s, 'resp-');
    await s.adoptSuggestion(r, 'postponed');
    expect(s.data.goals.where((g) => g.suggestionKey != null), isEmpty);
    expect(s.data.proposedGoals.single.suggestionKey, r.key);
  });

  test('an edited goal is never overwritten by a later update', () async {
    final s = await couple();
    addTearDown(s.close);
    final m = find(s, 'mortgage-');
    final id = await s.adoptSuggestion(m, 'active');
    await s.save('goals', {'id': id, 'target_cents': 1234500, 'name': 'My payoff'});
    expect(byKey(s, m.key)!.customized, isTrue);
    final account = s.data.accounts.firstWhere((a) => a.name == 'Mortgage');
    await s.save('accounts', {'id': account.id, 'opening_cents': 30000000});
    await s.syncSuggestedGoals();
    final after = byKey(s, m.key)!;
    expect(after.name, 'My payoff');
    expect(after.targetCents, 1234500);
  });

  test('an untouched goal follows the records', () async {
    final s = await couple();
    addTearDown(s.close);
    final m = find(s, 'mortgage-');
    await s.adoptSuggestion(m, 'active');
    final repaidBefore = byKey(s, m.key)!.savedCents;
    final target = byKey(s, m.key)!.targetCents;
    final account = s.data.accounts.firstWhere((a) => a.name == 'Mortgage');
    await s.save('accounts', {'id': account.id, 'opening_cents': 30000000});
    expect(await s.syncSuggestedGoals(), greaterThan(0));
    // Paying a mortgage down is progress toward clearing it, not a smaller
    // target: what was borrowed does not change because some of it was paid.
    expect(byKey(s, m.key)!.savedCents, greaterThan(repaidBefore));
    expect(byKey(s, m.key)!.targetCents, target);
  });

  test('a mortgage goal is a payoff, not a pot to save up', () async {
    final s = await couple();
    addTearDown(s.close);
    await s.adoptSuggestion(find(s, 'mortgage-'), 'active');
    final goal = byKey(s, find(s, 'mortgage-').key)!;
    expect(s.data.isPayoffGoal(goal), isTrue);
    // A savings plan would price it as a sum to accumulate.
    expect(s.data.planFor(goal, s.today), isNull);

    final payoff = s.data.payoffFor(goal, s.today)!;
    final account = s.data.accounts.firstWhere((a) => a.name == 'Mortgage');
    expect(payoff.owingCents, s.data.balanceOf(account).abs());
    expect(payoff.cleared, isFalse);
    expect(payoff.percentDone, lessThan(100),
        reason: 'a debt still owing is never finished');
    expect(payoff.monthlyPaymentCents, greaterThan(0));
  });

  test('an ordinary savings goal is not treated as a payoff', () async {
    final s = await couple();
    addTearDown(s.close);
    final resp = find(s, 'resp-');
    await s.adoptSuggestion(resp, 'active');
    final goal = byKey(s, resp.key)!;
    expect(s.data.isPayoffGoal(goal), isFalse);
    expect(s.data.payoffFor(goal, s.today), isNull);
  });

  test('a removed suggestion stays removed and can be restored', () async {
    final s = await couple();
    addTearDown(s.close);
    final r = find(s, 'resp-');
    await s.adoptSuggestion(r, 'dismissed');
    await s.syncSuggestedGoals();
    expect(byKey(s, r.key)!.suggestionState, 'dismissed');
    expect(s.data.proposedGoals, isEmpty);
    await s.adoptSuggestion(r, 'suggested');
    expect(byKey(s, r.key)!.suggestionState, 'suggested');
    expect(s.data.allGoals.where((g) => g.suggestionKey == r.key), hasLength(1));
  });

  test('priority can be changed and is kept', () async {
    final s = await couple();
    addTearDown(s.close);
    final g = suggestions(s).last;
    final id = await s.adoptSuggestion(g, 'active');
    await s.save('goals', {'id': id, 'priority': 1});
    await s.syncSuggestedGoals();
    expect(s.data.allGoals.firstWhere((x) => x.id == id).priority, 1);
  });

  test('a goal that no longer applies is archived only if untouched', () async {
    final s = await couple();
    addTearDown(s.close);
    final m = find(s, 'mortgage-');
    final id = await s.adoptSuggestion(m, 'active');
    final account = s.data.accounts.firstWhere((a) => a.name == 'Mortgage');
    await s.save('accounts', {'id': account.id, 'opening_cents': 0});
    await s.syncSuggestedGoals();
    expect(s.data.allGoals.firstWhere((g) => g.id == id).archived, isTrue);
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
    await s.adoptSuggestion(suggestions(s).first, 'active');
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

/// A goal made by hand, not adopted from a suggestion. This is the path the
/// household actually used, and before this it could only ever be savings.
void handMadePayoffTests() {
  group('a goal made by hand', () {
    test('can be about clearing a debt', () async {
      final s = await memoryStore();
      addTearDown(s.close);
      final account = await s.save('accounts', {
        'name': 'Mortgage',
        'kind': 'mortgage',
        'opening_cents': -27660000,
        'as_of': '2026-01-01',
      });
      await s.save('mortgages', {
        'account_id': account,
        'original_cents': 50000000,
        'original_months': 300,
        'remaining_months': 228,
        'rate_bps': 489,
        'frequency': 'monthly',
        'payment_cents': 288000,
      });
      // What the form writes when "Pay off a debt" is chosen: the figures
      // come from the debt, not from anything typed in.
      final owing = s.data.balanceOf(s.data.account(account)!).abs();
      await s.save('goals', {
        'name': 'Pay off the mortgage',
        'kind': 'short',
        'category': 'Debt payoff',
        'linked_account_id': account,
        'target_cents': 50000000,
        'saved_cents': 50000000 - owing,
        'target_date': '2031-06-01',
        'frequency': 'monthly',
      });

      final goal = s.data.goals.single;
      expect(s.data.isPayoffGoal(goal), isTrue);
      expect(s.data.planFor(goal, s.today), isNull,
          reason: 'it is not a sum to accumulate');

      final payoff = s.data.payoffFor(goal, s.today)!;
      expect(payoff.owingCents, owing);
      expect(payoff.originalCents, 50000000);
      expect(payoff.repaidCents, 50000000 - owing);
      expect(payoff.percentDone, greaterThan(0));
      expect(payoff.percentDone, lessThan(100));
      expect(payoff.monthlyPaymentCents, greaterThan(0));
      expect(payoff.progressUnknown, isFalse);
    });

    test('without the original amount it admits it cannot show progress',
        () async {
      final s = await memoryStore();
      addTearDown(s.close);
      final account = await s.save('accounts', {
        'name': 'Car loan',
        'kind': 'loan',
        'opening_cents': -1800000,
        'as_of': '2026-01-01',
      });
      await s.save('goals', {
        'name': 'Clear the car loan',
        'kind': 'short',
        'category': 'Debt payoff',
        'linked_account_id': account,
        'target_cents': 1800000,
        'saved_cents': 0,
        'target_date': '2029-01-01',
        'frequency': 'monthly',
      });
      final payoff = s.data.payoffFor(s.data.goals.single, s.today)!;
      expect(payoff.progressUnknown, isTrue);
      expect(payoff.percentDone, 0);
      expect(payoff.owingCents, 1800000);
      // No terms recorded, so no payoff date is invented.
      expect(payoff.clearedOn, isNull);
    });

    test('an ordinary savings goal is untouched by any of this', () async {
      final s = await memoryStore();
      addTearDown(s.close);
      await s.save('goals', {
        'name': 'Vacation',
        'kind': 'short',
        'category': 'Vacation',
        'target_cents': 500000,
        'saved_cents': 100000,
        'target_date': '2027-07-01',
        'frequency': 'monthly',
      });
      final goal = s.data.goals.single;
      expect(s.data.isPayoffGoal(goal), isFalse);
      expect(s.data.payoffFor(goal, s.today), isNull);
      expect(s.data.planFor(goal, s.today), isNotNull);
    });
  });
}

/// Every debt is worth clearing, not only a mortgage or a costly card.
void loanPayoffTests() {
  group('a loan', () {
    Future<Store> withLoan(String kind, {int? rateBps}) async {
      final s = await memoryStore();
      await s.save('accounts', {
        'name': 'Car loan',
        'kind': kind,
        'opening_cents': -1800000,
        'as_of': '2026-01-01',
        if (rateBps != null) 'rate_bps': rateBps,
      });
      return s;
    }

    test('is suggested as a goal to pay off', () async {
      final s = await withLoan('loan', rateBps: 620);
      addTearDown(s.close);
      final loan =
          suggestGoals(Planning(s.data, s.today)).singleWhere(
              (g) => g.name == 'Pay off Car loan');
      expect(loan.category, 'Debt');
      expect(loan.targetCents, 1800000);
      expect(loan.rationale, contains('6.2%'));
      expect(loan.rationale, contains('saves interest'));
      await s.close();
    });

    test('once adopted it behaves as a payoff, not as savings', () async {
      final s = await withLoan('loan', rateBps: 620);
      addTearDown(s.close);
      final suggestion = suggestGoals(Planning(s.data, s.today))
          .singleWhere((g) => g.name == 'Pay off Car loan');
      await s.adoptSuggestion(suggestion, 'active');
      final goal = s.data.goals.single;
      expect(s.data.isPayoffGoal(goal), isTrue);
      expect(s.data.planFor(goal, s.today), isNull);
      expect(s.data.payoffFor(goal, s.today)!.owingCents, 1800000);
      await s.close();
    });

    test('says so when no rate is recorded rather than assuming one',
        () async {
      final s = await withLoan('loan');
      addTearDown(s.close);
      final loan = suggestGoals(Planning(s.data, s.today))
          .singleWhere((g) => g.name == 'Pay off Car loan');
      expect(loan.assumptions.join(), contains('No interest rate'));
      await s.close();
    });

    test('a mortgage with no terms recorded is still suggested', () async {
      final s = await memoryStore();
      addTearDown(s.close);
      await s.save('accounts', {
        'name': 'Mortgage',
        'kind': 'mortgage',
        'opening_cents': -27660000,
        'as_of': '2026-01-01',
      });
      final suggestions = suggestGoals(Planning(s.data, s.today));
      final mortgage =
          suggestions.singleWhere((g) => g.name == 'Pay off Mortgage');
      expect(mortgage.category, 'Mortgage');
      expect(mortgage.rationale, contains('rate and amortization'));
      await s.close();
    });

    test('a mortgage with terms is suggested once, not twice', () async {
      final s = await couple();
      addTearDown(s.close);
      final forMortgage = suggestGoals(Planning(s.data, s.today))
          .where((g) => g.linkedAccountId != null)
          .where((g) => s.data.account(g.linkedAccountId!)?.kind ==
              AccountKind.mortgage);
      expect(forMortgage, hasLength(1));
    });
  });
}
