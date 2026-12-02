import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:dekorin_apps/data/datasources/remote/api_client.dart';
import 'package:dekorin_apps/data/repositories/auth_repository_impl.dart';
import 'package:dekorin_apps/domain/repositories/auth_repository.dart';

enum ForgotPasswordStep {
  enterPhone,
  verifyOtp,
  resetPassword,
}

class ForgotPasswordState {
  const ForgotPasswordState({
    this.step = ForgotPasswordStep.enterPhone,
    this.phone = '',
    this.otp = '',
    this.isLoading = false,
    this.errorMessage,
    this.resendCooldownSeconds = 0,
    this.isNewPasswordVisible = false,
    this.isConfirmPasswordVisible = false,
  });

  final ForgotPasswordStep step;
  final String phone;
  final String otp;
  final bool isLoading;
  final String? errorMessage;
  final int resendCooldownSeconds;
  final bool isNewPasswordVisible;
  final bool isConfirmPasswordVisible;

  ForgotPasswordState copyWith({
    ForgotPasswordStep? step,
    String? phone,
    String? otp,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
    int? resendCooldownSeconds,
    bool? isNewPasswordVisible,
    bool? isConfirmPasswordVisible,
  }) {
    return ForgotPasswordState(
      step: step ?? this.step,
      phone: phone ?? this.phone,
      otp: otp ?? this.otp,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      resendCooldownSeconds: resendCooldownSeconds ?? this.resendCooldownSeconds,
      isNewPasswordVisible: isNewPasswordVisible ?? this.isNewPasswordVisible,
      isConfirmPasswordVisible: isConfirmPasswordVisible ?? this.isConfirmPasswordVisible,
    );
  }
}

final forgotPasswordViewModelProvider =
    NotifierProvider.autoDispose<ForgotPasswordViewModel, ForgotPasswordState>(() {
  return ForgotPasswordViewModel();
});

class ForgotPasswordViewModel extends AutoDisposeNotifier<ForgotPasswordState> {
  late final AuthRepository _authRepository;
  Timer? _cooldownTimer;

  @override
  ForgotPasswordState build() {
    _authRepository = ref.watch(authRepositoryProvider);
    ref.onDispose(() {
      _cooldownTimer?.cancel();
    });
    return const ForgotPasswordState();
  }

  void clearError() {
    if (state.errorMessage != null) {
      state = state.copyWith(clearError: true);
    }
  }

  void toggleNewPasswordVisibility() {
    state = state.copyWith(isNewPasswordVisible: !state.isNewPasswordVisible);
  }

  void toggleConfirmPasswordVisibility() {
    state = state.copyWith(isConfirmPasswordVisible: !state.isConfirmPasswordVisible);
  }

  void goBackToPhoneStep() {
    _cooldownTimer?.cancel();
    state = state.copyWith(
      step: ForgotPasswordStep.enterPhone,
      otp: '',
      resendCooldownSeconds: 0,
      clearError: true,
    );
  }

  void _startCooldown(int seconds) {
    _cooldownTimer?.cancel();
    if (seconds <= 0) {
      state = state.copyWith(resendCooldownSeconds: 0);
      return;
    }
    state = state.copyWith(resendCooldownSeconds: seconds);
    _cooldownTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining = state.resendCooldownSeconds - 1;
      if (remaining <= 0) {
        timer.cancel();
        state = state.copyWith(resendCooldownSeconds: 0);
      } else {
        state = state.copyWith(resendCooldownSeconds: remaining);
      }
    });
  }

  String _extractErrorMessage(Object error, String fallback) {
    if (error is ApiException) {
      return error.message;
    }
    return error.toString().replaceFirst('Exception: ', '').trim().isNotEmpty
        ? error.toString().replaceFirst('Exception: ', '')
        : fallback;
  }

  Future<bool> requestOtp({
    required String phone,
    bool isResend = false,
  }) async {
    final trimmedPhone = phone.trim();
    final digitsOnly = trimmedPhone.replaceAll(RegExp(r'[^0-9]'), '');

    if (trimmedPhone.isEmpty) {
      state = state.copyWith(errorMessage: 'Nomor WhatsApp wajib diisi', clearError: false);
      return false;
    }
    if (digitsOnly.length < 9 || digitsOnly.length > 15) {
      state = state.copyWith(
        errorMessage: 'Nomor WhatsApp tidak valid (minimal 9 digit)',
        clearError: false,
      );
      return false;
    }
    if (isResend && state.resendCooldownSeconds > 0) {
      return false;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      final cooldown = await _authRepository.requestForgotPasswordOtp(phone: trimmedPhone);
      state = state.copyWith(
        isLoading: false,
        step: ForgotPasswordStep.verifyOtp,
        phone: trimmedPhone,
        otp: isResend ? '' : state.otp,
      );
      _startCooldown(cooldown > 0 ? cooldown : 60);
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _extractErrorMessage(e, 'Gagal mengirim kode OTP ke WhatsApp'),
        clearError: false,
      );
      return false;
    }
  }

  Future<bool> verifyOtp({required String otp}) async {
    final cleanOtp = otp.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(cleanOtp)) {
      state = state.copyWith(
        errorMessage: 'Kode OTP harus terdiri dari 6 digit angka',
        clearError: false,
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      await _authRepository.verifyForgotPasswordOtp(
        phone: state.phone,
        otp: cleanOtp,
      );
      _cooldownTimer?.cancel();
      state = state.copyWith(
        isLoading: false,
        otp: cleanOtp,
        step: ForgotPasswordStep.resetPassword,
      );
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _extractErrorMessage(e, 'Kode OTP tidak valid'),
        clearError: false,
      );
      return false;
    }
  }

  Future<bool> resetPassword({
    required String newPassword,
    required String confirmPassword,
  }) async {
    final next = newPassword.trim();
    final conf = confirmPassword.trim();

    if (next.isEmpty) {
      state = state.copyWith(errorMessage: 'Password baru wajib diisi', clearError: false);
      return false;
    }
    if (next.length < 6) {
      state = state.copyWith(errorMessage: 'Password baru minimal 6 karakter', clearError: false);
      return false;
    }
    if (next != conf) {
      state = state.copyWith(
        errorMessage: 'Konfirmasi password baru tidak cocok',
        clearError: false,
      );
      return false;
    }

    state = state.copyWith(isLoading: true, clearError: true);

    try {
      await _authRepository.resetPasswordWithOtp(
        phone: state.phone,
        otp: state.otp,
        newPassword: next,
      );
      state = state.copyWith(isLoading: false);
      return true;
    } catch (e) {
      state = state.copyWith(
        isLoading: false,
        errorMessage: _extractErrorMessage(e, 'Gagal mereset password'),
        clearError: false,
      );
      return false;
    }
  }
}
