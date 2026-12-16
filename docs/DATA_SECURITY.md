# Data security: what is and is not protected

Checked 2026-12-16.

| Layer | State |
|---|---|
| Working database (`budget_planner.sqlite`, app documents folder) | **Not encrypted.** Readable by anyone who can read the file. |
| Passcode lock | Keeps people out of the app UI only. It does not encrypt anything. Android hides the app in screenshots and the recent-apps view while it is on. |
| Encrypted backup | Passphrase protected: AES-256-GCM, key from PBKDF2-HMAC-SHA256 (200,000 iterations), random salt and nonce. Tested, including wrong passphrase and tampering. |
| Plain backup and CSV/PDF/text exports | Unencrypted by design; they hold the household's records. |
| Android system backup | Turned off (`android:allowBackup="false"`, set by `tool/prepare_platforms.py`) so the unencrypted database is not copied to Google Drive or by adb. |
| Logs | The app writes no financial data to logs. The only log line is the text of an error while importing old preferences. |
| Temporary files | Backups and exports are written only where the user chooses. |

## Why the database is not encrypted yet

Encrypting the working database means replacing SQLite with SQLCipher on both
platforms: `sqflite_sqlcipher` on Android and a SQLCipher build behind
`sqflite_common_ffi` on Windows, plus an in-place migration of every existing
database and a key kept in secure storage. None of this can be run or tested
in the build environment used for this project (no device, emulator or
Windows machine, and CI only compiles). A migration that fails halfway would
destroy household records, so it was **not** attempted blind.

What would make it safe to add later:

1. Add SQLCipher to a branch and run it on a real Android device and a Windows PC.
2. On first start, copy the old database, open the copy encrypted, check row counts in every table, and only then switch over; keep the old file until the user confirms.
3. Keep the key in the platform secure store, never in the database folder.
4. Keep encrypted backups readable across the change (they are independent of the database file).

Until then: use a device lock or BitLocker/full-disk encryption, keep the
passcode on, and store backups encrypted.

## Where the database lives, by platform

* **Android**: the app's private storage. The operating system encrypts that
  area with file-based encryption when a screen lock is set; other apps cannot
  read it without root. Android system backup is off.
* **Windows**: the file is in the user's Documents folder
  (`getApplicationDocumentsDirectory`). It is plain SQLite there, and if
  Documents is synced (for example by OneDrive) a plain copy may also exist in
  the cloud. Turn on BitLocker and check the sync setting. The location was not
  moved in this release because moving a live database without testing on a
  Windows machine risks household data.

## Strongest defensible position today

The working database is **not encrypted by the app**. Protection comes from
device lock plus operating-system or disk encryption, the app passcode (UI only),
disabled Android backup, and passphrase-encrypted backups for anything that
leaves the device. Do not describe the app as having an encrypted database.
