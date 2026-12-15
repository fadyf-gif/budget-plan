/// The yearly RRSP and TFSA update: room, deductions, carry-forward and the
/// reminders around them.
library;

import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/planning.dart';
import 'package:budget_plan/engine/registered_prompts.dart';
import 'package:budget_plan/engine/registered_room.dart';
import 'package:budget_plan/engine/rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

Future<(Store, int)> saver() async {
  final s = await memoryStore();
  final alex = await s.save(
      'members', {'name': 'Alex', 'role': 'earner', 'birth_year': 1988});
  await s.save('incomes',
      {'member_id': alex, 'label': 'Salary', 'amount_cents': 9000000});
  for (final kind in ['rrsp', 'tfsa', 'tfsa']) {
    await s.save('accounts', {
      'name': '$kind ${s.data.accounts.length}',
      'kind': kind,
      'owner_id': alex,
      'opening_cents': 0,
      'as_of': '2026-01-01',
    });
  }
  return (s, alex);
}

Set<PromptKind> kinds(Store s, [DateTime? on]) =>
    {for (final p in registeredPrompts(s.data, on ?? s.today)) p.kind};

Future<void> tfsa(Store s, int member, String kind, int cents,
        [String on = '2026-03-01']) =>
    s.save('tfsa_moves', {
      'member_id': member,
      'occurred_on': on,
      'kind': kind,
      'amount_cents': cents,
    });

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('contributions use room even when the deduction waits', () async {
    final (s, alex) = await saver();
    await s.save('tax_positions', {
      'member_id': alex,
      'year': 2026,
      'rrsp_limit_cents': 2000000,
      'rrsp_claim_cents': 0,
    });
    await s.save('rrsp_moves', {
      'member_id': alex,
      'occurred_on': '2026-02-01',
      'amount_cents': 500000,
    });
    var position = Planning(s.data, s.today).rrsp(s.data.members.single)!;
    expect(position.roomCents, 1500000);
    expect(position.claimCents, 0);
    expect(position.carryForwardCents, 500000);
    // The entered total and the record are the same money.
    await s.save('tax_positions', {
      'id': s.data.positions.single.id,
      'rrsp_contributed_cents': 500000,
    });
    position = Planning(s.data, s.today).rrsp(s.data.members.single)!;
    expect(position.roomCents, 1500000);
    await s.close();
  });

  test('last year is reconciled and carried into this one', () async {
    final (s, alex) = await saver();
    await s.save('tax_positions', {
      'member_id': alex,
      'year': 2025,
      'rrsp_contributed_cents': 800000,
      'rrsp_undeducted_cents': 100000,
    });
    expect(kinds(s), contains(PromptKind.reconcile));
    expect(carriedInto(s.data.position(alex, 2025)), isNull);
    await s.save('tax_positions', {
      'id': s.data.positions.single.id,
      'rrsp_deducted_cents': 600000,
    });
    expect(kinds(s), isNot(contains(PromptKind.reconcile)));
    expect(carriedInto(s.data.position(alex, 2025)), 300000);
    await s.close();
  });

  test('TFSA room covers every account and withdrawals return next year',
      () async {
    final (s, alex) = await saver();
    await s.save('tax_positions',
        {'member_id': alex, 'year': 2026, 'tfsa_room_cents': 1000000});
    await tfsa(s, alex, 'contribution', 600000);
    await tfsa(s, alex, 'withdrawal', 550000, '2026-04-01');
    var room = Planning(s.data, s.today).tfsa(s.data.members.single);
    expect((room.roomCents, room.confirmed), (400000, true));
    final year = tfsaYear(2026, s.data.tfsaMoves);
    expect((year.contributed, year.withdrawn), (600000, 550000));
    expect(kinds(s), contains(PromptKind.withdrawal));
    final next = tfsaRoom(
        year: 2027,
        moves: s.data.tfsaMoves,
        positions: s.data.positions);
    expect(next.roomCents, 400000 + tfsaLimitFor(2027) + 550000);

    await tfsa(s, alex, 'contribution', 500000, '2026-05-01');
    room = Planning(s.data, s.today).tfsa(s.data.members.single);
    expect(room.roomCents, -100000);
    expect(kinds(s), contains(PromptKind.overContribution));
    await s.close();
  });

  test('reminders follow the calendar and what is missing', () async {
    final (s, alex) = await saver();
    expect(kinds(s, DateTime.utc(2027, 1, 5)), {PromptKind.newYear});
    expect(kinds(s), {PromptKind.missingFigures});
    await s.save('tax_positions', {
      'member_id': alex,
      'year': 2026,
      'rrsp_limit_cents': 1000000,
      'tfsa_room_cents': 2000000,
    });
    expect(kinds(s), isEmpty);
    await s.save('rrsp_moves', {
      'member_id': alex,
      'occurred_on': '2026-02-01',
      'amount_cents': 1300000,
    });
    expect(kinds(s), {PromptKind.overContribution});
    await expectLater(s.delete('members', alex), throwsStateError);
    await s.close();
  });

  test('upgrades the sixth schema keeping registered records', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v6');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 6, onCreate: (db, _) => createSchemaVersion6(db)));
    await old.insert('members', {'id': 1, 'name': 'Alex', 'role': 'earner'});
    await old.insert('tax_positions',
        {'member_id': 1, 'year': 2026, 'rrsp_limit_cents': 100});
    await old.insert('tfsa_moves', {
      'member_id': 1,
      'occurred_on': '2026-01-02',
      'kind': 'contribution',
      'amount_cents': 500,
    });
    await old.close();
    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v6-backup').existsSync(), isTrue);
    expect(store.data.positions.single.rrspLimitCents, 100);
    expect(store.data.positions.single.confirmedOn, isNull);
    expect(store.data.tfsaMoves.single.amountCents, 500);
    await store.close();
    await folder.delete(recursive: true);
  });

  testWidgets('enter the yearly figures and choose to update the plan',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final (store, _) = await saver();
    await store.setSetting('onboarded', '1');
    await pumpApp(tester, store);
    expect(find.text('Registered savings to check'), findsOneWidget);
    await tapOn(tester, find.text('Enter figures'));
    await fill(tester, 'rrsp_limit_cents', '20000');
    await fill(tester, 'tfsa_room_cents', '15000');
    await tapOn(tester, find.text('Save'));
    expect(find.textContaining('Update the 2026 plan'), findsOneWidget);
    expect(store.data.accounts.first.roomCents, isNull);
    await tapOn(tester, find.text('Update plan'));
    expect([for (final a in store.data.accounts) a.roomCents],
        [2000000, 1500000, 1500000]);
    expect(store.data.positions.single.confirmedOn, isNotNull);
    expect(find.text('Registered savings to check'), findsNothing);
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
