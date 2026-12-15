import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../core/dates.dart';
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
          } else {
            if (from < 3) await upgradeToVersion3(db);
            if (from < 4) await upgradeToVersion4(db);
            if (from < 5) await upgradeToVersion5(db);
            if (from < 6) await upgradeToVersion6(db);
            if (from < 7) await upgradeToVersion7(db);
            if (from < 8) await upgradeToVersion8(db);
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
      asOf: today,
      settings: settings,
      respBeneficiaries: (await all('resp_beneficiaries'))
          .map(RespBeneficiary.new)
          .toList(),
      supporters:
          (await all('dependant_supporters')).map(Supporter.new).toList(),
      lifeEvents: (await all('life_events', 'start_date, id'))
          .map(LifeEvent.new)
          .toList(),
      members: (await all('members')).map(Member.new).toList(),
      incomes: (await all('incomes')).map(Income.new).toList(),
      deductions: (await all('deductions')).map(Deduction.new).toList(),
      accounts: (await all('accounts')).map(Account.new).toList(),
      accountOwners:
          (await all('account_owners')).map(AccountOwner.new).toList(),
      recurring: (await all('recurring')).map(Recurring.new).toList(),
      budgets: (await all('budgets')).map(Budget.new).toList(),
      entries: (await all('entries', 'occurred_on DESC, id DESC'))
          .map(Entry.new)
          .toList(),
      goals: (await all('goals')).map(Goal.new).toList(),
      mortgages: (await all('mortgages')).map(Mortgage.new).toList(),
      positions: (await all('tax_positions')).map(TaxPosition.new).toList(),
      rrspMoves: (await all('rrsp_moves', 'occurred_on DESC, id DESC'))
          .map(RrspMove.new)
          .toList(),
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
    if (table == 'members') {
      final duplicate = duplicateMember(values);
      if (duplicate != null) throw StateError(duplicate);
    }
    final id = await _db.transaction((tx) => _write(tx, table, values));
    await reload();
    return id;
  }

  /// Why these member values would list one person twice, or null.
  String? duplicateMember(DbRow values) {
    final id = values['id'] as int?;
    final current = id == null ? null : data.member(id);
    final name = values.containsKey('name')
        ? values['name'] as String?
        : current?.name;
    final year = values.containsKey('birth_year')
        ? values['birth_year'] as int?
        : current?.row['birth_year'] as int?;
    if (name == null) return null;
    String key(String text) =>
        text.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
    // Records already there are left alone until their identity changes.
    if (current != null &&
        key(current.name) == key(name) &&
        current.row['birth_year'] == year) {
      return null;
    }
    for (final other in data.allMembers) {
      final born = other.row['birth_year'] as int?;
      if (other.id != id &&
          key(other.name) == key(name) &&
          (born == null || year == null || born == year)) {
        return other.archived
            ? '${other.name} is already in the household, archived. Restore them instead.'
            : '${other.name} is already in the household. Give a different name or birth year.';
      }
    }
    return null;
  }

  /// Makes [memberIds] the children of a family RESP.
  Future<void> setBeneficiaries(int accountId, Iterable<int> memberIds) async {
    final wanted = memberIds.toSet();
    await _db.transaction((tx) async {
      final rows = await tx.query('resp_beneficiaries',
          where: 'account_id = ?', whereArgs: [accountId]);
      for (final row in rows) {
        if (!wanted.remove(row['member_id'])) {
          await tx.delete('resp_beneficiaries',
              where: 'id = ?', whereArgs: [row['id']]);
          await _log(tx, 'resp_beneficiaries', row['id']! as int, 'deleted',
              row, null);
        }
      }
      for (final member in wanted) {
        await _write(tx, 'resp_beneficiaries',
            {'account_id': accountId, 'member_id': member});
      }
    });
    await reload();
  }

  /// Makes [supporterIds] the people responsible for a dependant.
  Future<void> setSupporters(
      int dependantId, Iterable<int> supporterIds) async {
    final wanted = supporterIds.toSet()..remove(dependantId);
    await _db.transaction((tx) async {
      final rows = await tx.query('dependant_supporters',
          where: 'dependant_id = ?', whereArgs: [dependantId]);
      for (final row in rows) {
        if (!wanted.remove(row['supporter_id'])) {
          await tx.delete('dependant_supporters',
              where: 'id = ?', whereArgs: [row['id']]);
          await _log(tx, 'dependant_supporters', row['id']! as int, 'deleted',
              row, null);
        }
      }
      for (final supporter in wanted) {
        await _write(tx, 'dependant_supporters',
            {'dependant_id': dependantId, 'supporter_id': supporter});
      }
    });
    await reload();
  }

  /// Why [table] record [id] cannot be deleted without losing financial
  /// history, or null when deleting it is safe.
  String? deleteBlocker(String table, int id) {
    if (table == 'accounts') {
      final count = data.entries
          .where((e) => e.accountId == id || e.destinationId == id)
          .length;
      if (count > 0) {
        return 'It has $count transaction${count == 1 ? '' : 's'}. Archiving hides it and keeps that history.';
      }
    }
    if (table == 'members') {
      final kinds = [
        if (data.allIncomes.any((i) => i.memberId == id)) 'income',
        if (data.allDeductions.any((d) => d.memberId == id))
          'payroll deductions',
        if (data.accounts
                .any((a) => a.ownerId == id || a.beneficiaryId == id) ||
            data.respBeneficiaries.any((b) => b.memberId == id))
          'accounts',
        if (data.positions.any((p) => p.memberId == id) ||
            data.rrspMoves.any((m) => m.memberId == id) ||
            data.tfsaMoves.any((m) => m.memberId == id) ||
            data.respYears.any((r) => r.memberId == id))
          'registered savings records',
      ];
      if (kinds.isNotEmpty) {
        return 'Records are kept for this person: ${kinds.join(', ')}. Archiving keeps them.';
      }
    }
    return null;
  }

  Future<void> delete(String table, int id) async {
    final blocker = deleteBlocker(table, id);
    if (blocker != null) throw StateError(blocker);
    await _db.transaction((tx) async {
      // Record dependent rows removed by cascade so history stays complete.
      final children = <String, String>{
        if (table == 'members') 'account_owners': 'member_id = ?',
        if (table == 'accounts') 'account_owners': 'account_id = ?',
        if (table == 'accounts') 'mortgages': 'account_id = ?',
        if (table == 'accounts') 'resp_beneficiaries': 'account_id = ?',
        if (table == 'members') 'resp_beneficiaries': 'member_id = ?',
        if (table == 'members') 'life_events': 'member_id = ?',
        if (table == 'members')
          'dependant_supporters': 'dependant_id = ? OR supporter_id = ?',
      };
      // Benefits that exist only because of an event stop counting with it.
      if (table == 'life_events') await _archiveEventIncomes(tx, id, true);
      for (final child in children.entries) {
        final args = List.filled('?'.allMatches(child.value).length, id);
        for (final row in await tx
            .query(child.key, where: child.value, whereArgs: args)) {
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

  Future<void> _archiveEventIncomes(
      DatabaseExecutor db, int eventId, bool archived) async {
    for (final row in await db
        .query('incomes', where: 'life_event_id = ?', whereArgs: [eventId])) {
      await _write(db, 'incomes',
          {'id': row['id'], 'archived': archived ? 1 : 0});
    }
  }

  /// Archiving a life event also sets aside the incomes added for it, and
  /// restoring brings both back.
  Future<void> archive(String table, int id, {bool archived = true}) async {
    if (table == 'life_events') {
      await _db.transaction((tx) => _archiveEventIncomes(tx, id, archived));
    }
    await save(table, {'id': id, 'archived': archived ? 1 : 0});
  }

  /// Makes [memberIds] the joint owners of an account, besides its main owner.
  Future<void> setJointOwners(int accountId, Iterable<int> memberIds) async {
    final wanted = memberIds.toSet();
    final owner = data.account(accountId)?.ownerId;
    wanted.remove(owner);
    await _db.transaction((tx) async {
      final rows = await tx.query('account_owners',
          where: 'account_id = ?', whereArgs: [accountId]);
      for (final row in rows) {
        if (!wanted.remove(row['member_id'])) {
          await tx.delete('account_owners',
              where: 'id = ?', whereArgs: [row['id']]);
          await _log(
              tx, 'account_owners', row['id']! as int, 'deleted', row, null);
        }
      }
      for (final member in wanted) {
        await _write(tx, 'account_owners',
            {'account_id': accountId, 'member_id': member});
      }
    });
    await reload();
  }

  /// Sets or clears the main monthly amount for a spending category. Named
  /// estimates and estimates for one person are separate records.
  Future<void> setBudget(String category, int? monthlyCents,
      {bool isEstimate = true}) async {
    final current = data.mainBudget(category);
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
    // Older backups simply have none of the newer tables.
    final version = decoded['version'];
    if (version is! int || version < 2 || version > schemaVersion) {
      throw const FormatException(
          'This backup was made by a different version of the app.');
    }
    final content = decoded['tables'] as Map;
    const addedIn = {
      'mortgages': 3,
      'tax_positions': 3,
      'tfsa_moves': 3,
      'resp_years': 3,
      'policies': 3,
      'account_owners': 4,
      'life_events': 5,
      'dependant_supporters': 6,
      'rrsp_moves': 7,
      'resp_beneficiaries': 8,
    };
    if (tables.any(
        (t) => content[t] is! List && version >= (addedIn[t] ?? 2))) {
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
      if (version < 6) await tx.execute(linkSupportersSql);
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

    final names = {for (final m in data.allMembers) m.name.trim().toLowerCase()};
    for (final m in (source['members'] as List? ?? []).whereType<Map>()) {
      final earner = m['role'] == 'Income earner';
      final name = m['name']?.toString() ?? 'Household member';
      // The old app allowed two people with one name; keep both.
      var unique = name;
      for (var n = 2; !names.add(unique.trim().toLowerCase()); n++) {
        unique = '$name ($n)';
      }
      final memberId = await _write(tx, 'members', {
        'name': unique,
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
