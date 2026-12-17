import 'package:material_ui/material_ui.dart';

import 'package:dekorin_apps/config/theme/app_theme.dart';
import 'package:dekorin_apps/data/datasources/remote/api_client.dart';
import 'package:dekorin_apps/data/services/connection_status_service.dart';

/// Widget tampilan error ramah pengguna saat halaman belum memiliki cache lokal
/// dan gagal terhubung ke internet atau server Dekorin.
class ServerErrorStateWidget extends StatefulWidget {
  final Object error;
  final VoidCallback onRetry;
  final String? fallbackTitle;

  const ServerErrorStateWidget({
    super.key,
    required this.error,
    required this.onRetry,
    this.fallbackTitle,
  });

  @override
  State<ServerErrorStateWidget> createState() => _ServerErrorStateWidgetState();
}

class _ServerErrorStateWidgetState extends State<ServerErrorStateWidget> {
  bool _isRetrying = false;

  bool get _isOffline {
    if (widget.error is ApiException) {
      return (widget.error as ApiException).isOffline;
    }
    return ConnectionStatusService.instance.value.isOffline;
  }

  bool get _isServerDown {
    if (widget.error is ApiException) {
      return (widget.error as ApiException).isServerDown;
    }
    return ConnectionStatusService.instance.value.isServerDown;
  }

  Future<void> _handleRetry() async {
    if (_isRetrying) return;
    setState(() => _isRetrying = true);
    try {
      await ConnectionStatusService.instance.checkConnection();
      widget.onRetry();
    } finally {
      if (mounted) {
        setState(() => _isRetrying = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isOffline = _isOffline;
    final isServerDown = _isServerDown;

    final IconData iconData = isOffline
        ? Icons.wifi_off_rounded
        : isServerDown
            ? Icons.cloud_off_rounded
            : Icons.error_outline_rounded;

    final Color iconColor = isOffline
        ? AppColors.warningAmber
        : isServerDown
            ? AppColors.primaryGold
            : AppColors.errorRed;

    final Color badgeBg = isOffline
        ? const Color(0xFFFFF4E5)
        : isServerDown
            ? AppColors.goldLight
            : AppColors.errorRed.withValues(alpha: 0.1);

    final String title = isOffline
        ? 'Tidak Ada Koneksi Internet'
        : isServerDown
            ? 'Server Sedang Gangguan'
            : (widget.fallbackTitle ?? 'Gagal Memuat Data');

    final String message = isOffline
        ? 'Periksa koneksi Wi-Fi atau data seluler Anda, lalu tekan Coba Lagi untuk memuat data terbaru.'
        : isServerDown
            ? 'Server Dekorin sedang dalam pemeliharaan atau gangguan sementara. Data Anda tetap aman, silakan coba beberapa saat lagi.'
            : widget.error.toString();

    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: badgeBg,
                shape: BoxShape.circle,
              ),
              child: Icon(
                iconData,
                color: iconColor,
                size: 36,
              ),
            ),
            const SizedBox(height: 18),
            Text(
              title,
              style: AppTypography.titleLarge.copyWith(
                color: AppColors.textDark,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              message,
              style: AppTypography.bodyMedium.copyWith(
                color: AppColors.textLight,
                height: 1.5,
              ),
              textAlign: TextAlign.center,
            ),
            if (isServerDown) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: AppColors.goldLight,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.verified_user_outlined, size: 16, color: AppColors.secondaryGold),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        'Sesi login dan data Anda tetap aman tersimpan',
                        style: AppTypography.caption.copyWith(
                          color: AppColors.textDark,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 22),
            SizedBox(
              width: 180,
              child: ElevatedButton.icon(
                onPressed: _isRetrying ? null : _handleRetry,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryGold,
                  padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: _isRetrying
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.refresh_rounded, size: 18, color: Colors.white),
                label: Text(
                  _isRetrying ? 'Memeriksa...' : 'Coba Lagi',
                  style: AppTypography.button,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
