import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';

import 'package:dekorin_apps/config/theme/app_theme.dart';
import 'package:dekorin_apps/ui/core/widgets/app_update_dialog.dart';
import 'package:dekorin_apps/ui/core/widgets/dekorin_text_field.dart';
import 'package:dekorin_apps/ui/features/login/view_models/login_view_model.dart';
import 'package:dekorin_apps/ui/features/login/views/forgot_password_view.dart';
import 'package:dekorin_apps/ui/features/login/views/register_company_view.dart';

/// Login screen for the Dekorin app.
///
/// Displays the brand logo, phone/password fields, and a login button.
/// Listens to [loginViewModelProvider] for state changes via Riverpod.
class LoginView extends ConsumerStatefulWidget {
  const LoginView({super.key});

  @override
  ConsumerState<LoginView> createState() => _LoginViewState();
}

class _LoginViewState extends ConsumerState<LoginView> {
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _formKey = GlobalKey<FormState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      AppUpdateChecker.check(context);
    });
  }

  @override
  void dispose() {
    _phoneController.dispose();
    _passwordController.dispose();
    super.dispose();
  }

  void _onLogin() {
    ref.read(loginViewModelProvider.notifier).clearError();
    ref.read(loginViewModelProvider.notifier).login(phone: _phoneController.text, password: _passwordController.text);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(loginViewModelProvider);

    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 28),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  // --- Logo / Brand ---
                  _buildLogo(),
                  const SizedBox(height: 12),
                  Text(
                    'Kelola bisnis Anda\ndengan mudah dan efisien',
                    textAlign: TextAlign.center,
                    style: AppTypography.bodyMedium.copyWith(color: AppTheme.textLight, height: 1.5),
                  ),
                  const SizedBox(height: 48),

                  // --- Phone Field ---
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
                    textInputAction: TextInputAction.next,
                  ),
                  const SizedBox(height: 16),

                  // --- Password Field ---
                  DekorinTextField(
                    controller: _passwordController,
                    label: 'Password',
                    hint: 'Masukkan password',
                    prefixWidget: Padding(
                      padding: const EdgeInsets.all(12.0),
                      child: SvgPicture.asset(
                        'assets/icons/lock.svg',
                        width: 22,
                        height: 22,
                        colorFilter: const ColorFilter.mode(AppColors.textLight, BlendMode.srcIn),
                      ),
                    ),
                    obscureText: !state.isPasswordVisible,
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) => _onLogin(),
                    suffixIcon: IconButton(
                      icon: Icon(
                        state.isPasswordVisible ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                        color: AppTheme.textLight,
                      ),
                      onPressed: () {
                        ref.read(loginViewModelProvider.notifier).togglePasswordVisibility();
                      },
                    ),
                  ),
                  const SizedBox(height: 8),

                  // --- Lupa Password Link ---
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: state.isLoading
                          ? null
                          : () async {
                              final resetPhone = await Navigator.push<String>(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => ForgotPasswordView(
                                    initialPhone: _phoneController.text.trim(),
                                  ),
                                ),
                              );
                              if (resetPhone != null && resetPhone.isNotEmpty && mounted) {
                                _phoneController.text = resetPhone;
                                _passwordController.clear();
                              }
                            },
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        'Lupa Password?',
                        style: AppTypography.labelMedium.copyWith(
                          color: AppColors.primaryGold,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ),

                  // --- Error Message ---
                  if (state.errorMessage != null) ...[
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: AppTheme.errorRed.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.error_outline, color: AppTheme.errorRed, size: 20),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              state.errorMessage!,
                              style: AppTypography.bodyMedium.copyWith(color: AppTheme.errorRed, fontSize: 13),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 28),

                  // --- Login Button ---
                  ElevatedButton(
                    onPressed: state.isLoading ? null : _onLogin,
                    child: state.isLoading
                        ? const SizedBox(
                            height: 22,
                            width: 22,
                            child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white),
                          )
                        : Text('Masuk', style: AppTypography.button),
                  ),
                  const SizedBox(height: 14),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: OutlinedButton(
                      onPressed: state.isLoading
                          ? null
                          : () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(builder: (_) => const RegisterCompanyView()),
                              );
                            },
                      style: OutlinedButton.styleFrom(
                        side: const BorderSide(color: AppColors.primaryGold),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text(
                        'Daftar',
                        style: AppTypography.labelLarge.copyWith(color: AppColors.primaryGold),
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),

                  // --- Footer ---
                  Text(
                    '© 2026 Dekorin. All rights reserved.',
                    style: AppTypography.bodySmall.copyWith(color: AppTheme.textLight.withValues(alpha: 0.6)),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLogo() {
    return Image.asset(
      'assets/images/logo.png',
      height: 150,
      fit: BoxFit.contain,
      errorBuilder: (context, error, stackTrace) {
        return SizedBox(
          height: 150,
          child: Center(
            child: Text(
              'Dekorin',
              style: AppTypography.h1.copyWith(color: AppColors.primaryGold),
            ),
          ),
        );
      },
    );
  }
}
