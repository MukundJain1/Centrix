import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import 'auth_scale.dart';

class AuthBackground extends StatelessWidget {
  const AuthBackground({
    super.key,
    required this.child,
    this.contentAlignment = Alignment.center,
  });

  final Widget child;
  final Alignment contentAlignment;

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final sc = AuthScale.of(context);
    final hPad = mq.size.width < 360 ? 16.0 : 22.0;
    final vPad = sc.gap(20);

    return Stack(
      fit: StackFit.expand,
      children: [
        const ColoredBox(color: AppColors.background),
        Positioned(
          top: -90,
          right: -70,
          child: _glow(300, AppColors.primaryAccent.withValues(alpha: 0.16)),
        ),
        Positioned(
          bottom: -110,
          left: -80,
          child: _glow(280, AppColors.tertiaryAccent.withValues(alpha: 0.12)),
        ),
        Padding(
          padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
          child: SafeArea(
            bottom: !sc.keyboardOpen,
            child: LayoutBuilder(
              builder: (context, constraints) {
                return SingleChildScrollView(
                  physics: const BouncingScrollPhysics(),
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding:
                      EdgeInsets.symmetric(horizontal: hPad, vertical: vPad),
                  child: ConstrainedBox(
                    constraints: BoxConstraints(
                      minHeight: math.max(0, constraints.maxHeight - vPad * 2),
                    ),
                    child: Align(
                      alignment: contentAlignment,
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 420),
                        child: child,
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      ],
    );
  }

  Widget _glow(double size, Color color) {
    return IgnorePointer(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(
            colors: [color, color.withValues(alpha: 0)],
          ),
        ),
      ),
    );
  }
}
