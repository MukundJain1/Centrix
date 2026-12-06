import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/colors.dart';

class DonutSlice {
  const DonutSlice(
    this.value,
    this.color, {
    this.label = '',
  });

  final double value;
  final Color color;
  final String label;
}

class DonutChart extends StatefulWidget {
  const DonutChart({
    super.key,
    required this.size,
    required this.slices,
    required this.centerTop,
    required this.centerBottom,
    this.formatValue,
    this.onSliceSelected,
  });

  final double size;
  final List<DonutSlice> slices;
  final String centerTop;
  final String centerBottom;
  final String Function(double)? formatValue;
  final ValueChanged<int?>? onSliceSelected;

  @override
  State<DonutChart> createState() => _DonutChartState();
}

class _DonutChartState extends State<DonutChart>
    with TickerProviderStateMixin {
  late final AnimationController _introCtrl;
  late final AnimationController _popCtrl;
  int? _selectedIdx;

  @override
  void initState() {
    super.initState();
    _introCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    )..forward();
    _popCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    );
  }

  @override
  void dispose() {
    _introCtrl.dispose();
    _popCtrl.dispose();
    super.dispose();
  }

  void _selectSlice(int? idx) {
    if (_selectedIdx == idx) {
      HapticFeedback.selectionClick();
      setState(() => _selectedIdx = null);
      _popCtrl.reverse();
      widget.onSliceSelected?.call(null);
      return;
    }
    HapticFeedback.selectionClick();
    setState(() => _selectedIdx = idx);
    _popCtrl.forward(from: 0);
    widget.onSliceSelected?.call(idx);
  }

  void _handleTap(Offset localPos, double ringSize) {
    final total = widget.slices.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) return;

    final center = Offset(ringSize / 2, ringSize / 2);
    final dx = localPos.dx - center.dx;
    final dy = localPos.dy - center.dy;
    final dist = math.sqrt(dx * dx + dy * dy);
    final outerR = ringSize * 0.46;
    final innerR = ringSize * 0.23;

    if (dist < innerR || dist > outerR + 12) {
      if (_selectedIdx != null) {
        _selectSlice(null);
      }
      return;
    }

    var angle = math.atan2(dy, dx) + math.pi / 2;
    if (angle < 0) angle += 2 * math.pi;

    double cursor = 0;
    for (int i = 0; i < widget.slices.length; i++) {
      final sweep = (widget.slices[i].value / total) * 2 * math.pi;
      if (angle >= cursor && angle <= cursor + sweep) {
        _selectSlice(i);
        return;
      }
      cursor += sweep;
    }
  }

  @override
  Widget build(BuildContext context) {
    final total = widget.slices.fold<double>(0, (s, e) => s + e.value);
    final sel = (_selectedIdx != null &&
            _selectedIdx! >= 0 &&
            _selectedIdx! < widget.slices.length)
        ? widget.slices[_selectedIdx!]
        : null;

    final pct = (sel != null && total > 0)
        ? ((sel.value / total) * 100).round()
        : null;

    final topText = sel != null && sel.label.isNotEmpty
        ? '${sel.label} · $pct%'
        : widget.centerTop;
    final bottomText = (sel != null && widget.formatValue != null)
        ? widget.formatValue!(sel.value)
        : widget.centerBottom;

    final ringSize = widget.size;
    final hubSize = ringSize * 0.48;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          onTapDown: (d) => _handleTap(d.localPosition, ringSize),
          child: SizedBox(
            width: ringSize,
            height: ringSize,
            child: Stack(
              alignment: Alignment.center,
              children: [
                AnimatedBuilder(
                  animation: Listenable.merge([_introCtrl, _popCtrl]),
                  builder: (context, _) {
                    final sweepT =
                        Curves.easeOutCubic.transform(_introCtrl.value);
                    final popT = Curves.easeOutBack.transform(_popCtrl.value);
                    return CustomPaint(
                      size: Size(ringSize, ringSize),
                      painter: _Premium3dDonutPainter(
                        slices: widget.slices,
                        selectedIndex: _selectedIdx,
                        sweepProgress: sweepT,
                        popProgress: popT,
                      ),
                    );
                  },
                ),
                // Recessed 3D Glass Center Hub
                Container(
                  width: hubSize,
                  height: hubSize,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0xFF1F232E),
                        Color(0xFF12141B),
                      ],
                    ),
                    border: Border.all(
                      color: sel != null
                          ? sel.color.withValues(alpha: 0.45)
                          : Colors.white.withValues(alpha: 0.08),
                      width: 1.2,
                    ),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.5),
                        blurRadius: 12,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        topText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: sel != null ? sel.color : AppColors.textMuted,
                          fontSize: 10.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 3),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          bottomText,
                          style: AppText.displayFont(
                            fontSize: 17,
                            color: AppColors.textPrimary,
                            tabular: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (widget.slices.any((s) => s.label.isNotEmpty)) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.center,
            children: [
              for (int i = 0; i < widget.slices.length; i++)
                if (widget.slices[i].label.isNotEmpty &&
                    widget.slices[i].value > 0)
                  GestureDetector(
                    onTap: () => _selectSlice(i),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: _selectedIdx == i
                            ? widget.slices[i].color.withValues(alpha: 0.22)
                            : AppColors.background.withValues(alpha: 0.6),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _selectedIdx == i
                              ? widget.slices[i].color
                              : AppColors.hairline,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              color: widget.slices[i].color,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 5),
                          Text(
                            widget.slices[i].label,
                            style: TextStyle(
                              color: _selectedIdx == i
                                  ? AppColors.textPrimary
                                  : AppColors.textMuted,
                              fontSize: 11,
                              fontWeight: _selectedIdx == i
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
            ],
          ),
        ],
      ],
    );
  }
}

class _Premium3dDonutPainter extends CustomPainter {
  _Premium3dDonutPainter({
    required this.slices,
    required this.selectedIndex,
    required this.sweepProgress,
    required this.popProgress,
  });

  final List<DonutSlice> slices;
  final int? selectedIndex;
  final double sweepProgress;
  final double popProgress;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width * 0.355;
    final strokeW = size.width * 0.145;

    // 1. Deep recessed 3D outer well
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = AppColors.background
        ..style = PaintingStyle.stroke
        ..strokeWidth = strokeW + 6,
    );

    final total = slices.fold<double>(0, (s, e) => s + e.value);
    if (total <= 0) return;

    const gapAngle = 0.05;
    double startAngle = -math.pi / 2;

    for (int i = 0; i < slices.length; i++) {
      final slice = slices[i];
      if (slice.value <= 0) continue;

      final fullSweep = (slice.value / total) * 2 * math.pi * sweepProgress;
      final drawSweep = math.max(0.02, fullSweep - gapAngle);
      final isSelected = selectedIndex == i;
      final dimOthers = selectedIndex != null && !isSelected;

      final midAngle = startAngle + drawSweep / 2;
      final popDist = isSelected ? 8.0 * popProgress : 0.0;
      final sliceCenter = center +
          Offset(math.cos(midAngle) * popDist, math.sin(midAngle) * popDist);
      final rect = Rect.fromCircle(center: sliceCenter, radius: radius);

      final baseColor = dimOthers
          ? slice.color.withValues(alpha: 0.32)
          : slice.color;
      final darkerEdge = HSLColor.fromColor(baseColor)
          .withLightness(
              (HSLColor.fromColor(baseColor).lightness * 0.58).clamp(0.0, 1.0))
          .toColor();

      // 2. Ambient Ground Shadow
      canvas.drawArc(
        rect.shift(const Offset(0, 5)),
        startAngle,
        drawSweep,
        false,
        Paint()
          ..color = Colors.black.withValues(alpha: 0.5)
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? strokeW + 3 : strokeW
          ..strokeCap = StrokeCap.round,
      );

      // 3. 3D Extruded Bottom Bevel Layer (gives physical thickness)
      canvas.drawArc(
        rect.shift(const Offset(0, 2.5)),
        startAngle,
        drawSweep,
        false,
        Paint()
          ..color = darkerEdge
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? strokeW + 3 : strokeW
          ..strokeCap = StrokeCap.round,
      );

      // 4. Outer Glow when Selected
      if (isSelected) {
        canvas.drawArc(
          rect,
          startAngle,
          drawSweep,
          false,
          Paint()
            ..color = slice.color.withValues(alpha: 0.36)
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeW + 7
            ..strokeCap = StrokeCap.round
            ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 9),
        );
      }

      // 5. Main 3D Top Face Arc
      canvas.drawArc(
        rect,
        startAngle,
        drawSweep,
        false,
        Paint()
          ..color = baseColor
          ..style = PaintingStyle.stroke
          ..strokeWidth = isSelected ? strokeW + 3 : strokeW
          ..strokeCap = StrokeCap.round,
      );

      // 6. Specular Rim Highlight along the upper outer ridge
      canvas.drawArc(
        Rect.fromCircle(center: sliceCenter, radius: radius + strokeW * 0.24),
        startAngle + 0.02,
        math.max(0.01, drawSweep - 0.04),
        false,
        Paint()
          ..color = Colors.white.withValues(alpha: isSelected ? 0.42 : 0.2)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..strokeCap = StrokeCap.round,
      );

      startAngle += fullSweep;
    }
  }

  @override
  bool shouldRepaint(covariant _Premium3dDonutPainter old) {
    return old.selectedIndex != selectedIndex ||
        old.sweepProgress != sweepProgress ||
        old.popProgress != popProgress ||
        old.slices != slices;
  }
}
