import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../core/theme/colors.dart';
import '../dashboard/dashboard_screen.dart';
import '../onboarding/cycle_setup_screen.dart';
import '../onboarding/onboarding_screen.dart';
import '../settings/app_settings.dart';
import 'data/auth_models.dart';
import 'login_form.dart';
import 'register_flow.dart';
import 'widgets/auth_back_button.dart';
import 'widgets/auth_background.dart';
import 'widgets/auth_header.dart';
import 'widgets/auth_mode_toggle.dart';
import 'widgets/auth_scale.dart';

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _registerController = RegisterFlowController();

  bool _isLogin = true;
  RegisterStep _step = RegisterStep.phone;

  bool get _showBackArrow => !_isLogin && _step != RegisterStep.phone;

  void _setMode(bool login) {
    if (_isLogin == login) return;
    setState(() {
      _isLogin = login;
      _step = RegisterStep.phone;
    });
  }

  void _handleBack() {
    if (_registerController.goBack()) return;
    _setMode(true);
  }

  void _routeAfterAuth(MeModel me) {
    AppSettings.instance.setCurrency(me.currency);

    final Widget next;
    if (!me.baselineDone) {
      next = const OnboardingScreen();
    } else if (!me.cycleDone) {
      next = CycleSetupScreen(
        monthlySurplus: me.monthlySurplus ?? 0,
        currency: me.currency,
      );
    } else {
      next = DashboardScreen(dailyBudgetLimit: me.dailyLimit ?? 0);
    }

    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => next),
      (route) => false,
    );
  }

  String get _title {
    if (_isLogin) return 'Welcome back';
    switch (_step) {
      case RegisterStep.phone:
        return 'Create account';
      case RegisterStep.otp:
        return 'Verify number';
      case RegisterStep.setPin:
        return 'Set your PIN';
    }
  }

  String get _subtitle {
    if (_isLogin) return 'Unlock with fingerprint or your 4-digit PIN';
    switch (_step) {
      case RegisterStep.phone:
        return 'Enter your mobile number to get started';
      case RegisterStep.otp:
        return 'Enter the verification code sent to you';
      case RegisterStep.setPin:
        return 'Choose a secure PIN for your vault';
    }
  }

  @override
  Widget build(BuildContext context) {
    final sc = AuthScale.of(context);
    final showToggle = _isLogin || _step == RegisterStep.phone;

    final width = MediaQuery.sizeOf(context).width;
    final hPad = width < 360 ? 16.0 : 22.0;
    final contentWidth = math.min(420.0, width - hPad * 2);
    final backLeft = (width - contentWidth) / 2;
    final backTop = MediaQuery.paddingOf(context).top + 8;

    return PopScope(
      canPop: _isLogin,
      onPopInvokedWithResult: (didPop, result) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
        resizeToAvoidBottomInset: false,
        backgroundColor: AppColors.background,
        body: Stack(
          fit: StackFit.expand,
          children: [
            AuthBackground(
              contentAlignment: const Alignment(0, -0.22),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  AuthHeader(title: _title, subtitle: _subtitle),
                  SizedBox(height: sc.gap(26)),
                  if (showToggle) ...[
                    AuthModeToggle(isLogin: _isLogin, onChanged: _setMode),
                    SizedBox(height: sc.gap(20)),
                  ],
                  LiquidGlassBox(
                    borderRadius: 28,
                    padding: EdgeInsets.all(sc.size(22, min: 16)),
                    child: AnimatedSwitcher(
                      duration: const Duration(milliseconds: 240),
                      child: _isLogin
                          ? LoginForm(
                              key: const ValueKey('login'),
                              onSuccess: _routeAfterAuth,
                            )
                          : RegisterFlow(
                              key: const ValueKey('register'),
                              controller: _registerController,
                              onStepChanged: (s) => setState(() => _step = s),
                              onRegistered: _routeAfterAuth,
                              onSwitchToLogin: () => _setMode(true),
                            ),
                    ),
                  ),
                ],
              ),
            ),
            Positioned(
              top: backTop,
              left: backLeft,
              child: AnimatedOpacity(
                opacity: _showBackArrow ? 1 : 0,
                duration: const Duration(milliseconds: 200),
                child: IgnorePointer(
                  ignoring: !_showBackArrow,
                  child: AuthBackButton(onPressed: _handleBack),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
