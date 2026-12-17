import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;

import 'package:dekorin_apps/data/datasources/local/local_cache_service.dart';
import 'package:dekorin_apps/data/datasources/remote/api_endpoint.dart';
import 'package:dekorin_apps/data/datasources/remote/network_error_helper.dart';

/// Status konektivitas aplikasi terhadap internet & server Dekorin.
enum ServerConnectionStatus {
  /// Terhubung normal ke server.
  online,

  /// Perangkat tidak memiliki koneksi internet / DNS gagal.
  offline,

  /// Internet ada atau timeout, namun server Dekorin sedang gangguan / down (502/503/504/timeout).
  serverDown,
}

/// Snapshot status koneksi global yang diamati oleh UI (banner & error screen).
class ConnectionStateInfo {
  final ServerConnectionStatus status;
  final bool usingCachedData;
  final DateTime? lastSyncedAt;
  final String? lastErrorMessage;
  final bool isChecking;

  const ConnectionStateInfo({
    this.status = ServerConnectionStatus.online,
    this.usingCachedData = false,
    this.lastSyncedAt,
    this.lastErrorMessage,
    this.isChecking = false,
  });

  bool get isOnline => status == ServerConnectionStatus.online;
  bool get isOffline => status == ServerConnectionStatus.offline;
  bool get isServerDown => status == ServerConnectionStatus.serverDown;
  bool get hasIssue => !isOnline;

  ConnectionStateInfo copyWith({
    ServerConnectionStatus? status,
    bool? usingCachedData,
    DateTime? lastSyncedAt,
    String? lastErrorMessage,
    bool? isChecking,
    bool clearErrorMessage = false,
  }) {
    return ConnectionStateInfo(
      status: status ?? this.status,
      usingCachedData: usingCachedData ?? this.usingCachedData,
      lastSyncedAt: lastSyncedAt ?? this.lastSyncedAt,
      lastErrorMessage: clearErrorMessage ? null : (lastErrorMessage ?? this.lastErrorMessage),
      isChecking: isChecking ?? this.isChecking,
    );
  }
}

/// Layanan terpusat untuk melacak status koneksi internet & kesehatan server Dekorin.
///
/// Menggunakan [ValueNotifier] agar dapat diupdate langsung dari [ApiClient] (statis)
/// sekaligus diamati secara reaktif oleh Riverpod / widget Flutter.
class ConnectionStatusService extends ValueNotifier<ConnectionStateInfo> {
  ConnectionStatusService._() : super(const ConnectionStateInfo());

  static final ConnectionStatusService instance = ConnectionStatusService._();

  final Set<VoidCallback> _reconnectedListeners = <VoidCallback>{};

  /// Daftarkan callback yang dipanggil saat koneksi kembali pulih (dari offline/serverDown -> online).
  void addReconnectedListener(VoidCallback listener) {
    _reconnectedListeners.add(listener);
  }

  void removeReconnectedListener(VoidCallback listener) {
    _reconnectedListeners.remove(listener);
  }

  void _notifyReconnected() {
    for (final listener in List<VoidCallback>.from(_reconnectedListeners)) {
      try {
        listener();
      } catch (_) {}
    }
  }

  /// Dipanggil saat request HTTP berhasil (2xx).
  void reportOnline() {
    final wasHavingIssue = value.hasIssue;
    final now = DateTime.now();

    if (value.isOnline && !value.usingCachedData && !value.isChecking) {
      value = value.copyWith(lastSyncedAt: now);
      return;
    }

    value = ConnectionStateInfo(
      status: ServerConnectionStatus.online,
      usingCachedData: false,
      lastSyncedAt: now,
      isChecking: false,
    );

    if (wasHavingIssue) {
      _notifyReconnected();
    }
  }

  /// Dipanggil saat perangkat tidak memiliki koneksi internet.
  void reportOffline({
    bool servedFromCache = false,
    DateTime? cachedAt,
    String? message,
  }) {
    value = value.copyWith(
      status: ServerConnectionStatus.offline,
      usingCachedData: value.usingCachedData || servedFromCache,
      lastSyncedAt: cachedAt ?? value.lastSyncedAt ?? LocalCacheService.getLastSyncTime(),
      lastErrorMessage: message ?? 'Tidak ada koneksi internet. Periksa Wi-Fi atau data seluler Anda.',
      isChecking: false,
    );
  }

  /// Dipanggil saat server Dekorin sedang down / timeout / 502 / 503 / 504.
  void reportServerDown({
    bool servedFromCache = false,
    DateTime? cachedAt,
    String? message,
  }) {
    value = value.copyWith(
      status: ServerConnectionStatus.serverDown,
      usingCachedData: value.usingCachedData || servedFromCache,
      lastSyncedAt: cachedAt ?? value.lastSyncedAt ?? LocalCacheService.getLastSyncTime(),
      lastErrorMessage: message ??
          'Server Dekorin sedang gangguan atau pemeliharaan. Data Anda tetap aman, silakan coba lagi nanti.',
      isChecking: false,
    );
  }

  /// Melakukan pengecekan kesehatan server ringan ke endpoint publik `/app/version`.
  ///
  /// Mengembalikan `true` jika server kembali merespons normal.
  Future<bool> checkConnection() async {
    if (value.isChecking) return value.isOnline;

    value = value.copyWith(isChecking: true);
    try {
      final response = await http
          .get(
            Uri.parse('${ApiEndpoint.baseUrl}${ApiEndpoint.appVersion}'),
            headers: const {'Accept': 'application/json'},
          )
          .timeout(const Duration(seconds: 6));

      if (response.statusCode >= 200 && response.statusCode < 500) {
        reportOnline();
        return true;
      }

      reportServerDown();
      return false;
    } on TimeoutException {
      reportServerDown();
      return false;
    } catch (e) {
      if (isNetworkConnectionError(e)) {
        reportOffline();
      } else {
        reportServerDown();
      }
      return false;
    }
  }
}

/// Notifier Riverpod yang meneruskan perubahan dari singleton [ConnectionStatusService]
/// tanpa pernah men-dispose singleton saat `ProviderScope` dihancurkan.
class ConnectionStatusNotifier extends Notifier<ConnectionStateInfo> {
  @override
  ConnectionStateInfo build() {
    void listener() {
      state = ConnectionStatusService.instance.value;
    }

    ConnectionStatusService.instance.addListener(listener);
    ref.onDispose(() {
      ConnectionStatusService.instance.removeListener(listener);
    });
    return ConnectionStatusService.instance.value;
  }
}

/// Provider Riverpod untuk memantau status koneksi & mode offline secara reaktif di UI.
final connectionStatusProvider = NotifierProvider<ConnectionStatusNotifier, ConnectionStateInfo>(
  ConnectionStatusNotifier.new,
);
