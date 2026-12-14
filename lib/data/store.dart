import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../core/dates.dart';
import '../core/iterable.dart';
import '../engine/household.dart';
import 'database.dart';
import 'models.dart';

/// The single source of truth. Every write is validated by the database,
/// recorded in the audit history and followed by a reload, so all screens
/// recalculate from the same records.
class Store extends ChangeNotifier {
  Store._(this._db, this.clock);

  final Database _db;
  final DateTime Function() clock;
  HouseholdData data = HouseholdData.empty();

  DateTime get today => dateOnly(clock());

  static Future<Store> open({
    required DatabaseFactory factory,
    required String path,
    DateTime Function()? clock,
  }) async {
    if (path != inMemoryDatabasePath) await backUpBeforeUpgrade(path);
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: path != inMemoryDatabasePath,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = OFF'),
        onCreate: (db, _) => createSchema(db),
        onUpgrade: (db, from, _) async {
          if (from == 1) {
            await migrateFromV1(db);
          } else if (from == 2) {
            await upgradeToVersion3(db);
          }
        },
        onOpen: (db) => db.execute('PRAGMA foreign_keys = ON'),
      ),
    );
    final store = Store._(db, clock ?? DateTime.now);
    await store.reload();
    return store;
  }

  Future<void> close() => _db.close();

  Future<void> reload() async {
    Future<List<DbRow>> all(String table, [String order = 'id']) =>
        _db.query(table, orderBy: order);
    final settings = {
      for (final r in await _db.query('settings'))
        r['key']! as String: r['value']?.toString() ?? '',
    };
    data = HouseholdData(
      settings: settings,
      members: (await all('members')).map(Member.new).toList(),
      incomes: (await all('incomes')).map(Income.new).toList(),
      deductions: (await all('deductions')).map(Deduction.new).toList(),
      accounts: (await all('accounts')).map(Account.new).toList(),
      recurring: (await all('recurring')).map(Recurring.new).toList(),
      budgets: (await all('budgets')).map(Budget.new).toList(),
      entries: (await all('entries', 'occurred_on DESC, id DESC'))
          .map(Entry.new)
          .toList(),
      goals: (await all('goals')).map(Goal.new).toList(),
      mortgages: (await all('mortgages')).map(Mortgage.new).toList(),
      positions: (await all('tax_positions')).map(TaxPosition.new).toList(),
      tfsaMoves: (await all('tfsa_moves', 'occurred_on DESC, id DESC'))
          .map(TfsaMove.new)
          .toList(),
      respYears:
          (await all('resp_years', 'year')).map(RespYear.new).toList(),
      policies: (await all('policies')).map(Policy.new).toList(),
    );
    notifyListeners();
  }

  Future<DbRow?> _find(DatabaseExecutor db, String table, int id) async {
    final rows = await db.query(table, where: 'id = ?', whereArgs: [id]);
    return rows.isEmpty ? null : Map<String, Object?>.of(rows.first);
  }

  Future<void> _log(DatabaseExecutor db, String table, int id, String action,
      DbRow? before, DbRow? after) async {
    await db.insert('audit_log', {
      'at': clock().toIso8601String(),
      'table_name': table,
      'row_id': id,
      'action': action,
      'before_json': before == null ? null : jsonEncode(before),
      'after_json': after == null ? null : jsonEncode(after),
    });
  }

  Future<int> _write(DatabaseExecutor db, String table, DbRow values) async {
    final id = values['id'] as int?;
    final body = Map<String, Object?>.of(values)..remove('id');
    if (id == null) {
      final created = await db.insert(table, body);
      await _log(db, table, created, 'added', null, await _find(db, table, created));
      return created;
    }
    final before = await _find(db, table, id);
    if (before == null) throw StateError('That record no longer exists.');
    await db.update(table, body, where: 'id = ?', whereArgs: [id]);
    final after = await _find(db, table, id);
    if (jsonEncode(before) != jsonEncode(after)) {
      await _log(db, table, id, 'changed', before, after);
    }
    return id;
  }

  /// Inserts when [values] has no id, otherwise updates that record.
  Future<int> save(String table, DbRow values) async {
    final id = await _db.transaction((tx) => _write(tx, table, values));
    await reload();
    return id;
  }

  Future<void> delete(String table, int id) async {
    await _db.transaction((tx) async {
      // Record dependent rows removed by cascade so history stays complete.
      final children = <String, String>{
        if (table == 'members') 'incomes': 'member_id = ?',
        if (table == 'members') 'deductions': 'member_id = ?',
        if (table == 'members') 'tax_positions': 'member_id = ?',
        if (table == 'members') 'tfsa_moves': 'member_id = ?',
        if (table == 'members') 'resp_years': 'member_id = ?',
        if (table == 'members') 'policies': 'member_id = ?',
        if (table == 'accounts') 'mortgages': 'account_id = ?',
        if (table == 'accounts')
          'entries': 'account_id = ? OR destination_account_id = ?',
      };
      for (final child in children.entries) {
        final args = List.filled('?'.allMatches(child.value).length, id);
        for (final row
            in await tx.query(child.key, where: child.value, whereArgs: args)) {
          await _log(tx, child.key, row['id']! as int, 'deleted', row, null);
        }
      }
      final before = await _find(tx, table, id);
      if (before == null) return;
      await tx.delete(table, where: 'id = ?', whereArgs: [id]);
      await _log(tx, table, id, 'deleted', before, null);
    });
    await reload();
  }

  /// Sets or clears the typical monthly amount for a spending category.
  Future<void> setBudget(String category, int? monthlyCents,
      {bool isEstimate = true}) async {
    final current =
        data.budgets.where((b) => b.category == category).firstOrNull;
    if (monthlyCents == null) {
      if (current != null) await delete('budgets', current.id);
      return;
    }
    await save('budgets', {
      if (current != null) 'id': current.id,
      'category': category,
      'monthly_cents': monthlyCents,
      'is_estimate': isEstimate ? 1 : 0,
    });
  }

  /// Records a new balance for an account as a dated correction, which keeps
  /// the history needed for net worth over time.
  Future<void> setBalance(Account account, int balanceCents) async {
    final difference = balanceCents - data.balanceOf(account);
    if (difference == 0) return;
    await save('entries', {
      'account_id': account.id,
      'entry_type': 'adjustment',
      'amount_cents': difference,
      'description': 'Balance update',
      'category': 'Balance update',
      'occurred_on': isoDate(today),
    });
  }

  Future<void> setSetting(String key, String? value) async {
    if (value == null) {
      await _db.delete('settings', where: 'key = ?', whereArgs: [key]);
    } else {
      await _db.insert('settings', {'key': key, 'value': value},
          conflictAlgorithm: ConflictAlgorithm.replace);
    }
    await reload();
  }

  Future<List<DbRow>> history({String? table, int? rowId, int limit = 200}) =>
      _db.query(
        'audit_log',
        where: table == null ? null : 'table_name = ? AND row_id = ?',
        whereArgs: table == null ? null : [table, rowId],
        orderBy: 'id DESC',
        limit: limit,
      );

  static const _backupFormat = 'financial-planner-backup';

  Future<String> exportBackup() async {
    final dump = <String, List<DbRow>>{
      for (final table in tables) table: await _db.query(table),
    };
    return const JsonEncoder.withIndent('  ').convert({
      'format': _backupFormat,
      'version': schemaVersion,
      'exported_at': clock().toIso8601String(),
      'tables': dump,
    });
  }

  /// Replaces all data with the contents of a backup. Nothing changes unless
  /// the whole file can be restored.
  Future<void> restoreBackup(String text) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const FormatException('This file is not a Financial Planner backup.');
    }
    if (decoded is! Map ||
        decoded['format'] != _backupFormat ||
        decoded['tables'] is! Map) {
      throw const FormatException('This file is not a Financial Planner backup.');
    }
    // Version 2 backups simply have none of the newer tables.
    final version = decoded['version'];
    if (version != schemaVersion && version != 2) {
      throw const FormatException(
          'This backup was made by a different version of the app.');
    }
    final content = decoded['tables'] as Map;
    const added = {
      'mortgages', 'tax_positions', 'tfsa_moves', 'resp_years', 'policies',
    };
    if (tables.any((t) =>
        content[t] is! List && !(version == 2 && added.contains(t)))) {
      throw const FormatException('The backup is incomplete.');
    }
    await _db.transaction((tx) async {
      await tx.execute('PRAGMA defer_foreign_keys = ON');
      for (final table in tables.reversed) {
        await tx.delete(table);
      }
      for (final table in tables) {
        for (final row in content[table] as List? ?? const []) {
          await tx.insert(table, Map<String, Object?>.from(row as Map));
        }
      }
    });
    await reload();
  }

  /// Erases every record. The caller is responsible for confirming.
  Future<void> eraseAll() async {
    await _db.transaction((tx) async {
      await tx.execute('PRAGMA defer_foreign_keys = ON');
      for (final table in tables.reversed) {
        await tx.delete(table);
      }
    });
    await reload();
  }

  /// Imports the household data the first release kept in preferences. Runs
  /// once and leaves the original untouched.
  Future<void> importLegacyHousehold(String? json) async {
    if (data.settings['legacy_imported'] == '1') return;
    if (json != null) {
      final Object? decoded = jsonDecode(json);
      if (decoded is Map) await _db.transaction((tx) => _importLegacy(tx, decoded));
    }
    await setSetting('legacy_imported', '1');
  }

  Future<void> _importLegacy(Transaction tx, Map<dynamic, dynamic> source) async {
    int cents(Object? v) => v is num ? (v * 100).round() : 0;
    final date = isoDate(today);

    for (final m in (source['members'] as List? ?? []).whereType<Map>()) {
      final earner = m['role'] == 'Income earner';
      final name = m['name']?.toString() ?? 'Household member';
      final memberId = await _write(tx, 'members', {
        'name': name,
        'role': earner ? 'earner' : 'dependant',
      });
      if (cents(m['gross']) > 0) {
        await _write(tx, 'incomes', {
          'member_id': memberId,
          'label': 'Employment income',
          'amount_cents': cents(m['gross']),
          'is_estimate': 1,
        });
      }
      if (cents(m['other']) > 0) {
        await _write(tx, 'deductions', {
          'member_id': memberId,
          'label': 'Other payroll deductions',
          'kind': 'aftertax',
          'amount_cents': cents(m['other']),
          'frequency': 'annual',
        });
      }
      for (final kind in ['rrsp', 'tfsa', 'resp']) {
        final balance = cents(m['${kind}Balance']);
        final yearly = cents(m[kind]);
        if (balance == 0 && yearly == 0) continue;
        await _write(tx, 'accounts', {
          'name': '$name ${kind.toUpperCase()}',
          'kind': kind,
          if (kind == 'resp') 'beneficiary_id': memberId else 'owner_id': memberId,
          'opening_cents': balance,
          'as_of': date,
          'contribution_cents': yearly,
          'contribution_frequency': 'annual',
        });
      }
    }
    const categories = {
      'Housing': 'Other recurring',
      'Utilities': 'Utilities',
      'Insurance': 'Insurance',
      'Debt payment': 'Loan payments',
      'Subscriptions': 'Subscriptions',
      'Childcare': 'Childcare',
      'Groceries': 'Groceries',
      'Dining and outings': 'Restaurants',
      'Gifts': 'Gifts',
      'Shopping': 'Household purchases',
      'Transport': 'Transportation',
    };
    final budgets = <String, int>{};
    for (final p in (source['payments'] as List? ?? []).whereType<Map>()) {
      final amount = cents(p['amount']);
      if (amount <= 0) continue;
      final category = categories[p['category']];
      if (p['recurring'] == true) {
        await _write(tx, 'recurring', {
          'name': p['title']?.toString() ?? 'Payment',
          'category': category ?? 'Other recurring',
          'amount_cents': amount,
          'frequency': const {
                'Weekly': 'weekly',
                'Bi-weekly': 'biweekly',
                'Quarterly': 'quarterly',
                'Annually': 'annual',
              }[p['interval']] ??
              'monthly',
        });
      } else {
        final key = variableCategories.contains(category) ? category! : 'Miscellaneous';
        budgets[key] = (budgets[key] ?? 0) + amount;
      }
    }
    for (final b in budgets.entries) {
      await _write(tx, 'budgets', {'category': b.key, 'monthly_cents': b.value});
    }
  }
}
