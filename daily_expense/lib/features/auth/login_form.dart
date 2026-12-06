import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/app_snackbar.dart';
import 'auth_config.dart';
import 'auth_storage.dart';
import 'auth_validators.dart';
import 'biometric_auth_helper.dart';
import 'country.dart';
import 'data/auth_models.dart';
import 'data/auth_repository.dart';
import 'widgets/auth_button.dart';
import 'widgets/auth_error_text.dart';
import 'widgets/auth_label.dart';
import 'widgets/auth_phone_field.dart';
import 'widgets/auth_pin_label.dart';
import 'widgets/auth_pinput.dart';
import 'widgets/auth_scale.dart';
import 'widgets/shake_widget.dart';

class LoginForm extends StatefulWidget {
  const LoginForm({super.key, required this.onSuccess});

  final ValueChanged<MeModel> onSuccess;

  @override
  State<LoginForm> createState() => _LoginFormState();
}

class _LoginFormState extends State<LoginForm> {
  final _phoneCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _shakeKey = GlobalKey<ShakeWidgetState>();

  Country _country = Country.india;
  bool _showPin = false;
  bool _loading = false;
  String? _error;

  bool _bioSupported = false;
  bool _bioEnabled = false;
  String? _savedBioPin;

  @override
  void initState() {
    super.initState();
    _initRememberedAndBiometrics();
  }

  @override
  void dispose() {
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _initRememberedAndBiometrics() async {
    final country = await AuthStorage.loadCountry();
    final phone = await AuthStorage.loadLastPhone();
    final bioSupported = await BiometricAuthHelper.instance.isDeviceSupported();
    final bioEnabled = await BiometricAuthHelper.instance.isEnabled();
    final bioPin = await AuthStorage.loadBiometricPin();

    if (!mounted) return;
    setState(() {
      _country = country;
      if (phone != null && _phoneCtrl.text.isEmpty) _phoneCtrl.text = phone;
      _bioSupported = bioSupported;
      _bioEnabled = bioEnabled;
      _savedBioPin = bioPin;
    });

    // Automatically prompt fingerprint if user opted in and has a saved account
    if (bioSupported &&
        bioEnabled &&
        bioPin != null &&
        bioPin.length == AuthConfig.pinLength &&
        phone != null &&
        phone.isNotEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 260));
      if (mounted) {
        _unlockWithBiometrics();
      }
    }
  }

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  Future<void> _unlockWithBiometrics() async {
    if (_loading) return;
    final phone = _phoneCtrl.text.trim();
    final pin = _savedBioPin;
    if (phone.isEmpty || pin == null || pin.length != AuthConfig.pinLength) {
      AppSnackbar.info(
        context,
        'Sign in once with your PIN to link fingerprint login.',
      );
      return;
    }

    final verified = await BiometricAuthHelper.instance.authenticate(
      reason: 'Scan your fingerprint to sign in instantly',
    );
    if (!verified || !mounted) return;

    HapticFeedback.mediumImpact();
    await _performLogin(phone: phone, pin: pin, fromBiometric: true);
  }

  Future<void> _submit() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();

    final error = AuthValidators.phone(_phoneCtrl.text, _country) ??
        AuthValidators.pin(_pinCtrl.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }

    await _performLogin(
      phone: _phoneCtrl.text.trim(),
      pin: _pinCtrl.text,
      fromBiometric: false,
    );
  }

  Future<void> _performLogin({
    required String phone,
    required String pin,
    required bool fromBiometric,
  }) async {
    setState(() {
      _error = null;
      _loading = true;
    });

    try {
      final me = await AuthRepository.instance.login(_country, phone, pin);
      await AuthStorage.saveCountry(_country);
      await AuthStorage.saveLastPhone(phone);

      if (_bioEnabled) {
        await AuthStorage.saveBiometricPin(pin);
      } else if (!fromBiometric && _bioSupported && mounted) {
        final alreadyAsked =
            await BiometricAuthHelper.instance.wasPromptedOnce();
        if (!alreadyAsked && mounted) {
          await BiometricAuthHelper.instance.markPromptedOnce();
          await _askEnableBiometricsSheet(pin);
        }
      }

      if (!mounted) return;
      widget.onSuccess(me);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (fromBiometric && e.code == 'WRONG_PIN') {
        await AuthStorage.clearBiometricPin();
        await BiometricAuthHelper.instance.setEnabled(false);
        setState(() {
          _bioEnabled = false;
          _savedBioPin = null;
        });
      }
      _handleLoginError(e);
    } catch (_) {
      if (!mounted) return;
      AppSnackbar.error(context, 'Something went wrong. Please try again.');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _askEnableBiometricsSheet(String pin) async {
    final enable = await showModalBottomSheet<bool>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => LiquidGlassBox(
        borderRadius: 30,
        color: const Color(0xF0181A22),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(22, 12, 22, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 36,
                  height: 4,
                  decoration: BoxDecoration(
                    color: AppColors.sheetHandle,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                const SizedBox(height: 18),
                Container(
                  width: 56,
                  height: 56,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      colors: AppColors.mintCardGradient,
                    ),
                  ),
                  child: const Icon(
                    Icons.fingerprint_rounded,
                    color: AppColors.textOnPastel,
                    size: 30,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  'Enable Fingerprint Login?',
                  style: AppText.displayFont(fontSize: 20),
                ),
                const SizedBox(height: 6),
                const Text(
                  'Unlock your expense tracker next time with a single touch—no need to type your 4-digit PIN.',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 13,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 22),
                SizedBox(
                  width: double.infinity,
                  height: 52,
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.pop(ctx, true),
                    icon: const Icon(Icons.fingerprint_rounded, size: 20),
                    label: const Text(
                      'Enable Fingerprint Unlock',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppColors.secondaryAccent,
                      foregroundColor: AppColors.textOnPastel,
                      elevation: 0,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text(
                    'Maybe Later',
                    style: TextStyle(
                      color: AppColors.textMuted,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );

    if (enable == true) {
      final verified = await BiometricAuthHelper.instance.authenticate(
        reason: 'Confirm your fingerprint to enable quick unlock',
      );
      if (verified) {
        await BiometricAuthHelper.instance.setEnabled(true);
        await AuthStorage.saveBiometricPin(pin);
      }
    }
  }

  Future<void> _toggleBiometricSetting(bool next) async {
    HapticFeedback.selectionClick();
    if (!next) {
      await BiometricAuthHelper.instance.setEnabled(false);
      await AuthStorage.clearBiometricPin();
      if (!mounted) return;
      setState(() {
        _bioEnabled = false;
        _savedBioPin = null;
      });
      return;
    }

    final currentPin = _pinCtrl.text.trim();
    if (currentPin.length != AuthConfig.pinLength) {
      AppSnackbar.info(
        context,
        'Enter your ${AuthConfig.pinLength}-digit PIN first, then tap Unlock to link fingerprint.',
      );
      setState(() => _bioEnabled = true);
      return;
    }

    final ok = await BiometricAuthHelper.instance.authenticate(
      reason: 'Verify fingerprint to enable quick unlock',
    );
    if (!ok || !mounted) return;
    await BiometricAuthHelper.instance.setEnabled(true);
    await AuthStorage.saveBiometricPin(currentPin);
    setState(() {
      _bioEnabled = true;
      _savedBioPin = currentPin;
    });
  }

  void _handleLoginError(ApiException e) {
    switch (e.code) {
      case 'WRONG_PIN':
        final left = e.attemptsLeft;
        AppSnackbar.error(
          context,
          left == null
              ? 'Wrong PIN. Please try again.'
              : left == 1
                  ? 'Wrong PIN. 1 attempt left.'
                  : 'Wrong PIN. $left attempts left.',
          icon: Icons.lock_outline_rounded,
        );
        HapticFeedback.heavyImpact();
        _shakeKey.currentState?.shake();
        _pinCtrl.clear();
      case 'PIN_LOCKED':
        AppSnackbar.warning(context, e.message, icon: Icons.lock_clock_rounded);
        HapticFeedback.heavyImpact();
        _pinCtrl.clear();
      case 'NETWORK':
        AppSnackbar.error(context, e.message, icon: Icons.wifi_off_rounded);
      case 'INVALID_PHONE' || 'VALIDATION_ERROR':
        setState(() => _error = e.message);
      default:
        AppSnackbar.error(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sc = AuthScale.of(context);
    final canInstantFingerprint = _bioSupported &&
        _bioEnabled &&
        _savedBioPin != null &&
        _savedBioPin!.length == AuthConfig.pinLength &&
        _phoneCtrl.text.trim().isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AuthLabel('Mobile number'),
        const SizedBox(height: 8),
        AuthPhoneField(
          controller: _phoneCtrl,
          country: _country,
          onCountryChanged: (c) {
            if (mounted) setState(() => _country = c);
          },
          enabled: !_loading,
          onChanged: (_) => _clearError(),
        ),
        SizedBox(height: sc.gap(18)),
        AuthPinLabel(
          label: '${AuthConfig.pinLength}-digit PIN',
          visible: _showPin,
          onToggle: () => setState(() => _showPin = !_showPin),
        ),
        const SizedBox(height: 8),
        ShakeWidget(
          key: _shakeKey,
          child: AuthPinput(
            controller: _pinCtrl,
            length: AuthConfig.pinLength,
            enabled: !_loading,
            obscure: !_showPin,
            onChanged: (_) => _clearError(),
            onCompleted: (_) {
              if (AuthValidators.phone(_phoneCtrl.text, _country) == null) {
                _submit();
              }
            },
          ),
        ),
        AuthErrorText(message: _error),
        SizedBox(height: sc.gap(22)),
        AuthButton(label: 'Unlock', loading: _loading, onPressed: _submit),

        // 1-Tap Fingerprint Unlock Button (when linked) or Opt-in Switch
        if (_bioSupported) ...[
          SizedBox(height: sc.gap(14)),
          if (canInstantFingerprint)
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: _loading ? null : _unlockWithBiometrics,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: AppColors.mintCardGradient,
                  ),
                ),
                child: const Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      Icons.fingerprint_rounded,
                      color: AppColors.textOnPastel,
                      size: 22,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'Unlock with Fingerprint',
                      style: TextStyle(
                        color: AppColors.textOnPastel,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(
                color: AppColors.background.withValues(alpha: 0.65),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.hairline),
              ),
              child: Row(
                children: [
                  const Icon(
                    Icons.fingerprint_rounded,
                    color: AppColors.primaryAccent,
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Enable fingerprint unlock',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  CupertinoSwitch(
                    value: _bioEnabled,
                    activeTrackColor: AppColors.primaryAccent,
                    onChanged: _loading ? null : _toggleBiometricSetting,
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }
}
