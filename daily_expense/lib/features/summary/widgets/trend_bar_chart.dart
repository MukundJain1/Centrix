import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/colors.dart';

class ChartSeries {
  const ChartSeries({
    required this.name,
    required this.color,
    required this.values,
  });

  final String name;
  final Color color;
  final List<double> values;
}

class TrendBarChart extends StatefulWidget {
  const TrendBarChart({
    super.key,
    required this.labels,
    required this.series,
    required this.format,
    required this.compact,
    this.benchmarkValue,
    this.benchmarkLabel,
  });

  final List<String> labels;
  final List<ChartSeries> series;
  final String Function(double) format;
  final String Function(double) compact;
  final double? benchmarkValue;
  final String? benchmarkLabel;

  @override
  State<TrendBarChart> createState() => _TrendBarChartState();
}

class _TrendBarChartState extends State<TrendBarChart>
    with SingleTickerProviderStateMixin {
  late final AnimationController _animCtrl;
  int? _selectedIndex;

  @override
  void initState() {
    super.initState();
    _animCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
    )..forward();
    if (widget.labels.isNotEmpty) {
      _selectedIndex = widget.labels.length - 1;
    }
  }

  @override
  void didUpdateWidget(covariant TrendBarChart oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.labels.length != widget.labels.length) {
      _selectedIndex =
          widget.labels.isNotEmpty ? widget.labels.length - 1 : null;
      _animCtrl.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _animCtrl.dispose();
    super.dispose();
  }

  void _selectAtDx(double dx, double width) {
    final count = widget.labels.length;
    if (count == 0 || width <= 0) return;
    const leftPad = 40.0;
    const rightPad = 24.0;
    final plotW = math.max(1.0, width - leftPad - rightPad);
    final rel = ((dx - leftPad) / plotW).clamp(0.0, 0.9999);
    final idx = (rel * count).floor().clamp(0, count - 1);
    if (_selectedIndex != idx) {
      HapticFeedback.selectionClick();
      setState(() => _selectedIndex = idx);
    }
  }

  @override
  Widget build(BuildContext context) {
    final values = widget.series.isNotEmpty
        ? widget.series.first.values
        : const <double>[];
    final count = widget.labels.length;

    if (count == 0 || values.isEmpty) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 28),
        child: Center(
          child: Text(
            'No trend data in this window yet.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 13),
          ),
        ),
      );
    }

    final safeIdx = (_selectedIndex ?? (count - 1)).clamp(0, count - 1);
    final selectedVal = safeIdx < values.length ? values[safeIdx] : 0.0;
    final selectedLabel = widget.labels[safeIdx];
    final target = widget.benchmarkValue;
    final overTarget = target != null && target > 0 && selectedVal > target;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Responsive Scrubbing Pill Header (never overflows even on 320px screens)
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.65),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.hairline),
          ),
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: overTarget
                      ? AppColors.danger
                      : AppColors.secondaryAccent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  selectedLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (target != null && target > 0) ...[
                const SizedBox(width: 6),
                Flexible(
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: (overTarget
                              ? AppColors.danger
                              : AppColors.primaryAccent)
                          .withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      overTarget
                          ? '+${widget.compact(selectedVal - target)} over'
                          : '${widget.compact(target - selectedVal)} left',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: overTarget
                            ? AppColors.danger
                            : AppColors.primaryAccent,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ),
              ],
              const SizedBox(width: 8),
              Text(
                widget.format(selectedVal),
                style: AppText.displayFont(
                  fontSize: 15.5,
                  color: overTarget
                      ? AppColors.danger
                      : AppColors.secondaryAccent,
                  tabular: true,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final chartW = constraints.maxWidth;
            return GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapDown: (d) => _selectAtDx(d.localPosition.dx, chartW),
              onHorizontalDragUpdate: (d) =>
                  _selectAtDx(d.localPosition.dx, chartW),
              child: ClipRect(
                child: SizedBox(
                  width: chartW,
                  height: 194,
                  child: AnimatedBuilder(
                    animation: _animCtrl,
                    builder: (context, _) {
                      final progress =
                          Curves.easeOutCubic.transform(_animCtrl.value);
                      return CustomPaint(
                        size: Size(chartW, 194),
                        painter: _Iso3dBarPainter(
                          labels: widget.labels,
                          values: values,
                          selectedIndex: safeIdx,
                          progress: progress,
                          benchmarkValue: widget.benchmarkValue,
                          benchmarkLabel: widget.benchmarkLabel,
                          compact: widget.compact,
                        ),
                      );
                    },
                  ),
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Tap or slide bars to inspect',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
            ),
            if (target != null && target > 0) ...[
              const SizedBox(width: 8),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 12,
                    height: 2,
                    color: AppColors.primaryAccent,
                  ),
                  const SizedBox(width: 5),
                  Text(
                    '${widget.benchmarkLabel ?? 'Target'}: ${widget.compact(target)}',
                    style: const TextStyle(
                      color: AppColors.primaryAccent,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _Iso3dBarPainter extends CustomPainter {
  _Iso3dBarPainter({
    required this.labels,
    required this.values,
    required this.selectedIndex,
    required this.progress,
    required this.compact,
    this.benchmarkValue,
    this.benchmarkLabel,
  });

  final List<String> labels;
  final List<double> values;
  final int selectedIndex;
  final double progress;
  final String Function(double) compact;
  final double? benchmarkValue;
  final String? benchmarkLabel;

  @override
  void paint(Canvas canvas, Size size) {
    const leftPad = 40.0;
    // Extra right padding reserves room for the rightmost bar's 3D extrusion (`depthX`)
    // and half of the rightmost X-axis label so nothing ever clips or overflows!
    const rightPad = 24.0;
    const topPad = 16.0;
    const bottomPad = 28.0;

    final plotW = size.width - leftPad - rightPad;
    final plotH = size.height - topPad - bottomPad;
    if (plotW <= 0 || plotH <= 0) return;

    double maxVal = 0;
    for (final v in values) {
      if (v > maxVal) maxVal = v;
    }
    if (benchmarkValue != null && benchmarkValue! > maxVal) {
      maxVal = benchmarkValue!;
    }
    if (maxVal <= 0) maxVal = 100;
    maxVal *= 1.15;

    // 1. Horizontal Gridlines + Y-axis labels
    final gridPaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;

    for (int step = 0; step <= 3; step++) {
      final ratio = step / 3.0;
      final y = topPad + plotH * (1 - ratio);
      canvas.drawLine(
        Offset(leftPad, y),
        Offset(leftPad + plotW + 10, y),
        gridPaint,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: compact(maxVal * ratio),
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 9.5,
            fontFeatures: [FontFeature.tabularFigures()],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: leftPad - 4);
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }

    // 2. 3D Extruded Columns (proportionally sized to slotW)
    final count = labels.length;
    final slotW = plotW / count;
    final barW = (slotW * 0.44).clamp(7.0, 24.0);
    final depthX = (barW * 0.32).clamp(3.0, 7.5);
    final depthY = (barW * 0.22).clamp(2.5, 5.5);

    // Label stride adapts to width & item count so labels never collide
    final stride = count > 10 ? 3 : (count > 7 || size.width < 340 ? 2 : 1);

    for (int i = 0; i < count; i++) {
      final val = i < values.length ? values[i] : 0.0;
      final isSelected = i == selectedIndex;
      final isOver = benchmarkValue != null &&
          benchmarkValue! > 0 &&
          val > benchmarkValue!;

      // Shift center slightly left by half of depthX so bar + 3D side stay centered in slot
      final centerX = leftPad + slotW * (i + 0.5) - depthX * 0.35;
      final left = centerX - barW / 2;
      final bottom = topPad + plotH;

      // Subtle track pillar behind each bar
      final trackRect = RRect.fromRectAndRadius(
        Rect.fromLTRB(left, topPad, left + barW, bottom),
        const Radius.circular(5),
      );
      canvas.drawRRect(
        trackRect,
        Paint()..color = Colors.white.withValues(alpha: 0.025),
      );

      final rawH = (val / maxVal) * plotH * progress;
      final h = val > 0 ? math.max(6.0, rawH) : 2.0;
      final top = bottom - h;

      final List<Color> frontColors = isOver
          ? [const Color(0xFFFF7B80), AppColors.danger]
          : isSelected
              ? AppColors.voltCardGradient
              : [
                  AppColors.primaryAccent.withValues(alpha: 0.68),
                  AppColors.primaryAccent.withValues(alpha: 0.34),
                ];

      final Color topCapColor = isOver
          ? const Color(0xFFFFA3A6)
          : isSelected
              ? const Color(0xFFFAFFBE)
              : AppColors.primaryAccent.withValues(alpha: 0.88);

      final Color sideShadeColor = isOver
          ? const Color(0xFFB8292E)
          : isSelected
              ? const Color(0xFF9EB03A)
              : const Color(0xFF5D8A86).withValues(alpha: 0.58);

      if (val > 0) {
        if (isSelected) {
          canvas.drawRect(
            Rect.fromLTRB(left - 2, top, left + barW + depthX + 2, bottom),
            Paint()
              ..color = frontColors.first.withValues(alpha: 0.24)
              ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 10),
          );
        }

        // Top 3D diamond cap
        final topPath = Path()
          ..moveTo(left, top)
          ..lineTo(left + depthX, top - depthY)
          ..lineTo(left + barW + depthX, top - depthY)
          ..lineTo(left + barW, top)
          ..close();
        canvas.drawPath(topPath, Paint()..color = topCapColor);

        // Right 3D extruded face
        final sidePath = Path()
          ..moveTo(left + barW, top)
          ..lineTo(left + barW + depthX, top - depthY)
          ..lineTo(left + barW + depthX, bottom - depthY)
          ..lineTo(left + barW, bottom)
          ..close();
        canvas.drawPath(sidePath, Paint()..color = sideShadeColor);

        // Front main gradient face
        final frontRect = Rect.fromLTRB(left, top, left + barW, bottom);
        final frontPaint = Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: frontColors,
          ).createShader(frontRect);
        canvas.drawRect(frontRect, frontPaint);
      }

      if (i % stride == 0 || isSelected) {
        final labelPainter = TextPainter(
          text: TextSpan(
            text: labels[i],
            style: TextStyle(
              color: isSelected
                  ? AppColors.secondaryAccent
                  : AppColors.textMuted,
              fontSize: 10,
              fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
          textDirection: TextDirection.ltr,
        )..layout();

        // Clamp label X strictly inside [leftPad - 4, size.width - labelPainter.width - 2]
        final rawX = (centerX + depthX * 0.35) - labelPainter.width / 2;
        final double maxAllowedX =
            math.max(leftPad - 4.0, size.width - labelPainter.width - 2.0);
        final double clampedX =
            rawX.clamp(leftPad - 4.0, maxAllowedX).toDouble();
        labelPainter.paint(canvas, Offset(clampedX, bottom + 8.0));
      }
    }

    // 3. Dashed Target Benchmark Line across the 3D stage
    if (benchmarkValue != null &&
        benchmarkValue! > 0 &&
        benchmarkValue! <= maxVal) {
      final targetY = topPad + plotH * (1 - (benchmarkValue! / maxVal));
      final dashPaint = Paint()
        ..color = AppColors.primaryAccent.withValues(alpha: 0.85)
        ..strokeWidth = 1.5;

      final maxLineX = leftPad + plotW + 10;
      double x = leftPad;
      while (x < maxLineX) {
        canvas.drawLine(
          Offset(x, targetY),
          Offset(math.min(x + 5, maxLineX), targetY),
          dashPaint,
        );
        x += 9;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _Iso3dBarPainter old) {
    return old.selectedIndex != selectedIndex ||
        old.progress != progress ||
        old.values != values ||
        old.benchmarkValue != benchmarkValue;
  }
}
