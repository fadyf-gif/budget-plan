/// Individual and family RESPs: who they are for, what goes in, and the
/// grants kept apart from the household's own money.
library;

import 'dart:convert';
import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/models.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/resp_funding.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

Future<int> child(Store s, String name, int born) => s.save(
    'members', {'name': name, 'role': 'dependant', 'birth_year': born});

Future<int> plan(Store s, String name, int monthly,
        {int? beneficiary, bool family = false, int? expected}) =>
    s.save('accounts', {
      'name': name,
      'kind': 'resp',
      'resp_plan': family ? 'family' : 'individual',
      'beneficiary_id': beneficiary,
      'opening_cents': 0,
      'as_of': '2026-01-01',
      'contribution_cents': monthly,
      'contribution_frequency': 'monthly',
      'expected_grant_cents': expected,
    });

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('a family plan shares contributions between its children', () async {
    final s = await memoryStore();
    final kai = await child(s, 'Kai', 2016);
    final lee = await child(s, 'Lee', 2022);
    final id = await plan(s, 'Family RESP', 50001, family: true);
    await s.setBeneficiaries(id, [kai, lee]);
    Account account() => s.data.account(id)!;

    expect([for (final m in s.data.beneficiariesOf(account())) m.name],
        ['Kai', 'Lee']);
    final yearly = account().annualContributionCents;
    expect(yearly, 600012);
    expect(s.data.respYearlyFor(kai) + s.data.respYearlyFor(lee), yearly);

    final funding = respFunding(s.data, account(), 2026);
    expect(funding.personalCents, yearly);
    // 20% of at most 2,500 for each child.
    expect(funding.basicCents, 100000);
    expect(funding.basicIsOwnFigure, isFalse);
    expect(funding.additionalCents, isNull);
    expect(funding.totalCents, yearly + 100000);
    // Grants are not counted as the household's contributions.
    expect(funding.personalCents, yearly);
    expect(s.data.horizonFor(account(), 2026).$1, 14);
    await s.close();
  });

  test('the yearly grant limit is per child across plans', () async {
    final s = await memoryStore();
    final kai = await child(s, 'Kai', 2020);
    final first = await plan(s, 'One', 20000, beneficiary: kai);
    final second = await plan(s, 'Two', 20000, beneficiary: kai);
    final total = [first, second].fold(
        0,
        (sum, id) =>
            sum + respFunding(s.data, s.data.account(id)!, 2026).basicCents!);
    expect(total, 50000);
    await s.close();
  });

  test('the household\'s own grant figure replaces the estimate', () async {
    final s = await memoryStore();
    final kai = await child(s, 'Kai', 2020);
    final id =
        await plan(s, 'One', 20000, beneficiary: kai, expected: 12345);
    final funding = respFunding(s.data, s.data.account(id)!, 2026);
    expect(funding.basicCents, 12345);
    expect(funding.basicIsOwnFigure, isTrue);
    await s.close();
  });

  test('beneficiaries and withdrawals are kept', () async {
    final s = await memoryStore();
    final kai = await child(s, 'Kai', 2016);
    final lee = await child(s, 'Lee', 2022);
    final id = await plan(s, 'Family RESP', 10000, family: true);
    await s.setBeneficiaries(id, [kai, lee]);
    await s.setBeneficiaries(id, [lee]);
    expect(s.data.respBeneficiaries.single.memberId, lee);
    await expectLater(s.delete('members', lee), throwsStateError);
    await s.save('resp_years', {
      'member_id': lee,
      'year': 2025,
      'contribution_cents': 100000,
      'withdrawal_cents': 5000,
    });
    expect(s.data.respYears.single.withdrawalCents, 5000);
    await s.close();
  });

  test('upgrades the seventh schema and restores its backups', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v7');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 7, onCreate: (db, _) => createSchemaVersion7(db)));
    await old.insert(
        'members', {'id': 1, 'name': 'Kai', 'role': 'dependant'});
    await old.insert('accounts', {
      'id': 1,
      'name': 'RESP',
      'kind': 'resp',
      'beneficiary_id': 1,
      'opening_cents': 500,
      'as_of': '2026-01-01',
    });
    await old.close();
    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v7-backup').existsSync(), isTrue);
    final account = store.data.accounts.single;
    expect((account.familyPlan, account.openingCents), (false, 500));
    expect(store.data.members.single.hasSin, isFalse);
    expect(store.data.beneficiariesOf(account).single.name, 'Kai');

    final backup = jsonDecode(await store.exportBackup()) as Map;
    backup['version'] = 7;
    (backup['tables'] as Map).remove('resp_beneficiaries');
    await store.restoreBackup(jsonEncode(backup));
    expect(store.data.accounts.single.beneficiaryId, 1);
    await store.close();
    await folder.delete(recursive: true);
  });

  testWidgets('set up a family plan on screen', (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    await child(store, 'Jo', 2023);
    await pumpApp(tester, store);
    await goTo(tester, 'Wealth');
    await tapOn(tester, find.byTooltip('Edit Robin RESP'));
    await tapOn(tester, find.byKey(const ValueKey('resp_plan-individual')));
    await tapOn(tester, find.text('Family plan (several children)').last);
    await tapOn(tester, find.widgetWithText(FilterChip, 'Robin'));
    await tapOn(tester, find.widgetWithText(FilterChip, 'Jo'));
    await tapOn(tester, find.text('Save'));
    final account =
        store.data.accounts.firstWhere((a) => a.name == 'Robin RESP');
    expect(account.familyPlan, isTrue);
    expect(account.beneficiaryId, isNull);
    expect(store.data.beneficiariesOf(account), hasLength(2));
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
