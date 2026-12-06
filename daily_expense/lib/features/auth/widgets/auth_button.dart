import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import 'auth_scale.dart';

class AuthButton extends StatelessWidget {
  const AuthButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.loading = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final sc = AuthScale.of(context);

    return SizedBox(
      height: sc.size(54, min: 46),
      child: ElevatedButton(
        onPressed: loading ? null : onPressed,
        style: ElevatedButton.styleFrom(
          elevation: 0,
          backgroundColor: AppColors.secondaryAccent,
          disabledBackgroundColor:
              AppColors.secondaryAccent.withValues(alpha: 0.38),
          foregroundColor: AppColors.textOnPastel,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        child: loading
            ? const CupertinoActivityIndicator(
                radius: 10,
                color: AppColors.textOnPastel,
              )
            : Text(
                label,
                style: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.1,
                ),
              ),
      ),
    );
  }
}
