import 'package:flutter/foundation.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';

/// Hasil pengecekan dan unduhan patch Shorebird OTA.
enum ShorebirdPatchResult {
  upToDate,
  downloaded,
  restartRequired,
  unavailable,
  error,
}

/// Wrapper web-safe untuk Shorebird Code Push di platform mobile (Android & iOS).
class ShorebirdUpdateService {
  ShorebirdUpdateService._();

  static final ShorebirdUpdater _updater = ShorebirdUpdater();

  /// Apakah Shorebird updater aktif di build saat ini (selalu false di Web & debug build).
  static bool get isAvailable {
    if (kIsWeb) return false;
    try {
      return _updater.isAvailable;
    } catch (_) {
      return false;
    }
  }

  /// Membaca nomor patch yang sedang aktif saat ini, atau null jika belum ada / tidak tersedia.
  static Future<int?> readCurrentPatchNumber() async {
    if (!isAvailable) return null;
    try {
      final patch = await _updater.readCurrentPatch();
      return patch?.number;
    } catch (e) {
      debugPrint('ShorebirdUpdateService.readCurrentPatchNumber error: $e');
      return null;
    }
  }

  /// Memeriksa ketersediaan patch baru dan mengunduhnya jika tersedia.
  static Future<ShorebirdPatchResult> checkAndDownloadPatch() async {
    if (!isAvailable) return ShorebirdPatchResult.unavailable;
    try {
      final status = await _updater.checkForUpdate();
      switch (status) {
        case UpdateStatus.outdated:
          await _updater.update();
          return ShorebirdPatchResult.downloaded;
        case UpdateStatus.restartRequired:
          return ShorebirdPatchResult.restartRequired;
        case UpdateStatus.upToDate:
          return ShorebirdPatchResult.upToDate;
        case UpdateStatus.unavailable:
          return ShorebirdPatchResult.unavailable;
      }
    } catch (e) {
      debugPrint('ShorebirdUpdateService.checkAndDownloadPatch error: $e');
      return ShorebirdPatchResult.error;
    }
  }
}
