// lib/core/widgets/ios_kit.dart
//
// Shared iOS-style building blocks used by the onboarding screens:
// FloatingCard (3D floating card), GlassTopBar, PrimaryActionButton,
// SlidingSegmented, Pressable, Reveal, AmbientGlow.

import 'dart:ui';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../theme/colors.dart';

// ---------------------------------------------------------------------------
//  Ambient background glow
// ---------------------------------------------------------------------------
class AmbientGlow extends StatelessWidget {
  const AmbientGlow({
    super.key,
    this.primary = AppColors.primaryAccent,
    this.secondary = AppColors.tertiaryAccent,
  });

  final Color primary;
  final Color secondary;

  Widget _glow(double size, Color color) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Stack(
        children: [
          Positioned(
            top: -190,
            right: -150,
            child: _glow(420, primary.withValues(alpha: 0.12)),
          ),
          Positioned(
            top: 480,
            left: -230,
            child: _glow(400, secondary.withValues(alpha: 0.08)),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Staggered entrance
// ---------------------------------------------------------------------------
class Reveal extends StatefulWidget {
  const Reveal({super.key, required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<Reveal> createState() => _RevealState();
}

class _RevealState extends State<Reveal> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _c,
    curve: Curves.easeOut,
  );
  late final Animation<Offset> _slide = Tween<Offset>(
    begin: const Offset(0, 0.05),
    end: Offset.zero,
  ).animate(CurvedAnimation(parent: _c, curve: Curves.easeOutCubic));

  @override
  void initState() {
    super.initState();
    Future<void>.delayed(Duration(milliseconds: 30 + widget.index * 70), () {
      if (mounted) _c.forward();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _fade,
      child: SlideTransition(position: _slide, child: widget.child),
    );
  }
}

// ---------------------------------------------------------------------------
//  Press-scale feedback
// ---------------------------------------------------------------------------
class Pressable extends StatefulWidget {
  const Pressable({
    super.key,
    required this.child,
    this.onTap,
    this.scale = 0.97,
  });

  final Widget child;
  final VoidCallback? onTap;
  final double scale;

  @override
  State<Pressable> createState() => _PressableState();
}

class _PressableState extends State<Pressable> {
  bool _down = false;

  void _set(bool v) {
    if (widget.onTap == null) return;
    if (_down != v) setState(() => _down = v);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) => _set(true),
      onTapUp: (_) => _set(false),
      onTapCancel: () => _set(false),
      onTap: widget.onTap,
      child: AnimatedScale(
        scale: _down ? widget.scale : 1,
        duration: const Duration(milliseconds: 130),
        curve: Curves.easeOutCubic,
        child: widget.child,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Floating 3D card
//
//  - layered shadows (tinted glow + deep drop + contact shadow)
//  - gradient specular rim + top sheen + corner glow
//  - a "thickness" slab peeking out below the card
//  - gentle idle float (bobbing) and optional scroll-linked perspective tilt
// ---------------------------------------------------------------------------
class FloatingCard extends StatefulWidget {
  const FloatingCard({
    super.key,
    required this.child,
    this.tint = AppColors.primaryAccent,
    this.padding = const EdgeInsets.all(18),
    this.margin = EdgeInsets.zero,
    this.radius = 28,
    this.float = true,
    this.phase = 0,
    this.scrollController,
    this.maxTilt = 0.05,
  });

  final Widget child;
  final Color tint;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;

  /// Idle up/down bobbing.
  final bool float;

  /// 0..1 offset so neighbouring cards don't bob in sync.
  final double phase;

  /// When set, the card leans slightly based on its position on screen.
  final ScrollController? scrollController;
  final double maxTilt;

  @override
  State<FloatingCard> createState() => _FloatingCardState();
}

class _FloatingCardState extends State<FloatingCard>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 3800),
  );
  final ValueNotifier<double> _tilt = ValueNotifier<double>(0);

  @override
  void initState() {
    super.initState();
    if (widget.float) {
      _c.value = widget.phase % 1.0;
      _c.repeat(reverse: true);
    }
    widget.scrollController?.addListener(_updateTilt);
    WidgetsBinding.instance.addPostFrameCallback((_) => _updateTilt());
  }

  @override
  void dispose() {
    widget.scrollController?.removeListener(_updateTilt);
    _c.dispose();
    _tilt.dispose();
    super.dispose();
  }

  void _updateTilt() {
    if (!mounted || widget.scrollController == null || widget.maxTilt == 0) {
      return;
    }
    final ro = context.findRenderObject();
    if (ro is! RenderBox || !ro.attached || !ro.hasSize) return;
    final h = MediaQuery.sizeOf(context).height;
    final dy = ro.localToGlobal(Offset(0, ro.size.height / 2)).dy;
    final norm = ((dy - h * 0.45) / (h * 0.55)).clamp(-1.0, 1.0).toDouble();
    final next = norm * widget.maxTilt;
    if ((next - _tilt.value).abs() > 0.0004) _tilt.value = next;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.radius;
    final tint = widget.tint;
    final base = Color.alphaBlend(
      tint.withValues(alpha: 0.07),
      const Color(0xFF282C38),
    );

    return Padding(
      padding: widget.margin,
      child: AnimatedBuilder(
        animation: Listenable.merge([_c, _tilt]),
        builder: (context, _) {
          final t = Curves.easeInOutSine.transform(_c.value);
          final dy = widget.float ? (t - 0.5) * 2 * 3.0 : 0.0;
          final off = 20 - dy * 2;

          return Transform.translate(
            offset: Offset(0, dy),
            child: Transform(
              alignment: Alignment.center,
              transform: Matrix4.identity()
                ..setEntry(3, 2, 0.0012)
                ..rotateX(_tilt.value),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  // Thickness slab under the card
                  Positioned(
                    left: 14,
                    right: 14,
                    bottom: -7,
                    height: 40,
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(r),
                        color: Color.alphaBlend(
                          tint.withValues(alpha: 0.10),
                          const Color(0xFF0C0D11),
                        ),
                        border: Border.all(color: AppColors.hairline),
                      ),
                    ),
                  ),
                  // Card body
                  DecoratedBox(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(r),
                      boxShadow: [
                        BoxShadow(
                          color: tint.withValues(alpha: 0.16),
                          blurRadius: 36,
                          spreadRadius: -6,
                          offset: Offset(0, off),
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.55),
                          blurRadius: 30,
                          spreadRadius: -8,
                          offset: Offset(0, off * 0.7),
                        ),
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.35),
                          blurRadius: 5,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: Container(
                      padding: const EdgeInsets.all(1.2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(r),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          stops: const [0, 0.5, 1],
                          colors: [
                            Colors.white.withValues(alpha: 0.30),
                            Colors.white.withValues(alpha: 0.05),
                            tint.withValues(alpha: 0.18),
                          ],
                        ),
                      ),
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(r - 1.2),
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [base, const Color(0xFF181A21)],
                                  ),
                                ),
                              ),
                            ),
                            Positioned(
                              top: -70,
                              right: -50,
                              child: IgnorePointer(
                                child: Container(
                                  width: 190,
                                  height: 190,
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    gradient: RadialGradient(
                                      colors: [
                                        tint.withValues(alpha: 0.20),
                                        tint.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Positioned.fill(
                              child: IgnorePointer(
                                child: DecoratedBox(
                                  decoration: BoxDecoration(
                                    gradient: LinearGradient(
                                      begin: Alignment.topCenter,
                                      end: Alignment.center,
                                      colors: [
                                        Colors.white.withValues(alpha: 0.09),
                                        Colors.white.withValues(alpha: 0),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            Padding(
                              padding: widget.padding,
                              child: widget.child,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Frosted top bar that appears as the page scrolls (use inside a Stack)
// ---------------------------------------------------------------------------
class GlassTopBar extends StatelessWidget {
  const GlassTopBar({
    super.key,
    required this.title,
    required this.offset,
    this.onBack,
    this.trailing,
  });

  static const double height = 52;

  final String title;
  final ValueListenable<double> offset;
  final VoidCallback? onBack;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final topPad = MediaQuery.paddingOf(context).top;

    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: ValueListenableBuilder<double>(
        valueListenable: offset,
        builder: (_, off, __) {
          final t = ((off - 24) / 36).clamp(0.0, 1.0).toDouble();
          return ClipRect(
            child: BackdropFilter(
              filter: ImageFilter.blur(
                sigmaX: 0.01 + 26 * t,
                sigmaY: 0.01 + 26 * t,
              ),
              child: Container(
                height: topPad + height,
                padding: EdgeInsets.only(top: topPad),
                decoration: BoxDecoration(
                  color: AppColors.background.withValues(alpha: 0.72 * t),
                  border: Border(
                    bottom: BorderSide(
                      color: AppColors.hairline.withValues(alpha: t),
                    ),
                  ),
                ),
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    if (trailing != null)
                      Align(
                        alignment: Alignment.centerRight,
                        child: Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: trailing,
                        ),
                      ),
                    Opacity(
                      opacity: t,
                      child: Text(
                        title,
                        style: AppText.displayFont(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    if (onBack != null)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: const EdgeInsets.only(left: 14),
                          child: Pressable(
                            scale: 0.9,
                            onTap: () {
                              HapticFeedback.selectionClick();
                              onBack!();
                            },
                            child: Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: AppColors.inputSurface
                                    .withValues(alpha: 0.85),
                                shape: BoxShape.circle,
                                border: Border.all(color: AppColors.hairline),
                              ),
                              child: const Icon(
                                Icons.chevron_left_rounded,
                                size: 26,
                                color: AppColors.textPrimary,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Primary CTA
// ---------------------------------------------------------------------------
class PrimaryActionButton extends StatelessWidget {
  const PrimaryActionButton({
    super.key,
    required this.label,
    required this.onTap,
    this.loading = false,
    this.color = AppColors.primaryAccent,
    this.icon,
    this.height = 56,
  });

  final String label;
  final VoidCallback? onTap;
  final bool loading;
  final Color color;
  final IconData? icon;
  final double height;

  @override
  Widget build(BuildContext context) {
    final disabled = onTap == null || loading;

    return Pressable(
      scale: 0.97,
      onTap: disabled ? null : onTap,
      child: AnimatedOpacity(
        duration: const Duration(milliseconds: 200),
        opacity: (onTap == null && !loading) ? 0.5 : 1,
        child: Container(
          height: height,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(height * 0.32),
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [color, Color.lerp(color, Colors.black, 0.14)!],
            ),
            boxShadow: [
              BoxShadow(
                color: color.withValues(alpha: 0.30),
                blurRadius: 22,
                offset: const Offset(0, 9),
              ),
            ],
          ),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 200),
            child: loading
                ? const CupertinoActivityIndicator(
                    key: ValueKey('loading'),
                    radius: 11,
                    color: AppColors.textOnPastel,
                  )
                : Row(
                    key: const ValueKey('label'),
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          color: AppColors.textOnPastel,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.2,
                        ),
                      ),
                      if (icon != null) ...[
                        const SizedBox(width: 8),
                        Icon(icon, size: 19, color: AppColors.textOnPastel),
                      ],
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
//  Sliding segmented control
// ---------------------------------------------------------------------------
class SlidingSegmented<T> extends StatelessWidget {
  const SlidingSegmented({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.thumbColor = AppColors.secondaryAccent,
    this.thumbTextColor = AppColors.textOnPastel,
    this.height = 42,
  });

  final T value;
  final Map<T, String> options;
  final ValueChanged<T> onChanged;
  final Color thumbColor;
  final Color thumbTextColor;
  final double height;

  @override
  Widget build(BuildContext context) {
    final keys = options.keys.toList();
    final idx = keys.indexOf(value);
    final index = idx < 0 ? 0 : idx;
    final n = keys.length;
    final dx = n <= 1 ? 0.0 : -1 + 2 * index / (n - 1);

    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Stack(
        children: [
          AnimatedAlign(
            duration: const Duration(milliseconds: 280),
            curve: Curves.easeOutCubic,
            alignment: Alignment(dx, 0),
            child: FractionallySizedBox(
              widthFactor: 1 / n,
              heightFactor: 1,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: thumbColor,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: [
                    BoxShadow(
                      color: thumbColor.withValues(alpha: 0.28),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ],
                ),
              ),
            ),
          ),
          Row(
            children: [
              for (final key in keys)
                Expanded(
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => onChanged(key),
                    child: Center(
                      child: AnimatedDefaultTextStyle(
                        duration: const Duration(milliseconds: 200),
                        style: TextStyle(
                          color: key == value
                              ? thumbTextColor
                              : AppColors.textMuted,
                          fontSize: 13.5,
                          fontWeight:
                              key == value ? FontWeight.w800 : FontWeight.w500,
                        ),
                        child: Text(
                          options[key]!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ===========================================================================
//  v2 additions: PastelCard, SheetSurface, SectionLabel, RoundIconButton,
//  SoftChip, IconBadge, iosInputDecoration, FrostedBottomBar, IosPage
// ===========================================================================

/// Pastel gradient hero card with depth: slab, layered shadows, gloss.
class PastelCard extends StatelessWidget {
  const PastelCard({
    super.key,
    required this.colors,
    required this.child,
    this.padding = const EdgeInsets.all(20),
    this.margin = EdgeInsets.zero,
    this.radius = 26,
    this.slab = true,
  });

  final List<Color> colors;
  final Widget child;
  final EdgeInsetsGeometry padding;
  final EdgeInsetsGeometry margin;
  final double radius;
  final bool slab;

  @override
  Widget build(BuildContext context) {
    final glow = colors.last;
    return Padding(
      padding: margin,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          if (slab)
            Positioned(
              left: 14,
              right: 14,
              bottom: -6,
              height: 36,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(radius),
                  color: Color.lerp(glow, Colors.black, 0.4)!
                      .withValues(alpha: 0.6),
                ),
              ),
            ),
          DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: glow.withValues(alpha: 0.30),
                  blurRadius: 30,
                  spreadRadius: -6,
                  offset: const Offset(0, 16),
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.45),
                  blurRadius: 22,
                  spreadRadius: -8,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(radius),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: colors,
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: -70,
                    right: -50,
                    child: IgnorePointer(
                      child: Container(
                        width: 200,
                        height: 200,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          gradient: RadialGradient(
                            colors: [
                              Colors.white.withValues(alpha: 0.38),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned.fill(
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(radius),
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.38),
                          ),
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.center,
                            colors: [
                              Colors.white.withValues(alpha: 0.20),
                              Colors.white.withValues(alpha: 0),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                  Padding(padding: padding, child: child),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// iOS-style frosted bottom sheet surface (top-rounded, grab handle).
class SheetSurface extends StatelessWidget {
  const SheetSurface({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(22, 10, 22, 16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ClipRRect(
        borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 32, sigmaY: 32),
          child: Container(
            decoration: const BoxDecoration(
              color: Color(0xF0181A22),
              border: Border(top: BorderSide(color: AppColors.glassBorder)),
            ),
            child: SafeArea(
              top: false,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.sizeOf(context).height * 0.9,
                ),
                child: SingleChildScrollView(
                  padding: padding,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 38,
                          height: 5,
                          decoration: BoxDecoration(
                            color: AppColors.sheetHandle,
                            borderRadius: BorderRadius.circular(3),
                          ),
                        ),
                      ),
                      const SizedBox(height: 20),
                      child,
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class SectionLabel extends StatelessWidget {
  const SectionLabel(
    this.text, {
    super.key,
    this.color = AppColors.textMuted,
    this.padding = const EdgeInsets.fromLTRB(6, 0, 6, 10),
  });

  final String text;
  final Color color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: padding,
      child: Text(
        text.toUpperCase(),
        style: TextStyle(
          color: color,
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
        ),
      ),
    );
  }
}

class RoundIconButton extends StatelessWidget {
  const RoundIconButton({
    super.key,
    required this.icon,
    required this.onTap,
    this.color = AppColors.textMuted,
    this.size = 36,
    this.filled = true,
  });

  final IconData icon;
  final VoidCallback onTap;
  final Color color;
  final double size;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.88,
      onTap: onTap,
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: filled
              ? color.withValues(alpha: 0.13)
              : AppColors.inputSurface.withValues(alpha: 0.85),
          shape: BoxShape.circle,
          border: filled ? null : Border.all(color: AppColors.hairline),
        ),
        child: Icon(icon, size: size * 0.52, color: color),
      ),
    );
  }
}

class SoftChip extends StatelessWidget {
  const SoftChip({
    super.key,
    required this.label,
    required this.onTap,
    this.icon,
    this.selected = false,
    this.color = AppColors.secondaryAccent,
    this.selectedTextColor = AppColors.textOnPastel,
  });

  final String label;
  final VoidCallback onTap;
  final IconData? icon;
  final bool selected;
  final Color color;
  final Color selectedTextColor;

  @override
  Widget build(BuildContext context) {
    return Pressable(
      scale: 0.93,
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
        decoration: BoxDecoration(
          color: selected ? color : Colors.black.withValues(alpha: 0.28),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: selected ? color : AppColors.hairline),
          boxShadow: [
            if (selected)
              BoxShadow(
                color: color.withValues(alpha: 0.30),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
          ],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(
                icon,
                size: 15,
                color: selected ? selectedTextColor : color,
              ),
              const SizedBox(width: 6),
            ],
            Text(
              label,
              style: TextStyle(
                color: selected ? selectedTextColor : AppColors.textPrimary,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 44,
    this.circle = false,
  });

  final IconData icon;
  final Color color;
  final double size;
  final bool circle;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(size * 0.32),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [color.withValues(alpha: 0.30), color.withValues(alpha: 0.12)],
        ),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Icon(icon, color: color, size: size * 0.5),
    );
  }
}

InputDecoration iosInputDecoration({
  String? hint,
  Color accent = AppColors.secondaryAccent,
  String? prefixText,
  TextStyle? prefixStyle,
  Widget? prefixIcon,
  Widget? suffixIcon,
  bool error = false,
  String? helperText,
  bool hideCounter = false,
}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(16),
        borderSide: BorderSide(color: c, width: w),
      );
  final base = error ? AppColors.danger : AppColors.hairline;
  return InputDecoration(
    filled: true,
    fillColor: Colors.black.withValues(alpha: 0.30),
    hintText: hint,
    hintStyle: TextStyle(
      color: AppColors.textMuted.withValues(alpha: 0.75),
      fontWeight: FontWeight.w400,
    ),
    prefixText: prefixText,
    prefixStyle: prefixStyle,
    prefixIcon: prefixIcon,
    suffixIcon: suffixIcon,
    helperText: helperText,
    helperMaxLines: 2,
    helperStyle: const TextStyle(color: AppColors.textMuted, fontSize: 11.5),
    counterText: hideCounter ? '' : null,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
    border: b(base),
    enabledBorder: b(base),
    disabledBorder: b(AppColors.hairline),
    focusedBorder: b(error ? AppColors.danger : accent.withValues(alpha: 0.75), 1.4),
  );
}

/// Frosted bar pinned under a page (use as IosPage.bottom).
class FrostedBottomBar extends StatelessWidget {
  const FrostedBottomBar({super.key, required this.child, this.maxWidth = 600});
  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: Container(
          decoration: const BoxDecoration(
            color: Color(0xD915171E),
            border: Border(top: BorderSide(color: AppColors.hairline)),
          ),
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.only(bottom: 14),
            child: Padding(
              padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 0),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxWidth),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Full page scaffold: ambient glow, large title that collapses into a frosted
/// top bar, staggered children, optional pull-to-refresh and bottom bar.
class IosPage extends StatefulWidget {
  const IosPage({
    super.key,
    required this.title,
    required this.controller,
    required this.children,
    this.subtitle,
    this.onBack,
    this.trailing,
    this.bottom,
    this.onRefresh,
    this.maxWidth = 600,
    this.loading = false,
    this.bottomPadding = 32,
  });

  final String title;
  final String? subtitle;
  final ScrollController controller;
  final List<Widget> children;
  final VoidCallback? onBack;
  final Widget? trailing;
  final Widget? bottom;
  final Future<void> Function()? onRefresh;
  final double maxWidth;
  final bool loading;
  final double bottomPadding;

  @override
  State<IosPage> createState() => _IosPageState();
}

class _IosPageState extends State<IosPage> {
  final ValueNotifier<double> _offset = ValueNotifier<double>(0);

  void _onScroll() {
    if (widget.controller.hasClients) _offset.value = widget.controller.offset;
  }

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_onScroll);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_onScroll);
    _offset.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final hPad = MediaQuery.sizeOf(context).width < 360 ? 16.0 : 20.0;
    final topPad = MediaQuery.paddingOf(context).top + GlassTopBar.height;

    Widget list = ListView(
      controller: widget.controller,
      physics: const BouncingScrollPhysics(
        parent: AlwaysScrollableScrollPhysics(),
      ),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(hPad, topPad, hPad, widget.bottomPadding),
      children: [
        Reveal(
          index: 0,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(4, 4, 4, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  widget.title,
                  style: AppText.displayFont(fontSize: 34, letterSpacing: -1.1),
                ),
                if (widget.subtitle != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    widget.subtitle!,
                    style: const TextStyle(
                      fontSize: 14,
                      color: AppColors.textMuted,
                      height: 1.45,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        for (var i = 0; i < widget.children.length; i++)
          Reveal(index: i + 1 > 9 ? 9 : i + 1, child: widget.children[i]),
      ],
    );

    if (widget.onRefresh != null) {
      list = RefreshIndicator(
        edgeOffset: topPad,
        color: AppColors.secondaryAccent,
        backgroundColor: AppColors.inputSurface,
        onRefresh: widget.onRefresh!,
        child: list,
      );
    }

    return Scaffold(
      backgroundColor: AppColors.background,
      body: Stack(
        children: [
          const Positioned.fill(child: AmbientGlow()),
          Positioned.fill(
            child: widget.loading
                ? const Center(child: CupertinoActivityIndicator(radius: 14))
                : Column(
                    children: [
                      Expanded(
                        child: Align(
                          alignment: Alignment.topCenter,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(maxWidth: widget.maxWidth),
                            child: list,
                          ),
                        ),
                      ),
                      if (widget.bottom != null) widget.bottom!,
                    ],
                  ),
          ),
          GlassTopBar(
            title: widget.title,
            offset: _offset,
            onBack: widget.onBack,
            trailing: widget.trailing,
          ),
        ],
      ),
    );
  }
}