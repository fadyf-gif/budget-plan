/// Movement, in one place.
///
/// Two rules decide everything here. Nothing may stand between the household
/// and a figure they came to read, so entrances are short and the content is
/// laid out and readable from the first frame. And nothing repeats forever:
/// every animation in this app runs once and stops, so there is no animation
/// quietly spending battery behind a dashboard left open on a desk.
library;

import 'package:flutter/material.dart';

/// Timings. Short enough to feel immediate, long enough to read as motion.
abstract final class Motion {
  static const quick = Duration(milliseconds: 160);
  static const normal = Duration(milliseconds: 280);
  static const entrance = Duration(milliseconds: 420);
  static const count = Duration(milliseconds: 620);

  /// One easing curve throughout: decelerating, no overshoot, no bounce.
  static const curve = Curves.easeOutCubic;
  static const emphasis = Curves.easeOutQuart;

  /// How far apart staggered items start, and the most that can accumulate.
  static const stagger = Duration(milliseconds: 55);
  static const maxStagger = Duration(milliseconds: 440);
}

/// True when the device asks for less movement, or when a test is running
/// with animations switched off. Everything here honours it by showing the
/// finished state at once rather than by animating faster.
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) ?? false;

/// Fades and lifts its child into place once, when it is first built.
///
/// Used for the sections of a screen, with [index] setting the order. The
/// delay is capped so a long page never makes the last card wait.
class Reveal extends StatefulWidget {
  const Reveal({
    required this.child,
    this.index = 0,
    this.offset = 14,
    super.key,
  });

  final Widget child;
  final int index;

  /// How far the child travels upward, in logical pixels.
  final double offset;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  // The stagger is a delay inside one controller rather than a timer, so a
  // screen that is disposed mid-entrance leaves nothing pending behind it.
  late final int _delayMs = (Motion.stagger * widget.index).inMilliseconds
      .clamp(0, Motion.maxStagger.inMilliseconds);
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration:
        Duration(milliseconds: Motion.entrance.inMilliseconds + _delayMs),
  );
  late final Animation<double> _animation = CurvedAnimation(
    parent: _controller,
    curve: Interval(
        _delayMs / (Motion.entrance.inMilliseconds + _delayMs), 1,
        curve: Motion.curve),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (reduceMotion(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: _animation,
        // The child is built once; only the opacity and offset change.
        child: widget.child,
        builder: (context, child) => Opacity(
          opacity: _animation.value,
          child: Transform.translate(
            offset: Offset(0, widget.offset * (1 - _animation.value)),
            child: child,
          ),
        ),
      );
}

/// Numbers out of [children], revealed one after another.
List<Widget> revealed(List<Widget> children, {int from = 0}) => [
      for (var i = 0; i < children.length; i++)
        Reveal(index: from + i, child: children[i]),
    ];

/// Lifts a card slightly while a mouse is over it, on desktop.
///
/// Touch devices never see this; a finger has no hover, and a card that moves
/// under a thumb would feel like a mistake.
class Hoverable extends StatefulWidget {
  const Hoverable({required this.builder, this.onTap, super.key});

  final Widget Function(BuildContext context, bool hovered) builder;
  final VoidCallback? onTap;

  @override
  State<Hoverable> createState() => _HoverableState();
}

class _HoverableState extends State<Hoverable> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final quiet = reduceMotion(context);
    return MouseRegion(
      cursor: widget.onTap == null
          ? MouseCursor.defer
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedSlide(
          offset: _hovered && !quiet ? const Offset(0, -0.004) : Offset.zero,
          duration: Motion.quick,
          curve: Motion.curve,
          child: widget.builder(context, _hovered && !quiet),
        ),
      ),
    );
  }
}
