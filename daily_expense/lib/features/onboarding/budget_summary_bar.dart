// lib/features/budget/widgets/budget_summary_bar.dart

import 'package:flutter/material.dart';

import '../../../core/theme/colors.dart';
import '../../../core/utils/currency_format.dart';
import '../../../core/widgets/ios_kit.dart';

/// Floating bottom card: live Daily budget + Monthly surplus and the
/// primary save button. Numbers count smoothly as the user types.
class BudgetSummaryBar extends StatelessWidget {
  const BudgetSummaryBar({
    super.key,
    required this.dailyBudget,
    required this.surplus,
    required this.currency,
    required this.onSave,
    this.message,
    this.showButton = true,
    this.loading = false,
    this.buttonLabel = 'Save & continue',
  });

  final double dailyBudget;
  final double surplus;
  final String currency;
  final VoidCallback onSave;

  /// Hint shown under the numbers (e.g. expenses higher than income).
  final String? message;

  /// Hide the button while the keyboard is open to leave room for the form.
  final bool showButton;
  final bool loading;
  final String buttonLabel;

  @override
  Widget build(BuildContext context) {
    final negative = surplus < 0;
    final surplusColor = negative ? AppColors.danger : AppColors.success;

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 12),
        child: Center(
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: FloatingCard(
              float: false,
              maxTilt: 0,
              radius: 30,
              tint: negative ? AppColors.danger : AppColors.primaryAccent,
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: const [
                                Icon(
                                  Icons.today_rounded,
                                  size: 14,
                                  color: AppColors.textMuted,
                                ),
                                SizedBox(width: 5),
                                Text(
                                  'Daily budget',
                                  style: TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            _AnimatedMoney(
                              value: dailyBudget,
                              currency: currency,
                              style: AppText.displayFont(
                                fontSize: 34,
                                letterSpacing: -1.2,
                                tabular: true,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          const Text(
                            'Monthly surplus',
                            style: TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                          const SizedBox(height: 6),
                          AnimatedContainer(
                            duration: const Duration(milliseconds: 250),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: surplusColor.withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  negative
                                      ? Icons.south_east_rounded
                                      : Icons.north_east_rounded,
                                  size: 14,
                                  color: surplusColor,
                                ),
                                const SizedBox(width: 4),
                                _AnimatedMoney(
                                  value: surplus,
                                  currency: currency,
                                  style: AppText.displayFont(
                                    fontSize: 16,
                                    letterSpacing: -0.3,
                                    color: surplusColor,
                                    tabular: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: message == null
                        ? const SizedBox(width: double.infinity)
                        : Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 12,
                                vertical: 9,
                              ),
                              decoration: BoxDecoration(
                                color: AppColors.danger.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color:
                                      AppColors.danger.withValues(alpha: 0.28),
                                ),
                              ),
                              child: Row(
                                children: [
                                  const Icon(
                                    Icons.info_outline_rounded,
                                    size: 16,
                                    color: AppColors.danger,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      message!,
                                      style: const TextStyle(
                                        color: AppColors.danger,
                                        fontSize: 12.5,
                                        fontWeight: FontWeight.w500,
                                        height: 1.3,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                  ),
                  AnimatedSize(
                    duration: const Duration(milliseconds: 220),
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.topCenter,
                    child: showButton
                        ? Padding(
                            padding: const EdgeInsets.only(top: 16),
                            child: PrimaryActionButton(
                              label: buttonLabel,
                              loading: loading,
                              onTap: onSave,
                              height: 54,
                            ),
                          )
                        : const SizedBox(width: double.infinity),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Counts smoothly from the old value to the new one, and shrinks to fit
/// when the number is very large.
class _AnimatedMoney extends StatelessWidget {
  const _AnimatedMoney({
    required this.value,
    required this.currency,
    required this.style,
  });

  final double value;
  final String currency;
  final TextStyle style;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween<double>(end: value),
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) {
        return FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            CurrencyFormat.format(v, currency),
            maxLines: 1,
            style: style,
          ),
        );
      },
    );
  }
}