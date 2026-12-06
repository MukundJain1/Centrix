import 'package:flutter/material.dart';
import 'package:pinput/pinput.dart';

import '../../../core/theme/colors.dart';

class AuthPinput extends StatelessWidget {
  const AuthPinput({
    super.key,
    required this.controller,
    required this.length,
    this.enabled = true,
    this.obscure = false,
    this.maxBoxWidth = 60,
    this.onChanged,
    this.onCompleted,
  });

  final TextEditingController controller;
  final int length;
  final bool enabled;
  final bool obscure;
  final double maxBoxWidth;
  final ValueChanged<String>? onChanged;
  final ValueChanged<String>? onCompleted;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const minGap = 8.0;
        final available =
            constraints.maxWidth.isFinite ? constraints.maxWidth : 300.0;

        final boxWidth = ((available - minGap * (length - 1)) / length)
            .clamp(36.0, maxBoxWidth)
            .toDouble();
        final boxHeight = (boxWidth * 1.1).clamp(46.0, 58.0).toDouble();

        final base = PinTheme(
          width: boxWidth,
          height: boxHeight,
          textStyle: AppText.displayFont(
            fontSize: boxWidth < 44 ? 20 : 24,
            tabular: true,
          ),
          decoration: BoxDecoration(
            color: AppColors.background.withValues(alpha: 0.72),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.hairline),
          ),
        );

        return SizedBox(
          width: available,
          child: Pinput(
            controller: controller,
            length: length,
            enabled: enabled,
            obscureText: obscure,
            obscuringWidget: const Text(
              '●',
              style: TextStyle(color: AppColors.secondaryAccent, fontSize: 18),
            ),
            keyboardType: TextInputType.number,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            defaultPinTheme: base,
            focusedPinTheme: base.copyWith(
              decoration: base.decoration!.copyWith(
                border: Border.all(color: AppColors.secondaryAccent, width: 1.6),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.secondaryAccent.withValues(alpha: 0.18),
                    blurRadius: 10,
                  ),
                ],
              ),
            ),
            submittedPinTheme: base,
            onChanged: onChanged,
            onCompleted: onCompleted,
          ),
        );
      },
    );
  }
}
