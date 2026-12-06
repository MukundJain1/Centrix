import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/theme/colors.dart';
import '../app_settings.dart';

/// Asks once on first notification setup whether rupee amounts should be
/// masked on lock-screen notifications, with an interactive live preview.
Future<void> askNotificationPrivacyIfNeeded(BuildContext context) async {
  final settings = AppSettings.instance;
  if (settings.notificationPrivacyAsked || !context.mounted) return;

  final hideAmounts = await showModalBottomSheet<bool>(
    context: context,
    backgroundColor: Colors.transparent,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (ctx) => const _PrivacySetupSheet(),
  );

  settings.setHideNotificationAmounts(hideAmounts ?? true);
}

class _PrivacySetupSheet extends StatefulWidget {
  const _PrivacySetupSheet();

  @override
  State<_PrivacySetupSheet> createState() => _PrivacySetupSheetState();
}

class _PrivacySetupSheetState extends State<_PrivacySetupSheet> {
  bool _hidePreview = true;

  @override
  Widget build(BuildContext context) {
    return LiquidGlassBox(
      borderRadius: 32,
      color: const Color(0xF0161820),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.sheetHandle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: AppColors.mintCardGradient,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(
                      Icons.lock_person_outlined,
                      color: AppColors.textOnPastel,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'LOCK-SCREEN PRIVACY',
                          style: TextStyle(
                            color: AppColors.primaryAccent,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 1.1,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Hide amounts on lock screen?',
                          style: AppText.displayFont(fontSize: 18.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Live Lock-Screen Notification Banner Preview
              AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.inputSurface,
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: (_hidePreview
                            ? AppColors.primaryAccent
                            : AppColors.secondaryAccent)
                        .withValues(alpha: 0.4),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: AppColors.secondaryAccent,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Icon(
                            Icons.account_balance_wallet_rounded,
                            size: 13,
                            color: AppColors.textOnPastel,
                          ),
                        ),
                        const SizedBox(width: 8),
                        const Text(
                          'Spendly',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 10.5,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                          ),
                        ),
                        const Spacer(),
                        const Text(
                          'now',
                          style: TextStyle(
                            color: AppColors.textMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    AnimatedSwitcher(
                      duration: const Duration(milliseconds: 200),
                      child: Align(
                        key: ValueKey(_hidePreview),
                        alignment: Alignment.centerLeft,
                        child: Text(
                          _hidePreview
                              ? 'Caught that Swiggy order 🍕 · Food'
                              : 'Logged ₹240 at Swiggy · ₹760 left today',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 13.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _previewTogglePill(
                      label: 'Masked',
                      selected: _hidePreview,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _hidePreview = true);
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _previewTogglePill(
                      label: 'Show ₹',
                      selected: !_hidePreview,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        setState(() => _hidePreview = false);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              SizedBox(
                height: 52,
                child: ElevatedButton(
                  onPressed: () => Navigator.pop(context, _hidePreview),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.secondaryAccent,
                    foregroundColor: AppColors.textOnPastel,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                  ),
                  child: Text(
                    _hidePreview
                        ? 'Keep Amounts Hidden (Recommended)'
                        : 'Show Exact Rupee Amounts',
                    style: const TextStyle(
                      fontSize: 14.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewTogglePill({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryAccent : AppColors.inputSurface,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Center(
          child: Text(
            label,
            style: TextStyle(
              color: selected ? AppColors.textOnPastel : AppColors.textMuted,
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
