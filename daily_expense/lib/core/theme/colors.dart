import 'dart:ui';
import 'package:flutter/material.dart';

class AppRadius {
  static const double card = 22;
  static const double control = 14;
  static const double chip = 10;
}

class AppColors {
  // Obsidian Warm-Charcoal Canvas & Glass Layers
  static const Color background = Color(0xFF101115);
  static const Color inputSurface = Color(0xFF1A1C23);
  static const Color elevatedSurface = Color(0xFF242731);
  static const Color glassFill = Color(0xCC1B1D24);
  static const Color hairline = Color(0x16FFFFFF);
  static const Color glassBorder = Color(0x26FFFFFF);

  // Neo-Bank Pastel Gradient Accents (High Trust + Editorial Contrast)
  static const Color primaryAccent = Color(0xFFBCE8E4); // Soft Glacier Mint
  static const Color accentSoft = Color(0x26BCE8E4);
  static const Color secondaryAccent = Color(0xFFE7F58D); // Luminous Volt Cream
  static const Color tertiaryAccent = Color(0xFFCBBEE9); // Soft Iris Mist
  static const Color violetGlow = Color(0xFFCBBEE9);

  // Gradient Stops for 3D Floating Cards
  static const List<Color> mintCardGradient = [
    Color(0xFFD5F0ED),
    Color(0xFFAADCD7),
  ];
  static const List<Color> voltCardGradient = [
    Color(0xFFF1FA9C),
    Color(0xFFDCEB6E),
  ];
  static const List<Color> lavenderCardGradient = [
    Color(0xFFE2DAF4),
    Color(0xFFC2B3E5),
  ];

  // Semantic Status Colors
  static const Color success = Color(0xFF4ADE80);
  static const Color warning = Color(0xFFFACC15);
  static const Color danger = Color(0xFFFF5A5F);

  // Typography
  static const Color textPrimary = Color(0xFFF7F8FA);
  static const Color textSecondary = Color(0xFF9196A4);
  static const Color textMuted = Color(0xFF9196A4);
  static const Color textTertiary = Color(0x669196A4);
  static const Color textOnPastel = Color(0xFF111318);
  static const Color textOnAccent = Color(0xFF111318);
  static const Color sheetHandle = Color(0x3DFFFFFF);
}

class AppText {
  static TextStyle displayFont({
    double fontSize = 28,
    FontWeight fontWeight = FontWeight.w700,
    Color color = AppColors.textPrimary,
    double letterSpacing = -0.6,
    double? height,
    bool tabular = false,
  }) {
    return TextStyle(
      fontFamily: 'sans-serif-medium',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: letterSpacing,
      height: height,
      fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
    );
  }

  static TextStyle label({
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w500,
    Color color = AppColors.textMuted,
  }) {
    return TextStyle(
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color,
      letterSpacing: -0.1,
    );
  }
}

/// Reusable Liquid Glass container with translucent backdrop blur,
/// subtle 1px specular rim, and soft ambient elevation.
class LiquidGlassBox extends StatelessWidget {
  const LiquidGlassBox({
    super.key,
    required this.child,
    this.borderRadius = AppRadius.card,
    this.padding,
    this.margin,
    this.color = AppColors.glassFill,
    this.blurSigma = 18,
    this.showBorder = true,
  });

  final Widget child;
  final double borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final Color color;
  final double blurSigma;
  final bool showBorder;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(borderRadius);
    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.32),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: color,
              borderRadius: radius,
              border: showBorder
                  ? Border.all(color: AppColors.glassBorder, width: 1)
                  : null,
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}

/// Wraps each individual spend/income card so it floats with a subtle
/// 3D perspective tilt and depth scale as the user scrolls up and down.
class Scroll3dCard extends StatefulWidget {
  const Scroll3dCard({
    super.key,
    required this.child,
    this.scrollListenable,
  });

  final Widget child;
  final Listenable? scrollListenable;

  @override
  State<Scroll3dCard> createState() => _Scroll3dCardState();
}

class _Scroll3dCardState extends State<Scroll3dCard> {
  final GlobalKey _cardKey = GlobalKey();
  ScrollPosition? _scrollPosition;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final nextPosition = Scrollable.maybeOf(context)?.position;
    if (_scrollPosition != nextPosition) {
      _scrollPosition?.removeListener(_onScroll);
      _scrollPosition = nextPosition;
      _scrollPosition?.addListener(_onScroll);
    }
  }

  @override
  void dispose() {
    _scrollPosition?.removeListener(_onScroll);
    super.dispose();
  }

  void _onScroll() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    double tiltX = 0.0;
    double scale = 1.0;
    double opacity = 1.0;

    final renderObj = _cardKey.currentContext?.findRenderObject();
    if (renderObj is RenderBox && renderObj.hasSize) {
      final screenHeight = MediaQuery.sizeOf(context).height;
      final topY = renderObj.localToGlobal(Offset.zero).dy;
      final centerY = topY + renderObj.size.height * 0.5;
      // Normalized position from -1 (top edge) through 0 (center) to +1 (bottom edge)
      final normalized =
          ((centerY - screenHeight * 0.52) / (screenHeight * 0.52))
              .clamp(-1.15, 1.15);

      // Cards near the top or bottom edge gently pitch in 3D space and recede slightly
      tiltX = -normalized * 0.14;
      scale = (1.0 - (normalized.abs() * 0.045)).clamp(0.93, 1.0);
      opacity = (1.0 - (normalized.abs() * 0.14)).clamp(0.82, 1.0);
    }

    return Container(
      key: _cardKey,
      child: Transform(
        alignment: Alignment.center,
        transform: Matrix4.identity()
          ..setEntry(3, 2, 0.0014)
          ..rotateX(tiltX)
          ..scale(scale, scale),
        child: Opacity(
          opacity: opacity,
          child: widget.child,
        ),
      ),
    );
  }
}
