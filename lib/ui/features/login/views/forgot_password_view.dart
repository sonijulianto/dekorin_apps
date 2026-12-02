import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dekorin_apps/config/theme/app_colors.dart';
import 'package:dekorin_apps/config/theme/app_typography.dart';
import 'package:dekorin_apps/ui/core/widgets/dekorin_text_field.dart';
import 'package:dekorin_apps/ui/features/login/view_models/forgot_password_view_model.dart';

/// Halaman Lupa Password dengan verifikasi kode OTP via WhatsApp.
class ForgotPasswordView extends ConsumerStatefulWidget {
  const ForgotPasswordView({super.key, this.initialPhone = ''});

  final String initialPhone;

  @override
  ConsumerState<ForgotPasswordView> createState() => _ForgotPasswordViewState();
}

class _ForgotPasswordViewState extends ConsumerState<ForgotPasswordView> {
  late final TextEditingController _phoneController;
  final _otpController = TextEditingController();
  final _newPasswordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _phoneController = TextEditingController(text: widget.initialPhone);
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _otpController.dispose();
    _newPasswordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  void _showSnackBar(String message, {bool isError = false}) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: AppTypography.bodyMedium.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w500,
          ),
        ),
        backgroundColor: isError ? AppColors.errorRed : AppColors.successGreen,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        margin: const EdgeInsets.all(16),
      ),
    );
  }

  Future<void> _onRequestOtp({bool isResend = false}) async {
    FocusScope.of(context).unfocus();
    final notifier = ref.read(forgotPasswordViewModelProvider.notifier);
    final ok = await notifier.requestOtp(
      phone: _phoneController.text,
      isResend: isResend,
    );
    if (!mounted) return;
    if (ok) {
      if (isResend) {
        _otpController.clear();
      }
      _showSnackBar('Kode OTP telah dikirim ke WhatsApp Anda');
    }
  }

  Future<void> _onVerifyOtp() async {
    FocusScope.of(context).unfocus();
    final notifier = ref.read(forgotPasswordViewModelProvider.notifier);
    await notifier.verifyOtp(otp: _otpController.text);
  }

  Future<void> _onResetPassword() async {
    FocusScope.of(context).unfocus();
    final notifier = ref.read(forgotPasswordViewModelProvider.notifier);
    final ok = await notifier.resetPassword(
      newPassword: _newPasswordController.text,
      confirmPassword: _confirmPasswordController.text,
    );
    if (!mounted) return;
    if (ok) {
      _showSnackBar('Password berhasil direset! Silakan masuk.');
      Navigator.of(context).pop(_phoneController.text.trim());
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(forgotPasswordViewModelProvider);
    final notifier = ref.read(forgotPasswordViewModelProvider.notifier);

    return Scaffold(
      backgroundColor: AppColors.backgroundLight,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textDark),
          onPressed: state.isLoading ? null : () => Navigator.of(context).pop(),
        ),
        title: Text('Lupa Password', style: AppTypography.titleLarge),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 440),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeaderCard(state),
                  const SizedBox(height: 20),
                  _buildStepIndicator(state.step),
                  const SizedBox(height: 24),
                  if (state.step == ForgotPasswordStep.enterPhone)
                    _buildEnterPhoneStep(state)
                  else if (state.step == ForgotPasswordStep.verifyOtp)
                    _buildVerifyOtpStep(state, notifier)
                  else
                    _buildResetPasswordStep(state, notifier),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildHeaderCard(ForgotPasswordState state) {
    final String title;
    final String subtitle;
    switch (state.step) {
      case ForgotPasswordStep.enterPhone:
        title = 'Reset via WhatsApp';
        subtitle = 'Masukkan nomor WhatsApp yang terdaftar pada akun Dekorin Anda untuk menerima kode OTP 6 digit.';
      case ForgotPasswordStep.verifyOtp:
        title = 'Masukkan Kode OTP';
        subtitle = 'Kami telah mengirimkan 6 digit kode OTP ke WhatsApp ${state.phone}. Kode berlaku selama 5 menit.';
      case ForgotPasswordStep.resetPassword:
        title = 'Buat Password Baru';
        subtitle = 'Verifikasi berhasil! Silakan buat password baru minimal 6 karakter untuk akun Anda.';
    }

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.goldLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.3)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(12),
            ),
            child: SvgPicture.asset(
              state.step == ForgotPasswordStep.resetPassword
                  ? 'assets/icons/lock.svg'
                  : 'assets/icons/wa.svg',
              width: 24,
              height: 24,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: AppTypography.titleSmall.copyWith(
                    color: AppColors.secondaryGold,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: AppTypography.caption.copyWith(
                    color: AppColors.textDark.withValues(alpha: 0.8),
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStepIndicator(ForgotPasswordStep currentStep) {
    final steps = [
      (ForgotPasswordStep.enterPhone, '1. Nomor WA'),
      (ForgotPasswordStep.verifyOtp, '2. Kode OTP'),
      (ForgotPasswordStep.resetPassword, '3. Password'),
    ];

    return Row(
      children: steps.map((entry) {
        final step = entry.$1;
        final label = entry.$2;
        final isActive = step.index == currentStep.index;
        final isCompleted = step.index < currentStep.index;

        return Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
            decoration: BoxDecoration(
              color: isActive
                  ? AppColors.primaryGold
                  : isCompleted
                      ? AppColors.goldLight
                      : Colors.white,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: isActive || isCompleted ? AppColors.primaryGold : AppColors.borderLight,
              ),
            ),
            child: Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: AppTypography.caption.copyWith(
                color: isActive
                    ? Colors.white
                    : isCompleted
                        ? AppColors.secondaryGold
                        : AppColors.textLight,
                fontWeight: isActive || isCompleted ? FontWeight.bold : FontWeight.w500,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }

  Widget _buildErrorBanner(String? errorMessage) {
    if (errorMessage == null || errorMessage.isEmpty) {
      return const SizedBox.shrink();
    }
    return Padding(
      padding: const EdgeInsets.only(top: 14),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.errorRed.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          children: [
            const Icon(Icons.error_outline, color: AppColors.errorRed, size: 20),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                errorMessage,
                style: AppTypography.bodySmall.copyWith(color: AppColors.errorRed),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEnterPhoneStep(ForgotPasswordState state) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DekorinTextField(
            controller: _phoneController,
            label: 'Nomor WhatsApp / HP',
            hint: '081234567890',
            prefixWidget: Padding(
              padding: const EdgeInsets.all(12.0),
              child: SvgPicture.asset(
                'assets/icons/mobile-notch.svg',
                width: 22,
                height: 22,
                colorFilter: const ColorFilter.mode(AppColors.textLight, BlendMode.srcIn),
              ),
            ),
            keyboardType: TextInputType.phone,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _onRequestOtp(),
          ),
          _buildErrorBanner(state.errorMessage),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: state.isLoading ? null : () => _onRequestOtp(),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryGold,
                disabledBackgroundColor: AppColors.primaryGold.withValues(alpha: 0.6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              child: state.isLoading
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                    )
                  : Text('Kirim Kode OTP', style: AppTypography.button),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildVerifyOtpStep(
    ForgotPasswordState state,
    ForgotPasswordViewModel notifier,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DekorinTextField(
            controller: _otpController,
            label: 'Kode OTP (6 Digit)',
            hint: '123456',
            prefixWidget: Padding(
              padding: const EdgeInsets.all(12.0),
              child: SvgPicture.asset(
                'assets/icons/lock.svg',
                width: 22,
                height: 22,
                colorFilter: const ColorFilter.mode(AppColors.textLight, BlendMode.srcIn),
              ),
            ),
            keyboardType: TextInputType.number,
            inputFormatters: [
              FilteringTextInputFormatter.digitsOnly,
              LengthLimitingTextInputFormatter(6),
            ],
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _onVerifyOtp(),
          ),
          _buildErrorBanner(state.errorMessage),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: state.isLoading ? null : _onVerifyOtp,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryGold,
                disabledBackgroundColor: AppColors.primaryGold.withValues(alpha: 0.6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              child: state.isLoading
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                    )
                  : Text('Verifikasi OTP', style: AppTypography.button),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 4,
            children: [
              TextButton(
                onPressed: state.isLoading ? null : notifier.goBackToPhoneStep,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  'Ganti Nomor',
                  style: AppTypography.labelMedium.copyWith(color: AppColors.textLight),
                ),
              ),
              TextButton(
                onPressed: (state.isLoading || state.resendCooldownSeconds > 0)
                    ? null
                    : () => _onRequestOtp(isResend: true),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                child: Text(
                  state.resendCooldownSeconds > 0
                      ? 'Kirim Ulang (${state.resendCooldownSeconds} dtk)'
                      : 'Kirim Ulang OTP',
                  style: AppTypography.labelMedium.copyWith(
                    color: state.resendCooldownSeconds > 0
                        ? AppColors.textLight
                        : AppColors.primaryGold,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildResetPasswordStep(
    ForgotPasswordState state,
    ForgotPasswordViewModel notifier,
  ) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.borderLight),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DekorinTextField(
            controller: _newPasswordController,
            label: 'Password Baru',
            hint: 'Minimal 6 karakter',
            prefixWidget: Padding(
              padding: const EdgeInsets.all(12.0),
              child: SvgPicture.asset(
                'assets/icons/lock.svg',
                width: 22,
                height: 22,
                colorFilter: const ColorFilter.mode(AppColors.textLight, BlendMode.srcIn),
              ),
            ),
            obscureText: !state.isNewPasswordVisible,
            textInputAction: TextInputAction.next,
            suffixIcon: IconButton(
              icon: Icon(
                state.isNewPasswordVisible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: AppColors.textLight,
              ),
              onPressed: notifier.toggleNewPasswordVisibility,
            ),
          ),
          const SizedBox(height: 16),
          DekorinTextField(
            controller: _confirmPasswordController,
            label: 'Konfirmasi Password Baru',
            hint: 'Ulangi password baru',
            prefixWidget: Padding(
              padding: const EdgeInsets.all(12.0),
              child: SvgPicture.asset(
                'assets/icons/lock.svg',
                width: 22,
                height: 22,
                colorFilter: const ColorFilter.mode(AppColors.textLight, BlendMode.srcIn),
              ),
            ),
            obscureText: !state.isConfirmPasswordVisible,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: (_) => _onResetPassword(),
            suffixIcon: IconButton(
              icon: Icon(
                state.isConfirmPasswordVisible
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
                color: AppColors.textLight,
              ),
              onPressed: notifier.toggleConfirmPasswordVisibility,
            ),
          ),
          _buildErrorBanner(state.errorMessage),
          const SizedBox(height: 20),
          SizedBox(
            height: 50,
            child: ElevatedButton(
              onPressed: state.isLoading ? null : _onResetPassword,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.primaryGold,
                disabledBackgroundColor: AppColors.primaryGold.withValues(alpha: 0.6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                elevation: 0,
              ),
              child: state.isLoading
                  ? const SizedBox(
                      height: 22,
                      width: 22,
                      child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                    )
                  : Text('Simpan Password Baru', style: AppTypography.button),
            ),
          ),
        ],
      ),
    );
  }
}
