# Data security

What protects the household's records, how it was tested, and what it does
not protect against. Written to be checked, not to reassure.

## Summary

| Layer | State |
|---|---|
| Working database (`budget_planner.sqlite`) | **Encrypted.** SQLCipher 4, AES-256-CBC with per-page HMAC-SHA512, key held in the platform's secure storage. |
| Database journal and WAL | Encrypted by SQLCipher with the same key. Journals left by the unencrypted release are deleted during conversion. |
| Pre-upgrade copies the app keeps | Encrypted. Copies left by earlier releases are converted on first start. |
| Encrypted backup | Passphrase protected: AES-256-GCM, key from PBKDF2-HMAC-SHA256 (200,000 iterations), random salt and nonce. |
| Plain backup and CSV/PDF/text exports | Unencrypted by design; they hold the household's records and are written only where the household chooses. |
| Passcode lock | Keeps people out of the app UI. It is not the database key and is not part of it. |
| Android system backup | Off (`android:allowBackup="false"`), so the database is not copied to Google Drive or by adb. |
| Logs | No financial data, no key. Conversion notes name tables and counts only. |

## Encryption technology

* **SQLCipher 4** (community edition), the build bundled by the `sqlite3`
  Dart package through its build hook (`hooks: user_defines: sqlite3: source:
  sqlcipher` in `pubspec.yaml`). The exact library version the build loaded is
  printed by the "Prove the database is encrypted" step in CI.
* Per page: AES-256 in CBC mode with a random initialisation vector, and an
  HMAC-SHA512 over the page, so a changed byte is detected rather than
  decrypted into nonsense. This is what "authenticated" means here.
* The same library is used on Android, Windows and Linux, so there is one
  file format and one code path. `lib/main.dart` opens every platform through
  `sqflite_common_ffi`; the Android-only `sqflite` plugin was removed, because
  it uses the operating system's own SQLite, which has no encryption.

### The check that matters most

Plain SQLite **ignores** `PRAGMA key` without error. A build that silently
loaded the system library instead of SQLCipher would therefore write an
unencrypted database and look perfectly healthy. So the app asks the library
for `PRAGMA cipher_version` on a database held in memory **before** it touches
any file, and refuses to start if the answer is empty
(`DatabaseEncryption.requireCipher`). No file is created in that case.

## Key management

* 256 bits from `Random.secure()`, the platform's cryptographic random source,
  generated on first start. It is not derived from the four-digit passcode or
  any other guessable value.
* Passed to SQLCipher as a raw key (`PRAGMA key = "x'<64 hex>'"`), so there is
  no password-stretching step to get wrong.
* Stored under `db.key.v1` in `flutter_secure_storage`:
  * **Android**: Keystore-backed encrypted preferences
    (`encryptedSharedPreferences: true`), so the key is held by the operating
    system and not in the app's own files.
  * **Windows**: DPAPI-protected credential storage, tied to the Windows user
    account.
* After generating a key the app reads it back and refuses to create a
  database if it did not store (otherwise it would encrypt records with a key
  nobody can produce again).
* The key is never hardcoded, never written beside the database, never put in
  a backup or the audit history, and never logged. `PRAGMA key` is executed
  inside a `try` that replaces any driver error with a message of our own,
  because the driver puts the failing statement — which contains the key — in
  its exception text. Tests assert that no file in the database folder
  contains the key.

### If the key is gone

If the key cannot be found but an encrypted database is present — the file was
copied to another device, the app was reinstalled, the device was reset — the
app **stops and says so**. It does not create a new empty database, because
that would look exactly like the household's records having vanished.

Recovery in that case is the encrypted backup, restored onto a fresh install;
the passphrase for it is chosen by the household and is not kept on the device.
**There is no way to recover an encrypted database whose key is lost.** This is
the cost of real encryption, and it is why the app asks for backups.

## Converting an existing unencrypted database

Anyone upgrading from an earlier release has an unencrypted database. On the
first start after the update:

1. The app confirms SQLCipher is loaded, in memory, before touching the file.
2. It cleans up after an interrupted earlier attempt: a half-written encrypted
   file is discarded, and if the original is missing while the safety copy is
   present, the original is put back.
3. The file header is read. `SQLite format 3\0` means unencrypted; anything
   else means it is already encrypted and there is nothing to do.
4. The row count of every table is recorded.
5. The database is copied to `budget_planner.sqlite.pre-encryption`, and the
   copy's length is checked against the original.
6. `sqlcipher_export` writes an encrypted copy to
   `budget_planner.sqlite.encrypting`. The schema version is carried over by
   hand, because it lives in the file header and `sqlcipher_export` does not
   copy it — without this the next start would take the database for a new one
   and try to create its tables.
7. The encrypted copy is reopened with the key, confirmed to be encrypted, and
   its row counts are compared table by table with step 4.
8. Only then does the original give way to the encrypted file, and the old
   journal and WAL files are deleted so they cannot be replayed into it.
9. Pre-upgrade copies left by earlier releases are converted the same way. One
   that cannot be opened at all is left where it is rather than destroyed, and
   that is said in the log.
10. The unencrypted safety copy is deleted once the encrypted database has
    been opened with the key — keeping it would leave a second, unprotected
    copy of everything.

Every failure path puts the original back and changes nothing else. A crash at
any point leaves either the original database or a verified encrypted one.

## Backup and recovery

* The backup format is JSON written by the app, not a copy of the database
  file, so backups are unaffected by this change and older backups still
  restore. Restoring writes rows into the encrypted database, so restored
  records are encrypted too (tested).
* Recovery after reinstalling, replacing the device, or losing the key:
  install the app, let it create a fresh encrypted database, then restore the
  encrypted backup with its passphrase.
* The app's own encrypted backup is the only recovery route that survives the
  loss of the device's secure storage.

## Tested

`test/encryption_test.dart` runs on every push against real files with the
library the app ships:

* SQLCipher is really loaded (and is version 4.x).
* A fresh database is encrypted: the header is not SQLite's, and neither the
  household name nor the setting names appear anywhere in the file.
* The key is 64 hex characters, differs between runs, and is in no file in the
  database folder.
* Reopening with the stored key returns the same records; a different key and
  no key both fail.
* A missing key leaves the file byte-for-byte unchanged, and the records come
  back when the key does.
* An unencrypted database is converted with every row intact, the schema
  version carried over, and nothing readable left behind.
* An interrupted conversion and an interrupted swap both recover.
* A conversion that cannot be verified changes nothing.
* A backup taken from an encrypted database restores into a different device's
  encrypted database.

`tool/encryption_evidence.py` then opens the database a test just wrote using
**Python's own sqlite3 module** — plain SQLite, no SQLCipher — and the build
fails unless it is refused. The CI log shows the header bytes and the refusal.

`integration_test/app_test.dart` repeats the file checks on a real Android
device and on Windows, against the database the app actually uses, and
confirms the key is in that device's secure storage and in none of its files.

## What this does not protect against

* **A device someone else controls while it is unlocked.** The key is released
  to the app by the operating system, so anything running as the app or as
  that user can read the database. Encryption at rest is protection for a lost,
  stolen, resold or backed-up device, not against malware.
* **A rooted or jailbroken Android device, or a Windows account with the
  user's own credentials**, where the secure store can be read.
* **Memory.** Decrypted pages and the key itself are in the app's memory while
  it runs, and could appear in a crash dump or a swap file.
* **Exports the household makes.** A plain backup, CSV, PDF or text export is
  readable by anyone who gets the file.
* **The screen.** The passcode and Android's screenshot blocking help, but
  anyone watching the screen sees the figures.
* **Windows folder choice.** The database sits in the user's Documents folder.
  It is encrypted, so a synced copy is encrypted too, but turning on BitLocker
  is still worthwhile for everything else there.

## Not claimed

The app is not certified, has had no third-party security review or
penetration test, and the cryptography it uses is SQLCipher's rather than
anything written here. The claim made is narrower: the working database file
is encrypted with a key the device holds, and the build fails if that stops
being true.
