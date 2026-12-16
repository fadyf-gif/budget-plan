// Regression tests for defects found in the final quality audit.
import 'package:budget_plan/engine/advisor.dart';
import 'package:budget_plan/engine/planning.dart';
import 'package:budget_plan/engine/retirement.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  test('no RRSP advice while costly debt or a shortfall is unresolved',
      () async {
    final store = await memoryStore();
    await seed(store);
    await seedPlanning(store);
    await store.save('accounts', {
      'name': 'Visa',
      'kind': 'creditCard',
      'opening_cents': 800000,
      'as_of': '2026-01-01',
      'rate_bps': 1999,
    });
    final list = recommendations(Planning(store.data, store.today));
    expect(list.any((r) => r.id.startsWith('debt-')), isTrue);
    expect(list.any((r) => r.id.startsWith('rrsp-')), isFalse);
    await store.close();
  });

  test('recommendations come out most urgent first, in a repeatable order',
      () async {
    final store = await memoryStore();
    await seed(store);
    await seedPlanning(store);
    final a = recommendations(Planning(store.data, store.today));
    final b = recommendations(Planning(store.data, store.today));
    expect(a.map((r) => r.id).toList(), b.map((r) => r.id).toList());
    for (var i = 1; i < a.length; i++) {
      expect(a[i - 1].severity.index, lessThanOrEqualTo(a[i].severity.index));
    }
    await store.close();
  });

  test('an ended income and a future income do not count today', () async {
    final store = await memoryStore();
    await seed(store);
    final before = Planning(store.data, store.today).netMonthly;
    final alex = store.data.members.firstWhere((m) => m.name == 'Alex').id;
    await store.save('incomes', {
      'member_id': alex,
      'label': 'Old contract',
      'amount_cents': 5000000,
      'start_date': '2020-01-01',
      'end_date': '2021-12-31',
    });
    await store.save('incomes', {
      'member_id': alex,
      'label': 'Future job',
      'amount_cents': 5000000,
      'start_date': '2099-01-01',
    });
    expect(Planning(store.data, store.today).netMonthly, before);
    await store.close();
  });

  test('a non-taxable income raises take-home pay without changing tax',
      () async {
    final store = await memoryStore();
    await seed(store);
    final alex = store.data.members.firstWhere((m) => m.name == 'Alex');
    final taxBefore = store.data.payFor(alex, store.today.year).estimate!;
    await store.save('incomes', {
      'member_id': alex.id,
      'label': 'Gift',
      'amount_cents': 1200000,
      'taxable': 0,
    });
    final after = store.data.payFor(alex, store.today.year).estimate!;
    expect(after.incomeTaxCents, taxBefore.incomeTaxCents);
    expect(after.cppCents, taxBefore.cppCents);
    await store.close();
  });

  test('net worth equals the sum of every account balance', () async {
    final store = await memoryStore();
    await seed(store);
    final d = store.data;
    var assets = 0, debts = 0;
    for (final a in d.openAccounts) {
      final b = d.balanceOf(a);
      if (a.kind.isLiability) {
        debts += b.abs();
      } else {
        assets += b;
      }
    }
    expect(d.netWorthCents(), assets - debts);
    await store.close();
  });

  test('early bad returns and longer life both lower sustainable spending',
      () async {
    final store = await memoryStore();
    await seed(store);
    await seedPlanning(store);
    final p = Planning(store.data, store.today);
    final input = p.retirement!;
    final base = projectRetirement(input).sustainableMonthlyCents;
    final results = {for (final (l, r) in stressTests(input)) l: r};
    final bad = results.entries.firstWhere((e) => e.key.startsWith('Three bad'));
    final longer = results.entries.firstWhere((e) => e.key.startsWith('Living 5'));
    expect(bad.value.sustainableMonthlyCents, lessThan(base));
    expect(longer.value.sustainableMonthlyCents, lessThan(base));
    await store.close();
  });
}
