import 'dart:convert';
import 'dart:math';

import 'package:budget_plan/services/backup_crypto.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

String hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

const fast = 2000;

void main() {
  test('PBKDF2-HMAC-SHA-256 matches published test vectors', () {
    final salt = utf8.encode('salt');
    expect(hex(pbkdf2Sha256('password', salt, 1)),
        '120fb6cffcf8b32c43e7225256c4f837a86548c92ccc35480805987cb70be17b');
    expect(hex(pbkdf2Sha256('password', salt, 2)),
        'ae4d0c95af6b46d32d0adff928f06dd02a303f8ef3c251dfd6e2d85a95474c43');
    expect(hex(pbkdf2Sha256('password', salt, 4096)),
        'c5e478d59288c841aa530db6845c4c8d962893a001ce4e11a4963873aa98134a');
  });

  test('a backup survives a round trip with the right passphrase', () {
    const text = '{"format":"x","note":"café – naïve ✓","n":[1,2,3]}';
    final sealed = encryptBackup(text, 'correct horse', iterations: fast);
    expect(isEncryptedBackup(sealed), isTrue);
    expect(isEncryptedBackup(text), isFalse);
    expect(decryptBackup(sealed, 'correct horse'), text);
  });

  test('the file reveals nothing readable and differs every time', () {
    const text = 'secret mortgage balance 123456';
    final a = encryptBackup(text, 'long passphrase', iterations: fast);
    final b = encryptBackup(text, 'long passphrase', iterations: fast);
    expect(a, isNot(contains('secret')));
    expect(a, isNot(contains('mortgage')));
    expect(a, isNot(b));
    final envelope = jsonDecode(a) as Map;
    expect(base64Decode(envelope['data'] as String).length,
        utf8.encode(text).length + 16);
  });

  test('a wrong passphrase or a changed file is refused', () {
    final sealed = encryptBackup('hello', 'long passphrase', iterations: fast);
    expect(() => decryptBackup(sealed, 'wrong passphrase'),
        throwsA(isA<WrongPassphraseException>()));
    final envelope = jsonDecode(sealed) as Map<String, dynamic>;
    final data = base64Decode(envelope['data'] as String);
    data[0] ^= 1;
    envelope['data'] = base64Encode(data);
    expect(() => decryptBackup(jsonEncode(envelope), 'long passphrase'),
        throwsA(isA<WrongPassphraseException>()));
    // Changing the settings that feed the key also fails safely.
    final other = jsonDecode(sealed) as Map<String, dynamic>;
    other['iterations'] = (other['iterations'] as int) + 1;
    expect(() => decryptBackup(jsonEncode(other), 'long passphrase'),
        throwsA(isA<WrongPassphraseException>()));
  });

  test('bad input is rejected with clear errors', () {
    expect(() => encryptBackup('x', 'short', iterations: fast),
        throwsArgumentError);
    expect(() => encryptBackup('x', 'long passphrase', iterations: 10),
        throwsArgumentError);
    expect(() => decryptBackup('not json', 'long passphrase'),
        throwsFormatException);
    expect(() => decryptBackup('{"format":"other"}', 'long passphrase'),
        throwsFormatException);
    final damaged = jsonDecode(
        encryptBackup('x', 'long passphrase', iterations: fast)) as Map;
    damaged['nonce'] = 'AAAA';
    expect(() => decryptBackup(jsonEncode(damaged), 'long passphrase'),
        throwsFormatException);
    damaged['iterations'] = 999999999;
    expect(() => decryptBackup(jsonEncode(damaged), 'long passphrase'),
        throwsFormatException);
  });

  test('the same seed gives the same file, so the format is deterministic',
      () {
    final a = encryptBackup('same', 'long passphrase',
        iterations: fast, random: Random(1));
    final b = encryptBackup('same', 'long passphrase',
        iterations: fast, random: Random(1));
    expect(a, b);
  });

  test('a real backup can be sealed, opened and restored', () async {
    final store = await memoryStore();
    addTearDown(store.close);
    await store.setSetting('plan_to_age', '92');
    final plain = await store.exportBackup();
    final sealed = encryptBackup(plain, 'long passphrase', iterations: fast);
    await store.setSetting('plan_to_age', '70');
    await store.restoreBackup(decryptBackup(sealed, 'long passphrase'));
    expect(store.data.intSetting('plan_to_age'), 92);
  });
}
