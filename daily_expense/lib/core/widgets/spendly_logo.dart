// lib/core/widgets/spendly_logo.dart
//
// The Spendly mark: a bold "S" built from two rings, ending in a coin knob.
// Use it on splash / auth / empty states. [animate] draws the S in.

import 'dart:math' as math;

import 'package:flutter/material.dart';

class SpendlyLogoMark extends StatefulWidget {
  const SpendlyLogoMark({
    super.key,
    this.size = 120,
    this.animate = true,
    this.onDark = true,
  });

  final double size;
  final bool animate;

  /// true  → mint→volt "S" + lavender coin (for dark backgrounds)
  /// false → dark "S" + volt coin (for light / pastel backgrounds)
  final bool onDark;

  @override
  State<SpendlyLogoMark> createState() => _SpendlyLogoMarkState();
}

class _SpendlyLogoMarkState extends State<SpendlyLogoMark>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
    value: widget.animate ? 0 : 1,
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: widget.size,
      height: widget.size,
      child: AnimatedBuilder(
        animation: _c,
        builder: (_, __) => CustomPaint(
          painter: _SPainter(
            progress: Curves.easeOutCubic.transform(_c.value),
            onDark: widget.onDark,
          ),
        ),
      ),
    );
  }
}

class _SPainter extends CustomPainter {
  _SPainter({required this.progress, required this.onDark});

  final double progress;
  final bool onDark;

  static double _rad(double deg) => deg * math.pi / 180;

  @override
  void paint(Canvas canvas, Size size) {
    final k = size.width / 1024;
    final r = 134 * k;
    final stroke = 104 * k;
    final upper = Offset(512 * k, 378 * k);
    final lower = Offset(512 * k, 646 * k);

    // Full S path: upper ring counter-clockwise, then lower ring clockwise.
    final path = Path()
      ..arcTo(Rect.fromCircle(center: upper, radius: r), _rad(-35), -_rad(235),
          true)
      ..arcTo(Rect.fromCircle(center: lower, radius: r), _rad(-90), _rad(235),
          false);

    final metric = path.computeMetrics().first;
    final drawn = metric.extractPath(0, metric.length * progress);

    final shader = (onDark
            ? const LinearGradient(
                begin: Alignment.bottomLeft,
                end: Alignment.topRight,
                colors: [Color(0xFFE7F58D), Color(0xFFBCE8E4), Color(0xFF9FDDD4)],
              )
            : const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF2C2F3A), Color(0xFF0B0C10)],
              ))
        .createShader(Offset.zero & size);

    // soft shadow / glow
    canvas.drawPath(
      drawn.shift(Offset(0, 24 * k)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = (onDark ? const Color(0xFFBCE8E4) : Colors.black)
            .withValues(alpha: onDark ? 0.22 : 0.28)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 26 * k),
    );

    // the S
    canvas.drawPath(
      drawn,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..shader = shader,
    );

    // coin knob on the start end
    final knob = Offset(
      upper.dx + r * math.cos(_rad(-35)),
      upper.dy + r * math.sin(_rad(-35)),
    );
    canvas.drawCircle(
      knob,
      74 * k,
      Paint()..color = onDark ? const Color(0xFF101115) : const Color(0xFF16181F),
    );
    canvas.drawCircle(
      knob,
      50 * k,
      Paint()
        ..shader = (onDark
                ? const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFE9E2F7), Color(0xFFB7A5E4)],
                  )
                : const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFFF6FCB4), Color(0xFFD6E762)],
                  ))
            .createShader(Rect.fromCircle(center: knob, radius: 50 * k)),
    );
    canvas.drawOval(
      Rect.fromCenter(
        center: knob.translate(-13 * k, -19 * k),
        width: 48 * k,
        height: 26 * k,
      ),
      Paint()..color = Colors.white.withValues(alpha: 0.55),
    );
  }

  @override
  bool shouldRepaint(covariant _SPainter old) =>
      old.progress != progress || old.onDark != onDark;
}