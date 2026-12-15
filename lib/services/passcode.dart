/// The optional four-digit passcode.
///
/// The passcode itself is never stored. Only a salted, slowed hash of it is
/// kept, in the platform's secure storage (Android Keystore, Windows
/// Credential Manager), never in the database, backups, history or logs.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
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

enum Attempt { unlocked, wrong, wait }

bool isValidPin(String pin) => RegExp(r'^\d{4}$').hasMatch(pin);

class Passcode extends ChangeNotifier {
  Passcode({
    SecretStore secrets = const DeviceSecrets(),
    DateTime Function()? clock,
    this.iterations = 60000,
    this.recoveryWait = const Duration(hours: 24),
  })  : _secrets = secrets,
        _clock = clock ?? DateTime.now;

  static const _key = 'passcode.v1';
  static const freeAttempts = 5;

  final SecretStore _secrets;
  final DateTime Function() _clock;
  final int iterations;

  /// How long someone who forgot the passcode waits before it can be removed.
  final Duration recoveryWait;

  Map<String, Object?>? _record;
  bool _locked = false;
  bool _unavailable = false;
  DateTime _lastActive = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime? _leftAt;

  bool get enabled => _record != null;
  bool get locked => enabled && _locked;

  /// True when the device's secure storage could not be used.
  bool get unavailable => _unavailable;

  /// Minutes without use before the app locks.
  int get autoLockMinutes => (_record?['auto'] as int?) ?? 5;
  bool get lockOnLeave => _record?['leave'] == true;

  DateTime? get lockedOutUntil {
    final text = _record?['until'] as String?;
    final until = text == null ? null : DateTime.tryParse(text);
    return until != null && until.isAfter(_clock()) ? until : null;
  }

  DateTime? get recoveryReadyAt {
    final text = _record?['recovery'] as String?;
    final started = text == null ? null : DateTime.tryParse(text);
    return started?.add(recoveryWait);
  }

  bool get recoveryReady {
    final at = recoveryReadyAt;
    return at != null && !_clock().isBefore(at);
  }

  /// Reads the saved passcode, if any. The app starts locked when there is one.
  Future<void> load() async {
    try {
      final text = await _secrets.read(_key);
      _record = text == null
          ? null
          : Map<String, Object?>.from(jsonDecode(text) as Map);
      _locked = _record != null;
    } catch (_) {
      // Nothing about the passcode is logged. Without secure storage the
      // passcode cannot be offered.
      _record = null;
      _unavailable = true;
    }
    notifyListeners();
  }

  Uint8List _hash(String pin, List<int> salt) {
    // PBKDF2 with HMAC-SHA-256, so each guess costs the same as a login.
    final hmac = Hmac(sha256, utf8.encode(pin));
    var block = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final result = List<int>.from(block);
    for (var i = 1; i < iterations; i++) {
      block = hmac.convert(block).bytes;
      for (var j = 0; j < result.length; j++) {
        result[j] ^= block[j];
      }
    }
    return Uint8List.fromList(result);
  }

  bool _same(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  Future<void> _save() async {
    await _secrets.write(_key, jsonEncode(_record));
  }

  bool _matches(String pin) {
    final record = _record;
    if (record == null) return false;
    return _same(_hash(pin, base64Decode(record['salt']! as String)),
        base64Decode(record['hash']! as String));
  }

  /// Turns the passcode on. The app stays unlocked for this session.
  Future<void> enable(String pin) async {
    if (!isValidPin(pin)) throw ArgumentError('The passcode must be 4 digits.');
    final random = Random.secure();
    final salt = List<int>.generate(16, (_) => random.nextInt(256));
    _record = {
      'salt': base64Encode(salt),
      'hash': base64Encode(_hash(pin, salt)),
      'auto': 5,
      'leave': false,
    };
    await _save();
    _locked = false;
    _lastActive = _clock();
    notifyListeners();
  }

  Future<Attempt> unlock(String pin) async {
    if (!enabled) return Attempt.unlocked;
    if (lockedOutUntil != null) return Attempt.wait;
    if (isValidPin(pin) && _matches(pin)) {
      _record!
        ..remove('fails')
        ..remove('until')
        ..remove('recovery');
      await _save();
      _locked = false;
      _lastActive = _clock();
      notifyListeners();
      return Attempt.unlocked;
    }
    final fails = ((_record!['fails'] as int?) ?? 0) + 1;
    _record!['fails'] = fails;
    if (fails >= freeAttempts) {
      // 30 seconds, doubling with each further mistake, up to an hour.
      final seconds = min(3600, 30 * pow(2, fails - freeAttempts).toInt());
      _record!['until'] =
          _clock().add(Duration(seconds: seconds)).toIso8601String();
    }
    await _save();
    notifyListeners();
    return lockedOutUntil != null ? Attempt.wait : Attempt.wrong;
  }

  int get attemptsLeft =>
      max(0, freeAttempts - ((_record?['fails'] as int?) ?? 0));

  /// True when [pin] is the current passcode. Counts mistakes like unlocking.
  Future<bool> verify(String pin) async {
    if (lockedOutUntil != null) return false;
    if (isValidPin(pin) && _matches(pin)) return true;
    final fails = ((_record?['fails'] as int?) ?? 0) + 1;
    _record?['fails'] = fails;
    if (fails >= freeAttempts) {
      final seconds = min(3600, 30 * pow(2, fails - freeAttempts).toInt());
      _record?['until'] =
          _clock().add(Duration(seconds: seconds)).toIso8601String();
    }
    await _save();
    notifyListeners();
    return false;
  }

  Future<bool> change(String current, String next) async {
    if (!isValidPin(next) || !await verify(current)) return false;
    await enable(next);
    return true;
  }

  Future<bool> disable(String current) async {
    if (!await verify(current)) return false;
    await _remove();
    return true;
  }

  Future<void> _remove() async {
    await _secrets.delete(_key);
    _record = null;
    _locked = false;
    notifyListeners();
  }

  void lock() {
    if (!enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  Future<void> setAutoLock({int? minutes, bool? onLeave}) async {
    if (!enabled) return;
    if (minutes != null) _record!['auto'] = minutes;
    if (onLeave != null) _record!['leave'] = onLeave;
    await _save();
    notifyListeners();
  }

  /// Called when the person uses the app.
  void touch() => _lastActive = _clock();

  /// Locks the app when it has been left alone for the chosen time.
  void checkIdle() {
    if (!enabled || _locked) return;
    if (_clock().difference(_lastActive) >=
        Duration(minutes: autoLockMinutes)) {
      lock();
    }
  }

  void appLeft() {
    if (!enabled || _locked) return;
    _leftAt = _clock();
    if (lockOnLeave) lock();
  }

  void appReturned() {
    final left = _leftAt;
    _leftAt = null;
    if (!enabled || _locked || left == null) return;
    if (_clock().difference(left) >= Duration(minutes: autoLockMinutes)) {
      lock();
    } else {
      touch();
    }
  }

  /// For someone who forgot the passcode. The passcode can be removed after
  /// a wait, which keeps all data and settings. The wait is what stops a
  /// stranger from simply skipping the passcode.
  Future<void> startRecovery() async {
    if (!enabled || _record!['recovery'] != null) return;
    _record!['recovery'] = _clock().toIso8601String();
    await _save();
    notifyListeners();
  }

  Future<bool> removeAfterRecovery() async {
    if (!recoveryReady) return false;
    await _remove();
    return true;
  }
}
