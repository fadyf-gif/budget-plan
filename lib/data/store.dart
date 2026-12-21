import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:sqflite_common/sqlite_api.dart';

import '../core/dates.dart';
import '../core/iterable.dart';
import '../core/money.dart';
import '../engine/assumptions.dart';
import '../engine/goal_suggestions.dart';
import '../engine/household.dart';
import '../engine/planning.dart';
import '../engine/schedule.dart';
import 'database.dart';
import 'encryption.dart';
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
    String? keyHex,
  }) async {
    // An encrypted file's header cannot be read, so the copy kept before a
    // schema upgrade is made by DatabaseEncryption.prepare instead.
    if (path != inMemoryDatabasePath && keyHex == null) {
      await backUpBeforeUpgrade(path);
    }
    final db = await factory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: schemaVersion,
        singleInstance: path != inMemoryDatabasePath,
        onConfigure: (db) async {
          // SQLCipher needs the key before the first read of the file.
          await applyKey(db, keyHex);
          await db.execute('PRAGMA foreign_keys = OFF');
        },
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
            if (from < 9) await upgradeToVersion9(db);
            if (from < 10) await upgradeToVersion10(db);
            if (from < 11) await upgradeToVersion11(db);
            if (from < 12) await upgradeToVersion12(db);
            if (from < 13) await upgradeToVersion13(db);
            if (from < 14) await upgradeToVersion14(db);
            if (from < 15) await upgradeToVersion15(db);
            if (from < 16) await upgradeToVersion16(db);
            if (from < 17) await upgradeToVersion17(db);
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
    final assumptionRows = await _db.query('assumptions', orderBy: 'key');
    data = HouseholdData(
      asOf: today,
      settings: settings,
      assumptionRows: assumptionRows,
      assumptionValues: {
        for (final r in assumptionRows)
          if (r['value_cents'] != null)
            r['key']! as String: r['value_cents']! as int,
      },
      actions: (await all('actions', 'id')).map(ActionItem.new).toList(),
      hbpPlans: (await all('hbp_plans', 'withdrawal_year, id'))
          .map(HbpPlan.new)
          .toList(),
      hbpRepayments: (await all('hbp_repayments', 'repayment_year, id'))
          .map(HbpRepayment.new)
          .toList(),
      contributions: (await all('contributions', 'occurred_on, id'))
          .map(Contribution.new)
          .toList(),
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
      recurring: [
        for (final r in (await all('recurring')).map(Recurring.new))
          if (!r.isIncome) r
      ],
      recurringIncome: [
        for (final r in (await all('recurring')).map(Recurring.new))
          if (r.isIncome) r
      ],
      occurrences: (await all('occurrences', 'due_on, id'))
          .map(Occurrence.new)
          .toList(),
      voidedEntries: (await all('entries', 'occurred_on DESC, id DESC'))
          .map(Entry.new)
          .where((e) => e.voided)
          .toList(),
      budgets: (await all('budgets')).map(Budget.new).toList(),
      entries: (await all('entries', 'occurred_on DESC, id DESC'))
          .map(Entry.new)
          .where((e) => !e.voided)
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

  /// Keeps goals the household has already adopted in line with the records.
  /// Nothing is created here: a suggestion becomes a record only when the
  /// household acts on it (see [adoptSuggestion]). A goal the household has
  /// edited is never touched, a dismissed one is left alone, and one that no
  /// longer applies is archived only if it is still untouched. Safe to run
  /// any number of times. Returns how many goals changed.
  Future<int> syncSuggestedGoals() async {
    final wanted = {
      for (final s in suggestGoals(Planning(data, today))) s.key: s
    };
    var changes = 0;
    await _db.transaction((tx) async {
      for (final g in data.allGoals) {
        final key = g.suggestionKey;
        if (key == null || g.customized || g.suggestionState == 'dismissed') {
          continue;
        }
        final s = wanted[key];
        if (s == null) {
          if (!g.archived) {
            await _write(tx, 'goals', {'id': g.id, 'archived': 1});
            changes++;
          }
        } else {
          final values = _goalValues(s);
          if (_differs(g.row, values) || g.archived) {
            await _write(tx, 'goals', {'id': g.id, ...values, 'archived': 0});
            changes++;
          }
        }
      }
    });
    if (changes > 0) await reload();
    return changes;
  }

  Map<String, Object?> _goalValues(GoalSuggestion s) {
    // A goal built from the household's own records carries those records
    // with it: which account the money goes into, and which account it comes
    // from. Without that the goal looks empty on arrival and the same
    // contribution has to be entered a second time.
    final linked = s.linkedAccountId == null
        ? null
        : data.account(s.linkedAccountId!);
    // A debt is not somewhere savings are kept, so a payoff goal links to it
    // without claiming it as the saving account.
    final savesInto =
        linked != null && !linked.kind.isLiability ? linked.id : null;
    return {
      'name': s.name,
      'kind': s.longTerm ? 'long' : 'short',
      'category': s.category,
      'target_cents': s.targetCents,
      'saved_cents': s.savedCents,
      'planned_cents': s.plannedMonthlyCents,
      // plannedMonthlyCents is a monthly figure, so the goal has to read it
      // as one.
      'frequency': Frequency.monthly.name,
      'saving_account_id': savesInto,
      'funding_account_id': linked?.fundingAccountId,
      'target_date': s.targetDate == null ? null : isoDate(s.targetDate!),
      'priority': s.priority,
      'notes': s.notes,
      'linked_account_id': s.linkedAccountId,
      'linked_member_id': s.linkedMemberId,
    };
  }

  /// Records the household's decision about a suggestion (suggested,
  /// active, postponed or dismissed), creating the goal on first use and
  /// never twice. Returns the goal's id.
  Future<int> adoptSuggestion(GoalSuggestion s, String state) async {
    final existing =
        data.allGoals.where((g) => g.suggestionKey == s.key).firstOrNull;
    final id = await _db.transaction((tx) async {
      if (existing != null) {
        return _write(tx, 'goals',
            {'id': existing.id, 'suggestion_state': state});
      }
      return _write(tx, 'goals', {
        ..._goalValues(s),
        'frequency': 'monthly',
        'suggestion_key': s.key,
        'suggestion_state': state,
        'customized': 0,
      });
    });
    await reload();
    return id;
  }

  bool _differs(DbRow row, Map<String, Object?> values) {
    for (final e in values.entries) {
      if (row[e.key] != e.value) return true;
    }
    return false;
  }

  /// Inserts when [values] has no id, otherwise updates that record.
  Future<int> save(String table, DbRow values) async {
    if (table == 'members') {
      final duplicate = duplicateMember(values);
      if (duplicate != null) throw StateError(duplicate);
    }
    final body = Map<String, Object?>.of(_withPlanStart(table, values));
    if (table == 'goals' && body['id'] != null && !body.containsKey('customized')) {
      // An edit made by the household protects a proposed goal from updates.
      final current =
          data.allGoals.where((g) => g.id == body['id']).firstOrNull;
      if (current?.suggestionKey != null) body['customized'] = 1;
    }
    final id = await _db.transaction((tx) async {
      if (table == 'accounts') await _claimSalary(tx, body);
      return _write(tx, table, body);
    });
    await reload();
    return id;
  }

  /// Marking an account for someone's pay takes the mark off any other
  /// account, so each earner and each income has one place their pay goes.
  Future<void> _claimSalary(DatabaseExecutor db, DbRow values) async {
    final id = values['id'] as int?;
    final touches = values.containsKey('salary_member_id') ||
        values.containsKey('salary_income_id');
    final kind = values.containsKey('kind')
        ? values['kind']
        : data.account(id)?.kind.name;
    if (kind != 'chequing') {
      if (touches || values.containsKey('kind')) {
        values['salary_member_id'] = null;
        values['salary_income_id'] = null;
      }
      return;
    }
    if (!touches) return;
    final member = values['salary_member_id'] as int?;
    if (member == null) {
      values['salary_income_id'] = null;
      return;
    }
    final income = values['salary_income_id'] as int?;
    for (final (column, wanted) in [
      ('salary_member_id', member),
      if (income != null) ('salary_income_id', income),
    ]) {
      final rows = await db.query('accounts',
          where: '$column = ? AND archived = 0 AND id IS NOT ?',
          whereArgs: [wanted, id]);
      for (final row in rows) {
        await _write(db, 'accounts', {
          'id': row['id'],
          'salary_member_id': null,
          'salary_income_id': null,
        });
      }
    }
  }

  /// Notes when a regular contribution is first planned, so intervals can be
  /// tracked from then on.
  DbRow _withPlanStart(String table, DbRow values) {
    final String amount;
    if (table == 'goals') {
      amount = 'planned_cents';
    } else if (table == 'accounts') {
      amount = 'contribution_cents';
    } else {
      return values;
    }
    if (((values[amount] as int?) ?? 0) <= 0) return values;
    final id = values['id'] as int?;
    if (id != null) {
      final current = table == 'goals'
          ? data.allGoals.where((g) => g.id == id).firstOrNull?.row
          : data.account(id)?.row;
      if (current == null || ((current[amount] as int?) ?? 0) > 0) {
        return values;
      }
    }
    return {...values, 'plan_start': isoDate(today)};
  }

  /// Records that a contribution for one interval was made: the money moves
  /// from [fromId] to [toId] as a transfer, the goal's savings grow, and
  /// registered contribution records are kept in step. With [existingEntryId]
  /// an already recorded transfer is used instead of adding another.
  Future<void> confirmContribution({
    int? goalId,
    required int toId,
    required int fromId,
    required DateTime periodStart,
    required DateTime periodEnd,
    required int plannedCents,
    required int actualCents,
    required DateTime on,
    int? existingEntryId,
  }) async {
    final to = data.account(toId);
    final from = data.account(fromId);
    final goal = goalId == null
        ? null
        : data.allGoals.where((g) => g.id == goalId).firstOrNull;
    if (to == null || from == null || (goalId != null && goal == null)) {
      throw StateError('Choose where the money comes from and goes to.');
    }
    if (toId == fromId) {
      throw StateError('Choose two different accounts.');
    }
    if (actualCents <= 0) {
      throw StateError('Enter the amount that was contributed.');
    }
    if (data.contributions.any((c) =>
        c.done &&
        c.goalId == goalId &&
        (goalId != null || c.accountId == toId) &&
        c.periodStart == periodStart)) {
      throw StateError('This interval is already confirmed.');
    }
    var amount = actualCents;
    var date = on;
    if (existingEntryId != null) {
      final entry =
          data.entries.where((e) => e.id == existingEntryId).firstOrNull;
      if (entry == null ||
          entry.type != 'transfer' ||
          entry.destinationId != toId ||
          data.contributions.any((c) =>
              c.done &&
              c.entryId == existingEntryId &&
              (c.goalId == null) == (goalId == null))) {
        throw StateError('That transfer cannot be used.');
      }
      amount = entry.amountCents;
      date = entry.date;
    }
    final name = goal?.name ?? to.name;
    await _db.transaction((tx) async {
      final entryId = existingEntryId ??
          await _write(tx, 'entries', {
            'account_id': fromId,
            'destination_account_id': toId,
            'entry_type': 'transfer',
            'amount_cents': amount,
            'description': 'Contribution: $name',
            'category': 'Savings',
            'occurred_on': isoDate(date),
          });
      final records = await _registerContribution(
          tx, to, amount, date, periodStart, periodEnd);
      await _write(tx, 'contributions', {
        'goal_id': goalId,
        'account_id': toId,
        'from_account_id': fromId,
        'period_start': isoDate(periodStart),
        'planned_cents': plannedCents,
        'actual_cents': amount,
        'occurred_on': isoDate(date),
        'entry_id': entryId,
        'created_entry': existingEntryId == null ? 1 : 0,
        ...records,
      });
      if (goal != null) {
        await _write(tx, 'goals', {
          'id': goal.id,
          'saved_cents': goal.savedCents + amount,
          'saving_account_id': toId,
          'funding_account_id': fromId,
          if (goal.planStart == null) 'plan_start': isoDate(periodStart),
        });
      } else {
        await _write(tx, 'accounts', {
          'id': toId,
          'funding_account_id': fromId,
          if (to.planStart == null) 'plan_start': isoDate(periodStart),
        });
      }
    });
    await reload();
  }

  /// Adds the TFSA, RRSP or RESP record behind a contribution unless one for
  /// the same money is already there.
  Future<DbRow> _registerContribution(Transaction tx, Account to, int amount,
      DateTime date, DateTime periodStart, DateTime periodEnd) async {
    bool samePeriod(DateTime d) =>
        !d.isBefore(periodStart) && !d.isAfter(periodEnd);
    final owner = to.ownerId;
    if (to.kind == AccountKind.tfsa && owner != null) {
      final used = await _usedMoves(tx, 'tfsa_move_id');
      final exists = data.tfsaMoves.any((m) =>
          m.memberId == owner &&
          !m.withdrawal &&
          m.amountCents == amount &&
          samePeriod(m.date) &&
          !used.contains(m.id));
      if (exists) return const {};
      return {
        'tfsa_move_id': await _write(tx, 'tfsa_moves', {
          'member_id': owner,
          'occurred_on': isoDate(date),
          'kind': 'contribution',
          'amount_cents': amount,
        })
      };
    }
    if (to.kind == AccountKind.rrsp && owner != null) {
      final used = await _usedMoves(tx, 'rrsp_move_id');
      final exists = data.rrspMoves.any((m) =>
          m.memberId == owner &&
          m.amountCents == amount &&
          samePeriod(m.date) &&
          !used.contains(m.id));
      if (exists) return const {};
      return {
        'rrsp_move_id': await _write(tx, 'rrsp_moves', {
          'member_id': owner,
          'occurred_on': isoDate(date),
          'amount_cents': amount,
        })
      };
    }
    if (to.kind == AccountKind.resp) {
      final added = <String, int>{};
      for (final child in data.beneficiariesOf(to)) {
        final share = data.respShare(to, child.id, amount);
        if (share == 0) continue;
        final rows = await tx.query('resp_years',
            where: 'member_id = ? AND year = ?',
            whereArgs: [child.id, date.year]);
        await _write(tx, 'resp_years', {
          if (rows.isNotEmpty) 'id': rows.first['id'],
          if (rows.isEmpty) 'member_id': child.id,
          if (rows.isEmpty) 'year': date.year,
          'contribution_cents':
              (rows.isEmpty ? 0 : rows.first['contribution_cents']! as int) +
                  share,
        });
        added['${child.id}'] = share;
      }
      return added.isEmpty ? const {} : {'resp_added': jsonEncode(added)};
    }
    return const {};
  }

  Future<Set<Object?>> _usedMoves(DatabaseExecutor db, String column) async => {
        for (final row in await db.query('contributions',
            columns: [column], where: "status = 'done'"))
          row[column]
      };

  /// Undoes a confirmation without erasing it. A transfer the confirmation
  /// added is offset by an opposite one; one that already existed is left as
  /// it was. Savings and registered records go back.
  Future<void> reverseContribution(int id) async {
    await _db.transaction((tx) async {
      final row = await _find(tx, 'contributions', id);
      if (row == null || row['status'] != 'done') {
        throw StateError('That contribution is not confirmed.');
      }
      final record = Contribution(row);
      int? reversal;
      if (record.createdEntry && record.entryId != null) {
        final entry = (await _find(tx, 'entries', record.entryId!))!;
        reversal = await _write(tx, 'entries', {
          'account_id': entry['destination_account_id'],
          'destination_account_id': entry['account_id'],
          'entry_type': 'transfer',
          'amount_cents': entry['amount_cents'],
          'description': 'Reversal of ${entry['description']}',
          'category': 'Savings',
          'occurred_on': entry['occurred_on'],
        });
      }
      for (final (table, column) in const [
        ('tfsa_moves', 'tfsa_move_id'),
        ('rrsp_moves', 'rrsp_move_id'),
      ]) {
        final move = row[column] as int?;
        if (move == null) continue;
        final before = await _find(tx, table, move);
        if (before == null) continue;
        await tx.delete(table, where: 'id = ?', whereArgs: [move]);
        await _log(tx, table, move, 'deleted', before, null);
      }
      final added = row['resp_added'] as String?;
      if (added != null) {
        final shares = jsonDecode(added) as Map<String, dynamic>;
        for (final share in shares.entries) {
          final rows = await tx.query('resp_years',
              where: 'member_id = ? AND year = ?',
              whereArgs: [int.parse(share.key), record.date.year]);
          if (rows.isEmpty) continue;
          final left = (rows.first['contribution_cents']! as int) -
              (share.value as int);
          await _write(tx, 'resp_years', {
            'id': rows.first['id'],
            'contribution_cents': left < 0 ? 0 : left,
          });
        }
      }
      if (record.goalId != null) {
        final goal = await _find(tx, 'goals', record.goalId!);
        if (goal != null) {
          final left = (goal['saved_cents']! as int) - record.actualCents;
          await _write(tx, 'goals',
              {'id': goal['id'], 'saved_cents': left < 0 ? 0 : left});
        }
      }
      await _write(tx, 'contributions',
          {'id': id, 'status': 'reversed', 'reversal_entry_id': reversal});
    });
    await reload();
  }

  // ---- Home Buyers' Plan ---------------------------------------------------

  /// Designates all or part of an existing RRSP contribution as a repayment
  /// for [year]. Never automatic, and the same dollars cannot be counted twice.
  Future<int> designateHbpRepayment({
    required int planId,
    required int moveId,
    required int year,
    required int cents,
  }) async {
    if (cents <= 0) throw StateError('Enter an amount above zero.');
    final plan = data.hbpPlans.where((p) => p.id == planId).firstOrNull;
    final move = data.rrspMoves.where((m) => m.id == moveId).firstOrNull;
    if (plan == null || move == null) throw StateError('That record is missing.');
    if (plan.archived) throw StateError('This plan is archived.');
    if (plan.memberId != move.memberId) {
      throw StateError('The contribution belongs to someone else.');
    }
    if (year < plan.withdrawalYear) {
      throw StateError('That year is before the withdrawal.');
    }
    final left = move.amountCents - data.hbpDesignated(moveId);
    if (cents > left) {
      throw StateError(
          'Only ${formatMoney(left)} of that contribution is left to designate.');
    }
    final id = await _db.transaction((tx) => _write(tx, 'hbp_repayments', {
          'plan_id': planId,
          'rrsp_move_id': moveId,
          'repayment_year': year,
          'amount_cents': cents,
        }));
    await reload();
    return id;
  }

  /// Takes the designation off. The contribution stays, and counts as an
  /// ordinary RRSP contribution again. The change is kept in the history.
  Future<void> removeHbpDesignation(int id) async {
    await _db.transaction((tx) async {
      final before = await _find(tx, 'hbp_repayments', id);
      if (before == null) return;
      await tx.delete('hbp_repayments', where: 'id = ?', whereArgs: [id]);
      await _log(tx, 'hbp_repayments', id, 'deleted', before, null);
    });
    await reload();
  }

  // ---- Recurring schedules -------------------------------------------------

  /// Adds an occurrence for every due date since each confirmed schedule was
  /// last checked, so nothing missed is lost. Safe to run any number of times:
  /// a date is only ever added once. No money moves here.
  Future<int> generateDue() async {
    final day = today;
    var added = 0;
    await _db.transaction((tx) async {
      for (final r in [...data.recurring, ...data.recurringIncome]) {
        final first = r.trackFrom;
        if (first == null || r.archived || r.cancelled || r.paused) continue;
        final last = r.generatedThrough;
        final from = last == null || last.isBefore(first)
            ? first
            : last.add(const Duration(days: 1));
        if (from.isAfter(day)) continue;
        for (final due in r.datesBetween(from, day)) {
          final id = await tx.insert(
              'occurrences',
              {
                'recurring_id': r.id,
                'due_on': isoDate(due),
                'expected_cents': r.amountCents,
              },
              conflictAlgorithm: ConflictAlgorithm.ignore);
          if (id > 0) added++;
        }
        await tx.update('recurring', {'generated_through': isoDate(day)},
            where: 'id = ?', whereArgs: [r.id]);
      }
    });
    if (added > 0 || data.recurring.any((r) => r.generatedThrough != today)) {
      await reload();
    }
    return added;
  }

  /// Pauses or resumes a schedule. Days spent paused are not asked about
  /// afterwards.
  Future<void> setSchedulePaused(int id, bool paused) async {
    await _db.transaction((tx) async {
      await _write(tx, 'recurring', {
        'id': id,
        'paused': paused ? 1 : 0,
        if (!paused) 'generated_through': isoDate(today),
      });
    });
    await reload();
  }

  /// Cancels all future occurrences. What was confirmed stays as it was.
  Future<void> setScheduleCancelled(int id, bool cancelled) async {
    await _db.transaction((tx) async {
      await _write(tx, 'recurring', {
        'id': id,
        'cancelled': cancelled ? 1 : 0,
        if (!cancelled) 'generated_through': isoDate(today),
      });
      if (cancelled) {
        await tx.delete('occurrences',
            where: "recurring_id = ? AND status = 'pending'", whereArgs: [id]);
      }
    });
    await reload();
  }

  /// Occurrences waiting for an answer. Postponed ones return on their day.
  List<Occurrence> pendingOccurrences({bool includePostponed = false}) => [
        for (final o in data.occurrences)
          if (o.pending &&
              (includePostponed ||
                  o.remindOn == null ||
                  !o.remindOn!.isAfter(today)) &&
              _schedule(o.recurringId) != null)
            o
      ];

  Recurring? _schedule(int id) => [...data.recurring, ...data.recurringIncome]
      .where((r) => r.id == id)
      .firstOrNull;

  Recurring? scheduleOf(Occurrence o) => _schedule(o.recurringId);

  /// Records what really happened. This is the only place a schedule changes
  /// an account: the actual amount, on the actual date, in the chosen account.
  Future<void> confirmOccurrence(
    int id, {
    required int actualCents,
    required DateTime on,
    required int accountId,
    String? description,
    String? category,
  }) async {
    if (actualCents <= 0) throw StateError('Enter an amount above zero.');
    final account = data.account(accountId);
    if (account == null) throw StateError('Choose an account.');
    await _db.transaction((tx) async {
      final row = await _find(tx, 'occurrences', id);
      if (row == null || row['status'] != 'pending') {
        throw StateError('This one has already been dealt with.');
      }
      final r = _schedule(row['recurring_id']! as int);
      if (r == null) throw StateError('The schedule no longer exists.');
      final debt = r.debtAccountId != null && !r.isIncome
          ? data.account(r.debtAccountId)
          : null;
      // A payment towards one of the household's own debts moves money
      // between accounts. It is not spending.
      final transfer = debt != null && debt.id != accountId;
      final entry = await _write(tx, 'entries', {
        'account_id': accountId,
        if (transfer) 'destination_account_id': debt.id,
        'entry_type':
            transfer ? 'transfer' : (r.isIncome ? 'income' : 'expense'),
        'amount_cents': actualCents,
        'description': description ?? r.name,
        'category': transfer ? 'Transfer' : (category ?? r.category),
        'occurred_on': isoDate(on),
        'occurrence_id': id,
      });
      await tx.update(
          'occurrences', {'status': 'confirmed', 'entry_id': entry, 'remind_on': null},
          where: 'id = ?', whereArgs: [id]);
    });
    await reload();
  }

  Future<void> skipOccurrence(int id) async {
    await _db.transaction((tx) async {
      final changed = await tx.update(
          'occurrences', {'status': 'skipped', 'remind_on': null},
          where: "id = ? AND status = 'pending'", whereArgs: [id]);
      if (changed == 0) throw StateError('This one has already been dealt with.');
    });
    await reload();
  }

  Future<void> postponeOccurrence(int id, DateTime until) async {
    await _db.transaction((tx) async {
      await tx.update('occurrences', {'remind_on': isoDate(until)},
          where: "id = ? AND status = 'pending'", whereArgs: [id]);
    });
    await reload();
  }

  /// Puts a confirmed or skipped occurrence back to waiting. A confirmed
  /// one's transaction is kept in the record but no longer counts anywhere.
  Future<void> reopenOccurrence(int id) async {
    await _db.transaction((tx) async {
      final row = await _find(tx, 'occurrences', id);
      if (row == null || row['status'] == 'pending') {
        throw StateError('That is already waiting for an answer.');
      }
      final entry = row['entry_id'] as int?;
      if (entry != null) {
        await tx.update('entries',
            {'voided': 1, 'voided_on': isoDate(today)},
            where: 'id = ?', whereArgs: [entry]);
      }
      await tx.update('occurrences',
          {'status': 'pending', 'entry_id': null, 'remind_on': null},
          where: 'id = ?', whereArgs: [id]);
    });
    await reload();
  }

  /// Reverses any transaction without deleting it. Balances and totals go
  /// back as if it had never been recorded, and the record stays.
  Future<void> reverseEntry(int id) async {
    final entry = data.entries.where((e) => e.id == id).firstOrNull;
    if (entry == null) throw StateError('That transaction is already reversed.');
    if (data.contributions.any((c) =>
        c.entryId == id || c.reversalEntryId == id)) {
      throw StateError(
          'This transaction belongs to a confirmed contribution. Undo it under Goals instead.');
    }
    final occurrence = entry.occurrenceId;
    if (occurrence != null) {
      await reopenOccurrence(occurrence);
      return;
    }
    await _db.transaction((tx) async {
      await tx.update('entries', {'voided': 1, 'voided_on': isoDate(today)},
          where: 'id = ?', whereArgs: [id]);
    });
    await reload();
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
    if (table == 'entries' &&
        data.contributions.any((c) =>
            c.reversalEntryId == id ||
            (c.entryId == id && (c.createdEntry || c.done)))) {
      return 'This transaction belongs to a confirmed contribution. Undo it under Goals instead.';
    }
    if (table == 'entries' &&
        data.entries.any((e) => e.id == id && e.occurrenceId != null)) {
      return 'This transaction came from a schedule. Reverse it instead, which keeps the history.';
    }
    if (table == 'recurring' &&
        data.occurrences.any((o) => o.recurringId == id && !o.pending)) {
      return 'It has confirmed or skipped occurrences. Archiving stops it and keeps that history.';
    }
    if (table == 'goals' && data.contributions.any((c) => c.goalId == id)) {
      return 'It has contribution history. Archiving hides it and keeps that history.';
    }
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

  /// Records a review of one of the figures the app plans with.
  ///
  /// The previous record is copied to the history first, so a household can
  /// always see what the app used before and when it changed. Nothing is ever
  /// overwritten without that copy.
  Future<void> reviewAssumption(
    String key, {
    int? valueCents,
    int? effectiveYear,
    String? source,
    AssumptionStatus? status,
    String? note,
    DateTime? reviewedOn,
    int? reviewMonths,
  }) async {
    final existing = await _db.query('assumptions',
        where: 'key = ?', whereArgs: [key], limit: 1);
    final current = existing.isEmpty ? null : existing.first;
    if (current != null) {
      await _db.insert('assumption_history', {
        'key': key,
        'value_cents': current['value_cents'],
        'effective_year': current['effective_year'],
        'source': current['source'],
        'status': current['status'],
        'recorded_on': isoDate(today),
        'note': current['note'],
      });
    }
    final reviewed = reviewedOn ?? clock();
    final months = reviewMonths ??
        data.intSetting('assumption_review_months') ??
        defaultReviewMonths;
    final row = {
      'key': key,
      'value_cents': valueCents ?? current?['value_cents'],
      'effective_year': effectiveYear ?? current?['effective_year'],
      'source': source ?? current?['source'],
      'status': (status ?? AssumptionStatus.parse(current?['status'] as String?))
          .name,
      'reviewed_on': isoDate(reviewed),
      'next_review_on': isoDate(nextReview(dateOnly(reviewed), months)),
      'note': note ?? current?['note'],
    };
    if (current == null) {
      await _db.insert('assumptions', row);
    } else {
      await _db.update('assumptions', row, where: 'key = ?', whereArgs: [key]);
    }
    await reload();
  }

  /// Puts a reminder off without pretending the figure was checked.
  Future<void> postponeAssumption(String key, {int months = 1}) async {
    final existing = await _db.query('assumptions',
        where: 'key = ?', whereArgs: [key], limit: 1);
    final next = isoDate(addMonths(today, months));
    if (existing.isEmpty) {
      await _db.insert('assumptions', {
        'key': key,
        'status': AssumptionStatus.unverified.name,
        'next_review_on': next,
      });
    } else {
      await _db.update('assumptions', {'next_review_on': next},
          where: 'key = ?', whereArgs: [key]);
    }
    await reload();
  }

  /// What this figure was set to before, newest first.
  Future<List<DbRow>> assumptionHistory(String key) => _db.query(
      'assumption_history',
      where: 'key = ?',
      whereArgs: [key],
      orderBy: 'id DESC');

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
      'contributions': 9,
      'occurrences': 11,
      'hbp_plans': 12,
      'hbp_repayments': 12,
      'actions': 13,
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
