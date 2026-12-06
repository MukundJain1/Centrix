import 'package:shared_preferences/shared_preferences.dart';

import 'country.dart';

/// Convenience & biometric unlock storage on the phone.
class AuthStorage {
  AuthStorage._();

  static const _countryKey = 'auth_country_iso';
  static const _phoneKey = 'auth_last_phone';
  static const _bioPinKey = 'auth_biometric_pin';

  static Future<void> saveCountry(Country country) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_countryKey, country.iso);
    } catch (_) {}
  }

  static Future<Country> loadCountry() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return Country.byIso(prefs.getString(_countryKey)) ?? Country.india;
    } catch (_) {
      return Country.india;
    }
  }

  static Future<void> saveLastPhone(String phone) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_phoneKey, phone);
    } catch (_) {}
  }

  static Future<String?> loadLastPhone() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_phoneKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> saveBiometricPin(String pin) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_bioPinKey, pin);
    } catch (_) {}
  }

  static Future<String?> loadBiometricPin() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getString(_bioPinKey);
    } catch (_) {
      return null;
    }
  }

  static Future<void> clearBiometricPin() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_bioPinKey);
    } catch (_) {}
  }
}
