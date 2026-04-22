import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../main.dart';
import '../../utils/app_helpers.dart';

class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _emailFormKey = GlobalKey<FormState>();
  final _passwordFormKey = GlobalKey<FormState>();
  final _emailCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  final _newPassCtrl = TextEditingController();
  final _confirmPassCtrl = TextEditingController();

  bool _loading = false;
  bool _resending = false;
  bool _passVisible = false;

  // 0 = email, 1 = otp, 2 = new password, 3 = success
  int _step = 0;

  @override
  void dispose() {
    _emailCtrl.dispose();
    _otpCtrl.dispose();
    _newPassCtrl.dispose();
    _confirmPassCtrl.dispose();
    super.dispose();
  }

  // ── Step 0 → 1: Send recovery OTP ──────────────────────────
  Future<void> _sendOtp() async {
    if (!_emailFormKey.currentState!.validate()) return;
    setState(() => _loading = true);
    final email = _emailCtrl.text.trim();
    try {
      // Check if an account exists — RPC bypasses RLS.
      // If the RPC doesn't exist yet, skip the check and send anyway.
      try {
        final exists =
            await supabase.rpc('email_exists', params: {'check_email': email});
        if (exists != true) {
          if (!mounted) return;
          AppSnackBar.showInfo(
              context, 'No account found. Redirecting to Sign Up…');
          Navigator.of(context).pop({'goSignUp': true, 'email': email});
          return;
        }
      } catch (_) {
        // RPC not created yet — skip the new-user redirect
      }

      await supabase.auth.resetPasswordForEmail(email);
      if (mounted) {
        AppSnackBar.showSuccess(context, 'Recovery code sent to $email');
        setState(() => _step = 1);
      }
    } on AuthException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (e) {
      debugPrint('ForgotPassword._sendOtp error: $e');
      if (mounted) {
        AppSnackBar.showError(
            context, 'Could not send code. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Step 1 → 2: Verify recovery OTP ────────────────────────
  Future<void> _verifyOtp() async {
    final code = _otpCtrl.text.trim();
    if (code.length < 8) {
      AppSnackBar.showError(context, 'Please enter the full 8-digit code.');
      return;
    }
    setState(() => _loading = true);
    try {
      final res = await supabase.auth.verifyOTP(
        email: _emailCtrl.text.trim(),
        token: code,
        type: OtpType.recovery,
      );
      if (res.session == null) {
        if (mounted) {
          AppSnackBar.showError(context,
              'Code incorrect or expired. Tap Resend to get a new one.');
        }
        return;
      }
      if (mounted) setState(() => _step = 2);
    } on AuthException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (_) {
      if (mounted) {
        AppSnackBar.showError(context, 'Invalid or expired code. Try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  // ── Step 2 → 3: Set new password ──────────────────────────
  Future<void> _resetPassword() async {
    if (!_passwordFormKey.currentState!.validate()) return;
    setState(() => _loading = true);
    try {
      await supabase.auth.updateUser(
        UserAttributes(password: _newPassCtrl.text),
      );
      await supabase.auth.signOut();
      if (mounted) setState(() => _step = 3);
    } on AuthException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (_) {
      if (mounted) {
        AppSnackBar.showError(context, 'Could not reset password. Try again.');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _resendOtp() async {
    setState(() => _resending = true);
    try {
      await supabase.auth.resetPasswordForEmail(_emailCtrl.text.trim());
      if (mounted) {
        _otpCtrl.clear();
        AppSnackBar.showSuccess(
            context, 'New code sent to ${_emailCtrl.text.trim()}');
      }
    } on AuthException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (e) {
      debugPrint('ForgotPassword._resendOtp error: $e');
      if (mounted) {
        AppSnackBar.showError(context, 'Could not resend code. Try again.');
      }
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bgColor = isDark ? const Color(0xFF0B1120) : Colors.white;

    return Scaffold(
      backgroundColor: bgColor,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (_step < 3)
                IconButton(
                  icon: const Icon(Icons.arrow_back_ios_rounded),
                  onPressed: () {
                    if (_step == 0) {
                      Navigator.of(context).pop();
                    } else {
                      setState(() => _step = _step - 1);
                    }
                  },
                  padding: EdgeInsets.zero,
                ),
              const SizedBox(height: 24),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 400),
                child: _buildStep(isDark),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStep(bool isDark) {
    switch (_step) {
      case 0:
        return _buildEmailStep(isDark);
      case 1:
        return _buildOtpStep(isDark);
      case 2:
        return _buildPasswordStep(isDark);
      default:
        return _buildSuccessStep();
    }
  }

  // ── Step 0: Enter email ────────────────────────────────────
  Widget _buildEmailStep(bool isDark) {
    final headingColor = isDark ? Colors.white : const Color(0xFF1A1A2E);
    final labelColor = isDark ? Colors.white70 : const Color(0xFF374151);

    return Form(
      key: _emailFormKey,
      child: Column(
        key: const ValueKey('email_step'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: const Color(0xFF33b0f4).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.lock_reset_rounded,
                size: 36, color: Color(0xFF33b0f4)),
          ),
          const SizedBox(height: 24),
          Text(
            'Forgot Password?',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: headingColor,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Enter your email address and we\'ll send you a verification code to reset your password.',
            style: TextStyle(fontSize: 14, color: Colors.grey, height: 1.5),
          ),
          const SizedBox(height: 36),
          Text(
            'Email Address',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: labelColor,
            ),
          ),
          const SizedBox(height: 8),
          TextFormField(
            controller: _emailCtrl,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _sendOtp(),
            decoration: InputDecoration(
              hintText: 'you@example.com',
              prefixIcon: Icon(Icons.email_outlined,
                  size: 20, color: Colors.grey.shade500),
            ),
            validator: (val) {
              if (val == null || val.trim().isEmpty) {
                return 'Please enter your email address';
              }
              if (!RegExp(r'^[^@]+@[^@]+\.[^@]+').hasMatch(val.trim())) {
                return 'Please enter a valid email address';
              }
              return null;
            },
          ),
          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _loading ? null : _sendOtp,
              child: _loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2.5),
                    )
                  : const Text('Send Code', style: TextStyle(fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }

  // ── Step 1: Enter OTP ──────────────────────────────────────
  Widget _buildOtpStep(bool isDark) {
    final headingColor = isDark ? Colors.white : const Color(0xFF1A1A2E);

    return Column(
      key: const ValueKey('otp_step'),
      children: [
        Container(
          width: 80,
          height: 80,
          decoration: BoxDecoration(
            color: const Color(0xFF33b0f4).withValues(alpha: 0.1),
            shape: BoxShape.circle,
          ),
          child: const Icon(Icons.mark_email_read_outlined,
              size: 40, color: Color(0xFF33b0f4)),
        ),
        const SizedBox(height: 24),
        Text('Enter Verification Code',
            style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.bold,
                color: headingColor)),
        const SizedBox(height: 10),
        Text(
          'We sent an 8-digit code to\n${_emailCtrl.text.trim()}',
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 14, color: Colors.grey, height: 1.5),
        ),
        const SizedBox(height: 36),
        TextField(
          controller: _otpCtrl,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: 8,
          onSubmitted: (_) => _verifyOtp(),
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: TextStyle(
            fontSize: 26,
            fontWeight: FontWeight.w800,
            letterSpacing: 8,
            color: isDark ? Colors.white : const Color(0xFF1A1A2E),
          ),
          decoration: InputDecoration(
            counterText: '',
            hintText: '••••••••',
            hintStyle: TextStyle(
              letterSpacing: 8,
              fontSize: 26,
              color: Colors.grey.shade400,
              fontWeight: FontWeight.w800,
            ),
            filled: true,
            fillColor:
                isDark ? const Color(0xFF1F2937) : const Color(0xFFF0F9FF),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                  color:
                      isDark ? const Color(0xFF374151) : Colors.grey.shade300),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(
                  color:
                      isDark ? const Color(0xFF374151) : Colors.grey.shade300),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: Color(0xFF33b0f4), width: 2),
            ),
            contentPadding:
                const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
          ),
        ),
        const SizedBox(height: 28),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton(
            onPressed: _loading ? null : _verifyOtp,
            child: _loading
                ? const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2.5))
                : const Text('Verify Code', style: TextStyle(fontSize: 16)),
          ),
        ),
        const SizedBox(height: 20),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Text("Didn't receive the code? ",
                style: TextStyle(color: Colors.grey)),
            _resending
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Color(0xFF33b0f4)))
                : GestureDetector(
                    onTap: _resendOtp,
                    child: const Text('Resend',
                        style: TextStyle(
                            color: Color(0xFF33b0f4),
                            fontWeight: FontWeight.w600)),
                  ),
          ],
        ),
      ],
    );
  }

  // ── Step 2: New password ───────────────────────────────────
  Widget _buildPasswordStep(bool isDark) {
    final headingColor = isDark ? Colors.white : const Color(0xFF1A1A2E);
    final labelColor = isDark ? Colors.white70 : const Color(0xFF374151);

    return Form(
      key: _passwordFormKey,
      child: Column(
        key: const ValueKey('password_step'),
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
              color: const Color(0xFF33b0f4).withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(16),
            ),
            child: const Icon(Icons.password_rounded,
                size: 36, color: Color(0xFF33b0f4)),
          ),
          const SizedBox(height: 24),
          Text(
            'Set New Password',
            style: TextStyle(
              fontSize: 26,
              fontWeight: FontWeight.bold,
              color: headingColor,
            ),
          ),
          const SizedBox(height: 8),
          const Text(
            'Choose a strong password that you haven\'t used before.',
            style: TextStyle(fontSize: 14, color: Colors.grey, height: 1.5),
          ),
          const SizedBox(height: 36),
          Text('New Password',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: labelColor)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _newPassCtrl,
            obscureText: !_passVisible,
            textInputAction: TextInputAction.next,
            decoration: InputDecoration(
              hintText: 'Min. 6 characters',
              prefixIcon: const Icon(Icons.lock_outline, size: 20),
              suffixIcon: IconButton(
                icon: Icon(
                  _passVisible
                      ? Icons.visibility_off_outlined
                      : Icons.visibility_outlined,
                  size: 20,
                ),
                onPressed: () => setState(() => _passVisible = !_passVisible),
              ),
            ),
            validator: (v) {
              if (v == null || v.isEmpty) return 'Password is required';
              if (v.length < 6) return 'Must be at least 6 characters';
              return null;
            },
          ),
          const SizedBox(height: 16),
          Text('Confirm Password',
              style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: labelColor)),
          const SizedBox(height: 8),
          TextFormField(
            controller: _confirmPassCtrl,
            obscureText: true,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _resetPassword(),
            decoration: const InputDecoration(
              hintText: 'Re-enter your password',
              prefixIcon: Icon(Icons.lock_outline, size: 20),
            ),
            validator: (v) {
              if (v == null || v.isEmpty) return 'Please confirm your password';
              if (v != _newPassCtrl.text) return 'Passwords do not match';
              return null;
            },
          ),
          const SizedBox(height: 32),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: _loading ? null : _resetPassword,
              child: _loading
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2.5))
                  : const Text('Reset Password',
                      style: TextStyle(fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }

  // ── Step 3: Success ────────────────────────────────────────
  Widget _buildSuccessStep() {
    return Center(
      key: const ValueKey('success_step'),
      child: Column(
        children: [
          const SizedBox(height: 32),
          Container(
            width: 88,
            height: 88,
            decoration: BoxDecoration(
              color: const Color(0xFF2E7D32).withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: const Icon(Icons.check_circle_outline_rounded,
                size: 48, color: Color(0xFF2E7D32)),
          ),
          const SizedBox(height: 28),
          const Text(
            'Password Reset!',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 12),
          const Text(
            'Your password has been changed successfully.\nYou can now sign in with your new password.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14, color: Colors.grey, height: 1.6),
          ),
          const SizedBox(height: 40),
          SizedBox(
            width: double.infinity,
            height: 52,
            child: ElevatedButton(
              onPressed: () => Navigator.of(context).pop(),
              child:
                  const Text('Back to Login', style: TextStyle(fontSize: 16)),
            ),
          ),
        ],
      ),
    );
  }
}
