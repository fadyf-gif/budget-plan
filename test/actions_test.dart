import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/models.dart';
import 'package:budget_plan/engine/actions.dart';
import 'package:budget_plan/engine/advisor.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

Recommendation rec(String id, {int? amount}) => Recommendation(
      id: id,
      severity: Severity.important,
      title: 'Do $id',
      why: 'Because $id',
      when: 'Soon',
      impact: 'Helps',
      ifNot: 'Hurts',
      principle: 'Principle',
      confidence: Confidence.high,
      amountCents: amount,
    );

void main() {
  test('a tracked recommendation becomes one live action', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final r = rec('emergency', amount: 500000);
    final id = await store.save('actions', actionFrom(r, testDay));
    final item = store.data.actions.single;
    expect(item.id, id);
    expect(item.recKey, 'emergency');
    expect(item.status, ActionStatus.open);
    expect(item.amountCents, 500000);
    expect(item.live, isTrue);
    // The same recommendation cannot be tracked twice while it is live.
    await expectLater(
        store.save('actions', actionFrom(r, testDay)), throwsA(anything));
    expect(store.data.actions.length, 1);
  });

  test('finishing an action allows tracking the recommendation again',
      () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final r = rec('rrsp');
    final id = await store.save('actions', actionFrom(r, testDay));
    await store.save('actions',
        {'id': id, 'status': 'done', 'completed_on': '2026-06-20'});
    expect(store.data.actions.single.status, ActionStatus.done);
    expect(store.data.actions.single.completedOn, DateTime.utc(2026, 6, 20));
    await store.save('actions', actionFrom(r, testDay));
    expect(store.data.actions.length, 2);
    expect(store.data.actions.where((a) => a.live).length, 1);
  });

  test('invalid status is rejected by the database', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await expectLater(
        store.save('actions', {
          ...actionFrom(rec('x'), testDay),
          'status': 'bogus',
        }),
        throwsA(anything));
  });

  test('changes to actions are recorded in the history', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    final id = await store.save('actions', actionFrom(rec('a'), testDay));
    await store.save('actions', {'id': id, 'status': 'in_progress'});
    final history = await store.history(table: 'actions', rowId: id);
    expect(history.length, 2);
  });

  test('summary counts statuses, overdue and recent completions', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    Future<int> add(String key, {String? due, int? amount}) => store.save(
        'actions',
        {
          ...actionFrom(rec(key, amount: amount), testDay),
          'due_on': due,
        });
    await add('overdue', due: '2026-06-01');
    await add('future', due: '2026-09-01');
    final progress = await add('progress');
    await store.save('actions', {'id': progress, 'status': 'in_progress'});
    final done = await add('done', amount: 120000);
    await store.save('actions',
        {'id': done, 'status': 'done', 'completed_on': '2026-06-10'});
    final old = await add('old', amount: 30000);
    await store
        .save('actions', {'id': old, 'status': 'done', 'completed_on': '2026-01-02'});
    final dismissed = await add('dismissed');
    await store.save('actions', {'id': dismissed, 'status': 'dismissed'});

    final s = summarizeActions(store.data.actions, testDay);
    expect(s.open, 2);
    expect(s.inProgress, 1);
    expect(s.live, 3);
    expect(s.overdue, 1);
    expect(s.done, 2);
    expect(s.doneRecently, 1);
    expect(s.dismissed, 1);
    expect(s.completedAmountCents, 150000);
  });

  test('untracked and no-longer-recommended lists', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.save('actions', actionFrom(rec('a'), testDay));
    await store.save('actions', actionFrom(rec('gone'), testDay));
    final current = [rec('a'), rec('b'), rec('c')];
    expect(untracked(current, store.data.actions).map((r) => r.id), ['b', 'c']);
    expect(
        noLongerRecommended(store.data.actions, current).map((a) => a.recKey),
        ['gone']);
  });

  test('a backup keeps actions and an older backup still restores', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.save('actions', actionFrom(rec('keep'), testDay));
    final text = await store.exportBackup();
    await store.delete('actions', store.data.actions.single.id);
    expect(store.data.actions, isEmpty);
    await store.restoreBackup(text);
    expect(store.data.actions.single.recKey, 'keep');
  });

  test('upgrading from schema 12 adds the actions table and keeps data',
      () async {
    sqfliteFfiInit();
    final db = await databaseFactoryFfiNoIsolate
        .openDatabase(inMemoryDatabasePath);
    addTearDown(db.close);
    await createSchemaVersion11(db);
    await upgradeToVersion12(db);
    await db.insert('members', {'name': 'Sam', 'role': 'earner'});
    await upgradeToVersion13(db);
    await db.insert('actions', {
      'rec_key': 'x',
      'title': 'T',
      'status': 'open',
      'created_on': '2026-06-15',
    });
    expect((await db.query('members')).single['name'], 'Sam');
    expect((await db.query('actions')).length, 1);
  });
}
