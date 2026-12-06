import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/colors.dart';
import 'auth_scale.dart';

class AuthModeToggle extends StatelessWidget {
  const AuthModeToggle({
    super.key,
    required this.isLogin,
    required this.onChanged,
  });

  final bool isLogin;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final sc = AuthScale.of(context);
    final vPad = sc.size(11, min: 8);

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: AppColors.inputSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppColors.hairline),
      ),
      child: Row(
        children: [
          _tab('Sign In', isLogin, vPad, () {
            HapticFeedback.selectionClick();
            onChanged(true);
          }),
          _tab('Register', !isLogin, vPad, () {
            HapticFeedback.selectionClick();
            onChanged(false);
          }),
        ],
      ),
    );
  }

  Widget _tab(String text, bool selected, double vPad, VoidCallback onTap) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
          padding: EdgeInsets.symmetric(vertical: vPad),
          decoration: BoxDecoration(
            color: selected ? AppColors.secondaryAccent : Colors.transparent,
            borderRadius: BorderRadius.circular(14),
            boxShadow: [
              if (selected)
                BoxShadow(
                  color: AppColors.secondaryAccent.withValues(alpha: 0.22),
                  blurRadius: 12,
                  offset: const Offset(0, 4),
                ),
            ],
          ),
          child: Center(
            child: Text(
              text,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                color: selected ? AppColors.textOnPastel : AppColors.textMuted,
              ),
            ),
          ),
        ),
      ),
    );
  }
}
