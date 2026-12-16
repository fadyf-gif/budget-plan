/// Proves that the working database is encrypted, that an existing
/// unencrypted database is converted without losing a row, and that every
/// way it can go wrong leaves the household's records alone.
///
/// These tests run against real files, with the same SQLCipher library the
/// app ships, so a passing run is evidence about the file on disk and not
/// only about the app's own code.
library;

import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/encryption.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/services/secrets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _magic = 'SQLite format 3\u0000';

/// The plain SQLite header, as any other tool would read it.
Future<String> headerOf(String path) async {
  final handle = await File(path).open();
  final bytes = await handle.read(_magic.length);
  await handle.close();
  return String.fromCharCodes(bytes);
}

Future<bool> fileHolds(String path, String text) async {
  final bytes = await File(path).readAsBytes();
  final needle = text.codeUnits;
  for (var i = 0; i + needle.length <= bytes.length; i++) {
    var same = true;
    for (var j = 0; j < needle.length; j++) {
      if (bytes[i + j] != needle[j]) {
        same = false;
        break;
      }
    }
    if (same) return true;
  }
  return false;
}

void main() {
  sqfliteFfiInit();
  final factory = databaseFactoryFfiNoIsolate;

  late Directory folder;
  late String path;
  late MemorySecrets secrets;
  late DatabaseEncryption encryption;

  setUp(() async {
    folder = await Directory.systemTemp.createTemp('planner-encryption');
    path = '${folder.path}/budget_planner.sqlite';
    secrets = MemorySecrets();
    encryption = DatabaseEncryption(factory: factory, secrets: secrets);
  });

  tearDown(() async {
    if (await folder.exists()) await folder.delete(recursive: true);
  });

  /// An unencrypted database like the ones already on people's devices.
  Future<void> makePlainDatabase({String household = 'The Testers'}) async {
    final store = await Store.open(factory: factory, path: path);
    await store.setSetting('household_name', household);
    await store.close();
    expect(await headerOf(path), _magic, reason: 'should start unencrypted');
    expect(await fileHolds(path, household), isTrue,
        reason: 'an unencrypted database shows its contents');
  }

  test('the build really includes SQLCipher', () async {
    final version = await encryption.requireCipher();
    expect(version, isNotEmpty);
    // 4.x is the line that uses AES-256 with per-page HMAC.
    expect(version, startsWith('4.'));
    // Recorded so the build log names the library it actually loaded.
    final evidence =
        Directory('${Directory.current.path}/build/encryption-evidence');
    await evidence.create(recursive: true);
    await File('${evidence.path}/cipher_version.txt').writeAsString(version);
  });

  test('older unencrypted pre-upgrade copies are converted too', () async {
    await makePlainDatabase();
    // What earlier releases left beside the database.
    final stale = File('$path.v13-backup');
    await File(path).copy(stale.path);
    expect(await headerOf(stale.path), _magic);

    await encryption.prepare(path);
    expect(await headerOf(stale.path), isNot(_magic),
        reason: 'the older copy must not stay readable');
    expect(await fileHolds(stale.path, 'The Testers'), isFalse);
  });

  test('a fresh database is encrypted and holds no readable records',
      () async {
    final keyHex = await encryption.prepare(path);
    final store =
        await Store.open(factory: factory, path: path, keyHex: keyHex);
    await store.setSetting('household_name', 'The Testers');
    await store.close();

    expect(await headerOf(path), isNot(_magic));
    expect(await fileHolds(path, 'The Testers'), isFalse,
        reason: 'the household name must not be readable in the file');
    expect(await fileHolds(path, 'household_name'), isFalse,
        reason: 'not even the column and setting names are readable');
    expect(await databaseState(path), DatabaseState.encrypted);
  });

  test('the key is 256 bits of randomness, kept out of the database folder',
      () async {
    await encryption.prepare(path);
    final keyHex = secrets.values[databaseKeyName]!;
    expect(keyHex, matches(RegExp(r'^[0-9a-f]{64}$')));
    expect(newDatabaseKey(), isNot(newDatabaseKey()));
    for (final file in await folder.list().toList()) {
      final bytes = await File(file.path).readAsBytes();
      expect(String.fromCharCodes(bytes).contains(keyHex), isFalse,
          reason: 'the key must not be written beside the database');
    }
  });

  test('reopening with the stored key returns the same records', () async {
    final keyHex = await encryption.prepare(path);
    var store = await Store.open(factory: factory, path: path, keyHex: keyHex);
    await store.setSetting('household_name', 'The Testers');
    await store.close();

    final again = await encryption.prepare(path);
    expect(again, keyHex, reason: 'the key is reused, not replaced');
    store = await Store.open(factory: factory, path: path, keyHex: again);
    expect(store.data.name, 'The Testers');
    await store.close();
  });

  test('the wrong key cannot open the database', () async {
    final keyHex = await encryption.prepare(path);
    final store =
        await Store.open(factory: factory, path: path, keyHex: keyHex);
    await store.setSetting('household_name', 'The Testers');
    await store.close();

    await expectLater(
        Store.open(factory: factory, path: path, keyHex: newDatabaseKey()),
        throwsA(anything));
    // And with no key at all, which is how any ordinary SQLite tool reads it.
    await expectLater(
        factory.openDatabase(path,
            options: OpenDatabaseOptions(
                singleInstance: false,
                onOpen: (db) => db.rawQuery('SELECT * FROM settings'))),
        throwsA(anything));
  });

  test('a missing key never creates an empty database over the records',
      () async {
    final keyHex = await encryption.prepare(path);
    final store =
        await Store.open(factory: factory, path: path, keyHex: keyHex);
    await store.setSetting('household_name', 'The Testers');
    await store.close();
    final bytesBefore = await File(path).readAsBytes();

    secrets.values.clear();
    await expectLater(
        encryption.prepare(path), throwsA(isA<DatabaseEncryptionError>()));
    expect(await File(path).readAsBytes(), bytesBefore,
        reason: 'the database must be left untouched');

    // The records come back once the key is available again.
    secrets.values[databaseKeyName] = keyHex;
    final reopened =
        await Store.open(factory: factory, path: path, keyHex: keyHex);
    expect(reopened.data.name, 'The Testers');
    await reopened.close();
  });

  test('a damaged key is refused rather than used', () async {
    secrets.values[databaseKeyName] = 'not-a-key';
    await expectLater(
        encryption.prepare(path), throwsA(isA<DatabaseEncryptionError>()));
  });

  group('converting an existing unencrypted database', () {
    test('keeps every record and leaves nothing readable', () async {
      await makePlainDatabase();
      final store = await Store.open(factory: factory, path: path);
      await store.save(
          'members', {'name': 'Alex', 'role': 'earner', 'birth_year': 1991});
      await store.save('accounts', {
        'name': 'Chequing',
        'kind': 'chequing',
        'opening_cents': 123456,
        'as_of': '2026-01-01',
      });
      final before = store.data.accounts.length;
      await store.close();

      final keyHex = await encryption.prepare(path);
      expect(await headerOf(path), isNot(_magic));
      expect(await fileHolds(path, 'The Testers'), isFalse);
      expect(await fileHolds(path, 'Chequing'), isFalse);

      final after =
          await Store.open(factory: factory, path: path, keyHex: keyHex);
      expect(after.data.name, 'The Testers');
      expect(after.data.members.single.name, 'Alex');
      expect(after.data.accounts.length, before);
      expect(after.data.accounts.single.openingCents, 123456);
      await after.close();
    });

    test('carries the schema version, so no table is recreated', () async {
      await makePlainDatabase();
      final keyHex = await encryption.prepare(path);
      final db = await factory.openDatabase(path,
          options: OpenDatabaseOptions(
              singleInstance: false,
              onConfigure: (db) => applyKey(db, keyHex)));
      final rows = await db.rawQuery('PRAGMA user_version');
      await db.close();
      expect(rows.first.values.first, schemaVersion);
    });

    test('leaves no unencrypted copy behind', () async {
      await makePlainDatabase();
      await encryption.prepare(path);
      for (final file in await folder.list().toList()) {
        expect(await headerOf(file.path), isNot(_magic),
            reason: '${file.path} is still readable as plain SQLite');
      }
    });

    test('does nothing the second time', () async {
      await makePlainDatabase();
      final keyHex = await encryption.prepare(path);
      final bytes = await File(path).readAsBytes();
      final again = await encryption.prepare(path);
      expect(again, keyHex);
      expect(await File(path).readAsBytes(), bytes);
    });

    test('an interrupted conversion is rolled back and retried', () async {
      await makePlainDatabase();
      // What a crash part way through leaves behind: a half-written
      // encrypted file beside the untouched original.
      await File('$path.encrypting').writeAsBytes([1, 2, 3, 4]);

      final keyHex = await encryption.prepare(path);
      expect(File('$path.encrypting').existsSync(), isFalse);
      final store =
          await Store.open(factory: factory, path: path, keyHex: keyHex);
      expect(store.data.name, 'The Testers');
      await store.close();
    });

    test('an interrupted swap puts the original database back', () async {
      await makePlainDatabase();
      // The crash happened between removing the original and renaming the
      // encrypted replacement, so only the safety copy is left.
      await File(path).rename('$path.pre-encryption');
      await File('$path.encrypting').writeAsBytes([1, 2, 3, 4]);

      final keyHex = await encryption.prepare(path);
      final store =
          await Store.open(factory: factory, path: path, keyHex: keyHex);
      expect(store.data.name, 'The Testers',
          reason: 'the records from before the crash are still here');
      await store.close();
      expect(File('$path.pre-encryption').existsSync(), isFalse);
    });

    test('a conversion that cannot be verified changes nothing', () async {
      await makePlainDatabase();
      final bytesBefore = await File(path).readAsBytes();
      // A key the export cannot use: the conversion must fail and put
      // everything back.
      await expectLater(
          encryption.encryptInPlace(path: path, keyHex: 'short'),
          throwsA(isA<DatabaseEncryptionError>()));
      expect(await File(path).readAsBytes(), bytesBefore);
      expect(await headerOf(path), _magic);
      expect(File('$path.encrypting').existsSync(), isFalse);
    });
  });

  test('a backup taken from an encrypted database restores into one',
      () async {
    final keyHex = await encryption.prepare(path);
    var store = await Store.open(factory: factory, path: path, keyHex: keyHex);
    await store.setSetting('household_name', 'The Testers');
    await store.save('accounts', {
      'name': 'Chequing',
      'kind': 'chequing',
      'opening_cents': 500000,
      'as_of': '2026-01-01',
    });
    final text = await store.exportBackup();
    await store.close();

    // A new device: new folder, new key, nothing in common but the backup.
    final second = await Directory.systemTemp.createTemp('planner-restore');
    addTearDown(() => second.delete(recursive: true));
    final other = '${second.path}/budget_planner.sqlite';
    final otherKey = await DatabaseEncryption(
            factory: factory, secrets: MemorySecrets())
        .prepare(other);
    expect(otherKey, isNot(keyHex));
    store = await Store.open(factory: factory, path: other, keyHex: otherKey);
    await store.restoreBackup(text);
    expect(store.data.name, 'The Testers');
    expect(store.data.accounts.single.openingCents, 500000);
    await store.close();

    expect(await headerOf(other), isNot(_magic));
    expect(await fileHolds(other, 'Chequing'), isFalse,
        reason: 'restored records are encrypted too');
  });

  test('an older encrypted database is copied before its schema is upgraded',
      () async {
    final keyHex = await encryption.prepare(path);
    final store =
        await Store.open(factory: factory, path: path, keyHex: keyHex);
    await store.setSetting('household_name', 'The Testers');
    await store.close();
    // Put the file back to the schema the previous release wrote.
    final db = await factory.openDatabase(path,
        options: OpenDatabaseOptions(
            singleInstance: false,
            onConfigure: (db) => applyKey(db, keyHex)));
    await db.execute('PRAGMA user_version = ${schemaVersion - 1}');
    await db.close();

    await encryption.prepare(path);
    final copy = File('$path.v${schemaVersion - 1}-backup');
    expect(await copy.exists(), isTrue, reason: 'a copy is kept first');
    expect(await headerOf(copy.path), isNot(_magic),
        reason: 'the copy is encrypted as well');

    // The copy holds the records, readable only with the same key.
    final saved = await factory.openDatabase(copy.path,
        options: OpenDatabaseOptions(
            singleInstance: false,
            onConfigure: (db) => applyKey(db, keyHex)));
    final rows = await saved.rawQuery(
        "SELECT value FROM settings WHERE key = 'household_name'");
    await saved.close();
    expect(rows.single['value'], 'The Testers');
  });

  // Leaves a real encrypted database where the build can check it with an
  // independent SQLite tool (see the "Prove the database is encrypted" step
  // in .github/workflows/ci.yml).
  test('writes an encrypted database for independent inspection', () async {
    final evidence =
        Directory('${Directory.current.path}/build/encryption-evidence');
    await evidence.create(recursive: true);
    final target = '${evidence.path}/encrypted.sqlite';
    if (await File(target).exists()) await File(target).delete();
    final keyHex = await DatabaseEncryption(
            factory: factory, secrets: MemorySecrets())
        .prepare(target);
    final store =
        await Store.open(factory: factory, path: target, keyHex: keyHex);
    await store.setSetting('household_name', 'Encryption evidence');
    await store.save('accounts', {
      'name': 'Evidence chequing',
      'kind': 'chequing',
      'opening_cents': 424242,
      'as_of': '2026-01-01',
    });
    await store.close();
    expect(await headerOf(target), isNot(_magic));
    expect(await fileHolds(target, 'Evidence chequing'), isFalse);
  });
}
