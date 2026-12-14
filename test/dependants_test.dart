/// Dependants shared between several people, the rules around them, and one
/// record per person.
library;

import 'dart:convert';
import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/models.dart';
import 'package:budget_plan/data/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

Future<int> person(Store s, String name, String role, [int? born]) =>
    s.save('members', {'name': name, 'role': role, 'birth_year': born});

List<String> names(List<Member> members) =>
    [for (final m in members) m.name];

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('earners and dependants are linked many to many', () async {
    final s = await memoryStore();
    final ana = await person(s, 'Ana', 'earner');
    final ben = await person(s, 'Ben', 'earner');
    final kai = await person(s, 'Kai', 'dependant', 2020);
    final lee = await person(s, 'Lee', 'dependant', 2023);
    await s.setSupporters(kai, [ana, ben]);
    await s.setSupporters(lee, [ana]);
    Member m(int id) => s.data.member(id)!;
    expect(names(s.data.supportersOf(m(kai))), ['Ana', 'Ben']);
    expect(names(s.data.dependantsOf(m(ana))), ['Kai', 'Lee']);
    expect(names(s.data.dependantsOf(m(ben))), ['Kai']);

    await s.setSupporters(kai, [ben]);
    expect(names(s.data.dependantsOf(m(ana))), ['Lee']);
    expect(s.data.supporters, hasLength(2));
    await s.close();
  });

  test('a dependant cannot be responsible for a dependant', () async {
    final s = await memoryStore();
    final ana = await person(s, 'Ana', 'earner');
    final kai = await person(s, 'Kai', 'dependant');
    final lee = await person(s, 'Lee', 'dependant');
    await s.setSupporters(kai, [ana]);
    await expectLater(
        s.setSupporters(lee, [kai]), throwsA(isA<DatabaseException>()));
    await expectLater(
        s.setSupporters(ana, [ana]).then((_) => s.setSupporters(ana, [kai])),
        throwsA(isA<DatabaseException>()));
    await expectLater(s.save('members', {'id': ana, 'role': 'dependant'}),
        throwsA(isA<DatabaseException>()));
    await expectLater(s.save('members', {'id': kai, 'role': 'earner'}),
        throwsA(isA<DatabaseException>()));
    expect(s.data.supporters, hasLength(1));
    await s.close();
  });

  test('the same person is not added twice', () async {
    final s = await memoryStore();
    final alex = await person(s, 'Alex Roy', 'earner', 1988);
    await expectLater(
        person(s, ' alex  roy ', 'member', 1988), throwsStateError);
    await expectLater(person(s, 'Alex Roy', 'member'), throwsStateError);
    // A different birth year is a different person.
    final junior = await person(s, 'Alex Roy', 'dependant', 2021);
    await expectLater(s.save('members', {'id': junior, 'birth_year': 1988}),
        throwsStateError);
    await s.save('members', {'id': alex, 'retirement_age': 60});
    await s.archive('members', junior);
    await expectLater(
        person(s, 'Alex Roy', 'dependant', 2021), throwsStateError);
    expect(s.data.allMembers, hasLength(2));
    await s.close();
  });

  test('upgrade and older backups keep the recorded supporter', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v5');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 5, onCreate: (db, _) => createSchemaVersion5(db)));
    await old.insert('members', {'id': 1, 'name': 'Ana', 'role': 'earner'});
    await old.insert('members',
        {'id': 2, 'name': 'Kai', 'role': 'dependant', 'supported_by_id': 1});
    // Allowed before, and not valid: it is not carried over.
    await old.insert('members',
        {'id': 3, 'name': 'Lee', 'role': 'dependant', 'supported_by_id': 2});
    await old.close();

    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v5-backup').existsSync(), isTrue);
    expect(store.data.members, hasLength(3));
    expect(names(store.data.supportersOf(store.data.member(2)!)), ['Ana']);
    expect(store.data.supportersOf(store.data.member(3)!), isEmpty);

    final backup = jsonDecode(await store.exportBackup()) as Map;
    backup['version'] = 5;
    (backup['tables'] as Map).remove('dependant_supporters');
    await store.restoreBackup(jsonEncode(backup));
    expect(store.data.supporters.single.dependantId, 2);
    await store.close();
    await folder.delete(recursive: true);
  });

  testWidgets('choose two supporters on screen and see both relationships',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    await pumpApp(tester, store);
    await goTo(tester, 'Household');
    await tapOn(tester, find.byTooltip('Edit Robin'));
    await tapOn(tester, find.widgetWithText(FilterChip, 'Alex'));
    await tapOn(tester, find.widgetWithText(FilterChip, 'Sam'));
    await tapOn(tester, find.text('Save'));
    final robin = store.data.members.firstWhere((m) => m.name == 'Robin');
    expect(names(store.data.supportersOf(robin)), ['Alex', 'Sam']);
    expect(find.textContaining('Supported by Alex, Sam'), findsOneWidget);
    expect(find.textContaining('Supports Robin'), findsNWidgets(2));

    await tapOn(tester, find.text('Add member'));
    await fill(tester, 'name', 'sam');
    await tapOn(tester, find.text('Save'));
    expect(find.textContaining('already in the household'), findsOneWidget);
    await tapOn(tester, find.text('Cancel'));
    expect(store.data.members, hasLength(3));
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
