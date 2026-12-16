/// Small secrets kept apart from the household's data: the passcode hash and
/// the database encryption key.
///
/// On Android these go to the Keystore-backed encrypted preferences, on
/// Windows to DPAPI-protected credential storage. They are never written to
/// the database, a backup, the audit history or a log.
library;

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Somewhere small secrets can be kept apart from the household's data.
abstract class SecretStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class DeviceSecrets implements SecretStore {
  const DeviceSecrets();
  static const _storage = FlutterSecureStorage(
    aOptions: AndroidOptions(encryptedSharedPreferences: true),
  );

  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
  @override
  Future<void> delete(String key) => _storage.delete(key: key);
}

/// For tests, which must never touch a real device's storage.
class MemorySecrets implements SecretStore {
  final Map<String, String> values = {};
  @override
  Future<String?> read(String key) async => values[key];
  @override
  Future<void> write(String key, String value) async => values[key] = value;
  @override
  Future<void> delete(String key) async => values.remove(key);
}
