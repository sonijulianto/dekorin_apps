import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dekorin_apps/data/repositories/auth_repository_impl.dart';
import 'package:dekorin_apps/domain/models/user.dart';
import 'package:dekorin_apps/domain/repositories/auth_repository.dart';
import 'package:dekorin_apps/ui/features/login/view_models/forgot_password_view_model.dart';
import 'package:dekorin_apps/ui/features/login/views/forgot_password_view.dart';

class FakeForgotPasswordAuthRepository implements AuthRepository {
  bool requestOtpCalled = false;
  bool verifyOtpCalled = false;
  bool resetPasswordCalled = false;
  String? lastPhone;
  String? lastOtp;
  String? lastNewPassword;
  String? errorToThrow;

  @override
  Future<User> login({
    required String phone,
    required String password,
    String? email,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    throw UnimplementedError();
  }

  @override
  Future<int> requestForgotPasswordOtp({required String phone}) async {
    if (errorToThrow != null) throw Exception(errorToThrow);
    requestOtpCalled = true;
    lastPhone = phone;
    return 60;
  }

  @override
  Future<void> verifyForgotPasswordOtp({
    required String phone,
    required String otp,
  }) async {
    if (errorToThrow != null) throw Exception(errorToThrow);
    verifyOtpCalled = true;
    lastPhone = phone;
    lastOtp = otp;
  }

  @override
  Future<void> resetPasswordWithOtp({
    required String phone,
    required String otp,
    required String newPassword,
  }) async {
    if (errorToThrow != null) throw Exception(errorToThrow);
    resetPasswordCalled = true;
    lastPhone = phone;
    lastOtp = otp;
    lastNewPassword = newPassword;
  }
}

void main() {
  group('ForgotPasswordViewModel', () {
    late FakeForgotPasswordAuthRepository fakeRepo;
    late ProviderContainer container;

    setUp(() {
      fakeRepo = FakeForgotPasswordAuthRepository();
      container = ProviderContainer(
        overrides: [
          authRepositoryProvider.overrideWithValue(fakeRepo),
        ],
      );
    });

    tearDown(() {
      container.dispose();
    });

    test('validates phone before requesting OTP', () async {
      final notifier = container.read(forgotPasswordViewModelProvider.notifier);

      expect(await notifier.requestOtp(phone: ''), false);
      expect(
        container.read(forgotPasswordViewModelProvider).errorMessage,
        'Nomor WhatsApp wajib diisi',
      );

      expect(await notifier.requestOtp(phone: '0812'), false);
      expect(
        container.read(forgotPasswordViewModelProvider).errorMessage,
        'Nomor WhatsApp tidak valid (minimal 9 digit)',
      );
      expect(fakeRepo.requestOtpCalled, false);
    });

    test('moves through request -> verify -> reset flow cleanly', () async {
      final notifier = container.read(forgotPasswordViewModelProvider.notifier);

      final requested = await notifier.requestOtp(phone: '081234567890');
      expect(requested, true);
      expect(fakeRepo.requestOtpCalled, true);
      expect(
        container.read(forgotPasswordViewModelProvider).step,
        ForgotPasswordStep.verifyOtp,
      );
      expect(
        container.read(forgotPasswordViewModelProvider).resendCooldownSeconds,
        60,
      );

      // Invalid OTP format
      expect(await notifier.verifyOtp(otp: '123'), false);
      expect(fakeRepo.verifyOtpCalled, false);

      // Valid OTP format
      final verified = await notifier.verifyOtp(otp: '654321');
      expect(verified, true);
      expect(fakeRepo.verifyOtpCalled, true);
      expect(
        container.read(forgotPasswordViewModelProvider).step,
        ForgotPasswordStep.resetPassword,
      );

      // Password mismatch
      expect(
        await notifier.resetPassword(
          newPassword: 'password123',
          confirmPassword: 'different123',
        ),
        false,
      );
      expect(fakeRepo.resetPasswordCalled, false);

      // Valid reset
      final resetOk = await notifier.resetPassword(
        newPassword: 'password123',
        confirmPassword: 'password123',
      );
      expect(resetOk, true);
      expect(fakeRepo.resetPasswordCalled, true);
      expect(fakeRepo.lastPhone, '081234567890');
      expect(fakeRepo.lastOtp, '654321');
      expect(fakeRepo.lastNewPassword, 'password123');
    });
  });

  group('ForgotPasswordView Widget Tests', () {
    testWidgets('renders step 1 and advances to OTP step on submit', (WidgetTester tester) async {
      final fakeRepo = FakeForgotPasswordAuthRepository();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authRepositoryProvider.overrideWithValue(fakeRepo),
          ],
          child: const MaterialApp(
            home: ForgotPasswordView(initialPhone: '081234567890'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Lupa Password'), findsOneWidget);
      expect(find.text('Reset via WhatsApp'), findsOneWidget);
      expect(find.text('Kirim Kode OTP'), findsOneWidget);

      await tester.tap(find.text('Kirim Kode OTP'));
      await tester.pumpAndSettle();

      expect(fakeRepo.requestOtpCalled, true);
      expect(find.text('Verifikasi OTP'), findsOneWidget);
      expect(find.text('Kode OTP (6 Digit)'), findsOneWidget);
    });
  });
}
