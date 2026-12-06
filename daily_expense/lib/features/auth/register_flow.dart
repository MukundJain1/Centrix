import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/cupertino.dart' show CupertinoSwitch;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/network/api_exception.dart';
import '../../core/theme/colors.dart';
import 'auth_config.dart';
import 'auth_storage.dart';
import 'auth_validators.dart';
import 'biometric_auth_helper.dart';
import 'country.dart';
import 'data/auth_models.dart';
import 'data/auth_repository.dart';
import 'widgets/auth_3d_snackbar.dart';
import 'widgets/auth_button.dart';
import 'widgets/auth_error_text.dart';
import 'widgets/auth_label.dart';
import 'widgets/auth_phone_field.dart';
import 'widgets/auth_pin_label.dart';
import 'widgets/auth_pinput.dart';
import 'widgets/auth_scale.dart';
import 'widgets/otp_verification.dart';

enum RegisterStep { phone, otp, setPin }

class RegisterFlowController {
  bool Function()? _handler;
  bool goBack() => _handler?.call() ?? false;
}

class RegisterFlow extends StatefulWidget {
  const RegisterFlow({
    super.key,
    required this.controller,
    required this.onStepChanged,
    required this.onRegistered,
    this.onSwitchToLogin,
  });

  final RegisterFlowController controller;
  final ValueChanged<RegisterStep> onStepChanged;
  final ValueChanged<MeModel> onRegistered;
  final VoidCallback? onSwitchToLogin;

  @override
  State<RegisterFlow> createState() => _RegisterFlowState();
}

class _RegisterFlowState extends State<RegisterFlow> {
  final _auth = AuthRepository.instance;

  final _phoneCtrl = TextEditingController();
  final _pinCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();

  Country _country = Country.india;
  RegisterStep _step = RegisterStep.phone;
  bool _showPin = false;
  bool _loading = false;
  bool _exchangingToken = false;
  String? _error;

  bool _bioSupported = false;
  bool _enableFingerprint = true;

  String? _registrationToken;
  String? _verificationId;
  int? _resendToken;

  @override
  void initState() {
    super.initState();
    widget.controller._handler = _goBack;
    BiometricAuthHelper.instance.isDeviceSupported().then((ok) {
      if (mounted) setState(() => _bioSupported = ok);
    });
  }

  @override
  void dispose() {
    if (widget.controller._handler == _goBack) {
      widget.controller._handler = null;
    }
    _phoneCtrl.dispose();
    _pinCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  void _clearError() {
    if (_error != null) setState(() => _error = null);
  }

  void _goTo(RegisterStep step) {
    setState(() {
      _step = step;
      _error = null;
      _loading = false;
    });
    widget.onStepChanged(step);
  }

  Future<void> _handlePhoneExists(String message) async {
    showAuth3dSnackBar(
      context,
      message: message,
      isError: true,
      icon: Icons.person_search_rounded,
    );
    await AuthStorage.saveCountry(_country);
    await AuthStorage.saveLastPhone(_phoneCtrl.text.trim());
    if (!mounted) return;
    widget.onSwitchToLogin?.call();
  }

  void _showApiError(ApiException e) {
    final serverTrouble =
        e.isNetwork || e.code == 'UNKNOWN' || (e.statusCode ?? 0) >= 500;
    if (serverTrouble) {
      showAuth3dSnackBar(
        context,
        message: e.message,
        isError: true,
        icon: e.isNetwork ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
      );
    } else {
      setState(() => _error = e.message);
      showAuth3dSnackBar(
        context,
        message: e.message,
        isError: true,
      );
    }
  }

  bool _goBack() {
    if (_step == RegisterStep.phone) return false;
    if (_loading || _exchangingToken) return true;

    if (_step == RegisterStep.setPin) {
      _registrationToken = null;
      _pinCtrl.clear();
      _confirmCtrl.clear();
      _showPin = false;
    }
    _goTo(RegisterStep.phone);
    return true;
  }

  Future<String?> _requestFirebaseOtp({required bool isResend}) async {
    final phone = _phoneCtrl.text.trim();
    final phoneE164 = '${_country.dialCode}$phone';
    final completer = Completer<String?>();

    try {
      await FirebaseAuth.instance.verifyPhoneNumber(
        phoneNumber: phoneE164,
        forceResendingToken: isResend ? _resendToken : null,
        verificationCompleted: (PhoneAuthCredential credential) async {
          if (!completer.isCompleted) completer.complete(null);
          await _exchangeFirebaseCredential(credential);
        },
        verificationFailed: (FirebaseAuthException e) {
          final msg = e.message ?? 'Could not send OTP. Please try again.';
          if (mounted) {
            setState(() => _loading = false);
            showAuth3dSnackBar(
              context,
              message: msg,
              isError: true,
              icon: Icons.sms_failed_rounded,
            );
          }
          if (!completer.isCompleted) completer.complete(msg);
        },
        codeSent: (String verificationId, int? resendToken) {
          _verificationId = verificationId;
          _resendToken = resendToken;
          if (mounted) {
            showAuth3dSnackBar(
              context,
              message: isResend
                  ? 'New OTP sent to ${_country.dialCode} $phone'
                  : 'OTP sent to ${_country.dialCode} $phone',
              isError: false,
              icon: Icons.mark_email_read_rounded,
            );
            if (!isResend) {
              _goTo(RegisterStep.otp);
            }
          }
          if (!completer.isCompleted) completer.complete(null);
        },
        codeAutoRetrievalTimeout: (String verificationId) {
          _verificationId = verificationId;
        },
      );
    } catch (_) {
      const msg = 'Could not start phone verification. Please try again.';
      if (mounted) {
        setState(() => _loading = false);
        showAuth3dSnackBar(context, message: msg, isError: true);
      }
      if (!completer.isCompleted) completer.complete(msg);
    }

    return completer.future;
  }

  Future<void> _sendOtp() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();

    final error = AuthValidators.phone(_phoneCtrl.text, _country);
    if (error != null) {
      setState(() => _error = error);
      return;
    }

    setState(() {
      _error = null;
      _loading = true;
    });

    final phone = _phoneCtrl.text.trim();

    try {
      await _auth.checkPhoneAvailable(_country, phone);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      if (e.code == 'PHONE_EXISTS') {
        await AuthStorage.saveCountry(_country);
        await AuthStorage.saveLastPhone(phone);
        if (!mounted) return;
        setState(() => _error = e.message);
        showAuth3dSnackBar(
          context,
          message: e.message,
          isError: true,
          icon: Icons.person_search_rounded,
        );
        return;
      }
      _showApiError(e);
      return;
    } catch (_) {
      if (!mounted) return;
      setState(() => _loading = false);
      showAuth3dSnackBar(
        context,
        message: 'Could not check number availability. Please try again.',
        isError: true,
      );
      return;
    }

    if (!mounted) return;
    await _requestFirebaseOtp(isResend: false);
  }

  Future<String?> _verifyOtp(String otp) async {
    final vId = _verificationId;
    if (vId == null) {
      const msg = 'Session expired. Please request a new code.';
      showAuth3dSnackBar(context, message: msg, isError: true);
      return msg;
    }

    try {
      final credential = PhoneAuthProvider.credential(
        verificationId: vId,
        smsCode: otp,
      );
      return await _exchangeFirebaseCredential(credential);
    } on FirebaseAuthException catch (e) {
      final msg = e.code == 'invalid-verification-code'
          ? 'That code is not right.'
          : (e.message ?? 'Could not verify the code. Please try again.');
      if (mounted) {
        showAuth3dSnackBar(
          context,
          message: msg,
          isError: true,
          icon: Icons.gpp_bad_rounded,
        );
      }
      return msg;
    } catch (_) {
      const msg = 'Could not verify the code. Please try again.';
      if (mounted) {
        showAuth3dSnackBar(context, message: msg, isError: true);
      }
      return msg;
    }
  }

  Future<String?> _exchangeFirebaseCredential(
    PhoneAuthCredential credential,
  ) async {
    if (_exchangingToken) return null;
    _exchangingToken = true;

    try {
      final userCred =
          await FirebaseAuth.instance.signInWithCredential(credential);
      final idToken = await userCred.user?.getIdToken();
      await FirebaseAuth.instance.signOut();

      if (idToken == null) {
        const msg = 'Could not verify phone token. Please try again.';
        if (mounted) {
          showAuth3dSnackBar(context, message: msg, isError: true);
        }
        return msg;
      }

      final token = await _auth.verifyFirebaseOtp(idToken, _country);
      if (!mounted || _step == RegisterStep.setPin) return null;

      showAuth3dSnackBar(
        context,
        message: 'Mobile number verified successfully!',
        isError: false,
        icon: Icons.verified_rounded,
      );
      _registrationToken = token;
      _goTo(RegisterStep.setPin);
      return null;
    } on ApiException catch (e) {
      if (!mounted) return e.message;
      if (e.code == 'PHONE_EXISTS') {
        await _handlePhoneExists(e.message);
        return null;
      }
      showAuth3dSnackBar(
        context,
        message: e.message,
        isError: true,
        icon: Icons.gpp_bad_rounded,
      );
      return e.message;
    } catch (_) {
      const msg = 'Could not verify the code. Please try again.';
      if (mounted) {
        showAuth3dSnackBar(context, message: msg, isError: true);
      }
      return msg;
    } finally {
      _exchangingToken = false;
    }
  }

  Future<String?> _resendOtp() {
    return _requestFirebaseOtp(isResend: true);
  }

  void _changeNumber() => _goTo(RegisterStep.phone);

  Future<void> _createAccount() async {
    if (_loading) return;
    FocusScope.of(context).unfocus();

    final error = AuthValidators.pin(_pinCtrl.text) ??
        AuthValidators.confirmPin(_pinCtrl.text, _confirmCtrl.text);
    if (error != null) {
      setState(() => _error = error);
      return;
    }

    final token = _registrationToken;
    if (token == null) {
      _goTo(RegisterStep.phone);
      showAuth3dSnackBar(
        context,
        message: 'Please verify your number again.',
        isError: true,
      );
      return;
    }

    setState(() {
      _error = null;
      _loading = true;
    });

    try {
      final pin = _pinCtrl.text;
      final me = await _auth.register(token, pin);
      await AuthStorage.saveCountry(_country);
      await AuthStorage.saveLastPhone(_phoneCtrl.text.trim());

      if (_bioSupported && _enableFingerprint) {
        final verified = await BiometricAuthHelper.instance.authenticate(
          reason: 'Verify your fingerprint for future quick unlock',
        );
        if (verified) {
          await BiometricAuthHelper.instance.setEnabled(true);
          await AuthStorage.saveBiometricPin(pin);
          await BiometricAuthHelper.instance.markPromptedOnce();
        }
      }

      if (!mounted) return;
      widget.onRegistered(me);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.code == 'INVALID_REGISTRATION') {
        _goTo(RegisterStep.phone);
        showAuth3dSnackBar(
          context,
          message: 'Please verify your number again.',
          isError: true,
        );
      } else if (e.code == 'PHONE_EXISTS') {
        await _handlePhoneExists(e.message);
      } else {
        _showApiError(e);
      }
    } catch (_) {
      if (!mounted) return;
      showAuth3dSnackBar(
        context,
        message: 'Something went wrong. Please try again.',
        isError: true,
      );
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 240),
      child: KeyedSubtree(
        key: ValueKey(_step),
        child: switch (_step) {
          RegisterStep.phone => _phoneStep(),
          RegisterStep.otp => _otpStep(),
          RegisterStep.setPin => _pinStep(),
        },
      ),
    );
  }

  Widget _phoneStep() {
    final sc = AuthScale.of(context);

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
          textInputAction: TextInputAction.done,
          onChanged: (_) => _clearError(),
          onSubmitted: (_) => _sendOtp(),
        ),
        const SizedBox(height: 10),
        const Text(
          'We will send a one-time code to verify this number.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 12),
        ),
        AuthErrorText(message: _error),
        SizedBox(height: sc.gap(24)),
        AuthButton(label: 'Send OTP', loading: _loading, onPressed: _sendOtp),
      ],
    );
  }

  Widget _otpStep() {
    return OtpVerification(
      dialCode: _country.dialCode,
      phone: _phoneCtrl.text.trim(),
      onVerify: _verifyOtp,
      onResend: _resendOtp,
      onChangeNumber: _changeNumber,
    );
  }

  Widget _pinStep() {
    final sc = AuthScale.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _verifiedChip(sc),
        SizedBox(height: sc.gap(20)),
        AuthPinLabel(
          label: 'Create a ${AuthConfig.pinLength}-digit PIN',
          visible: _showPin,
          onToggle: () => setState(() => _showPin = !_showPin),
        ),
        const SizedBox(height: 8),
        AuthPinput(
          controller: _pinCtrl,
          length: AuthConfig.pinLength,
          enabled: !_loading,
          obscure: !_showPin,
          onChanged: (_) => _clearError(),
        ),
        SizedBox(height: sc.gap(18)),
        const AuthLabel('Confirm PIN'),
        const SizedBox(height: 8),
        AuthPinput(
          controller: _confirmCtrl,
          length: AuthConfig.pinLength,
          enabled: !_loading,
          obscure: !_showPin,
          onChanged: (_) => _clearError(),
        ),
        if (_bioSupported) ...[
          SizedBox(height: sc.gap(16)),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: AppColors.background.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(14),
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
                    'Enable fingerprint login',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                CupertinoSwitch(
                  value: _enableFingerprint,
                  activeTrackColor: AppColors.primaryAccent,
                  onChanged: _loading
                      ? null
                      : (v) {
                          HapticFeedback.selectionClick();
                          setState(() => _enableFingerprint = v);
                        },
                ),
              ],
            ),
          ),
        ],
        AuthErrorText(message: _error),
        SizedBox(height: sc.gap(24)),
        AuthButton(
          label: 'Create Account',
          loading: _loading,
          onPressed: _createAccount,
        ),
      ],
    );
  }

  Widget _verifiedChip(AuthScale sc) {
    final phone = _phoneCtrl.text.trim();
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: 14,
        vertical: sc.size(11, min: 8),
      ),
      decoration: BoxDecoration(
        color: AppColors.primaryAccent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(14),
        border:
            Border.all(color: AppColors.primaryAccent.withValues(alpha: 0.45)),
      ),
      child: Row(
        children: [
          const Icon(
            Icons.verified_rounded,
            size: 18,
            color: AppColors.primaryAccent,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              '${_country.dialCode} $phone verified',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: AppColors.textPrimary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }
}