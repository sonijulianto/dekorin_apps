import 'package:dekorin_apps/domain/models/user.dart';

/// Contract for authentication operations.
abstract class AuthRepository {
  /// Attempts to log in with the given [phone] and [password].
  Future<User> login({
    required String phone,
    required String password,
    String? email,
  });

  /// Mengubah password akun user yang sedang aktif
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  });

  /// Mengirimkan OTP reset password ke nomor WhatsApp terdaftar
  Future<int> requestForgotPasswordOtp({required String phone});

  /// Memverifikasi kode OTP reset password
  Future<void> verifyForgotPasswordOtp({
    required String phone,
    required String otp,
  });

  /// Mereset password dengan kode OTP WhatsApp yang valid
  Future<void> resetPasswordWithOtp({
    required String phone,
    required String otp,
    required String newPassword,
  });
}
