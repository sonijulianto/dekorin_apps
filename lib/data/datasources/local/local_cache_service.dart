import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Entri cache lokal untuk respons HTTP GET beserta waktu simpan.
class CachedApiResponse {
  final dynamic data;
  final DateTime cachedAt;

  const CachedApiResponse({
    required this.data,
    required this.cachedAt,
  });
}

/// Penyimpanan cache lokal ringan berbasis [SharedPreferences] (Mobile & Web)
/// untuk mendukung mode Read-Only Offline saat tidak ada internet atau server down.
///
/// - Semua key diberi prefix `api_cache_v1:` agar terisolasi dari preferensi lain.
/// - Menerapkan batas maksimal entri (LRU sederhana) agar penyimpanan lokal tetap hemat.
/// - Otomatis dibersihkan saat user logout melalui [DataPreferences.logout].
class LocalCacheService {
  LocalCacheService._();

  static const String _keyPrefix = 'api_cache_v1:';
  static const String _indexKey = 'api_cache_v1_index';
  static const String _lastSyncKey = 'api_cache_v1_last_sync';
  static const int _maxEntries = 60;
  static const int _maxPayloadBytes = 512 * 1024; // 512 KB per entri

  static SharedPreferences? _prefs;

  /// Diinisialisasi sekali dari [DataPreferences.init].
  static void init(SharedPreferences prefs) {
    _prefs = prefs;
  }

  static Future<SharedPreferences> _ensurePrefs() async {
    return _prefs ??= await SharedPreferences.getInstance();
  }

  /// Menentukan apakah endpoint GET layak disimpan ke cache lokal.
  static bool isCacheableEndpoint(String endpoint) {
    final normalized = endpoint.trim();
    if (normalized.isEmpty) return false;
    if (normalized.startsWith('/app/version')) return false;
    if (normalized.startsWith('/client-logs')) return false;
    if (normalized.startsWith('/auth/')) return false;
    return true;
  }

  static String _storageKey(String endpoint) => '$_keyPrefix$endpoint';

  /// Menyimpan respons JSON dari endpoint GET ke penyimpanan lokal.
  static Future<void> save(String endpoint, dynamic data) async {
    if (!isCacheableEndpoint(endpoint)) return;

    try {
      final prefs = await _ensurePrefs();
      final nowMs = DateTime.now().millisecondsSinceEpoch;
      final encoded = jsonEncode({
        'ts': nowMs,
        'data': data,
      });

      // Hindari menyimpan payload raksasa ke SharedPreferences
      if (encoded.length > _maxPayloadBytes) return;

      final key = _storageKey(endpoint);
      await prefs.setString(key, encoded);
      await prefs.setInt(_lastSyncKey, nowMs);

      // Update daftar indeks LRU
      final index = List<String>.from(prefs.getStringList(_indexKey) ?? const []);
      index.remove(key);
      index.add(key);

      while (index.length > _maxEntries) {
        final oldestKey = index.removeAt(0);
        await prefs.remove(oldestKey);
      }

      await prefs.setStringList(_indexKey, index);
    } catch (_) {
      // Gagal menulis cache tidak boleh mengganggu alur utama aplikasi
    }
  }

  /// Membaca respons cache lokal untuk [endpoint] jika tersedia.
  static CachedApiResponse? read(String endpoint) {
    if (!isCacheableEndpoint(endpoint)) return null;
    final prefs = _prefs;
    if (prefs == null) return null;

    try {
      final raw = prefs.getString(_storageKey(endpoint));
      if (raw == null || raw.isEmpty) return null;

      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return null;

      final ts = (decoded['ts'] as num?)?.toInt();
      if (ts == null) return null;

      return CachedApiResponse(
        data: decoded['data'],
        cachedAt: DateTime.fromMillisecondsSinceEpoch(ts),
      );
    } catch (_) {
      return null;
    }
  }

  /// Waktu sinkronisasi terakhir yang berhasil ke server.
  static DateTime? getLastSyncTime() {
    final prefs = _prefs;
    if (prefs == null) return null;
    final ts = prefs.getInt(_lastSyncKey);
    if (ts == null) return null;
    return DateTime.fromMillisecondsSinceEpoch(ts);
  }

  /// Menghapus seluruh cache lokal (wajib dipanggil saat logout / ganti akun).
  static Future<void> clearAll() async {
    try {
      final prefs = await _ensurePrefs();
      final keysToRemove = prefs
          .getKeys()
          .where((k) => k.startsWith(_keyPrefix) || k == _indexKey || k == _lastSyncKey)
          .toList();

      for (final key in keysToRemove) {
        await prefs.remove(key);
      }
    } catch (_) {}
  }
}
