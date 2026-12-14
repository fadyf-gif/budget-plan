/// Benefit and leave income, and life events that change figures only while
/// they apply.
library;

import 'dart:io';

import 'package:budget_plan/data/database.dart';
import 'package:budget_plan/data/store.dart';
import 'package:budget_plan/engine/payroll.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support.dart';

/// [testDay] is 15 June 2026.
Future<(Store, int, int)> household() async {
  final s = await memoryStore();
  final alex = await s.save('members', {'name': 'Alex', 'role': 'earner'});
  final job = await s.save('incomes',
      {'member_id': alex, 'label': 'Salary', 'amount_cents': 8000000});
  return (s, alex, job);
}

void main() {
  setUpAll(() async {
    sqfliteFfiInit();
    await loadFonts();
  });

  test('EI has no payroll deductions and the child benefit no tax', () async {
    final (s, alex, _) = await household();
    final member = s.data.members.single;
    final salaryOnly = s.data.payFor(member, 2026);

    await s.save('incomes', {
      'member_id': alex,
      'label': 'EI',
      'employment': 'ei',
      'amount_cents': 100000,
      'per': 'biweekly',
    });
    final withEi = s.data.payFor(member, 2026);
    expect(withEi.grossCents, salaryOnly.grossCents + 2600000);
    expect(withEi.input!.employmentCents, 8000000);
    expect(withEi.input!.otherTaxableCents, 2600000);
    expect(withEi.estimate!.cppCents, salaryOnly.estimate!.cppCents);
    expect(withEi.estimate!.eiCents, salaryOnly.estimate!.eiCents);
    expect(withEi.estimate!.federalTaxCents,
        greaterThan(salaryOnly.estimate!.federalTaxCents));
    expect(withEi.benefitNetCents, inExclusiveRange(0, 2600000));

    await s.save('incomes', {
      'member_id': alex,
      'label': 'Child benefit',
      'employment': 'ccb',
      'amount_cents': 60000,
      'per': 'monthly',
      'taxable': 0,
    });
    final withCcb = s.data.payFor(member, 2026);
    expect(withCcb.netCents, withEi.netCents! + 720000);
    expect(withCcb.input!.otherTaxableCents, 2600000);

    // An amount entered after deductions is used exactly as entered.
    await s.save('incomes', {
      'member_id': alex,
      'label': 'Rent',
      'employment': 'rental',
      'amount_cents': 90000,
      'per': 'monthly',
      'amount_net': 1,
    });
    expect(s.data.payFor(member, 2026).netCents, withCcb.netCents! + 1080000);
    await s.close();
  });

  test('deposits in the bank are not counted as income again', () async {
    final (s, _, _) = await household();
    final bank = await s.save('accounts', {
      'name': 'Chequing',
      'kind': 'chequing',
      'opening_cents': 0,
      'as_of': '2026-01-01',
    });
    final before = s.data.cashFlow(s.today).netMonthlyCents;
    await s.save('entries', {
      'account_id': bank,
      'entry_type': 'income',
      'amount_cents': 250000,
      'description': 'Pay',
      'category': 'Pay',
      'occurred_on': '2026-06-12',
    });
    expect(s.data.cashFlow(s.today).netMonthlyCents, before);
    await s.close();
  });

  test('income counts only between its start and end dates', () async {
    final (s, alex, _) = await household();
    Future<void> extra(String label, [Map<String, Object?> more = const {}]) =>
        s.save('incomes', {
          'member_id': alex,
          'label': label,
          'employment': 'other',
          'amount_cents': 1200000,
          ...more,
        });
    await extra('Ended', {'end_date': '2026-05-31'});
    await extra('Later', {'start_date': '2026-07-01'});
    await extra('Now',
        {'start_date': '2026-06-15', 'end_date': '2026-06-15'});
    expect(s.data.incomes.map((i) => i.label), ['Salary', 'Now']);
    expect(s.data.allIncomes, hasLength(4));
    expect(s.data.at(DateTime.utc(2026, 8, 1)).incomes.map((i) => i.label),
        ['Salary', 'Later']);
    await s.close();
  });

  test('a leave lowers pay only while it lasts and can be undone', () async {
    final (s, alex, job) = await household();
    await s.save('accounts', {
      'name': 'Work RRSP',
      'kind': 'rrsp',
      'owner_id': alex,
      'opening_cents': 0,
      'as_of': '2026-01-01',
      'contribution_cents': 40000,
      'via_payroll': 1,
    });
    final usual = s.data.cashFlow(s.today);
    final event = await s.save('life_events', {
      'kind': 'parental',
      'member_id': alex,
      'start_date': '2026-09-01',
      'end_date': '2026-11-30',
      'work_pay_pct': 0,
      'topup_pct': 20,
    });
    await s.save('incomes', {
      'member_id': alex,
      'label': 'EI parental',
      'employment': 'parental',
      'amount_cents': 100000,
      'per': 'biweekly',
      'temporary': 1,
      'start_date': '2026-09-01',
      'end_date': '2026-11-30',
      'life_event_id': event,
    });
    // Nothing changes before it starts.
    expect(s.data.cashFlow(s.today).netMonthlyCents, usual.netMonthlyCents);

    final during = DateTime.utc(2026, 10, 1);
    final pay = s.data.at(during).payFor(s.data.members.single, 2026);
    expect(pay.input!.employmentCents, 1600000);
    expect(pay.input!.otherTaxableCents, 2600000);
    expect(pay.payrollRrspCents, 96000);

    final (without, with_) =
        s.data.eventImpact(s.data.lifeEvents.single, s.today);
    expect(without.netMonthlyCents, usual.netMonthlyCents);
    expect(with_.netMonthlyCents, lessThan(without.netMonthlyCents));
    final after = s.data.cashFlow(DateTime.utc(2026, 12, 1));
    expect(after.netMonthlyCents, usual.netMonthlyCents);

    // The salary record itself was never rewritten.
    expect(s.data.allIncomes.firstWhere((i) => i.id == job).amountCents,
        8000000);

    await s.archive('life_events', event);
    expect(s.data.allIncomes.where((i) => !i.archived), hasLength(1));
    expect(s.data.cashFlow(during).netMonthlyCents, usual.netMonthlyCents);
    await s.archive('life_events', event, archived: false);
    expect(s.data.cashFlow(during).netMonthlyCents, with_.netMonthlyCents);

    await s.delete('life_events', event);
    expect(s.data.lifeEvents, isEmpty);
    expect(s.data.cashFlow(during).netMonthlyCents, usual.netMonthlyCents);
    expect(await s.history(table: 'life_events', rowId: event), isNotEmpty);
    await s.close();
  });

  test('job loss flags a shortfall and a new job is unaffected', () async {
    final (s, alex, _) = await household();
    await s.save('recurring', {
      'name': 'Rent',
      'category': 'Rent',
      'amount_cents': 250000,
    });
    await s.save('life_events', {
      'kind': 'jobLoss',
      'member_id': alex,
      'start_date': '2026-06-01',
      'work_pay_pct': 0,
    });
    var flow = s.data.cashFlow(s.today);
    expect(flow.netMonthlyCents, 0);
    expect(flow.surplusCents, -250000);
    expect(flow.incomeComplete, isTrue);

    await s.save('incomes', {
      'member_id': alex,
      'label': 'New job',
      'amount_cents': 6000000,
      'start_date': '2026-06-10',
    });
    flow = s.data.cashFlow(s.today);
    expect(flow.netMonthlyCents, greaterThan(250000));
    await s.close();
  });

  test('upgrades the fourth schema and keeps incomes as they were', () async {
    final folder = await Directory.systemTemp.createTemp('planner-v4');
    final path = '${folder.path}/planner.db';
    final old = await databaseFactoryFfi.openDatabase(path,
        options: OpenDatabaseOptions(
            version: 4, onCreate: (db, _) => createSchemaVersion4(db)));
    await old.insert('members', {'id': 1, 'name': 'Alex', 'role': 'earner'});
    await old.insert('incomes',
        {'member_id': 1, 'label': 'Salary', 'amount_cents': 8000000});
    await old.close();

    final store = await Store.open(
        factory: databaseFactoryFfi, path: path, clock: () => testDay);
    expect(File('$path.v4-backup').existsSync(), isTrue);
    final income = store.data.incomes.single;
    expect((income.amountCents, income.taxable, income.amountIsNet),
        (8000000, true, false));
    expect(store.data.payFor(store.data.members.single, 2026).netCents,
        PayrollEngine.calculate(
                const PayInput(employmentCents: 8000000), year: 2026)
            .netCents);
    await store.close();
    await folder.delete(recursive: true);
  });

  testWidgets('record a maternity leave with EI from the Household screen',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    await pumpApp(tester, store);
    final usual = store.data.cashFlow(store.today).netMonthlyCents;
    await goTo(tester, 'Household');
    await tapOn(tester, find.text('Add event'));
    await tapOn(tester, find.text('Save'));
    expect(store.data.lifeEvents.single.workPayPct, 0);
    await tapOn(tester, find.widgetWithText(FilledButton, 'Add'));
    await fill(tester, 'amount_cents', '1100');
    await tapOn(tester, find.text('Save'));
    final benefit = store.data.allIncomes.last;
    expect(benefit.employment, 'maternity');
    expect(benefit.lifeEventId, store.data.lifeEvents.single.id);
    expect(store.data.cashFlow(store.today).netMonthlyCents, lessThan(usual));
    expect(find.text('Monthly income gap'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
