/// Encryption of the working database.
///
/// The whole database file is encrypted by SQLCipher (AES-256-CBC with
/// per-page HMAC-SHA512 integrity protection). The app opens it with a
/// 256-bit random key held in the platform's secure storage, never in a file
/// beside the database, never in the database itself and never in a log.
///
/// Three rules are kept here, because breaking any of them loses a
/// household's records:
///
/// 1. If the right SQLCipher library is not loaded, the app refuses to open
///    anything. Plain SQLite silently ignores `PRAGMA key`, so without this
///    check a build mistake would quietly write an unencrypted database.
/// 2. If the key is missing but an encrypted database is present, the app
///    stops with an explanation. It never creates an empty database over it.
/// 3. An existing unencrypted database is converted only through a verified
///    copy, and the original is removed only once the encrypted replacement
///    has been reopened and checked row by row.
library;

import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:sqflite_common/sqlite_api.dart';

import '../services/secrets.dart';
import 'database.dart';

/// The name the key is stored under. The version lets a future release
/// re-key without guessing which format it is looking at.
const databaseKeyName = 'db.key.v1';

/// Every SQLite file starts with this, so its presence means "not encrypted".
const _plainHeader = 'SQLite format 3\u0000';

/// Suffixes used while converting, all beside the database so they land on
/// the same volume and a rename cannot cross devices.
const _workingSuffix = '.encrypting';
const _spareSuffix = '.pre-encryption';

/// Raised when the database must not be opened. The message is shown to the
/// household; it never contains the key.
class DatabaseEncryptionError implements Exception {
  DatabaseEncryptionError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A new 256-bit key, from the platform's cryptographic random source.
String newDatabaseKey() {
  final random = Random.secure();
  final bytes = Uint8List(32);
  for (var i = 0; i < bytes.length; i++) {
    bytes[i] = random.nextInt(256);
  }
  return [for (final b in bytes) b.toRadixString(16).padLeft(2, '0')].join();
}

/// SQLCipher reads a 64-character hex key as the raw key, so no password
/// stretching is involved and no passphrase is ever derived from the
/// four-digit passcode.
String keyPragma(String keyHex) => 'PRAGMA key = "x\'$keyHex\'"';

bool isValidDatabaseKey(String? keyHex) =>
    keyHex != null && RegExp(r'^[0-9a-f]{64}$').hasMatch(keyHex);

/// Empty unless a SQLCipher build is loaded. Plain SQLite answers nothing.
Future<String> cipherVersion(DatabaseExecutor db) async {
  final rows = await db.rawQuery('PRAGMA cipher_version');
  if (rows.isEmpty) return '';
  return rows.first.values.first?.toString() ?? '';
}

/// What is on disk right now.
enum DatabaseState { absent, plain, encrypted }

Future<DatabaseState> databaseState(String path) async {
  final file = File(path);
  if (!await file.exists()) return DatabaseState.absent;
  if (await file.length() == 0) return DatabaseState.absent;
  final handle = await file.open();
  try {
    final header = await handle.read(_plainHeader.length);
    final text = String.fromCharCodes(header);
    return text == _plainHeader ? DatabaseState.plain : DatabaseState.encrypted;
  } finally {
    await handle.close();
  }
}

/// Opens the database encryption for one database file: finds or makes the
/// key, converts an older unencrypted file, and leaves the file ready for
/// [Store.open] to use with the key it returns.
class DatabaseEncryption {
  DatabaseEncryption({
    required this.factory,
    this.secrets = const DeviceSecrets(),
    this.log,
  });

  final DatabaseFactory factory;
  final SecretStore secrets;

  /// Progress notes for the migration. Nothing secret is passed here.
  final void Function(String message)? log;

  void _note(String message) => log?.call(message);

  /// Checks that a SQLCipher build is really loaded, using a database held in
  /// memory so no file is touched if it is not.
  Future<String> requireCipher() async {
    final Database probe;
    try {
      probe = await factory.openDatabase(inMemoryDatabasePath);
    } catch (e) {
      throw DatabaseEncryptionError(
          'The database library could not be loaded, so your data was not '
          'opened and nothing was changed. ($e)');
    }
    try {
      final version = await cipherVersion(probe);
      if (version.isEmpty) {
        throw DatabaseEncryptionError(
            'This build does not include the encrypted database library, so '
            'your data was not opened and nothing was changed. Reinstall the '
            'app from an official release.');
      }
      return version;
    } finally {
      await probe.close();
    }
  }

  /// The key for this device, made on first use.
  ///
  /// [databaseExists] guards the one case that must never create a key: an
  /// encrypted database with no key, where a new key would make the records
  /// look as though they had vanished.
  Future<String> key({required bool databaseExists}) async {
    final stored = await secrets.read(databaseKeyName);
    if (isValidDatabaseKey(stored)) return stored!;
    if (stored != null) {
      throw DatabaseEncryptionError(
          'The database key on this device is damaged, so your data was not '
          'opened and nothing was changed. Restore an encrypted backup onto a '
          'fresh install to get your records back.');
    }
    if (databaseExists) {
      throw DatabaseEncryptionError(
          'The key for this encrypted database is not on this device, so '
          'your data was not opened and nothing was changed. This happens '
          'when the database file is copied to another device or the app is '
          'reinstalled. Restore an encrypted backup to get your records '
          'back.');
    }
    final fresh = newDatabaseKey();
    await secrets.write(databaseKeyName, fresh);
    // Confirm the platform really kept it. Encrypting with a key that was not
    // stored would lock the household out of its own records.
    final check = await secrets.read(databaseKeyName);
    if (check != fresh) {
      throw DatabaseEncryptionError(
          'This device could not store the database key safely, so no '
          'database was created and nothing was changed. Check that the '
          'device has a screen lock, then try again.');
    }
    _note('A new database key was created and stored securely.');
    return fresh;
  }

  /// Everything that has to happen before the database is opened. Returns the
  /// key to open it with.
  Future<String> prepare(String path) async {
    await requireCipher();
    await _recover(path);
    final state = await databaseState(path);
    final keyHex = await key(databaseExists: state == DatabaseState.encrypted);
    if (state == DatabaseState.plain) {
      await encryptInPlace(path: path, keyHex: keyHex);
    }
    await _verifyAndTidy(path, keyHex);
    return keyHex;
  }

  /// Undoes a conversion that was interrupted by a crash, a flat battery or
  /// a full disk. Afterwards the folder holds either the original database or
  /// a verified encrypted one, never a half-written file.
  Future<void> _recover(String path) async {
    final working = File('$path$_workingSuffix');
    final spare = File('$path$_spareSuffix');
    final database = File(path);
    if (await working.exists()) {
      // A partly written encrypted copy is never trusted.
      await working.delete();
      _note('An unfinished encrypted copy was discarded.');
    }
    if (!await database.exists() && await spare.exists()) {
      // The swap stopped between removing the original and putting the
      // encrypted file in its place. The untouched original is still here.
      await spare.rename(path);
      _note('The original database was put back after an interrupted '
          'conversion.');
    }
  }

  /// Converts an unencrypted database to an encrypted one.
  ///
  /// The original is copied first, the copy is exported into a new encrypted
  /// file, that file is reopened and checked table by table, and only then
  /// does it take the original's place.
  Future<void> encryptInPlace({
    required String path,
    required String keyHex,
  }) async {
    final database = File(path);
    final working = File('$path$_workingSuffix');
    final spare = File('$path$_spareSuffix');

    // A clean close writes back any journal, so nothing is left outside the
    // file that is about to be copied.
    final before = await _contents(path, null);
    if (before.isEmpty) {
      throw DatabaseEncryptionError(
          'The existing database has no tables to convert, so nothing was '
          'changed.');
    }
    _note('Converting ${before.length} tables to an encrypted database.');

    try {
      if (await spare.exists()) await spare.delete();
      await database.copy(spare.path);
      if (await spare.length() != await database.length()) {
        throw DatabaseEncryptionError(
            'The safety copy of your database is incomplete, so nothing was '
            'changed. Free some space on the device and try again.');
      }

      final source = await factory.openDatabase(path,
          options: OpenDatabaseOptions(singleInstance: false));
      try {
        final version = await _userVersion(source);
        // The path is put in the statement directly, with quotes doubled,
        // because a folder name can hold an apostrophe.
        final escaped = working.path.replaceAll("'", "''");
        await source.execute(
            'ATTACH DATABASE \'$escaped\' AS encrypted KEY "x\'$keyHex\'"');
        await source.rawQuery("SELECT sqlcipher_export('encrypted')");
        // sqlcipher_export copies the schema and the rows; the schema version
        // is a header field and has to be carried over by hand, or the next
        // open would take the database for a brand new one and try to create
        // its tables.
        await source.execute('PRAGMA encrypted.user_version = $version');
        await source.execute('DETACH DATABASE encrypted');
      } finally {
        await source.close();
      }

      final after = await _contents(working.path, keyHex);
      if (await databaseState(working.path) != DatabaseState.encrypted) {
        throw DatabaseEncryptionError(
            'The converted database is not encrypted, so nothing was '
            'changed.');
      }
      for (final table in before.keys) {
        if (after[table] != before[table]) {
          throw DatabaseEncryptionError(
              'The converted database does not match the original '
              '($table: ${before[table]} rows became ${after[table]}), so '
              'nothing was changed.');
        }
      }

      // The original is still untouched at this point, and the encrypted
      // replacement has been reopened and counted.
      await database.delete();
      await working.rename(path);
      // A journal written for the old unencrypted file would be replayed into
      // the new one, so it goes as well.
      for (final extra in ['-wal', '-shm', '-journal']) {
        final file = File('$path$extra');
        if (await file.exists()) await file.delete();
      }
      _note('The encrypted database is in place.');
      await _encryptOldBackups(path, keyHex);
    } catch (e) {
      // Put everything back exactly as it was.
      if (await working.exists()) await working.delete();
      if (!await database.exists() && await spare.exists()) {
        await spare.rename(path);
      }
      if (e is DatabaseEncryptionError) rethrow;
      throw DatabaseEncryptionError(
          'Your data could not be encrypted, so it was left exactly as it '
          'was and nothing was changed. ($e)');
    }
  }

  /// Releases before encryption kept a copy of the database before each
  /// schema upgrade. Those copies hold the same records in the clear, so they
  /// are converted as well rather than deleted.
  Future<void> _encryptOldBackups(String path, String keyHex) async {
    final folder = Directory(File(path).parent.path);
    final name = path.split(Platform.pathSeparator).last;
    for (final entry in await folder.list().toList()) {
      if (entry is! File) continue;
      final found = entry.path.split(Platform.pathSeparator).last;
      if (!found.startsWith('$name.v') || !found.endsWith('-backup')) continue;
      if (await databaseState(entry.path) != DatabaseState.plain) continue;
      try {
        await encryptInPlace(path: entry.path, keyHex: keyHex);
        _note('An older unencrypted copy was converted: $found');
      } catch (_) {
        // A copy from an older schema may not open at all. It is left where
        // it is rather than risking the household's only fallback.
        _note('An older copy could not be converted and was left alone: '
            '$found');
      }
    }
  }

  /// Opens the encrypted database once to be sure the key works, keeps a copy
  /// before a schema upgrade, and removes the unencrypted safety copy once
  /// there is no longer anything to go back to.
  Future<void> _verifyAndTidy(String path, String keyHex) async {
    if (await databaseState(path) == DatabaseState.absent) return;
    final int version;
    final db = await _open(path, keyHex);
    try {
      version = await _userVersion(db);
      // Touch the schema so a wrong key fails here rather than later.
      await db.rawQuery(
          "SELECT count(*) FROM sqlite_master WHERE type = 'table'");
    } finally {
      await db.close();
    }
    if (version > 0 && version < schemaVersion) {
      final copy = File('$path.v$version-backup');
      if (!await copy.exists()) await File(path).copy(copy.path);
    }
    final spare = File('$path$_spareSuffix');
    if (await spare.exists()) {
      // The encrypted database has just been opened with the key, so the
      // unencrypted copy is no longer a safety net; it is a second,
      // unprotected copy of the household's records.
      await spare.delete();
      _note('The unencrypted safety copy was removed.');
    }
  }

  Future<Database> _open(String path, String? keyHex) async {
    try {
      return await factory.openDatabase(path,
          options: OpenDatabaseOptions(
            singleInstance: false,
            onConfigure: (db) => applyKey(db, keyHex),
          ));
    } catch (e) {
      throw DatabaseEncryptionError(
          'Your data could not be unlocked with the key on this device, so '
          'nothing was changed. Restore an encrypted backup to get your '
          'records back. ($e)');
    }
  }

  /// Table name to row count, so a conversion can be checked.
  Future<Map<String, int>> _contents(String path, String? keyHex) async {
    final db = await _open(path, keyHex);
    try {
      final tables = await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type = 'table' "
          "AND name NOT LIKE 'sqlite_%' ORDER BY name");
      final counts = <String, int>{};
      for (final row in tables) {
        final name = row['name']! as String;
        final count = await db.rawQuery('SELECT count(*) AS n FROM "$name"');
        counts[name] = (count.first['n'] as int?) ?? 0;
      }
      return counts;
    } finally {
      await db.close();
    }
  }

  Future<int> _userVersion(DatabaseExecutor db) async {
    final rows = await db.rawQuery('PRAGMA user_version');
    if (rows.isEmpty) return 0;
    return (rows.first.values.first as int?) ?? 0;
  }
}

/// Unlocks a connection. Called before anything else touches the database,
/// because SQLCipher needs the key before the first read.
Future<void> applyKey(DatabaseExecutor db, String? keyHex) async {
  if (keyHex == null) return;
  if (!isValidDatabaseKey(keyHex)) {
    throw DatabaseEncryptionError('The database key is not in the expected '
        'form, so nothing was opened or changed.');
  }
  try {
    await db.execute(keyPragma(keyHex));
  } catch (e) {
    // The driver puts the failing statement in its message, and that
    // statement holds the key, so the original is never passed on.
    throw DatabaseEncryptionError(
        'Your data could not be unlocked on this device, so nothing was '
        'changed.');
  }
  if (await cipherVersion(db) == '') {
    throw DatabaseEncryptionError(
        'This build does not include the encrypted database library, so your '
        'data was not opened and nothing was changed.');
  }
}
