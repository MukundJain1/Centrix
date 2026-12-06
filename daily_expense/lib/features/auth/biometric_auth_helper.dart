import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Handles hardware fingerprint / Face ID availability, user opt-in state,
/// and biometric prompt verification for quick sign-in without typing the PIN.
class BiometricAuthHelper {
  BiometricAuthHelper._();

  static final BiometricAuthHelper instance = BiometricAuthHelper._();

  static const _enabledKey = 'auth_biometric_enabled';
  static const _promptedOnceKey = 'auth_biometric_prompted_once';

  final LocalAuthentication _localAuth = LocalAuthentication();

  Future<bool> isDeviceSupported() async {
    if (kIsWeb) return false;
    try {
      final supported = await _localAuth.isDeviceSupported();
      final canCheck = await _localAuth.canCheckBiometrics;
      if (!supported || !canCheck) return false;
      final enrolled = await _localAuth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<bool> isEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_enabledKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> setEnabled(bool enabled) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledKey, enabled);
    } catch (_) {}
  }

  Future<bool> wasPromptedOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(_promptedOnceKey) ?? false;
    } catch (_) {
      return false;
    }
  }

  Future<void> markPromptedOnce() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_promptedOnceKey, true);
    } catch (_) {}
  }

  /// Triggers the native fingerprint / biometric sheet on the device.
  /// Triggers the native fingerprint / biometric sheet on the device.
  Future<bool> authenticate({
    String reason = 'Verify your fingerprint to unlock your expense tracker',
  }) async {
    if (kIsWeb) return false;
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } on PlatformException {
      return false;
    } catch (_) {
      return false;
    }
  }
}
