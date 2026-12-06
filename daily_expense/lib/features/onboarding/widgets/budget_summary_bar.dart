import 'dart:ui';

import 'package:flutter/cupertino.dart' show CupertinoActivityIndicator;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/colors.dart';
import '../../../core/utils/currency_format.dart';

class BudgetSummaryBar extends StatefulWidget {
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
  final String? message;
  final bool showButton;
  final bool loading;
  final String buttonLabel;

  @override
  State<BudgetSummaryBar> createState() => _BudgetSummaryBarState();
}

class _BudgetSummaryBarState extends State<BudgetSummaryBar> {
  bool _ctaDown = false;

  @override
  Widget build(BuildContext context) {
    final isNegative = widget.surplus < 0;
    final surplusColor =
        isNegative ? AppColors.danger : AppColors.primaryAccent;

    return ClipRRect(
      borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 28, sigmaY: 28),
        child: Container(
          width: double.infinity,
          decoration: BoxDecoration(
            color: const Color(0xED15171F),
            borderRadius:
                const BorderRadius.vertical(top: Radius.circular(28)),
            border: const Border(
              top: BorderSide(color: AppColors.glassBorder, width: 1),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.48),
                blurRadius: 26,
                offset: const Offset(0, -8),
              ),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 16),
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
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
                                  children: [
                                    Container(
                                      width: 8,
                                      height: 8,
                                      decoration: BoxDecoration(
                                        color: isNegative
                                            ? AppColors.danger
                                            : AppColors.secondaryAccent,
                                        shape: BoxShape.circle,
                                        boxShadow: [
                                          BoxShadow(
                                            color: (isNegative
                                                    ? AppColors.danger
                                                    : AppColors.secondaryAccent)
                                                .withValues(alpha: 0.55),
                                            blurRadius: 6,
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    const Text(
                                      'DAILY BUDGET',
                                      style: TextStyle(
                                        color: AppColors.textMuted,
                                        fontSize: 10.5,
                                        fontWeight: FontWeight.w800,
                                        letterSpacing: 1.0,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 3),
                                _AnimatedMoney(
                                  value: widget.dailyBudget,
                                  currency: widget.currency,
                                  style: AppText.displayFont(
                                    fontSize: 30,
                                    color: isNegative
                                        ? AppColors.danger
                                        : AppColors.textPrimary,
                                    letterSpacing: -0.8,
                                    tabular: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 13,
                              vertical: 8,
                            ),
                            decoration: BoxDecoration(
                              gradient: const LinearGradient(
                                begin: Alignment.topLeft,
                                end: Alignment.bottomRight,
                                colors: [
                                  Color(0xFF21242E),
                                  Color(0xFF171920),
                                ],
                              ),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: AppColors.hairline),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                const Text(
                                  'Monthly surplus',
                                  style: TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                _AnimatedMoney(
                                  value: widget.surplus,
                                  currency: widget.currency,
                                  style: AppText.displayFont(
                                    fontSize: 16,
                                    color: surplusColor,
                                    letterSpacing: -0.3,
                                    tabular: true,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        alignment: Alignment.topCenter,
                        child: widget.message == null
                            ? const SizedBox(width: double.infinity)
                            : Padding(
                                padding: const EdgeInsets.only(top: 10),
                                child: Row(
                                  children: [
                                    const Icon(
                                      Icons.error_outline_rounded,
                                      size: 15,
                                      color: AppColors.danger,
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        widget.message!,
                                        style: const TextStyle(
                                          color: AppColors.danger,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                      ),
                      AnimatedSize(
                        duration: const Duration(milliseconds: 200),
                        alignment: Alignment.topCenter,
                        child: widget.showButton
                            ? Padding(
                                padding: const EdgeInsets.only(top: 14),
                                child: GestureDetector(
                                  onTapDown: (_) {
                                    if (!widget.loading) {
                                      setState(() => _ctaDown = true);
                                    }
                                  },
                                  onTapUp: (_) =>
                                      setState(() => _ctaDown = false),
                                  onTapCancel: () =>
                                      setState(() => _ctaDown = false),
                                  onTap: widget.loading
                                      ? null
                                      : () {
                                          HapticFeedback.mediumImpact();
                                          widget.onSave();
                                        },
                                  child: AnimatedScale(
                                    scale: _ctaDown ? 0.97 : 1.0,
                                    duration: const Duration(milliseconds: 120),
                                    curve: Curves.easeOutCubic,
                                    child: Container(
                                      height: 52,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(16),
                                        gradient: LinearGradient(
                                          begin: Alignment.topLeft,
                                          end: Alignment.bottomRight,
                                          colors: [
                                            AppColors.secondaryAccent,
                                            Color.lerp(
                                              AppColors.secondaryAccent,
                                              Colors.black,
                                              0.12,
                                            )!,
                                          ],
                                        ),
                                        boxShadow: [
                                          BoxShadow(
                                            color: AppColors.secondaryAccent
                                                .withValues(alpha: 0.28),
                                            blurRadius: 20,
                                            offset: const Offset(0, 8),
                                          ),
                                        ],
                                      ),
                                      child: widget.loading
                                          ? const CupertinoActivityIndicator(
                                              radius: 10,
                                              color: AppColors.textOnPastel,
                                            )
                                          : Row(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Text(
                                                  widget.buttonLabel,
                                                  style: const TextStyle(
                                                    color: AppColors.textOnPastel,
                                                    fontSize: 15.5,
                                                    fontWeight: FontWeight.w800,
                                                    letterSpacing: -0.2,
                                                  ),
                                                ),
                                                const SizedBox(width: 6),
                                                const Icon(
                                                  Icons.arrow_forward_rounded,
                                                  size: 18,
                                                  color: AppColors.textOnPastel,
                                                ),
                                              ],
                                            ),
                                    ),
                                  ),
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
        ),
      ),
    );
  }
}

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
      duration: const Duration(milliseconds: 260),
      curve: Curves.easeOutCubic,
      builder: (context, v, _) {
        return FittedBox(
          fit: BoxFit.scaleDown,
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
