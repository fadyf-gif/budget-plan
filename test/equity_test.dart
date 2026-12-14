/// Home and vehicle equity, and a net worth breakdown that adds up.
library;

import 'package:budget_plan/data/models.dart';
import 'package:budget_plan/data/store.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

Future<int> add(Store s, String name, AccountKind kind, int cents,
        [Map<String, Object?> more = const {}]) =>
    s.save('accounts', {
      'name': name,
      'kind': kind.name,
      'opening_cents': cents,
      'as_of': '2026-01-01',
      ...more,
    });

void main() {
  setUpAll(loadFonts);

  test('two properties and a vehicle reconcile with net worth', () async {
    final s = await memoryStore();
    final house = await add(s, 'House', AccountKind.property, 80000000);
    final condo = await add(s, 'Condo', AccountKind.property, 45000000);
    final car = await add(s, 'Car', AccountKind.vehicle, 3000000);
    await add(s, 'Chequing', AccountKind.chequing, 500000);
    await add(s, 'Broker', AccountKind.investment, 700000);
    await add(s, 'TFSA', AccountKind.tfsa, 900000);
    await add(s, 'Jewellery', AccountKind.otherAsset, 100000);
    final first = await add(s, 'House mortgage', AccountKind.mortgage,
        50000000, {'secured_by_id': house});
    final second = await add(s, 'Condo mortgage', AccountKind.mortgage,
        30000000, {'secured_by_id': condo});
    await add(s, 'Home line', AccountKind.lineOfCredit, 1000000,
        {'secured_by_id': house});
    await add(s, 'Car loan', AccountKind.loan, 1200000,
        {'secured_by_id': car, 'min_payment_cents': 40000, 'rate_bps': 699});
    await add(s, 'Visa', AccountKind.creditCard, 200000);

    final b = s.data.netWorthBreakdown();
    expect(b.cashCents, 500000);
    expect(b.investmentCents, 700000);
    expect(b.registeredCents, 900000);
    expect(b.propertyCents, 125000000);
    expect(b.vehicleCents, 3000000);
    expect(b.otherAssetCents, 100000);
    expect(b.mortgageCents, 80000000);
    expect(b.otherDebtCents, 2400000);
    expect(b.homeEquityCents, 125000000 - 81000000);
    expect(b.vehicleEquityCents, 1800000);
    expect(b.assetsCents, s.data.assetsCents());
    expect(b.liabilitiesCents, s.data.liabilitiesCents());
    expect(b.netWorthCents, s.data.netWorthCents());
    // Equity plus everything not secured gives the same total: nothing twice.
    expect(
        b.homeEquityCents +
            b.vehicleEquityCents +
            b.cashCents +
            b.investmentCents +
            b.registeredCents +
            b.otherAssetCents -
            200000,
        b.netWorthCents);

    await s.save('mortgages', {
      'account_id': first,
      'remaining_months': 300,
      'rate_bps': 450,
      'payment_cents': 277000,
      'renewal_date': '2028-05-01',
    });
    await s.save('recurring', {
      'name': 'Condo mortgage payment',
      'category': 'Mortgage',
      'amount_cents': 180000,
      'debt_account_id': second,
    });
    await s.save('recurring', {
      'name': 'Condo fees',
      'category': 'Utilities',
      'amount_cents': 45000,
      'asset_id': condo,
    });
    await s.save('recurring', {
      'name': 'House tax',
      'category': 'Property tax',
      'amount_cents': 480000,
      'frequency': 'annual',
      'asset_id': house,
    });
    await s.save('policies', {
      'kind': 'home',
      'premium_cents': 9000,
      'asset_id': house,
    });

    final one = s.data.assetSummary(s.data.account(house)!, s.today);
    expect((one.valueCents, one.owedCents, one.equityCents),
        (80000000, 51000000, 29000000));
    expect(one.monthlyPaymentCents, 277000);
    expect(one.monthlyExpenseCents, 40000 + 9000);
    final two = s.data.assetSummary(s.data.account(condo)!, s.today);
    expect(two.equityCents, 15000000);
    expect(two.monthlyPaymentCents, 180000);
    expect(two.expenses.single.name, 'Condo fees');
    final auto = s.data.assetSummary(s.data.account(car)!, s.today);
    expect((auto.equityCents, auto.monthlyPaymentCents), (1800000, 40000));

    // Changing one property's value moves only its own equity.
    await s.setBalance(s.data.account(condo)!, 47000000);
    expect(s.data.assetSummary(s.data.account(condo)!, s.today).equityCents,
        17000000);
    expect(s.data.assetSummary(s.data.account(house)!, s.today).equityCents,
        29000000);
    await s.close();
  });

  testWidgets('link an existing mortgage to its home from the Wealth screen',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    await pumpApp(tester, store);
    await goTo(tester, 'Wealth');
    expect(find.text('Net worth breakdown'), findsOneWidget);
    expect(store.data.unlinkedMortgages, hasLength(1));
    await tapOn(tester, find.text('Link Mortgage to this home'));
    final home = store.data.accounts.firstWhere((a) => a.name == 'Home');
    expect(store.data.unlinkedMortgages, isEmpty);
    expect(store.data.equityOf(home), 72000000 - 41000000);
    expect(find.text('Home equity'), findsWidgets);
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
