/// Passphrase protection for backup files.
///
/// A key is derived from the passphrase with PBKDF2-HMAC-SHA-256 and a random
/// salt, and the backup is sealed with AES-256-GCM, which also detects any
/// change to the file. The passphrase is never stored: a forgotten passphrase
/// cannot be recovered, and neither can the backup.
///
/// This protects backup files only. The working database on the device is not
/// encrypted.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:pointycastle/export.dart';

const encryptedBackupFormat = 'financial-planner-backup-encrypted';
const defaultBackupIterations = 200000;
const minPassphraseLength = 8;
const _minIterations = 1000;
const _maxIterations = 5000000;

class WrongPassphraseException implements Exception {
  const WrongPassphraseException();
  String get message =>
      'The passphrase is wrong, or the file has been changed.';
  @override
  String toString() => message;
}

/// True when [text] is an encrypted backup envelope.
bool isEncryptedBackup(String text) {
  try {
    final decoded = jsonDecode(text);
    return decoded is Map && decoded['format'] == encryptedBackupFormat;
  } on FormatException {
    return false;
  }
}

/// PBKDF2 with HMAC-SHA-256, producing 32 bytes.
Uint8List pbkdf2Sha256(String passphrase, List<int> salt, int iterations) {
  if (iterations < 1) throw ArgumentError('Iterations must be positive.');
  final hmac = Hmac(sha256, utf8.encode(passphrase));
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

Uint8List _randomBytes(int length, Random random) =>
    Uint8List.fromList(List.generate(length, (_) => random.nextInt(256)));

GCMBlockCipher _cipher(bool encrypt, Uint8List key, Uint8List nonce) =>
    GCMBlockCipher(AESEngine())
      ..init(
          encrypt,
          AEADParameters(KeyParameter(key), 128, nonce,
              Uint8List.fromList(utf8.encode(encryptedBackupFormat))));

/// Seals [plaintext] with [passphrase]. The slow key derivation is the whole
/// cost; pass [iterations] lower only in tests.
String encryptBackup(String plaintext, String passphrase,
    {int iterations = defaultBackupIterations, Random? random}) {
  if (passphrase.length < minPassphraseLength) {
    throw ArgumentError(
        'The passphrase needs at least $minPassphraseLength characters.');
  }
  if (iterations < _minIterations || iterations > _maxIterations) {
    throw ArgumentError('Unsupported iteration count.');
  }
  final source = random ?? Random.secure();
  final salt = _randomBytes(16, source);
  final nonce = _randomBytes(12, source);
  final key = pbkdf2Sha256(passphrase, salt, iterations);
  final sealed = _cipher(true, key, nonce)
      .process(Uint8List.fromList(utf8.encode(plaintext)));
  return jsonEncode({
    'format': encryptedBackupFormat,
    'version': 1,
    'kdf': 'pbkdf2-hmac-sha256',
    'iterations': iterations,
    'cipher': 'aes-256-gcm',
    'salt': base64Encode(salt),
    'nonce': base64Encode(nonce),
    'data': base64Encode(sealed),
  });
}

/// Opens an envelope made by [encryptBackup]. Throws [FormatException] when
/// the file is not an envelope and [WrongPassphraseException] when the
/// passphrase is wrong or the contents were altered.
String decryptBackup(String envelope, String passphrase) {
  final Object? decoded;
  try {
    decoded = jsonDecode(envelope);
  } on FormatException {
    throw const FormatException('This file is not an encrypted backup.');
  }
  if (decoded is! Map ||
      decoded['format'] != encryptedBackupFormat ||
      decoded['kdf'] != 'pbkdf2-hmac-sha256' ||
      decoded['cipher'] != 'aes-256-gcm') {
    throw const FormatException('This file is not an encrypted backup.');
  }
  final iterations = decoded['iterations'];
  if (iterations is! int ||
      iterations < _minIterations ||
      iterations > _maxIterations) {
    throw const FormatException('The encrypted backup is damaged.');
  }
  final Uint8List salt, nonce, data;
  try {
    salt = base64Decode(decoded['salt'] as String);
    nonce = base64Decode(decoded['nonce'] as String);
    data = base64Decode(decoded['data'] as String);
  } catch (_) {
    throw const FormatException('The encrypted backup is damaged.');
  }
  if (nonce.length != 12 || salt.isEmpty || data.length < 16) {
    throw const FormatException('The encrypted backup is damaged.');
  }
  final key = pbkdf2Sha256(passphrase, salt, iterations);
  try {
    return utf8.decode(_cipher(false, key, nonce).process(data));
  } on InvalidCipherTextException {
    throw const WrongPassphraseException();
  } on FormatException {
    throw const WrongPassphraseException();
  }
}
