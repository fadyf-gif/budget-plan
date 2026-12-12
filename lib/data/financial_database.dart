import 'dart:io';

import 'package:path/path.dart' as path;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common/sqlite_api.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart' as ffi;

enum AccountClass { asset, liability }

class FinancialAccount {
  const FinancialAccount({
    required this.id,
    required this.name,
    required this.type,
    required this.accountClass,
    required this.openingBalanceCents,
    required this.balanceCents,
  });

  final int id;
  final String name;
  final String type;
  final AccountClass accountClass;
  final int openingBalanceCents;
  final int balanceCents;

  bool get isLiability => accountClass == AccountClass.liability;
}

class FinancialDatabase {
  FinancialDatabase._();

  static final FinancialDatabase instance = FinancialDatabase._();

  Database? _database;
  Database get database {
    final value = _database;
    if (value == null) {
      throw StateError('Financial database has not been initialized.');
    }
    return value;
  }

  Future<void> initialize({String? databasePath}) async {
    if (_database != null) return;

    final DatabaseFactory factory;
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      ffi.sqfliteFfiInit();
      factory = ffi.databaseFactoryFfi;
    } else {
      factory = sqflite.databaseFactory;
    }

    final resolvedPath = databasePath ?? path.join(
      (await getApplicationDocumentsDirectory()).path,
      'budget_planner.sqlite',
    );
    _database = await factory.openDatabase(
      resolvedPath,
      options: OpenDatabaseOptions(
        version: 1,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: (db, version) async {
          await db.execute('''
            CREATE TABLE households (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              name TEXT NOT NULL,
              currency_code TEXT NOT NULL DEFAULT 'CAD',
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE accounts (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              household_id INTEGER NOT NULL REFERENCES households(id),
              name TEXT NOT NULL,
              account_type TEXT NOT NULL,
              account_class TEXT NOT NULL CHECK(account_class IN ('asset', 'liability')),
              opening_balance_cents INTEGER NOT NULL DEFAULT 0,
              archived INTEGER NOT NULL DEFAULT 0,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            CREATE TABLE entries (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              household_id INTEGER NOT NULL REFERENCES households(id),
              account_id INTEGER NOT NULL REFERENCES accounts(id),
              destination_account_id INTEGER REFERENCES accounts(id),
              entry_type TEXT NOT NULL CHECK(entry_type IN ('income', 'expense', 'transfer')),
              amount_cents INTEGER NOT NULL CHECK(amount_cents > 0),
              description TEXT NOT NULL,
              category TEXT NOT NULL,
              occurred_at TEXT NOT NULL,
              notes TEXT
            )
          ''');
          await db.execute('''
            CREATE TABLE goals (
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              household_id INTEGER NOT NULL REFERENCES households(id),
              name TEXT NOT NULL,
              target_cents INTEGER NOT NULL CHECK(target_cents > 0),
              saved_cents INTEGER NOT NULL DEFAULT 0,
              months INTEGER NOT NULL CHECK(months > 0),
              term TEXT NOT NULL,
              created_at TEXT NOT NULL
            )
          ''');
          await db.insert('households', {
            'id': 1,
            'name': 'My household',
            'currency_code': 'CAD',
            'created_at': DateTime.now().toIso8601String(),
          });
          await db.insert('accounts', {
            'household_id': 1,
            'name': 'Everyday chequing',
            'account_type': 'Chequing',
            'account_class': 'asset',
            'opening_balance_cents': 0,
            'created_at': DateTime.now().toIso8601String(),
          });
          await db.execute(
            'CREATE INDEX idx_entries_account_date ON entries(account_id, occurred_at)',
          );
          await db.execute(
            'CREATE INDEX idx_entries_destination ON entries(destination_account_id)',
          );
        },
      ),
    );
  }

  Future<List<FinancialAccount>> getAccounts() async {
    final rows = await database.query(
      'accounts',
      where: 'archived = 0',
      orderBy: 'created_at ASC, id ASC',
    );
    final entries = await database.query('entries');
    return rows.map((row) {
      final isLiability = row['account_class'] == 'liability';
      final id = row['id'] as int;
      var balance = row['opening_balance_cents'] as int;
      for (final entry in entries) {
        final amount = entry['amount_cents'] as int;
        final type = entry['entry_type'] as String;
        if (entry['account_id'] == id) {
          if (type == 'income') {
            balance += isLiability ? -amount : amount;
          } else if (type == 'expense') {
            balance += isLiability ? amount : -amount;
          } else {
            balance += isLiability ? amount : -amount;
          }
        }
        if (type == 'transfer' && entry['destination_account_id'] == id) {
          balance += isLiability ? -amount : amount;
        }
      }
      return FinancialAccount(
        id: id,
        name: row['name'] as String,
        type: row['account_type'] as String,
        accountClass: isLiability ? AccountClass.liability : AccountClass.asset,
        openingBalanceCents: row['opening_balance_cents'] as int,
        balanceCents: balance,
      );
    }).toList();
  }

  Future<int> addAccount({
    required String name,
    required String type,
    required AccountClass accountClass,
    required int openingBalanceCents,
  }) async {
    final cleanName = name.trim();
    if (cleanName.isEmpty) throw ArgumentError('Account name is required.');
    if (openingBalanceCents < 0) {
      throw ArgumentError('Opening balance cannot be negative.');
    }
    return database.insert('accounts', {
      'household_id': 1,
      'name': cleanName,
      'account_type': type,
      'account_class': accountClass.name,
      'opening_balance_cents': openingBalanceCents,
      'created_at': DateTime.now().toIso8601String(),
    });
  }

  Future<void> archiveAccount(int accountId) async {
    final rows = await database.rawQuery(
      'SELECT COUNT(*) AS total FROM entries WHERE account_id = ? OR destination_account_id = ?',
      [accountId, accountId],
    );
    final count = rows.first['total'] as int;
    if (count > 0) {
      throw StateError('This account has financial history and cannot be archived.');
    }
    await database.update(
      'accounts',
      {'archived': 1},
      where: 'id = ?',
      whereArgs: [accountId],
    );
  }

  Future<int> addEntry({
    required int accountId,
    int? destinationAccountId,
    required String entryType,
    required int amountCents,
    required String description,
    required String category,
    DateTime? occurredAt,
  }) async {
    if (amountCents <= 0) throw ArgumentError('Amount must be greater than zero.');
    if (entryType == 'transfer') {
      if (destinationAccountId == null || destinationAccountId == accountId) {
        throw ArgumentError('Choose two different accounts for a transfer.');
      }
    } else if (destinationAccountId != null) {
      throw ArgumentError('Only transfers can have a destination account.');
    }
    return database.insert('entries', {
      'household_id': 1,
      'account_id': accountId,
      'destination_account_id': destinationAccountId,
      'entry_type': entryType,
      'amount_cents': amountCents,
      'description': description.trim(),
      'category': category,
      'occurred_at': (occurredAt ?? DateTime.now()).toIso8601String(),
    });
  }

  Future<List<Map<String, Object?>>> getEntries({int? accountId}) {
    return database.query(
      'entries',
      where: accountId == null ? null : '(account_id = ? OR destination_account_id = ?)',
      whereArgs: accountId == null ? null : [accountId, accountId],
      orderBy: 'occurred_at DESC, id DESC',
    );
  }

  Future<void> deleteEntry(int entryId) async {
    await database.delete('entries', where: 'id = ?', whereArgs: [entryId]);
  }

  Future<int> netWorthCents() async {
    final accounts = await getAccounts();
    return accounts.fold<int>(
      0,
      (total, account) => total +
          (account.isLiability ? -account.balanceCents : account.balanceCents),
    );
  }

  Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}
