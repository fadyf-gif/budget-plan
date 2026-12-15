import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

void main() {
  setUpAll(loadFonts);

  testWidgets('enter mortgage, tax and RESP facts and see them used',
      (tester) async {
    useSize(tester, const Size(1280, 800));
    final store = await memoryStore();
    await seed(store);
    final files = await pumpApp(tester, store);
    Future<void> view(String label) =>
        tapOn(tester, find.widgetWithText(ChoiceChip, label));

    await goTo(tester, 'Financial Advisor');
    expect(find.text('What to do, in order'), findsOneWidget);
    await tapOn(tester, find.text('Save yearly review'));
    expect(files.saved.keys, contains('wealth-review-2026.txt'));

    await view('Mortgage');
    await tapOn(tester, find.text('Mortgage details'));
    await fill(tester, 'rate_bps', '4.59');
    await fill(tester, 'remaining_months', '276');
    await tapOn(tester, find.text('Save'));
    expect(store.data.mortgages.single.rateBps, 459);
    expect(find.text('Paying extra each month'), findsOneWidget);
    expect(find.text('Prepay, invest, or both?'), findsOneWidget);

    await view('RRSP and TFSA');
    expect(find.text('Room left to contribute'), findsNothing);
    await tapOn(tester, find.text('2026 figures'));
    await fill(tester, 'rrsp_limit_cents', '30000');
    await tapOn(tester, find.text('Save'));
    expect(store.data.positions.single.rrspLimitCents, 3000000);
    // Saving the yearly figures asks before changing the plan.
    expect(find.textContaining('Update the 2026 plan'), findsOneWidget);
    await tapOn(tester, find.text('Cancel'));
    expect(find.text('Room left to contribute'), findsOneWidget);

    await view('Education');
    await tapOn(tester, find.text('Add a year'));
    await fill(tester, 'contribution_cents', '2500');
    await tapOn(tester, find.text('Save'));
    expect(store.data.respYears.single.year, 2021);
    expect(find.text('2021'), findsWidgets);

    await view('Next dollar');
    await tester.enterText(find.byKey(const Key('next-amount')), '2500');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await view('What if');
    await tapOn(tester, find.text('Invest \$500 more a month'));
    expect(find.text('With change'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await store.close();
  });
}
