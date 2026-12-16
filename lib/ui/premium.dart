/// The pieces the whole application is built from: a figure that counts up,
/// a strip of headline numbers, a progress track, a deep feature card and the
/// introduction at the top of the dashboard.
///
/// Everything here is presentation. No figure is worked out in this file; it
/// is handed the cents and shows them.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';
import 'theme.dart';
import 'widgets.dart';

/// A small, wide, quiet label — the way a column is headed on a statement.
class Eyebrow extends StatelessWidget {
  const Eyebrow(this.text, {this.color, super.key});
  final String text;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
        text.toUpperCase(),
        style: context.text.labelMedium?.copyWith(color: color),
      );
}

/// A money figure that counts up to its value when it first appears.
///
/// It counts to the real figure and stops there, it never counts past it, and
/// the moment it settles the exact text is what every other part of the app
/// shows. A household reading a balance mid-count sees a smaller number on
/// its way up, never a larger one, so nothing here can flatter a balance.
/// With reduced motion, or when the figure changes because a record changed,
/// the final text appears at once.
class CountingMoney extends StatefulWidget {
  const CountingMoney(
    this.cents, {
    this.style,
    this.exact = false,
    this.color,
    super.key,
  });

  final int cents;
  final TextStyle? style;

  /// Show cents as well as dollars.
  final bool exact;
  final Color? color;

  @override
  State<CountingMoney> createState() => _CountingMoneyState();
}

class _CountingMoneyState extends State<CountingMoney>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller =
      AnimationController(vsync: this, duration: Motion.count);
  late int _from = widget.cents;
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (reduceMotion(context)) {
      _controller.value = 1;
    } else {
      // The first appearance counts from zero. A later change jumps, because
      // a balance that drifts while being read is a balance misread.
      _from = 0;
      _controller.forward();
    }
  }

  @override
  void didUpdateWidget(CountingMoney old) {
    super.didUpdateWidget(old);
    if (old.cents != widget.cents) {
      _from = widget.cents;
      _controller.value = 1;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final style = (widget.style ?? context.text.displaySmall)
        ?.copyWith(color: widget.color, fontFeatures: tabularFigures);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final t = Motion.emphasis.transform(_controller.value);
        final value = _controller.isCompleted
            ? widget.cents
            : _from + ((widget.cents - _from) * t).round();
        return Text(
          widget.exact ? exactMoney(value) : money(value),
          style: style,
          maxLines: 1,
        );
      },
    );
  }
}

/// A headline figure with its label above it, as used along the top of the
/// dashboard. Figures are separated by hairlines on wide screens.
class HeadlineFigure {
  const HeadlineFigure({
    required this.label,
    required this.cents,
    this.detail,
    this.known = true,
    this.color,
  });

  final String label;
  final int cents;
  final String? detail;

  /// False when the household has not entered enough for the figure to mean
  /// anything. A dash is shown rather than a confident zero.
  final bool known;
  final Color? color;
}

class MetricStrip extends StatelessWidget {
  const MetricStrip(this.metrics, {super.key});
  final List<HeadlineFigure> metrics;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return LayoutBuilder(builder: (context, constraints) {
      final columns = constraints.maxWidth >= 860
          ? metrics.length
          : constraints.maxWidth >= 480
              ? 2
              : 1;
      final width = columns == 1
          ? constraints.maxWidth
          : (constraints.maxWidth - 1 * (columns - 1)) / columns;
      return Wrap(
        children: [
          for (var i = 0; i < metrics.length; i++)
            Container(
              width: width - 0.01,
              padding: EdgeInsets.fromLTRB(i % columns == 0 ? 0 : 18, 10, 18, 10),
              decoration: BoxDecoration(
                border: Border(
                  left: i % columns == 0
                      ? BorderSide.none
                      : BorderSide(color: colors.hairline),
                ),
              ),
              child: _One(metrics[i]),
            ),
        ],
      );
    });
  }
}

class _One extends StatelessWidget {
  const _One(this.figure);
  final HeadlineFigure figure;

  @override
  Widget build(BuildContext context) {
    final m = figure;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Eyebrow(m.label),
        const SizedBox(height: 6),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: m.known
              ? CountingMoney(m.cents,
                  style: context.text.headlineMedium, color: m.color)
              : Text('—',
                  style: context.text.headlineMedium
                      ?.copyWith(color: context.colors.muted)),
        ),
        if (m.detail != null) ...[
          const SizedBox(height: 4),
          Text(m.detail!,
              style: context.text.bodySmall, maxLines: 2,
              overflow: TextOverflow.ellipsis),
        ],
      ],
    );
  }
}

/// A thin progress track that fills to its value once, when it appears.
class ProgressTrack extends StatelessWidget {
  const ProgressTrack(this.fraction, {this.color, this.height = 6, super.key});

  /// 0 to 1. Values above 1 fill the track and no more.
  final double fraction;
  final Color? color;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final target = fraction.isFinite ? fraction.clamp(0.0, 1.0) : 0.0;
    final quiet = reduceMotion(context);
    return ClipRRect(
      borderRadius: BorderRadius.circular(height),
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: quiet ? target : 0, end: target),
        duration: quiet ? Duration.zero : Motion.count,
        curve: Motion.curve,
        builder: (context, value, _) => LinearProgressIndicator(
          value: value,
          minHeight: height,
          backgroundColor: colors.hairline,
          valueColor:
              AlwaysStoppedAnimation(color ?? Theme.of(context).colorScheme.primary),
        ),
      ),
    );
  }
}

/// One deep card, for the thing most worth reading on a screen. Deliberately
/// rare: everything looks important if everything is dark.
class FeatureCard extends StatelessWidget {
  const FeatureCard({
    required this.eyebrow,
    required this.title,
    required this.child,
    this.action,
    super.key,
  });

  final String eyebrow;
  final String title;
  final Widget child;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: colors.feature,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.metallic.withValues(alpha: 0.28)),
      ),
      child: DefaultTextStyle.merge(
        style: TextStyle(color: colors.onFeature),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Eyebrow(eyebrow, color: colors.metallic),
            const SizedBox(height: 8),
            Text(title,
                style: context.text.titleLarge?.copyWith(color: colors.onFeature)),
            const SizedBox(height: 10),
            DefaultTextStyle.merge(
              style: context.text.bodyMedium!
                  .copyWith(color: colors.onFeature.withValues(alpha: 0.86)),
              child: child,
            ),
            if (action != null) ...[const SizedBox(height: 14), action!],
          ],
        ),
      ),
    );
  }
}

/// The introduction at the top of the dashboard.
///
/// Deliberately short: where the household stands, in one figure, with an
/// honest line underneath about what that figure rests on, and the two or
/// three numbers that qualify it. Everything in it comes from their own
/// records; when something is not known it says so rather than showing a
/// confident zero.
class DashboardIntro extends StatelessWidget {
  const DashboardIntro({
    required this.eyebrow,
    required this.cents,
    required this.known,
    required this.standing,
    this.standingColor,
    this.secondary = const [],
    super.key,
  });

  final String eyebrow;
  final int cents;
  final bool known;
  final String standing;
  final Color? standingColor;

  /// Figures that qualify the headline, shown beside it on a wide screen and
  /// underneath it on a narrow one.
  final List<HeadlineFigure> secondary;

  @override
  Widget build(BuildContext context) {
    final colors = context.colors;
    final scheme = context.scheme;
    final wide = MediaQuery.sizeOf(context).width >= 700;
    final pad = wide ? 24.0 : 18.0;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.hairline),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color.alphaBlend(colors.tint, scheme.surface),
            scheme.surface,
          ],
        ),
      ),
      child: Stack(
        children: [
          // Three quiet arcs, drawn rather than imported, so the panel has
          // some depth without a picture in it.
          Positioned(
            right: -70,
            top: -90,
            child: IgnorePointer(
              child: CustomPaint(
                size: const Size(260, 260),
                painter: _ArcPainter(colors.metallic.withValues(alpha: 0.26)),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(pad, pad - 2, pad, pad - 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.end,
                  spacing: 28,
                  runSpacing: 16,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Eyebrow(eyebrow),
                        const SizedBox(height: 6),
                        known
                            ? CountingMoney(cents)
                            : Text('—', style: context.text.displaySmall),
                      ],
                    ),
                    for (final m in secondary)
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 220),
                        child: _One(m),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                StandingDot(standing,
                    color: standingColor ?? colors.metallic),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ArcPainter extends CustomPainter {
  const _ArcPainter(this.color);
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = color;
    final centre = Offset(size.width / 2, size.height / 2);
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(centre, size.width / 2 - i * 26, paint);
    }
  }

  @override
  bool shouldRepaint(_ArcPainter old) => old.color != color;
}

/// A short line of text that says how something is going, with a dot in the
/// colour of the answer. Used instead of a coloured badge, which would shout.
class StandingDot extends StatelessWidget {
  const StandingDot(this.text, {required this.color, super.key});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 7,
            height: 7,
            margin: const EdgeInsets.only(right: 8),
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
          Flexible(
            child: Text(text,
                style: context.text.bodySmall
                    ?.copyWith(color: context.scheme.onSurface)),
          ),
        ],
      );
}

/// Money in the app's own figures, lined up in columns.
class MoneyText extends StatelessWidget {
  const MoneyText(this.cents, {this.style, this.exact = false, this.color, super.key});
  final int cents;
  final TextStyle? style;
  final bool exact;
  final Color? color;

  @override
  Widget build(BuildContext context) => Text(
        exact ? exactMoney(cents) : money(cents),
        style: (style ?? context.text.bodyMedium)
            ?.copyWith(color: color, fontFeatures: tabularFigures),
      );
}

/// Rounds a fraction for display without ever showing 100% for something
/// unfinished, which is the kind of flattery a planner must not do.
int honestPercent(num part, num whole) {
  if (whole <= 0) return 0;
  final pct = part / whole * 100;
  if (pct >= 100) return pct >= 99.995 ? 100 : 99;
  return math.max(0, pct).floor();
}
