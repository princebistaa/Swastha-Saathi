import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../main.dart';
import '../../utils/app_helpers.dart';
import '../../features/dashboard/patient/patient_dashboard.dart';
import '../../features/dashboard/doctor/doctor_dashboard.dart';
import '../../features/dashboard/admin/admin_dashboard.dart';
import 'forgot_password_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;

  // Sign In
  final _signInFormKey = GlobalKey<FormState>();
  final _signInEmailCtrl = TextEditingController();
  final _signInPassCtrl = TextEditingController();
  bool _signInPassVisible = false;
  bool _signingIn = false;

  // Sign Up
  final _signUpFormKey = GlobalKey<FormState>();
  final _signUpNameCtrl = TextEditingController();
  final _signUpEmailCtrl = TextEditingController();
  final _signUpPassCtrl = TextEditingController();
  final _signUpConfirmPassCtrl = TextEditingController();
  final _licenseCtrl = TextEditingController();
  bool _signUpPassVisible = false;
  bool _signingUp = false;
  String _selectedRole = 'patient';

  // OTP state
  bool _otpSent = false;
  String _pendingEmail = '';
  final _otpCtrl = TextEditingController();
  bool _verifyingOtp = false;
  bool _resendingOtp = false;
  static const int _otpLength = 8;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _tabCtrl.addListener(() {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _signInEmailCtrl.dispose();
    _signInPassCtrl.dispose();
    _signUpNameCtrl.dispose();
    _signUpEmailCtrl.dispose();
    _signUpPassCtrl.dispose();
    _signUpConfirmPassCtrl.dispose();
    _licenseCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_signInFormKey.currentState!.validate()) return;
    setState(() => _signingIn = true);
    try {
      final res = await supabase.auth.signInWithPassword(
        email: _signInEmailCtrl.text.trim(),
        password: _signInPassCtrl.text,
      );
      if (!mounted) return;
      if (res.session == null) {
        AppSnackBar.showInfo(
            context, 'Please verify your email first, then sign in.');
        return;
      }
      await _routeByRole(res.user!.id);
    } on AuthException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, _friendlyError(e.message));
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Sign-in failed. Please try again.');
    } finally {
      if (mounted) setState(() => _signingIn = false);
    }
  }

  Future<void> _signUp() async {
    if (!_signUpFormKey.currentState!.validate()) return;
    setState(() => _signingUp = true);
    try {
      final email = _signUpEmailCtrl.text.trim();
      final res = await supabase.auth.signUp(
        email: email,
        password: _signUpPassCtrl.text,
        data: {
          'name': _signUpNameCtrl.text.trim(),
          'role': _selectedRole,
          'license_id':
              _selectedRole == 'doctor' ? _licenseCtrl.text.trim() : null,
        },
      );
      if (!mounted) return;
      if (res.session != null) {
        await _routeByRole(res.user!.id);
        return;
      }
      setState(() {
        _pendingEmail = email;
        _otpSent = true;
        _otpCtrl.clear();
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, _friendlyError(e.message));
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Sign-up failed. Please try again.');
    } finally {
      if (mounted) setState(() => _signingUp = false);
    }
  }

  Future<void> _verifyOtp() async {
    final code = _otpCtrl.text.trim();
    if (code.length != _otpLength) {
      AppSnackBar.showError(
          context, 'Please enter the full $_otpLength-digit code.');
      return;
    }
    setState(() => _verifyingOtp = true);
    try {
      final res = await supabase.auth.verifyOTP(
        email: _pendingEmail,
        token: code,
        type: OtpType.email,
      );
      if (!mounted) return;
      if (res.session == null || res.user == null) {
        AppSnackBar.showError(context,
            'Code incorrect or expired — tap Resend OTP to get a new one.');
        return;
      }
      await _routeByRole(res.user!.id);
    } on AuthException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, _friendlyError(e.message));
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Verification failed. Please try again.');
    } finally {
      if (mounted) setState(() => _verifyingOtp = false);
    }
  }

  Future<void> _resendOtp() async {
    setState(() => _resendingOtp = true);
    try {
      await supabase.auth.resend(type: OtpType.signup, email: _pendingEmail);
      if (!mounted) return;
      _otpCtrl.clear();
      AppSnackBar.showSuccess(context, 'New OTP sent to $_pendingEmail');
    } on AuthException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, _friendlyError(e.message));
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Could not resend OTP. Try again.');
    } finally {
      if (mounted) setState(() => _resendingOtp = false);
    }
  }

  Future<void> _routeByRole(String userId) async {
    try {
      final profile = await supabase
          .from('profiles')
          .select('role')
          .eq('id', userId)
          .maybeSingle();
      if (profile == null) {
        if (!mounted) return;
        AppSnackBar.showError(context, 'Profile not found. Please try again.');
        await supabase.auth.signOut();
        return;
      }
      if (!mounted) return;
      Widget dest;
      switch (profile['role'] as String) {
        case 'doctor':
          dest = const DoctorDashboard();
          break;
        case 'admin':
          dest = const AdminDashboard();
          break;
        default:
          dest = const PatientDashboard();
      }
      Navigator.of(context).pushAndRemoveUntil(
        PageRouteBuilder(
          pageBuilder: (_, __, ___) => dest,
          transitionsBuilder: (_, anim, __, child) =>
              FadeTransition(opacity: anim, child: child),
          transitionDuration: const Duration(milliseconds: 400),
        ),
        (_) => false,
      );
    } on PostgrestException catch (e) {
      if (!mounted) return;
      AppSnackBar.showError(context, 'Profile error: ${e.message}');
      await supabase.auth.signOut();
    } catch (_) {
      if (!mounted) return;
      AppSnackBar.showError(
          context, 'Could not load profile. Please sign in again.');
      await supabase.auth.signOut();
    }
  }

  String _friendlyError(String raw) {
    final m = raw.toLowerCase();
    if (m.contains('invalid login') || m.contains('invalid credentials')) {
      return 'Incorrect email or password.';
    }
    if (m.contains('email not confirmed')) {
      return 'Please verify your email before signing in.';
    }
    if (m.contains('already registered')) {
      return 'This email is already registered. Try signing in.';
    }
    if (m.contains('password should be at least')) {
      return 'Password must be at least 6 characters.';
    }
    if (m.contains('otp') || m.contains('token')) {
      return 'Invalid or expired code. Request a new OTP.';
    }
    if (m.contains('rate limit') || m.contains('too many')) {
      return 'Too many attempts. Please wait a moment and try again.';
    }
    return raw;
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Scaffold(
      backgroundColor:
          isDark ? const Color(0xFF0F172A) : const Color(0xFFF0F9FF),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            children: [
              Container(
                width: 80,
                height: 80,
                decoration: BoxDecoration(
                  color: kPrimaryColor,
                  borderRadius: BorderRadius.circular(22),
                  boxShadow: [
                    BoxShadow(
                        color: kPrimaryColor.withValues(alpha: 0.35),
                        blurRadius: 20,
                        offset: const Offset(0, 8))
                  ],
                ),
                child: const Icon(Icons.health_and_safety_rounded,
                    size: 44, color: Colors.white),
              ),
              const SizedBox(height: 18),
              const Text('Swastha Saathi',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text('Your Smart Health Companion',
                  style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).textTheme.bodySmall?.color)),
              const SizedBox(height: 32),
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                transitionBuilder: (child, anim) =>
                    FadeTransition(opacity: anim, child: child),
                child: _otpSent
                    ? _OtpCard(
                        key: const ValueKey('otp'),
                        email: _pendingEmail,
                        otpCtrl: _otpCtrl,
                        otpLength: _otpLength,
                        verifying: _verifyingOtp,
                        resending: _resendingOtp,
                        onVerify: _verifyOtp,
                        onResend: _resendOtp,
                        onBack: () => setState(() => _otpSent = false),
                      )
                    : _AuthCard(
                        key: const ValueKey('auth'),
                        tabCtrl: _tabCtrl,
                        signInFormKey: _signInFormKey,
                        signInEmailCtrl: _signInEmailCtrl,
                        signInPassCtrl: _signInPassCtrl,
                        signInPassVisible: _signInPassVisible,
                        signingIn: _signingIn,
                        onSignIn: _signIn,
                        onToggleSignInPass: () => setState(
                            () => _signInPassVisible = !_signInPassVisible),
                        onForgotPassword: () async {
                          final result = await Navigator.of(context)
                              .push<Map<String, dynamic>>(
                            PageRouteBuilder(
                              pageBuilder: (_, __, ___) =>
                                  const ForgotPasswordScreen(),
                              transitionsBuilder: (_, anim, __, child) =>
                                  FadeTransition(opacity: anim, child: child),
                              transitionDuration:
                                  const Duration(milliseconds: 300),
                            ),
                          );
                          if (result != null &&
                              result['goSignUp'] == true &&
                              mounted) {
                            final email = result['email'] as String? ?? '';
                            _signUpEmailCtrl.text = email;
                            _tabCtrl.animateTo(1);
                          }
                        },
                        signUpFormKey: _signUpFormKey,
                        signUpNameCtrl: _signUpNameCtrl,
                        signUpEmailCtrl: _signUpEmailCtrl,
                        signUpPassCtrl: _signUpPassCtrl,
                        signUpConfirmPassCtrl: _signUpConfirmPassCtrl,
                        licenseCtrl: _licenseCtrl,
                        signUpPassVisible: _signUpPassVisible,
                        signingUp: _signingUp,
                        selectedRole: _selectedRole,
                        onSignUp: _signUp,
                        onToggleSignUpPass: () => setState(
                            () => _signUpPassVisible = !_signUpPassVisible),
                        onRoleChanged: (r) => setState(() => _selectedRole = r),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// =============================================================================
// OTP CARD
// =============================================================================
class _OtpCard extends StatelessWidget {
  final String email;
  final TextEditingController otpCtrl;
  final int otpLength;
  final bool verifying;
  final bool resending;
  final VoidCallback onVerify;
  final VoidCallback onResend;
  final VoidCallback onBack;

  const _OtpCard({
    super.key,
    required this.email,
    required this.otpCtrl,
    required this.otpLength,
    required this.verifying,
    required this.resending,
    required this.onVerify,
    required this.onResend,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = Theme.of(context).textTheme.bodySmall?.color;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
            color: isDark ? const Color(0xFF1F2937) : const Color(0xFFE0F2FE)),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                    color: Colors.blue.withValues(alpha: 0.06),
                    blurRadius: 24,
                    offset: const Offset(0, 8))
              ],
      ),
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 64,
            height: 64,
            decoration: BoxDecoration(
                color: kPrimaryColor.withValues(alpha: 0.1),
                shape: BoxShape.circle),
            child: const Icon(Icons.mark_email_read_outlined,
                size: 32, color: kPrimaryColor),
          ),
          const SizedBox(height: 18),
          const Text('Verify your email',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800)),
          const SizedBox(height: 8),
          Text('We sent an $otpLength-digit code to',
              style: TextStyle(fontSize: 13, color: muted),
              textAlign: TextAlign.center),
          const SizedBox(height: 4),
          Text(email,
              style: const TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: kPrimaryColor),
              textAlign: TextAlign.center),
          const SizedBox(height: 28),
          TextField(
            controller: otpCtrl,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: otpLength,
            onSubmitted: (_) => onVerify(),
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: const TextStyle(
                fontSize: 24, fontWeight: FontWeight.w800, letterSpacing: 8),
            decoration: InputDecoration(
              counterText: '',
              hintText: '•' * otpLength,
              hintStyle: TextStyle(
                  letterSpacing: 8,
                  fontSize: 24,
                  color: Colors.grey.shade400,
                  fontWeight: FontWeight.w800),
              filled: true,
              fillColor:
                  isDark ? const Color(0xFF1F2937) : const Color(0xFFF0F9FF),
              border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(color: Colors.grey.shade300)),
              enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: BorderSide(
                      color: isDark
                          ? const Color(0xFF374151)
                          : Colors.grey.shade300)),
              focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(16),
                  borderSide: const BorderSide(color: kPrimaryColor, width: 2)),
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 18, horizontal: 16),
            ),
          ),
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            height: 50,
            child: ElevatedButton(
              onPressed: verifying ? null : onVerify,
              child: verifying
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(
                          color: Colors.white, strokeWidth: 2.5))
                  : const Text('Verify & Continue',
                      style:
                          TextStyle(fontWeight: FontWeight.w700, fontSize: 15)),
            ),
          ),
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text("Didn't receive it? ",
                  style: TextStyle(fontSize: 13, color: muted)),
              GestureDetector(
                onTap: resending ? null : onResend,
                child: Text(resending ? 'Sending...' : 'Resend OTP',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: resending ? Colors.grey : kPrimaryColor)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextButton.icon(
            onPressed: onBack,
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('Back to Sign Up'),
            style: TextButton.styleFrom(foregroundColor: Colors.grey),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// AUTH CARD (Sign In / Sign Up tabs)
// =============================================================================
class _AuthCard extends StatelessWidget {
  final TabController tabCtrl;
  final GlobalKey<FormState> signInFormKey;
  final TextEditingController signInEmailCtrl, signInPassCtrl;
  final bool signInPassVisible, signingIn;
  final VoidCallback onSignIn, onToggleSignInPass, onForgotPassword;
  final GlobalKey<FormState> signUpFormKey;
  final TextEditingController signUpNameCtrl,
      signUpEmailCtrl,
      signUpPassCtrl,
      signUpConfirmPassCtrl,
      licenseCtrl;
  final bool signUpPassVisible, signingUp;
  final String selectedRole;
  final VoidCallback onSignUp, onToggleSignUpPass;
  final ValueChanged<String> onRoleChanged;

  const _AuthCard({
    super.key,
    required this.tabCtrl,
    required this.signInFormKey,
    required this.signInEmailCtrl,
    required this.signInPassCtrl,
    required this.signInPassVisible,
    required this.signingIn,
    required this.onSignIn,
    required this.onToggleSignInPass,
    required this.onForgotPassword,
    required this.signUpFormKey,
    required this.signUpNameCtrl,
    required this.signUpEmailCtrl,
    required this.signUpPassCtrl,
    required this.signUpConfirmPassCtrl,
    required this.licenseCtrl,
    required this.signUpPassVisible,
    required this.signingUp,
    required this.selectedRole,
    required this.onSignUp,
    required this.onToggleSignUpPass,
    required this.onRoleChanged,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF111827) : Colors.white,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
            color: isDark ? const Color(0xFF1F2937) : const Color(0xFFE0F2FE)),
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                    color: Colors.blue.withValues(alpha: 0.06),
                    blurRadius: 24,
                    offset: const Offset(0, 8))
              ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            margin: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: isDark ? const Color(0xFF0F172A) : const Color(0xFFF0F9FF),
              borderRadius: BorderRadius.circular(16),
            ),
            child: TabBar(
              controller: tabCtrl,
              indicator: BoxDecoration(
                  color: kPrimaryColor,
                  borderRadius: BorderRadius.circular(12)),
              indicatorSize: TabBarIndicatorSize.tab,
              labelColor: Colors.white,
              unselectedLabelColor:
                  Theme.of(context).textTheme.bodySmall?.color,
              labelStyle:
                  const TextStyle(fontWeight: FontWeight.w700, fontSize: 14),
              dividerColor: Colors.transparent,
              tabs: const [Tab(text: 'Sign In'), Tab(text: 'Sign Up')],
            ),
          ),
          AnimatedSize(
            duration: const Duration(milliseconds: 250),
            curve: Curves.easeInOut,
            child: tabCtrl.index == 0
                ? _SignInForm(
                    formKey: signInFormKey,
                    emailCtrl: signInEmailCtrl,
                    passCtrl: signInPassCtrl,
                    passVisible: signInPassVisible,
                    loading: signingIn,
                    onSubmit: onSignIn,
                    onTogglePass: onToggleSignInPass,
                    onForgotPassword: onForgotPassword,
                  )
                : _SignUpForm(
                    formKey: signUpFormKey,
                    nameCtrl: signUpNameCtrl,
                    emailCtrl: signUpEmailCtrl,
                    passCtrl: signUpPassCtrl,
                    confirmPassCtrl: signUpConfirmPassCtrl,
                    licenseCtrl: licenseCtrl,
                    passVisible: signUpPassVisible,
                    loading: signingUp,
                    selectedRole: selectedRole,
                    onSubmit: onSignUp,
                    onTogglePass: onToggleSignUpPass,
                    onRoleChanged: onRoleChanged,
                  ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// SIGN IN FORM
// =============================================================================
class _SignInForm extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController emailCtrl, passCtrl;
  final bool passVisible, loading;
  final VoidCallback onSubmit, onTogglePass, onForgotPassword;

  const _SignInForm({
    required this.formKey,
    required this.emailCtrl,
    required this.passCtrl,
    required this.passVisible,
    required this.loading,
    required this.onSubmit,
    required this.onTogglePass,
    required this.onForgotPassword,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Label('Email address'),
            const SizedBox(height: 8),
            TextFormField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: const InputDecoration(
                  hintText: 'you@example.com',
                  prefixIcon: Icon(Icons.email_outlined, size: 20)),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Email is required';
                if (!v.contains('@')) return 'Enter a valid email';
                return null;
              },
            ),
            const SizedBox(height: 16),
            const _Label('Password'),
            const SizedBox(height: 8),
            TextFormField(
              controller: passCtrl,
              obscureText: !passVisible,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => onSubmit(),
              decoration: InputDecoration(
                hintText: '••••••••',
                prefixIcon: const Icon(Icons.lock_outline, size: 20),
                suffixIcon: IconButton(
                  icon: Icon(
                      passVisible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20),
                  onPressed: onTogglePass,
                ),
              ),
              validator: (v) =>
                  (v == null || v.isEmpty) ? 'Password is required' : null,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onForgotPassword,
                style: TextButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: const Text('Forgot Password?',
                    style: TextStyle(
                        fontSize: 13,
                        color: kPrimaryColor,
                        fontWeight: FontWeight.w600)),
              ),
            ),
            const SizedBox(height: 24),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: loading ? null : onSubmit,
                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5))
                    : const Text('Sign In',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// SIGN UP FORM
// =============================================================================
class _SignUpForm extends StatelessWidget {
  final GlobalKey<FormState> formKey;
  final TextEditingController nameCtrl,
      emailCtrl,
      passCtrl,
      confirmPassCtrl,
      licenseCtrl;
  final bool passVisible, loading;
  final String selectedRole;
  final VoidCallback onSubmit, onTogglePass;
  final ValueChanged<String> onRoleChanged;

  const _SignUpForm({
    required this.formKey,
    required this.nameCtrl,
    required this.emailCtrl,
    required this.passCtrl,
    required this.confirmPassCtrl,
    required this.licenseCtrl,
    required this.passVisible,
    required this.loading,
    required this.selectedRole,
    required this.onSubmit,
    required this.onTogglePass,
    required this.onRoleChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
      child: Form(
        key: formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _Label('Full Name'),
            const SizedBox(height: 8),
            TextFormField(
              controller: nameCtrl,
              textCapitalization: TextCapitalization.words,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(
                  hintText: 'e.g. Sita Sharma',
                  prefixIcon: Icon(Icons.person_outline, size: 20)),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Name is required' : null,
            ),
            const SizedBox(height: 12),
            const _Label('I am a'),
            const SizedBox(height: 8),
            Row(
              children: [
                _RoleChip(
                    label: 'Patient',
                    icon: Icons.personal_injury_outlined,
                    selected: selectedRole == 'patient',
                    onTap: () => onRoleChanged('patient')),
                const SizedBox(width: 10),
                _RoleChip(
                    label: 'Doctor',
                    icon: Icons.medical_services_outlined,
                    selected: selectedRole == 'doctor',
                    onTap: () => onRoleChanged('doctor')),
              ],
            ),
            if (selectedRole == 'doctor') ...[
              const SizedBox(height: 12),
              const _Label('Medical License ID'),
              const SizedBox(height: 8),
              TextFormField(
                controller: licenseCtrl,
                textCapitalization: TextCapitalization.characters,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                    hintText: 'e.g. NMC-12345',
                    prefixIcon: Icon(Icons.badge_outlined, size: 20)),
                validator: (v) => (selectedRole == 'doctor' &&
                        (v == null || v.trim().isEmpty))
                    ? 'License ID required for doctors'
                    : null,
              ),
            ],
            const SizedBox(height: 12),
            const _Label('Email address'),
            const SizedBox(height: 8),
            TextFormField(
              controller: emailCtrl,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autocorrect: false,
              decoration: const InputDecoration(
                  hintText: 'you@example.com',
                  prefixIcon: Icon(Icons.email_outlined, size: 20)),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return 'Email is required';
                if (!v.contains('@')) return 'Enter a valid email';
                return null;
              },
            ),
            const SizedBox(height: 12),
            const _Label('Password'),
            const SizedBox(height: 8),
            TextFormField(
              controller: passCtrl,
              obscureText: !passVisible,
              textInputAction: TextInputAction.next,
              decoration: InputDecoration(
                hintText: 'Min. 6 characters',
                prefixIcon: const Icon(Icons.lock_outline, size: 20),
                suffixIcon: IconButton(
                  icon: Icon(
                      passVisible
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined,
                      size: 20),
                  onPressed: onTogglePass,
                ),
              ),
              validator: (v) {
                if (v == null || v.isEmpty) return 'Password is required';
                if (v.length < 6) return 'Must be at least 6 characters';
                return null;
              },
            ),
            const SizedBox(height: 12),
            const _Label('Confirm Password'),
            const SizedBox(height: 8),
            TextFormField(
              controller: confirmPassCtrl,
              obscureText: true,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: (_) => onSubmit(),
              decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.lock_outline, size: 20)),
              validator: (v) {
                if (v == null || v.isEmpty) {
                  return 'Please confirm your password';
                }
                if (v != passCtrl.text) return 'Passwords do not match';
                return null;
              },
            ),
            const SizedBox(height: 20),
            SizedBox(
              width: double.infinity,
              height: 50,
              child: ElevatedButton(
                onPressed: loading ? null : onSubmit,
                child: loading
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                            color: Colors.white, strokeWidth: 2.5))
                    : const Text('Create Account',
                        style: TextStyle(
                            fontWeight: FontWeight.w700, fontSize: 15)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// =============================================================================
// SHARED MICRO-WIDGETS
// =============================================================================
class _Label extends StatelessWidget {
  final String text;
  const _Label(this.text);

  @override
  Widget build(BuildContext context) {
    return Text(text,
        style: TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: Theme.of(context).brightness == Brightness.dark
              ? Colors.white70
              : const Color(0xFF374151),
        ));
  }
}

class _RoleChip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  const _RoleChip(
      {required this.label,
      required this.icon,
      required this.selected,
      required this.onTap});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            color: selected
                ? kPrimaryColor
                : (isDark ? const Color(0xFF1F2937) : const Color(0xFFF0F9FF)),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(
                color: selected ? kPrimaryColor : Colors.grey.shade300,
                width: selected ? 2 : 1),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon,
                  size: 18, color: selected ? Colors.white : kPrimaryColor),
              const SizedBox(width: 8),
              Text(label,
                  style: TextStyle(
                      fontWeight: FontWeight.w600,
                      fontSize: 14,
                      color: selected ? Colors.white : kPrimaryColor)),
            ],
          ),
        ),
      ),
    );
  }
}
