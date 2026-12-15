import 'dart:io';

import 'package:budget_plan/app.dart';
import 'package:budget_plan/services/passcode.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/services/files.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final testDay = DateTime(2026, 6, 15);

class MemoryFiles implements FileGateway {
  final saved = <String, Uint8List>{};
  Uint8List? next;

  @override
  Future<bool> save(String suggestedName, Uint8List bytes) async {
    saved[suggestedName] = bytes;
    return true;
  }

  @override
  Future<Uint8List?> open() async => next;
}

Future<Store> memoryStore([String path = inMemoryDatabasePath]) {
  sqfliteFfiInit();
  return Store.open(
      factory: databaseFactoryFfiNoIsolate, path: path, clock: () => testDay);
}

void useSize(WidgetTester tester, Size size) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
}

/// Real fonts, so screenshots are readable and text takes its true width.
Future<void> loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'];
  if (root == null) return;
  final folder = '$root/bin/cache/artifacts/material_fonts';
  Future<void> load(String family, List<String> files) async {
    final loader = FontLoader(family);
    for (final name in files) {
      final file = File('$folder/$name');
      if (file.existsSync()) {
        loader.addFont(
            Future.value(ByteData.sublistView(file.readAsBytesSync())));
      }
    }
    await loader.load();
  }

  await load('Roboto',
      ['Roboto-Regular.ttf', 'Roboto-Medium.ttf', 'Roboto-Bold.ttf']);
  await load('MaterialIcons', ['MaterialIcons-Regular.otf']);
}

Future<MemoryFiles> pumpApp(WidgetTester tester, Store store,
    [MemoryFiles? files, Passcode? passcode]) async {
  final gateway = files ?? MemoryFiles();
  await tester
      .pumpWidget(PlannerApp(store: store, files: gateway, passcode: passcode));
  await tester.pumpAndSettle();
  return gateway;
}

Future<void> tapOn(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder.first);
  await tester.pumpAndSettle();
  await tester.tap(finder.first);
  await tester.pumpAndSettle();
}

Future<void> fill(WidgetTester tester, String field, String text) async {
  final finder = find.byKey(Key('field-$field'));
  await tester.ensureVisible(finder);
  await tester.enterText(finder, text);
  await tester.pumpAndSettle();
}

Future<void> goTo(WidgetTester tester, String section) => tapOn(
    tester,
    find.descendant(
        of: find.byType(NavigationRail), matching: find.text(section)));

/// Invented records for tests only; the app itself starts empty.
Future<void> seed(Store s) async {
  Future<int> add(String table, Map<String, Object?> row) => s.save(table, row);
  await s.setSetting('household_name', 'Sample household');
  await s.setSetting('onboarded', '1');
  final alex = await add('members',
      {'name': 'Alex', 'role': 'earner', 'birth_year': 1988});
  final sam = await add('members',
      {'name': 'Sam', 'role': 'earner', 'birth_year': 1990});
  final kid = await add('members',
      {'name': 'Robin', 'role': 'dependant', 'birth_year': 2021});
  for (final (member, cents) in [(alex, 9500000), (sam, 6200000)]) {
    await add('incomes',
        {'member_id': member, 'label': 'Salary', 'amount_cents': cents});
  }
  await add('deductions', {
    'member_id': alex,
    'label': 'Pension plan',
    'kind': 'pretax',
    'amount_cents': 18000,
  });
  final bank = await add('accounts', {
    'name': 'Joint chequing',
    'kind': 'chequing',
    'opening_cents': 620000,
    'as_of': '2026-01-01',
  });
  for (final row in [
    {'name': 'Alex RRSP', 'kind': 'rrsp', 'owner_id': alex, 'opening_cents': 4200000, 'contribution_cents': 40000},
    {'name': 'Sam TFSA', 'kind': 'tfsa', 'owner_id': sam, 'opening_cents': 1800000, 'contribution_cents': 25000},
    {'name': 'Robin RESP', 'kind': 'resp', 'beneficiary_id': kid, 'opening_cents': 650000, 'contribution_cents': 20800},
    {'name': 'Home', 'kind': 'property', 'opening_cents': 72000000},
    {'name': 'Mortgage', 'kind': 'mortgage', 'opening_cents': 41000000},
  ]) {
    await add('accounts', {...row, 'as_of': '2026-01-01'});
  }
  for (final (name, category, cents) in [
    ('Mortgage payment', 'Mortgage', 265000),
    ('Property tax', 'Property tax', 42000),
    ('Hydro and gas', 'Utilities', 26000),
    ('Internet', 'Internet', 9000),
    ('Phones', 'Mobile phones', 12000),
    ('Car loan', 'Car payments', 48000),
  ]) {
    await add('recurring', {
      'name': name,
      'category': category,
      'amount_cents': cents,
      'payment_date': '2026-06-20',
    });
  }
  for (final (category, cents) in [
    ('Groceries', 120000),
    ('Restaurants', 35000),
    ('Transportation', 25000),
    ("Children's expenses", 40000),
    ('Travel', 30000),
  ]) {
    await s.setBudget(category, cents);
  }
  for (var month = 1; month <= 6; month++) {
    await add('entries', {
      'account_id': bank,
      'entry_type': month.isEven ? 'income' : 'expense',
      'amount_cents': 90000 + month * 11000,
      'description': month.isEven ? 'Pay' : 'Groceries',
      'category': month.isEven ? 'Pay' : 'Groceries',
      'occurred_on': '2026-0$month-10',
    });
  }
  await add('goals', {
    'name': 'Emergency fund',
    'kind': 'short',
    'category': 'Emergency fund',
    'target_cents': 2000000,
    'saved_cents': 620000,
    'target_date': '2027-06-15',
    'planned_cents': 80000,
  });
  await add('goals', {
    'name': 'Retirement',
    'kind': 'long',
    'category': 'Retirement',
    'saved_cents': 4200000,
    'planned_cents': 60000,
    'years': 25,
    'inflation_bps': 200,
  });
}

/// Adds the details the Financial Advisor uses on top of [seed].
Future<void> seedPlanning(Store s) async {
  final data = s.data;
  final adults =
      data.members.where((m) => m.name == 'Alex' || m.name == 'Sam').toList();
  final kid = data.members.firstWhere((m) => m.name == 'Robin');
  await s.save('mortgages', {
    'account_id': data.accounts.firstWhere((a) => a.name == 'Mortgage').id,
    'original_cents': 45000000,
    'remaining_months': 276,
    'rate_bps': 459,
    'renewal_date': '2027-03-01',
    'lump_privilege_bps': 1500,
  });
  for (final m in adults) {
    await s.save('members', {
      'id': m.id,
      'cpp_monthly_cents': 90000,
      'oas_years': 40,
      'retirement_age': 65,
    });
    await s.save('tax_positions', {
      'member_id': m.id,
      'year': 2026,
      'rrsp_limit_cents': 3000000,
      'tfsa_room_cents': 4000000,
      'next_income_cents': 9800000,
    });
  }
  for (var year = 2021; year <= 2025; year++) {
    await s.save('resp_years',
        {'member_id': kid.id, 'year': year, 'contribution_cents': 200000});
  }
  await s.save('members', {'id': kid.id, 'edu_cost_cents': 1500000});
  await s.setSetting('risk_reaction', 'hold');
  await s.setSetting('family_net_income_cents', '13000000');
}
