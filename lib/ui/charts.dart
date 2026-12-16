import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'motion.dart';
import 'premium.dart';
import 'widgets.dart';

/// A labelled amount. Charts always print values as text too, so nothing
/// depends on colour or hovering.
class Slice {
  const Slice(this.label, this.cents, {this.color});
  final String label;
  final int cents;
  final Color? color;
}

class Bars extends StatelessWidget {
  const Bars(this.items, {super.key});
  final List<Slice> items;

  @override
  Widget build(BuildContext context) {
    final max = items.fold<int>(1, (m, s) => math.max(m, s.cents.abs()));
    return Column(
      children: [
        for (var i = 0; i < items.length; i++)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 5),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Fact(items[i].label, money(items[i].cents)),
                ProgressTrack(
                  items[i].cents.abs() / max,
                  color: items[i].color ?? context.colors.seriesAt(i),
                  height: 8,
                ),
              ],
            ),
          ),
      ],
    );
  }
}

class Donut extends StatelessWidget {
  const Donut(this.items, {this.centre, super.key});
  final List<Slice> items;
  final String? centre;

  @override
  Widget build(BuildContext context) {
    final shown = items.where((s) => s.cents > 0).toList();
    final total = shown.fold<int>(0, (s, e) => s + e.cents);
    final colors = [
      for (var i = 0; i < shown.length; i++)
        shown[i].color ?? context.colors.seriesAt(i),
    ];
    final ring = SizedBox(
      width: 148,
      height: 148,
      child: CustomPaint(
        painter: _DonutPainter([for (final s in shown) s.cents], colors),
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(30),
            child: FittedBox(
              child: Text(centre ?? money(total),
                  style: context.text.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ),
    );
    final legend = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < shown.length; i++)
          Row(
            children: [
              Container(
                  width: 10,
                  height: 10,
                  decoration:
                      BoxDecoration(color: colors[i], shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(
                child: Fact(shown[i].label,
                    '${money(shown[i].cents)} · ${(shown[i].cents * 100 / total).round()}%'),
              ),
            ],
          ),
      ],
    );
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth < 430
          ? Column(children: [ring, const SizedBox(height: 10), legend])
          : Row(children: [
              ring,
              const SizedBox(width: 18),
              Expanded(child: legend),
            ]),
    );
  }
}

class _DonutPainter extends CustomPainter {
  _DonutPainter(this.values, this.colors);
  final List<int> values;
  final List<Color> colors;

  @override
  void paint(Canvas canvas, Size size) {
    final total = values.fold<int>(0, (s, v) => s + v);
    if (total == 0) return;
    final rect = (Offset.zero & size).deflate(13);
    var start = -math.pi / 2;
    for (var i = 0; i < values.length; i++) {
      final sweep = values[i] / total * math.pi * 2;
      canvas.drawArc(
        rect,
        start,
        math.max(sweep - (values.length > 1 ? 0.02 : 0), 0.005),
        false,
        Paint()
          ..color = colors[i]
          ..style = PaintingStyle.stroke
          ..strokeWidth = 22,
      );
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(_DonutPainter old) => true;
}

class LineSeries {
  const LineSeries(this.label, this.values, {this.dashed = false});
  final String label;
  final List<int> values;
  final bool dashed;
}

class LineGraph extends StatelessWidget {
  const LineGraph(
      {required this.series,
      required this.xLabels,
      this.height = 200,
      super.key});

  final List<LineSeries> series;

  /// One label per point; only a few are drawn.
  final List<String> xLabels;
  final double height;

  @override
  Widget build(BuildContext context) {
    final colors = [
      for (var i = 0; i < series.length; i++) context.colors.seriesAt(i),
    ];
    final summary = series
        .map((s) => '${s.label} from ${money(s.values.first)} to ${money(s.values.last)}')
        .join('; ');
    return Semantics(
      label: summary,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: height,
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: reduceMotion(context) ? 1 : 0, end: 1),
              duration: reduceMotion(context) ? Duration.zero : Motion.count,
              curve: Motion.curve,
              builder: (context, progress, _) => CustomPaint(
                painter: _LinePainter(
                  series,
                  colors,
                  xLabels,
                  context.text.labelSmall!
                      .copyWith(color: context.colors.muted),
                  context.colors.hairline,
                  progress,
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 14,
            children: [
              for (var i = 0; i < series.length; i++)
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Container(width: 14, height: 3, color: colors[i]),
                  const SizedBox(width: 6),
                  Text('${series[i].label}: ${money(series[i].values.last)}',
                      style: context.text.bodySmall),
                ]),
            ],
          ),
        ],
      ),
    );
  }
}

String _short(int cents) {
  final dollars = cents / 100;
  final a = dollars.abs();
  if (a >= 1000000) return '\$${(dollars / 1000000).toStringAsFixed(1)}M';
  if (a >= 10000) return '\$${(dollars / 1000).round()}k';
  if (a >= 1000) return '\$${(dollars / 1000).toStringAsFixed(1)}k';
  return '\$${dollars.round()}';
}

class _LinePainter extends CustomPainter {
  _LinePainter(this.series, this.colors, this.xLabels, this.style, this.grid,
      this.progress);
  final List<LineSeries> series;
  final List<Color> colors;
  final List<String> xLabels;
  final TextStyle style;
  final Color grid;

  /// 0 to 1, how much of the plot has been drawn. The axes are always drawn
  /// in full, so the scale a figure is read against never moves.
  final double progress;

  void _text(Canvas canvas, String text, Offset at, {bool right = false}) {
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      textDirection: TextDirection.ltr,
    )..layout();
    painter.paint(canvas, right ? at.translate(-painter.width, 0) : at);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final all = series.expand((s) => s.values);
    var low = all.fold<int>(0, math.min);
    var high = all.fold<int>(0, math.max);
    if (high == low) high = low + 100;
    const left = 50.0, bottom = 18.0, top = 6.0;
    final plot = Rect.fromLTRB(left, top, size.width - 6, size.height - bottom);
    double y(int v) => plot.bottom - (v - low) / (high - low) * plot.height;
    for (var i = 0; i <= 4; i++) {
      final v = low + (high - low) * i ~/ 4;
      canvas.drawLine(Offset(plot.left, y(v)), Offset(plot.right, y(v)),
          Paint()..color = grid);
      _text(canvas, _short(v), Offset(left - 6, y(v) - 7), right: true);
    }
    final count = xLabels.length;
    double x(int i) => count < 2
        ? plot.center.dx
        : plot.left + plot.width * i / (count - 1);
    final step = math.max(1, (count / 6).ceil());
    for (var i = 0; i < count; i += step) {
      _text(canvas, xLabels[i], Offset(math.min(x(i) - 10, size.width - 40),
          plot.bottom + 4));
    }
    canvas.save();
    canvas.clipRect(Rect.fromLTRB(
        plot.left, 0, plot.left + plot.width * progress + 1, size.height));
    for (var s = 0; s < series.length; s++) {
      final values = series[s].values;
      final paint = Paint()
        ..color = colors[s]
        ..strokeWidth = 2.5
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;

      // A wash under the first series, so the eye follows the shape of the
      // whole plan rather than one thin line.
      if (s == 0 && values.length > 1 && !series[s].dashed) {
        final area = Path()..moveTo(x(0), plot.bottom);
        for (var i = 0; i < values.length; i++) {
          area.lineTo(x(i), y(values[i]));
        }
        area
          ..lineTo(x(values.length - 1), plot.bottom)
          ..close();
        canvas.drawPath(
          area,
          Paint()
            ..shader = LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                colors[s].withValues(alpha: 0.22),
                colors[s].withValues(alpha: 0.02),
              ],
            ).createShader(plot),
        );
      }

      if (values.length > 1) {
        if (series[s].dashed) {
          for (var i = 0; i + 1 < values.length; i++) {
            final a = Offset(x(i), y(values[i]));
            final b = Offset(x(i + 1), y(values[i + 1]));
            canvas.drawLine(a, Offset.lerp(a, b, 0.55)!, paint);
          }
        } else {
          final line = Path()..moveTo(x(0), y(values[0]));
          for (var i = 1; i < values.length; i++) {
            line.lineTo(x(i), y(values[i]));
          }
          canvas.drawPath(line, paint);
        }
      }
      if (values.length == 1) {
        canvas.drawCircle(Offset(x(0), y(values[0])), 4, Paint()..color = colors[s]);
      }
    }
    canvas.restore();

    // The last recorded point, marked once the line has reached it.
    if (progress > 0.995) {
      for (var s = 0; s < series.length; s++) {
        final values = series[s].values;
        if (values.length < 2 || series[s].dashed) continue;
        final at = Offset(x(values.length - 1), y(values.last));
        canvas
          ..drawCircle(at, 4.5, Paint()..color = colors[s])
          ..drawCircle(
              at,
              2,
              Paint()
                ..color = const Color(0xFFFFFFFF)
                ..blendMode = BlendMode.srcOver);
      }
    }
  }

  @override
  bool shouldRepaint(_LinePainter old) => true;

  @override
  bool hitTest(Offset position) => false;
}
