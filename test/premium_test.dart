/// The design system: that a counting figure never flatters a balance, that
/// progress cannot overstate itself, that entrances finish, that reduced
/// motion is honoured, and that the palette is readable.
library;

import 'dart:math' as math;

import 'package:budget_plan/core/money.dart';
import 'package:budget_plan/ui/motion.dart';
import 'package:budget_plan/ui/premium.dart';
import 'package:budget_plan/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget wrap(Widget child, {bool quietMotion = false, Brightness? brightness}) =>
    MaterialApp(
      theme: buildTheme(AppPalette.ivory, brightness ?? Brightness.light),
      home: MediaQuery(
        data: MediaQueryData(
            size: const Size(900, 700), disableAnimations: quietMotion),
        child: Scaffold(body: Center(child: child)),
      ),
    );

/// WCAG contrast ratio between two opaque colours.
double contrast(Color a, Color b) {
  final high = a.computeLuminance() > b.computeLuminance()
      ? a.computeLuminance()
      : b.computeLuminance();
  final low = a.computeLuminance() > b.computeLuminance()
      ? b.computeLuminance()
      : a.computeLuminance();
  return (high + 0.05) / (low + 0.05);
}

/// Perceptual distance between two colours, CIE76. Colour is never the only
/// thing carrying meaning in this app's charts — every series prints its
/// figure as text — but two series still have to look different.
double difference(Color a, Color b) {
  List<double> lab(Color c) {
    double channel(double x) =>
        x <= 0.04045 ? x / 12.92 : math.pow((x + 0.055) / 1.055, 2.4).toDouble();
    final r = channel(c.r), g = channel(c.g), bl = channel(c.b);
    final x = (0.4124 * r + 0.3576 * g + 0.1805 * bl) / 0.95047;
    final y = 0.2126 * r + 0.7152 * g + 0.0722 * bl;
    final z = (0.0193 * r + 0.1192 * g + 0.9505 * bl) / 1.08883;
    double f(double t) =>
        t > 0.008856 ? math.pow(t, 1 / 3).toDouble() : 7.787 * t + 16 / 116;
    final fx = f(x), fy = f(y), fz = f(z);
    return [116 * fy - 16, 500 * (fx - fy), 200 * (fy - fz)];
  }

  final p = lab(a), q = lab(b);
  return math.sqrt(math.pow(p[0] - q[0], 2) +
      math.pow(p[1] - q[1], 2) +
      math.pow(p[2] - q[2], 2));
}

String? textOf(WidgetTester tester, Type type) {
  final texts = tester.widgetList<Text>(find.descendant(
      of: find.byType(type), matching: find.byType(Text)));
  return texts.isEmpty ? null : texts.first.data;
}

void main() {
  group('a counting figure', () {
    testWidgets('settles on exactly the figure it was given', (tester) async {
      await tester.pumpWidget(wrap(const CountingMoney(1482500)));
      await tester.pumpAndSettle();
      expect(find.text(formatMoney(1482500, showCents: false)), findsOneWidget);
    });

    testWidgets('never shows more than the figure on the way up',
        (tester) async {
      const target = 1482500;
      await tester.pumpWidget(wrap(const CountingMoney(target)));
      // Step through the whole count and read what is on screen each frame.
      for (var i = 0; i < 24; i++) {
        await tester.pump(const Duration(milliseconds: 30));
        final shown = textOf(tester, CountingMoney);
        final digits = shown!.replaceAll(RegExp(r'[^0-9]'), '');
        if (digits.isEmpty) continue;
        expect(int.parse(digits) * 100, lessThanOrEqualTo(target),
            reason: 'a balance must never be overstated, even in passing');
      }
      await tester.pumpAndSettle();
      expect(find.text(formatMoney(target, showCents: false)), findsOneWidget);
    });

    testWidgets('shows the figure at once when motion is reduced',
        (tester) async {
      await tester
          .pumpWidget(wrap(const CountingMoney(500000), quietMotion: true));
      await tester.pump();
      expect(find.text(formatMoney(500000, showCents: false)), findsOneWidget);
    });

    testWidgets('a figure that changes jumps rather than drifting',
        (tester) async {
      await tester.pumpWidget(wrap(const CountingMoney(100000)));
      await tester.pumpAndSettle();
      await tester.pumpWidget(wrap(const CountingMoney(250000)));
      await tester.pump();
      expect(find.text(formatMoney(250000, showCents: false)), findsOneWidget,
          reason: 'a balance that drifts while being read is misread');
    });
  });

  group('progress', () {
    testWidgets('cannot fill past its track', (tester) async {
      await tester.pumpWidget(wrap(const ProgressTrack(2.5)));
      await tester.pumpAndSettle();
      final bar = tester.widget<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator));
      expect(bar.value, 1.0);
    });

    testWidgets('survives a figure that is not a number', (tester) async {
      await tester.pumpWidget(wrap(const ProgressTrack(double.nan)));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });

    test('a part of a whole is never rounded up to finished', () {
      expect(honestPercent(999, 1000), 99);
      expect(honestPercent(1000, 1000), 100);
      expect(honestPercent(1200, 1000), 100);
      expect(honestPercent(0, 1000), 0);
      expect(honestPercent(5, 0), 0, reason: 'nothing to be a part of');
    });
  });

  group('entrances', () {
    testWidgets('finish, and leave nothing running', (tester) async {
      await tester.pumpWidget(wrap(
        Column(children: revealed([for (var i = 0; i < 6; i++) Text('row $i')])),
      ));
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        expect(find.text('row $i'), findsOneWidget);
      }
      final opacities = tester.widgetList<Opacity>(find.byType(Opacity));
      for (final o in opacities) {
        expect(o.opacity, 1.0, reason: 'every section ends fully visible');
      }
    });

    testWidgets('are skipped entirely when motion is reduced', (tester) async {
      await tester.pumpWidget(
          wrap(const Reveal(index: 5, child: Text('here')), quietMotion: true));
      await tester.pump();
      final opacity = tester.widget<Opacity>(find.byType(Opacity));
      expect(opacity.opacity, 1.0, reason: 'visible on the first frame');
    });
  });

  group('the introduction', () {
    testWidgets('says nothing is known rather than showing a zero',
        (tester) async {
      await tester.pumpWidget(wrap(const SizedBox(
        width: 700,
        child: DashboardIntro(
          eyebrow: 'Net worth',
          cents: 0,
          known: false,
          standing: 'Add an account to see where the household stands.',
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.text('—'), findsOneWidget);
      expect(find.textContaining('Add an account'), findsOneWidget);
    });

    testWidgets('shows the household figure and its qualifiers',
        (tester) async {
      await tester.pumpWidget(wrap(SizedBox(
        width: 860,
        child: DashboardIntro(
          eyebrow: 'Net worth',
          cents: 148250000,
          known: true,
          standing: 'Up \$1,200 since last month.',
          secondary: const [
            HeadlineFigure(label: 'Take-home pay / month', cents: 967000),
            HeadlineFigure(
                label: 'Monthly surplus', cents: 0, known: false),
          ],
        ),
      )));
      await tester.pumpAndSettle();
      expect(find.text(formatMoney(148250000, showCents: false)),
          findsOneWidget);
      expect(find.text(formatMoney(967000, showCents: false)), findsOneWidget);
      expect(find.text('—'), findsOneWidget, reason: 'the unknown one');
      expect(tester.takeException(), isNull);
    });
  });

  group('the palette', () {
    test('is readable in both light and dark', () {
      for (final brightness in Brightness.values) {
        final theme = buildTheme(AppPalette.ivory, brightness);
        final colors = theme.extension<AppColors>()!;
        final surface = theme.colorScheme.surface;
        final background = theme.scaffoldBackgroundColor;
        final body = theme.textTheme.bodyMedium!.color!;

        // Body text against both the page and a card: WCAG AA is 4.5.
        expect(contrast(body, surface), greaterThanOrEqualTo(4.5),
            reason: '$brightness body on a card');
        expect(contrast(body, background), greaterThanOrEqualTo(4.5),
            reason: '$brightness body on the page');
        // The quieter label colour still has to be read: AA large text is 3.
        expect(contrast(colors.muted, surface), greaterThanOrEqualTo(3.0),
            reason: '$brightness eyebrow labels');
        // Text on the one deep card.
        expect(contrast(colors.onFeature, colors.feature),
            greaterThanOrEqualTo(4.5),
            reason: '$brightness feature card');
        // Money that is doing well or badly must not rely on colour alone,
        // but it still has to be legible where it is used.
        expect(contrast(colors.positive, surface), greaterThanOrEqualTo(3.0),
            reason: '$brightness positive figures');
        expect(contrast(colors.negative, surface), greaterThanOrEqualTo(3.0),
            reason: '$brightness negative figures');
      }
    });

    test('chart series are told apart by eye, not only by lightness', () {
      // Two colours of similar lightness can still be plainly different, so
      // the measure here is perceptual distance in CIELAB rather than the
      // contrast ratio, which answers a different question. Around 2.3 is
      // the smallest difference anyone notices; 25 is unmistakable.
      for (final brightness in Brightness.values) {
        final theme = buildTheme(AppPalette.ivory, brightness);
        final colors = theme.extension<AppColors>()!;
        final first = colors.series.take(4).toList();
        for (var i = 0; i < first.length; i++) {
          expect(contrast(first[i], theme.colorScheme.surface),
              greaterThanOrEqualTo(3.0),
              reason: '$brightness series $i against a card');
          for (var j = i + 1; j < first.length; j++) {
            expect(difference(first[i], first[j]), greaterThanOrEqualTo(25),
                reason: '$brightness series $i and $j look alike');
          }
        }
      }
    });

    test('Ivory is what a new household sees', () {
      expect(AppPalette.parse(null), AppPalette.ivory);
      expect(AppPalette.parse('nonsense'), AppPalette.ivory);
      // The palettes people may already have chosen still work.
      expect(AppPalette.parse('meridian'), AppPalette.meridian);
      expect(AppPalette.parse('sage'), AppPalette.sage);
      expect(AppPalette.parse('midnight'), AppPalette.midnight);
      expect(AppPalette.parse('sand'), AppPalette.sand);
    });

    test('Ivory holds the specified colours exactly', () {
      final theme = buildTheme(AppPalette.ivory, Brightness.light);
      final colors = theme.extension<AppColors>()!;
      expect(theme.scaffoldBackgroundColor,
          const Color(0xFFF6F3EC)); // warm ivory
      expect(theme.colorScheme.primary, const Color(0xFF14263D)); // navy
      expect(theme.textTheme.bodyMedium!.color,
          const Color(0xFF292D32)); // charcoal
      expect(colors.hairline, const Color(0xFFD9D8D1)); // soft stone
      expect(colors.positive, const Color(0xFF426B59)); // forest green
      expect(colors.feature, const Color(0xFF14263D));
      expect(colors.onFeature, const Color(0xFFF6F3EC));
      expect(colors.radius, 5, reason: 'corners are barely rounded');
      expect(theme.textTheme.headlineMedium!.fontFamily, 'Georgia',
          reason: 'headings are set in a serif');
      expect(theme.textTheme.displaySmall!.fontFamily, isNot('Georgia'),
          reason: 'figures stay in the sans, so columns line up');
      expect(theme.textTheme.bodyMedium!.fontFamily, isNot('Georgia'));
    });

    test('the navigation rail carries the palette deep tone', () {
      for (final brightness in Brightness.values) {
        final theme = buildTheme(AppPalette.ivory, brightness);
        final colors = theme.extension<AppColors>()!;
        final rail = theme.navigationRailTheme;
        expect(rail.backgroundColor, colors.feature,
            reason: 'the rail and the feature card share one deep tone');
        expect(rail.selectedLabelTextStyle!.color, colors.onFeature);
        // An unselected destination recedes but stays readable.
        expect(contrast(rail.unselectedLabelTextStyle!.color!, colors.feature),
            greaterThanOrEqualTo(4.5),
            reason: '$brightness unselected rail labels');
        expect(contrast(colors.onFeature, colors.feature),
            greaterThanOrEqualTo(4.5));
      }
      expect(buildTheme(AppPalette.ivory, Brightness.light).extension<AppColors>()!.feature,
          const Color(0xFF14263D));
    });

    test('each palette takes its deep tone from its own character', () {
      // A sage theme gets a deep green rail, not somebody else's navy.
      final tones = {
        for (final p in AppPalette.values)
          p: buildTheme(p, Brightness.light).extension<AppColors>()!.feature,
      };
      expect(tones[AppPalette.ivory], const Color(0xFF14263D));
      expect(tones.values.toSet().length, AppPalette.values.length,
          reason: 'no two palettes share a rail colour');
      for (final entry in tones.entries) {
        final colors =
            buildTheme(entry.key, Brightness.light).extension<AppColors>()!;
        expect(contrast(colors.onFeature, entry.value),
            greaterThanOrEqualTo(4.5),
            reason: '${entry.key.name} rail text');
      }
    });

    test('progress is shown in green, not in the structural colour', () {
      final colors =
          buildTheme(AppPalette.ivory, Brightness.light).extension<AppColors>()!;
      expect(colors.positive, isNot(const Color(0xFF14263D)));
      expect(
          buildTheme(AppPalette.ivory, Brightness.light)
              .progressIndicatorTheme
              .color,
          colors.positive);
    });

    test('every palette keeps its figures legible', () {
      for (final palette in AppPalette.values) {
        for (final brightness in Brightness.values) {
          final theme = buildTheme(palette, brightness);
          expect(
              contrast(theme.textTheme.bodyMedium!.color!,
                  theme.colorScheme.surface),
              greaterThanOrEqualTo(4.5),
              reason: '${palette.name} $brightness');
        }
      }
    });
  });
}
