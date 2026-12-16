/// Renders every screen at tablet, phone-width and desktop sizes. Layout
/// overflow fails the test. Run with --update-goldens to write screenshots.
library;

import 'package:budget_plan/screens/advisor/advisor_page.dart';
import 'package:budget_plan/screens/shell.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support.dart';

const sizes = {
  'tablet-landscape': Size(1280, 800),
  'tablet-portrait': Size(800, 1280),
  'narrow': Size(412, 870),
  'desktop': Size(1600, 900),
};

void main() {
  setUpAll(loadFonts);

  Future<void> open(WidgetTester tester, Size size, Section section) async {
    if (size.width >= 840) {
      await goTo(tester, section.label);
    } else if (Section.primary.contains(section)) {
      await tapOn(
          tester,
          find.descendant(
              of: find.byType(NavigationBar),
              matching: find.text(section.short)));
    } else {
      await tapOn(tester, find.byTooltip(section.label));
    }
  }

  for (final entry in sizes.entries) {
    testWidgets('every screen fits ${entry.key}', (tester) async {
      useSize(tester, entry.value);
      final store = await memoryStore();
      await seed(store);
      await pumpApp(tester, store);
      for (final section in Section.values) {
        await open(tester, entry.value, section);
        expect(tester.takeException(), isNull, reason: section.label);
        if (autoUpdateGoldenFiles) {
          await expectLater(find.byType(MaterialApp),
              matchesGoldenFile('shots/${entry.key}-${section.name}.png'));
        }
      }
      await store.close();
    });

    testWidgets('empty app and setup fit ${entry.key}', (tester) async {
      useSize(tester, entry.value);
      final store = await memoryStore();
      await pumpApp(tester, store);
      for (var step = 1; step <= 10; step++) {
        expect(tester.takeException(), isNull, reason: 'step $step');
        if (autoUpdateGoldenFiles && step < 3) {
          await expectLater(find.byType(MaterialApp),
              matchesGoldenFile('shots/${entry.key}-setup$step.png'));
        }
        if (step < 10) await tapOn(tester, find.text('Skip'));
      }
      await tapOn(tester, find.text('See my overview'));
      for (final section in Section.values) {
        await open(tester, entry.value, section);
        expect(tester.takeException(), isNull, reason: section.label);
      }
      await store.close();
    });
  }

  for (final entry in sizes.entries) {
    testWidgets('every advisor view fits ${entry.key}', (tester) async {
      useSize(tester, entry.value);
      final store = await memoryStore();
      await seed(store);
      await seedPlanning(store);
      await pumpApp(tester, store);
      await open(tester, entry.value, Section.advisor);
      for (final view in AdvisorView.values) {
        await tapOn(tester, find.widgetWithText(ChoiceChip, view.label));
        if (view == AdvisorView.whatIf) {
          await tapOn(tester, find.text('Invest \$500 more a month'));
        }
        expect(tester.takeException(), isNull, reason: view.label);
        if (autoUpdateGoldenFiles) {
          await expectLater(find.byType(MaterialApp),
              matchesGoldenFile('shots/${entry.key}-advisor-${view.name}.png'));
        }
      }
      await store.close();
    });
  }

  testWidgets('forms and dark themes fit', (tester) async {
    for (final size in [const Size(412, 870), const Size(1280, 800)]) {
      useSize(tester, size);
      final store = await memoryStore();
      await seed(store);
      await store.setSetting('theme_mode', 'dark');
      await store.setSetting('palette', 'midnight');
      await pumpApp(tester, store);
      final section = size.width >= 840 ? goTo : null;
      if (section != null) {
        await section(tester, 'Wealth');
      } else {
        await tapOn(tester, find.text('Wealth'));
      }
      if (autoUpdateGoldenFiles) {
        await expectLater(find.byType(MaterialApp),
            matchesGoldenFile('shots/dark-${size.width.round()}-wealth.png'));
      }
      await tapOn(tester, find.byTooltip('Edit Alex RRSP'));
      expect(tester.takeException(), isNull);
      if (autoUpdateGoldenFiles) {
        await expectLater(find.byType(MaterialApp),
            matchesGoldenFile('shots/dark-${size.width.round()}-form.png'));
      }
      await tapOn(tester, find.text('Cancel'));
      await tester.pumpWidget(const SizedBox());
      await store.close();
    }
  });
}
