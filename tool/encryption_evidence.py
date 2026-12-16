"""Independent check that the working database really is encrypted.

Python's own sqlite3 module is plain SQLite with no SQLCipher, so it stands
in for any ordinary database tool someone might point at the file. The file
it reads is written by the last test in test/encryption_test.dart, which
stores a household name and an account through the app's own code.

Run after `flutter test`. Exits non-zero if the file can be read.
"""
import os
import sqlite3
import sys

PATH = os.path.join('build', 'encryption-evidence', 'encrypted.sqlite')
MAGIC = b'SQLite format 3\x00'
SECRET = b'Evidence chequing'


def main() -> int:
    if not os.path.exists(PATH):
        print(f'{PATH} is missing; run flutter test first.', file=sys.stderr)
        return 1
    version = os.path.join(os.path.dirname(PATH), 'cipher_version.txt')
    if os.path.exists(version):
        print('SQLCipher library loaded by the app:', open(version).read())
    data = open(PATH, 'rb').read()
    print(f'{PATH}: {len(data)} bytes')
    print('First 16 bytes:', data[:16].hex(' '))

    if data[:16] == MAGIC:
        print('FAIL: the file starts with the plain SQLite header.',
              file=sys.stderr)
        return 1
    if SECRET in data:
        print('FAIL: an account name is readable in the file.', file=sys.stderr)
        return 1

    try:
        rows = sqlite3.connect(f'file:{PATH}?mode=ro', uri=True).execute(
            'select name from sqlite_master').fetchall()
    except sqlite3.DatabaseError as error:
        print(f'Plain SQLite refused the file, as expected: {error}')
    else:
        print(f'FAIL: plain SQLite read the schema: {rows}', file=sys.stderr)
        return 1

    print('PASS: the database is not readable without the key.')
    return 0


if __name__ == '__main__':
    sys.exit(main())
