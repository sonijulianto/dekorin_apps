import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'package:dekorin_apps/config/theme/app_theme.dart';
import 'package:dekorin_apps/data/services/connection_status_service.dart';

/// Banner global yang muncul otomatis di bagian atas layar ketika perangkat offline
/// atau server Dekorin sedang gangguan / pemeliharaan.
///
/// Menampilkan:
/// - Status jelas: Mode Offline vs Server Sedang Gangguan
/// - Timestamp data terakhir yang berhasil disinkronkan (mode baca / cache lokal)
/// - Tombol "Coba Lagi" untuk mengecek koneksi & menyegarkan data
class ConnectionStatusBanner extends ConsumerWidget {
  final VoidCallback? onReconnected;

  const ConnectionStatusBanner({
    super.key,
    this.onReconnected,
  });

  String _formatLastSync(DateTime? dt) {
    if (dt == null) return '';
    final now = DateTime.now();
    final isSameDay = dt.year == now.year && dt.month == now.month && dt.day == now.day;
    if (isSameDay) {
      return DateFormat('HH:mm', 'id_ID').format(dt);
    }
    return DateFormat('dd MMM, HH:mm', 'id_ID').format(dt);
  }

  Future<void> _handleRetry(BuildContext context) async {
    final recovered = await ConnectionStatusService.instance.checkConnection();
    if (!context.mounted) return;

    if (recovered) {
      onReconnected?.call();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Koneksi kembali normal! Memperbarui data terbaru...',
            style: AppTypography.bodySmall.copyWith(color: Colors.white),
          ),
          backgroundColor: AppColors.successGreen,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
    } else {
      final info = ConnectionStatusService.instance.value;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            info.isOffline
                ? 'Masih belum ada koneksi internet.'
                : 'Server masih dalam pemulihan. Data terakhir tetap dapat dilihat.',
            style: AppTypography.bodySmall.copyWith(color: Colors.white),
          ),
          backgroundColor: AppColors.textDark,
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 3),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final info = ref.watch(connectionStatusProvider);

    if (info.isOnline) {
      return const SizedBox.shrink();
    }

    final isOffline = info.isOffline;
    final bgColor = isOffline ? const Color(0xFFFFF6E8) : const Color(0xFFFFF1EE);
    final borderColor = isOffline
        ? AppColors.warningAmber.withValues(alpha: 0.45)
        : AppColors.errorRed.withValues(alpha: 0.35);
    final accentColor = isOffline ? const Color(0xFFB45309) : const Color(0xFFB91C1C);

    final title = isOffline
        ? (info.usingCachedData ? 'Mode Offline (Hanya Baca)' : 'Tidak Ada Koneksi Internet')
        : (info.usingCachedData ? 'Server Gangguan • Mode Baca' : 'Server Sedang Gangguan');

    final syncTime = _formatLastSync(info.lastSyncedAt);
    final subtitle = info.usingCachedData && syncTime.isNotEmpty
        ? 'Menampilkan data terakhir ($syncTime)'
        : isOffline
            ? 'Periksa Wi-Fi atau data seluler Anda'
            : 'Data Anda tetap aman, coba beberapa saat lagi';

    return Material(
      color: bgColor,
      child: SafeArea(
        bottom: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
          decoration: BoxDecoration(
            color: bgColor,
            border: Border(
              bottom: BorderSide(color: borderColor, width: 1),
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: accentColor.withValues(alpha: 0.12),
                  shape: BoxShape.circle,
                ),
                child: Icon(
                  isOffline ? Icons.wifi_off_rounded : Icons.cloud_off_rounded,
                  size: 16,
                  color: accentColor,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: AppTypography.labelMedium.copyWith(
                        color: accentColor,
                        fontWeight: FontWeight.w700,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    Text(
                      subtitle,
                      style: AppTypography.caption.copyWith(
                        color: AppColors.textDark.withValues(alpha: 0.78),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: info.isChecking ? null : () => _handleRetry(context),
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: accentColor.withValues(alpha: 0.35)),
                  ),
                  child: info.isChecking
                      ? SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: accentColor,
                          ),
                        )
                      : Text(
                          'Coba Lagi',
                          style: AppTypography.caption.copyWith(
                            color: accentColor,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
