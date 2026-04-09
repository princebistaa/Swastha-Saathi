// lib/screens/auth/otp_screen.dart
// FIX: Accepts 'name' from signup and explicitly upserts it into profiles
//      after email verification — no longer relies on trigger metadata timing.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../main.dart';
import '../../utils/app_helpers.dart';
import '../dashboards/patient_dashboard.dart';
import '../dashboards/doctor_dashboard.dart';

class OtpScreen extends StatefulWidget {
  final String  email;
  final String  name;       // ← NEW: received from SignupScreen
  final bool    isDoctor;
  final String? licenseId;

  const OtpScreen({
    super.key,
    required this.email,
    required this.name,     // ← NEW
    required this.isDoctor,
    this.licenseId,
  });

  @override
  State<OtpScreen> createState() => _OtpScreenState();
}

class _OtpScreenState extends State<OtpScreen> {
  final List<TextEditingController> _controllers =
      List.generate(8, (_) => TextEditingController());
  final List<FocusNode> _focusNodes =
      List.generate(8, (_) => FocusNode());

  bool _isLoading   = false;
  bool _isResending = false;

  @override
  void dispose() {
    for (final c in _controllers) c.dispose();
    for (final f in _focusNodes)  f.dispose();
    super.dispose();
  }

  String get _otpCode => _controllers.map((c) => c.text).join();

  Future<void> _verifyOtp() async {
    if (_otpCode.length < 8) {
      AppSnackBar.showError(context, 'Please enter all 8 digits of the code.');
      return;
    }

    setState(() => _isLoading = true);
    try {
      // 1. Verify the OTP
      await supabase.auth.verifyOTP(
        email: widget.email,
        token: _otpCode,
        type: OtpType.signup,
      );

      final userId = supabase.auth.currentUser?.id;
      if (userId == null) throw Exception('No user after verification');

      // 2. ── WRITE PROFILE DATA EXPLICITLY ────────────────────────────
      //    The SQL trigger may not reliably get 'name' from metadata.
      //    We upsert it here so it's always correct.
      final profileData = <String, dynamic>{
        'id':    userId,
        'email': widget.email,
        'name':  widget.name.trim(),
        'role':  widget.isDoctor ? 'doctor' : 'patient',
      };

      if (widget.isDoctor &&
          widget.licenseId != null &&
          widget.licenseId!.isNotEmpty) {
        profileData['license_id'] = widget.licenseId;
      }

      await supabase
          .from('profiles')
          .upsert(profileData, onConflict: 'id');
      // ── END PROFILE WRITE ─────────────────────────────────────────────

      if (!mounted) return;

      AppSnackBar.showSuccess(
          context, '🎉 Email verified! Welcome to Swastha Saathi.');

      final destination =
          widget.isDoctor ? const DoctorDashboard() : const PatientDashboard();

      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute(builder: (_) => destination),
        (_) => false,
      );
    } on AuthException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Verification failed. Please try again.');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _resendOtp() async {
    setState(() => _isResending = true);
    try {
      await supabase.auth.resend(
        type: OtpType.signup,
        email: widget.email,
      );
      if (mounted) {
        AppSnackBar.showInfo(
            context, 'A new code has been sent to ${widget.email}');
        for (final c in _controllers) c.clear();
        _focusNodes[0].requestFocus();
      }
    } on AuthException catch (e) {
      if (mounted) AppSnackBar.showError(context, e.message);
    } catch (e) {
      if (mounted) {
        AppSnackBar.showError(context, 'Could not resend code. Try again.');
      }
    } finally {
      if (mounted) setState(() => _isResending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Align(
                alignment: Alignment.centerLeft,
                child: IconButton(
                  icon: const Icon(Icons.arrow_back_ios_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                  padding: EdgeInsets.zero,
                ),
              ),
              const SizedBox(height: 32),

              Container(
                width: 80, height: 80,
                decoration: BoxDecoration(
                  color: const Color(0xFF33b0f4).withOpacity(0.1),
                  shape: BoxShape.circle,
                ),
                child: const Icon(Icons.mark_email_read_outlined,
                    size: 40, color: Color(0xFF33b0f4)),
              ),
              const SizedBox(height: 24),

              const Text('Verify Your Email',
                  style: TextStyle(
                      fontSize: 26,
                      fontWeight: FontWeight.bold,
                      color: Color(0xFF1A1A2E))),
              const SizedBox(height: 10),
              Text(
                'We sent an 8-digit code to\n${widget.email}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 14, color: Colors.grey, height: 1.5),
              ),
              const SizedBox(height: 40),

              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: List.generate(8, _buildOtpBox),
              ),
              const SizedBox(height: 36),

              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton(
                  onPressed: _isLoading ? null : _verifyOtp,
                  child: _isLoading
                      ? const SizedBox(
                          width: 22, height: 22,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2.5))
                      : const Text('Verify & Continue',
                          style: TextStyle(fontSize: 16)),
                ),
              ),
              const SizedBox(height: 24),

              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Text("Didn't receive the code? ",
                      style: TextStyle(color: Colors.grey)),
                  _isResending
                      ? const SizedBox(
                          width: 16, height: 16,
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
          ),
        ),
      ),
    );
  }

  Widget _buildOtpBox(int index) {
    return Container(
      width: 38, height: 50,
      margin: const EdgeInsets.symmetric(horizontal: 3),
      child: TextFormField(
        controller: _controllers[index],
        focusNode: _focusNodes[index],
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        maxLength: 1,
        style: const TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.bold,
            color: Color(0xFF1A1A2E)),
        decoration: InputDecoration(
          counterText: '',
          filled: true,
          fillColor: Colors.grey.shade50,
          border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: Colors.grey.shade300)),
          enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: BorderSide(color: Colors.grey.shade300)),
          focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide:
                  const BorderSide(color: Color(0xFF33b0f4), width: 2)),
          contentPadding: EdgeInsets.zero,
        ),
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        onChanged: (val) {
          if (val.isNotEmpty && index < 7) {
            _focusNodes[index + 1].requestFocus();
          } else if (val.isEmpty && index > 0) {
            _focusNodes[index - 1].requestFocus();
          }
          if (index == 7 && val.isNotEmpty) _verifyOtp();
        },
      ),
    );
  }
}
