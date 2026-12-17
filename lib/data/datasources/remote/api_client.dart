import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'package:dekorin_apps/data/datasources/local/data_preferences.dart';
import 'package:dekorin_apps/data/datasources/local/local_cache_service.dart';
import 'package:dekorin_apps/data/datasources/remote/api_endpoint.dart';
import 'package:dekorin_apps/data/datasources/remote/image_compressor.dart';
import 'package:dekorin_apps/data/datasources/remote/network_error_helper.dart';
import 'package:dekorin_apps/data/services/connection_status_service.dart';
import 'package:dekorin_apps/data/services/error_log_service.dart';
import 'package:dekorin_apps/domain/models/picked_image_data.dart';

/// Klasifikasi jenis error API agar UI dapat menampilkan pesan & aksi yang tepat.
enum ApiErrorType {
  offline,
  serverDown,
  unauthorized,
  client,
  unknown,
}

/// Exception khusus yang membawa pesan error dari API beserta klasifikasinya.
class ApiException implements Exception {
  final String message;
  final int? statusCode;
  final ApiErrorType errorType;

  ApiException(
    this.message, {
    this.statusCode,
    this.errorType = ApiErrorType.unknown,
  });

  bool get isOffline => errorType == ApiErrorType.offline;
  bool get isServerDown => errorType == ApiErrorType.serverDown;
  bool get isNetworkOrServerIssue => isOffline || isServerDown;

  @override
  String toString() => message;
}

/// HTTP Client terpusat untuk seluruh aplikasi (Mobile & Web).
///
/// Menangani:
/// - Base URL otomatis dari [ApiEndpoint]
/// - Header `Content-Type` & `Authorization` (Bearer token) otomatis
/// - Auto-retry ringan untuk request `GET` saat terjadi gangguan sesaat
/// - Network-First + Local Cache Fallback otomatis untuk request `GET`
/// - Deteksi perbedaan Offline vs Server Down (termasuk kode Cloudflare 52x & Nginx 502/503/504)
/// - Sinkronisasi status global ke [ConnectionStatusService]
class ApiClient {
  ApiClient._();

  /// Timeout default untuk semua HTTP request normal.
  static const _timeout = Duration(seconds: 15);

  /// Timeout cepat saat server sudah terdeteksi gangguan dan cache lokal tersedia.
  static const _fastFallbackTimeout = Duration(seconds: 5);

  /// Jeda sebelum retry otomatis untuk request GET.
  static const _retryDelay = Duration(milliseconds: 1200);

  /// Callback global yang dipanggil saat token kadaluarsa atau tidak valid (HTTP 401)
  static void Function()? onUnauthorized;
  static bool _isHandlingUnauthorized = false;

  static void _triggerUnauthorized() {
    if (_isHandlingUnauthorized) return;
    _isHandlingUnauthorized = true;

    DataPreferences.logout();

    try {
      onUnauthorized?.call();
    } catch (_) {}

    Future.delayed(const Duration(seconds: 2), () {
      _isHandlingUnauthorized = false;
    });
  }

  /// Mendeteksi status HTTP yang menandakan server origin/gateway sedang down
  /// (Nginx 502/503/504 dan Cloudflare 520-526).
  static bool _isServerUnavailableStatus(int statusCode) {
    return statusCode == 502 ||
        statusCode == 503 ||
        statusCode == 504 ||
        (statusCode >= 520 && statusCode <= 526);
  }

  static Map<String, String> _headers({bool withToken = true}) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
    };
    if (withToken) {
      final token = DataPreferences.getToken();
      if (token.isNotEmpty) {
        headers['Authorization'] = 'Bearer $token';
      }
    }
    return headers;
  }

  static dynamic _handleResponse(
    http.Response response, {
    String method = 'HTTP',
    String endpoint = '',
    bool isMutation = false,
  }) {
    final isClientLogs = endpoint == ApiEndpoint.clientLogs;

    if (endpoint.isNotEmpty && !isClientLogs) {
      ErrorLogService.instance.addBreadcrumb('api', '$method $endpoint -> ${response.statusCode}');
    }

    // Status 502/503/504 & Cloudflare 52x -> Server sedang down / tidak dapat dijangkau
    if (_isServerUnavailableStatus(response.statusCode)) {
      throw ApiException(
        isMutation
            ? 'Server Dekorin sedang gangguan. Perubahan belum dapat disimpan, silakan coba beberapa saat lagi.'
            : 'Server Dekorin sedang gangguan atau pemeliharaan. Data Anda tetap aman, silakan coba beberapa saat lagi.',
        statusCode: response.statusCode,
        errorType: ApiErrorType.serverDown,
      );
    }

    if (response.statusCode >= 500 && !isClientLogs) {
      unawaited(
        ErrorLogService.instance.reportError(
          ApiException('HTTP ${response.statusCode} on $method $endpoint', statusCode: response.statusCode),
          StackTrace.current,
          level: 'error',
          apiContext: {
            'method': method,
            'endpoint': endpoint,
            'status_code': response.statusCode,
            'response_snippet': response.body,
          },
        ),
      );
    }

    dynamic body;
    try {
      body = jsonDecode(response.body);
    } catch (_) {
      if (response.statusCode >= 200 && response.statusCode < 300) {
        if (!isClientLogs) {
          ConnectionStatusService.instance.reportOnline();
        }
        return response.body;
      }
      if (response.statusCode == 401) {
        if (!isClientLogs) {
          ConnectionStatusService.instance.reportOnline();
        }
        _triggerUnauthorized();
        throw ApiException(
          'Sesi Anda telah berakhir. Silakan masuk kembali.',
          statusCode: 401,
          errorType: ApiErrorType.unauthorized,
        );
      }
      if (response.statusCode == 413) {
        if (!isClientLogs) {
          ConnectionStatusService.instance.reportOnline();
        }
        throw ApiException(
          'Ukuran file terlalu besar melebihi kapasitas server (413 Payload Too Large).',
          statusCode: 413,
          errorType: ApiErrorType.client,
        );
      }
      if (response.statusCode >= 500) {
        throw ApiException(
          'Server sedang mengalami kendala (${response.statusCode}). Silakan coba beberapa saat lagi.',
          statusCode: response.statusCode,
          errorType: ApiErrorType.serverDown,
        );
      }
      if (!isClientLogs) {
        ConnectionStatusService.instance.reportOnline();
      }
      throw ApiException(
        response.body.isNotEmpty
            ? response.body
            : 'Terjadi kesalahan pada server (${response.statusCode}).',
        statusCode: response.statusCode,
        errorType: ApiErrorType.client,
      );
    }

    if (response.statusCode >= 200 && response.statusCode < 300) {
      if (!isClientLogs) {
        ConnectionStatusService.instance.reportOnline();
      }
      return body;
    }

    if (response.statusCode == 401) {
      if (!isClientLogs) {
        ConnectionStatusService.instance.reportOnline();
      }
      _triggerUnauthorized();
      throw ApiException(
        'Sesi Anda telah berakhir. Silakan masuk kembali.',
        statusCode: 401,
        errorType: ApiErrorType.unauthorized,
      );
    }
    if (response.statusCode == 413) {
      if (!isClientLogs) {
        ConnectionStatusService.instance.reportOnline();
      }
      throw ApiException(
        'Ukuran file terlalu besar melebihi kapasitas server (413 Payload Too Large).',
        statusCode: 413,
        errorType: ApiErrorType.client,
      );
    }

    if (response.statusCode >= 400 && response.statusCode < 500 && !isClientLogs) {
      ConnectionStatusService.instance.reportOnline();
    }

    String errorMessage = 'Terjadi kesalahan pada server.';
    if (body is Map) {
      errorMessage = body['error'] ?? body['message'] ?? errorMessage;
    }
    throw ApiException(
      errorMessage,
      statusCode: response.statusCode,
      errorType: response.statusCode >= 500 ? ApiErrorType.serverDown : ApiErrorType.client,
    );
  }

  static Future<dynamic> _executeRequest(
    Future<http.Response> Function() requestFn, {
    String method = 'HTTP',
    String endpoint = '',
    Duration? timeout,
    String? timeoutMessage,
    bool allowRetry = false,
    bool enableCache = false,
    bool isMutation = false,
  }) async {
    final isClientLogs = endpoint == ApiEndpoint.clientLogs;
    final canUseCache = enableCache && method == 'GET' && LocalCacheService.isCacheableEndpoint(endpoint);
    final cachedEntry = canUseCache ? LocalCacheService.read(endpoint) : null;
    final currentlyHasIssue = ConnectionStatusService.instance.value.hasIssue;

    // Jika server sudah terdeteksi gangguan dan cache lokal tersedia,
    // gunakan timeout singkat & tanpa retry agar data cache tampil cepat.
    final effectiveTimeout = timeout ??
        (currentlyHasIssue && cachedEntry != null ? _fastFallbackTimeout : _timeout);
    final maxAttempts = (allowRetry && !currentlyHasIssue) ? 2 : 1;

    for (int attempt = 1; attempt <= maxAttempts; attempt++) {
      try {
        final response = await requestFn().timeout(effectiveTimeout);
        final parsed = _handleResponse(
          response,
          method: method,
          endpoint: endpoint,
          isMutation: isMutation,
        );

        if (canUseCache) {
          unawaited(LocalCacheService.save(endpoint, parsed));
        }

        return parsed;
      } on TimeoutException {
        if (attempt < maxAttempts) {
          await Future.delayed(_retryDelay);
          continue;
        }

        if (!isClientLogs) {
          ErrorLogService.instance.addBreadcrumb('api', '$method $endpoint -> TIMEOUT');
        }

        if (cachedEntry != null) {
          if (!isClientLogs) {
            ConnectionStatusService.instance.reportServerDown(
              servedFromCache: true,
              cachedAt: cachedEntry.cachedAt,
            );
          }
          return cachedEntry.data;
        }

        if (!isClientLogs) {
          ConnectionStatusService.instance.reportServerDown();
        }
        throw ApiException(
          timeoutMessage ??
              (isMutation
                  ? 'Server tidak merespons. Perubahan belum dapat disimpan, silakan coba beberapa saat lagi.'
                  : 'Server Dekorin tidak merespons (timeout). Data Anda tetap aman, silakan coba beberapa saat lagi.'),
          errorType: ApiErrorType.serverDown,
        );
      } on ApiException catch (e) {
        final isTransientServerDown = e.isServerDown &&
            e.statusCode != null &&
            _isServerUnavailableStatus(e.statusCode!);

        if (isTransientServerDown && attempt < maxAttempts) {
          await Future.delayed(_retryDelay);
          continue;
        }

        if (e.isServerDown) {
          if (cachedEntry != null) {
            if (!isClientLogs) {
              ConnectionStatusService.instance.reportServerDown(
                servedFromCache: true,
                cachedAt: cachedEntry.cachedAt,
              );
            }
            return cachedEntry.data;
          }
          if (!isClientLogs) {
            ConnectionStatusService.instance.reportServerDown(message: e.message);
          }
        }
        rethrow;
      } catch (e, stack) {
        if (isNetworkConnectionError(e)) {
          if (attempt < maxAttempts) {
            await Future.delayed(_retryDelay);
            continue;
          }

          if (!isClientLogs) {
            ErrorLogService.instance.addBreadcrumb('api', '$method $endpoint -> OFFLINE');
          }

          if (cachedEntry != null) {
            if (!isClientLogs) {
              ConnectionStatusService.instance.reportOffline(
                servedFromCache: true,
                cachedAt: cachedEntry.cachedAt,
              );
            }
            return cachedEntry.data;
          }

          if (!isClientLogs) {
            ConnectionStatusService.instance.reportOffline();
          }
          throw ApiException(
            isMutation
                ? 'Tidak ada koneksi internet. Perubahan belum dapat disimpan saat mode offline.'
                : 'Tidak ada koneksi internet. Periksa Wi-Fi atau data seluler Anda.',
            errorType: ApiErrorType.offline,
          );
        }

        if (!isClientLogs) {
          unawaited(
            ErrorLogService.instance.reportError(
              e,
              stack,
              level: 'error',
              apiContext: {'method': method, 'endpoint': endpoint},
            ),
          );
        }
        throw ApiException('Terjadi kesalahan: $e');
      }
    }

    throw ApiException('Gagal menghubungi server. Silakan coba lagi.');
  }

  // ── GET ───────────────────────────────────────────────────
  static Future<dynamic> get(
    String endpoint, {
    bool withToken = true,
    bool enableCache = true,
    bool allowRetry = true,
  }) {
    return _executeRequest(
      () => http.get(
        Uri.parse('${ApiEndpoint.baseUrl}$endpoint'),
        headers: _headers(withToken: withToken),
      ),
      method: 'GET',
      endpoint: endpoint,
      allowRetry: allowRetry,
      enableCache: enableCache,
    );
  }

  // ── POST ──────────────────────────────────────────────────
  static Future<dynamic> post(
    String endpoint, {
    Map<String, dynamic>? body,
    bool withToken = true,
    Duration? timeout,
  }) {
    final effectiveTimeout = timeout ?? _timeout;
    return _executeRequest(
      () => http.post(
        Uri.parse('${ApiEndpoint.baseUrl}$endpoint'),
        headers: _headers(withToken: withToken),
        body: body != null ? jsonEncode(body) : null,
      ),
      method: 'POST',
      endpoint: endpoint,
      timeout: effectiveTimeout,
      isMutation: true,
      timeoutMessage:
          'Server tidak merespons (${effectiveTimeout.inSeconds} detik). Perubahan belum tersimpan, silakan coba lagi.',
    );
  }

  // ── PUT ───────────────────────────────────────────────────
  static Future<dynamic> put(
    String endpoint, {
    Map<String, dynamic>? body,
    bool withToken = true,
  }) {
    return _executeRequest(
      () => http.put(
        Uri.parse('${ApiEndpoint.baseUrl}$endpoint'),
        headers: _headers(withToken: withToken),
        body: body != null ? jsonEncode(body) : null,
      ),
      method: 'PUT',
      endpoint: endpoint,
      isMutation: true,
    );
  }

  // ── PATCH ──────────────────────────────────────────────────
  static Future<dynamic> patch(
    String endpoint, {
    Map<String, dynamic>? body,
    bool withToken = true,
  }) {
    return _executeRequest(
      () => http.patch(
        Uri.parse('${ApiEndpoint.baseUrl}$endpoint'),
        headers: _headers(withToken: withToken),
        body: body != null ? jsonEncode(body) : null,
      ),
      method: 'PATCH',
      endpoint: endpoint,
      isMutation: true,
    );
  }

  // ── DELETE ────────────────────────────────────────────────
  static Future<dynamic> delete(String endpoint, {bool withToken = true}) {
    return _executeRequest(
      () => http.delete(
        Uri.parse('${ApiEndpoint.baseUrl}$endpoint'),
        headers: _headers(withToken: withToken),
      ),
      method: 'DELETE',
      endpoint: endpoint,
      isMutation: true,
    );
  }

  // ── UPLOAD IMAGE ──────────────────────────────────────────
  static Future<String> uploadImage(
    PickedImageData image, {
    bool withToken = true,
  }) async {
    final body = await uploadMultipart(
      '/upload',
      fileField: 'image',
      image: image,
      withToken: withToken,
      timeout: const Duration(seconds: 45),
      timeoutMessage: 'Gagal mengunggah gambar (timeout). Periksa koneksi internet Anda.',
    );
    return body['url'] as String? ?? '';
  }

  // ── UPLOAD MULTIPART GENERIC ──────────────────────────────
  static Future<dynamic> uploadMultipart(
    String endpoint, {
    required String fileField,
    required PickedImageData image,
    Map<String, String>? fields,
    bool withToken = true,
    Duration timeout = const Duration(seconds: 45),
    String? timeoutMessage,
  }) async {
    try {
      final processedImage = await ImageCompressor.compressUnder5MB(image);

      final uri = Uri.parse('${ApiEndpoint.baseUrl}$endpoint');
      final request = http.MultipartRequest('POST', uri);

      if (withToken) {
        final token = DataPreferences.getToken();
        if (token.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $token';
        }
      }

      if (fields != null) {
        request.fields.addAll(fields);
      }

      final multipartFile = http.MultipartFile.fromBytes(
        fileField,
        processedImage.bytes,
        filename: processedImage.filename,
      );
      request.files.add(multipartFile);

      final streamedResponse = await request.send().timeout(timeout);
      final response = await http.Response.fromStream(streamedResponse).timeout(timeout);
      return _handleResponse(response, method: 'POST', endpoint: endpoint, isMutation: true);
    } on TimeoutException {
      ConnectionStatusService.instance.reportServerDown();
      throw ApiException(
        timeoutMessage ??
            'Server tidak merespons saat memproses file. Silakan coba beberapa saat lagi.',
        errorType: ApiErrorType.serverDown,
      );
    } on ApiException catch (e) {
      if (e.isServerDown) {
        ConnectionStatusService.instance.reportServerDown(message: e.message);
      }
      rethrow;
    } catch (e) {
      if (isNetworkConnectionError(e)) {
        ConnectionStatusService.instance.reportOffline();
        throw ApiException(
          'Tidak ada koneksi internet. Upload file belum dapat dilakukan saat mode offline.',
          errorType: ApiErrorType.offline,
        );
      }
      throw ApiException('Gagal memproses file: $e');
    }
  }

  // ── UPLOAD RAW FILE BYTES (PDF / DOKUMEN) ─────────────────
  static Future<dynamic> uploadRawBytes(
    String endpoint, {
    required String fileField,
    required List<int> bytes,
    required String filename,
    Map<String, String>? fields,
    bool withToken = true,
    Duration timeout = const Duration(seconds: 60),
    String? timeoutMessage,
  }) async {
    try {
      final uri = Uri.parse('${ApiEndpoint.baseUrl}$endpoint');
      final request = http.MultipartRequest('POST', uri);

      if (withToken) {
        final token = DataPreferences.getToken();
        if (token.isNotEmpty) {
          request.headers['Authorization'] = 'Bearer $token';
        }
      }

      if (fields != null) {
        request.fields.addAll(fields);
      }

      request.files.add(
        http.MultipartFile.fromBytes(
          fileField,
          bytes,
          filename: filename,
        ),
      );

      final streamedResponse = await request.send().timeout(timeout);
      final response = await http.Response.fromStream(streamedResponse).timeout(timeout);
      return _handleResponse(response, method: 'POST', endpoint: endpoint, isMutation: true);
    } on TimeoutException {
      ConnectionStatusService.instance.reportServerDown();
      throw ApiException(
        timeoutMessage ??
            'Server tidak merespons saat mengunggah dokumen. Silakan coba beberapa saat lagi.',
        errorType: ApiErrorType.serverDown,
      );
    } on ApiException catch (e) {
      if (e.isServerDown) {
        ConnectionStatusService.instance.reportServerDown(message: e.message);
      }
      rethrow;
    } catch (e) {
      if (isNetworkConnectionError(e)) {
        ConnectionStatusService.instance.reportOffline();
        throw ApiException(
          'Tidak ada koneksi internet. Upload dokumen belum dapat dilakukan saat mode offline.',
          errorType: ApiErrorType.offline,
        );
      }
      throw ApiException('Gagal mengunggah dokumen: $e');
    }
  }
}
