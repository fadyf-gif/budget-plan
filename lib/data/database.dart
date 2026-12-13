import 'dart:io';

import 'package:sqflite_common/sqlite_api.dart';

const schemaVersion = 2;

const tables = [
  'members', 'incomes', 'deductions', 'accounts', 'recurring', 'budgets',
  'entries', 'goals', 'settings', 'audit_log',
];

const _schema = [
  '''
  CREATE TABLE members (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    role TEXT NOT NULL CHECK(role IN ('earner','dependant','member')),
    birth_year INTEGER,
    supported_by_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    province TEXT NOT NULL DEFAULT 'ON',
    retirement_age INTEGER
  )''',
  '''
  CREATE TABLE incomes (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    label TEXT NOT NULL,
    employment TEXT NOT NULL DEFAULT 'employee',
    basis TEXT NOT NULL DEFAULT 'salary',
    amount_cents INTEGER NOT NULL DEFAULT 0 CHECK(amount_cents >= 0),
    hours_x100 INTEGER,
    frequency TEXT NOT NULL DEFAULT 'biweekly',
    bonus_cents INTEGER NOT NULL DEFAULT 0,
    other_taxable_cents INTEGER NOT NULL DEFAULT 0,
    net_per_pay_cents INTEGER,
    is_estimate INTEGER NOT NULL DEFAULT 1
  )''',
  '''
  CREATE TABLE deductions (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    member_id INTEGER NOT NULL REFERENCES members(id) ON DELETE CASCADE,
    label TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN ('pretax','aftertax')),
    amount_cents INTEGER NOT NULL CHECK(amount_cents >= 0),
    frequency TEXT NOT NULL DEFAULT 'biweekly'
  )''',
  '''
  CREATE TABLE accounts (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    kind TEXT NOT NULL,
    owner_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    beneficiary_id INTEGER REFERENCES members(id) ON DELETE SET NULL,
    opening_cents INTEGER NOT NULL DEFAULT 0,
    as_of TEXT NOT NULL,
    opened_on TEXT,
    contribution_cents INTEGER NOT NULL DEFAULT 0,
    contribution_frequency TEXT NOT NULL DEFAULT 'monthly',
    via_payroll INTEGER NOT NULL DEFAULT 0,
    return_bps INTEGER,
    fee_bps INTEGER NOT NULL DEFAULT 0,
    room_cents INTEGER,
    grant_received_cents INTEGER,
    allocation TEXT,
    archived INTEGER NOT NULL DEFAULT 0
  )''',
  '''
  CREATE TABLE recurring (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    category TEXT NOT NULL,
    amount_cents INTEGER NOT NULL CHECK(amount_cents >= 0),
    frequency TEXT NOT NULL DEFAULT 'monthly',
    every_n INTEGER,
    every_unit TEXT,
    payment_date TEXT,
    start_date TEXT,
    end_date TEXT,
    account_id INTEGER REFERENCES accounts(id) ON DELETE SET NULL,
    variable INTEGER NOT NULL DEFAULT 0,
    paused INTEGER NOT NULL DEFAULT 0,
    archived INTEGER NOT NULL DEFAULT 0
  )''',
  '''
  CREATE TABLE budgets (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    category TEXT NOT NULL UNIQUE,
    monthly_cents INTEGER NOT NULL CHECK(monthly_cents >= 0),
    is_estimate INTEGER NOT NULL DEFAULT 1
  )''',
  '''
  CREATE TABLE entries (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    account_id INTEGER NOT NULL REFERENCES accounts(id) ON DELETE CASCADE,
    destination_account_id INTEGER REFERENCES accounts(id) ON DELETE CASCADE,
    entry_type TEXT NOT NULL CHECK(entry_type IN ('income','expense','transfer','adjustment')),
    amount_cents INTEGER NOT NULL CHECK(amount_cents > 0 OR (entry_type = 'adjustment' AND amount_cents <> 0)),
    description TEXT NOT NULL,
    category TEXT NOT NULL,
    occurred_on TEXT NOT NULL,
    notes TEXT
  )''',
  '''
  CREATE TABLE goals (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    name TEXT NOT NULL,
    kind TEXT NOT NULL CHECK(kind IN ('short','long')),
    category TEXT,
    target_cents INTEGER,
    saved_cents INTEGER NOT NULL DEFAULT 0,
    target_date TEXT,
    frequency TEXT NOT NULL DEFAULT 'monthly',
    planned_cents INTEGER,
    interest_bps INTEGER NOT NULL DEFAULT 0,
    years INTEGER,
    return_bps INTEGER,
    fee_bps INTEGER NOT NULL DEFAULT 0,
    inflation_bps INTEGER NOT NULL DEFAULT 0,
    compounding INTEGER NOT NULL DEFAULT 12,
    at_start INTEGER NOT NULL DEFAULT 0
  )''',
  'CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT)',
  '''
  CREATE TABLE audit_log (
    id INTEGER PRIMARY KEY AUTOINCREMENT,
    at TEXT NOT NULL,
    table_name TEXT NOT NULL,
    row_id INTEGER NOT NULL,
    action TEXT NOT NULL,
    before_json TEXT,
    after_json TEXT
  )''',
  'CREATE INDEX idx_entries_account ON entries(account_id, occurred_on)',
  'CREATE INDEX idx_entries_destination ON entries(destination_account_id)',
];

Future<void> createSchema(DatabaseExecutor db) async {
  for (final statement in _schema) {
    await db.execute(statement);
  }
}

const _v1Kinds = {
  'Chequing': 'chequing',
  'Savings': 'savings',
  'Cash': 'cash',
  'Investment': 'investment',
  'Other asset': 'otherAsset',
  'Credit card': 'creditCard',
  'Line of credit': 'lineOfCredit',
  'Personal loan': 'loan',
  'Mortgage': 'mortgage',
  'Other liability': 'otherLiability',
};

/// Moves the first release's data into the new schema. Old tables are renamed
/// first and dropped only after every row has been copied; the whole upgrade
/// runs in one transaction.
Future<void> migrateFromV1(DatabaseExecutor db) async {
  const old = ['households', 'accounts', 'entries', 'goals'];
  await db.execute('DROP INDEX IF EXISTS idx_entries_account_date');
  await db.execute('DROP INDEX IF EXISTS idx_entries_destination');
  for (final table in old) {
    await db.execute('ALTER TABLE $table RENAME TO v1_$table');
  }
  await createSchema(db);

  String day(Object? iso) {
    final text = iso?.toString() ?? '';
    return text.length >= 10 ? text.substring(0, 10) : '2000-01-01';
  }

  for (final row in await db.query('v1_households', limit: 1)) {
    final name = row['name']?.toString() ?? '';
    if (name.isNotEmpty && name != 'My household') {
      await db.insert('settings', {'key': 'household_name', 'value': name});
    }
  }
  final accounts = await db.query('v1_accounts');
  for (final a in accounts) {
    final liability = a['account_class'] == 'liability';
    await db.insert('accounts', {
      'id': a['id'],
      'name': a['name'],
      'kind': _v1Kinds[a['account_type']] ??
          (liability ? 'otherLiability' : 'otherAsset'),
      'opening_cents': a['opening_balance_cents'],
      'as_of': day(a['created_at']),
      'archived': a['archived'],
    });
  }
  for (final e in await db.query('v1_entries')) {
    await db.insert('entries', {
      'id': e['id'],
      'account_id': e['account_id'],
      'destination_account_id': e['destination_account_id'],
      'entry_type': e['entry_type'],
      'amount_cents': e['amount_cents'],
      'description': e['description'],
      'category': e['category'],
      'occurred_on': day(e['occurred_at']),
      'notes': e['notes'],
    });
  }
  for (final g in await db.query('v1_goals')) {
    final created = DateTime.tryParse(g['created_at']?.toString() ?? '') ??
        DateTime.now();
    final target = DateTime.utc(
        created.year, created.month + (g['months'] as int), created.day);
    await db.insert('goals', {
      'id': g['id'],
      'name': g['name'],
      'kind': 'short',
      'target_cents': g['target_cents'],
      'saved_cents': g['saved_cents'],
      'target_date': target.toIso8601String().substring(0, 10),
    });
  }
  for (final table in ['entries', 'goals', 'accounts', 'households']) {
    await db.execute('DROP TABLE v1_$table');
  }
}

/// Keeps an untouched copy of a first-release database before it is upgraded.
/// The schema version is stored big-endian at byte 60 of the SQLite header.
Future<void> backUpBeforeUpgrade(String databasePath) async {
  final file = File(databasePath);
  if (!await file.exists() || await file.length() < 100) return;
  final handle = await file.open();
  await handle.setPosition(60);
  final bytes = await handle.read(4);
  await handle.close();
  final version =
      (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
  if (version >= schemaVersion || version == 0) return;
  final copy = File('$databasePath.v$version-backup');
  if (!await copy.exists()) await file.copy(copy.path);
}
