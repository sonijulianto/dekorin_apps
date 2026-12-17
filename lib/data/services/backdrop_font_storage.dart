import 'dart:convert';
import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Metadata font kustom (.ttf / .otf) yang disimpan lokal di perangkat/browser.
class StoredBackdropFont {
  const StoredBackdropFont({
    required this.id,
    required this.name,
    required this.fileName,
    required this.sizeBytes,
    required this.addedAtIso,
  });

  final String id;
  final String name;
  final String fileName;
  final int sizeBytes;
  final String addedAtIso;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'fileName': fileName,
        'sizeBytes': sizeBytes,
        'addedAtIso': addedAtIso,
      };

  factory StoredBackdropFont.fromJson(Map<String, dynamic> json) {
    return StoredBackdropFont(
      id: (json['id'] as String?) ?? '',
      name: (json['name'] as String?) ?? 'Custom Font',
      fileName: (json['fileName'] as String?) ?? '',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      addedAtIso: (json['addedAtIso'] as String?) ?? '',
    );
  }
}

/// Service penyimpanan lokal untuk font pola nama backdrop (.ttf / .otf).
/// Bekerja lintas platform (Android, iOS, macOS, dan Flutter Web PWA)
/// menggunakan SharedPreferences tanpa perlu upload ke server.
class BackdropFontStorage {
  BackdropFontStorage._();

  static const String _indexKey = 'backdrop_custom_fonts_index_v1';
  static const String _bytesPrefix = 'backdrop_custom_font_bytes_v1_';
  static const String _lastFontIdKey = 'backdrop_last_font_id_v1';
  static const String _lastFontSizeKey = 'backdrop_last_font_size_pt_v1';

  /// Batas aman ukuran file font agar penyimpanan lokal (terutama Web localStorage) tetap lancar.
  static const int maxFontFileBytes = 3 * 1024 * 1024; // 3 MB

  /// Mengambil daftar semua font lokal yang tersimpan.
  static Future<List<StoredBackdropFont>> listFonts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_indexKey);
    if (raw == null || raw.isEmpty) return [];

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map<String, dynamic>>()
          .map(StoredBackdropFont.fromJson)
          .where((f) => f.id.isNotEmpty)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// Mengecek apakah bytes font menggunakan format OpenType CFF (PostScript outlines, header 'OTTO').
  /// Format ini tidak didukung langsung oleh `package:pdf` TrueType parser, sehingga akan
  /// dirender otomatis menggunakan Flutter Engine (220 DPI) saat generate PDF.
  static bool isCffOpenType(Uint8List bytes) {
    if (bytes.length < 12) return false;
    // Magic bytes 'OTTO' (0x4F 0x54 0x54 0x4F)
    return bytes[0] == 0x4F &&
        bytes[1] == 0x54 &&
        bytes[2] == 0x54 &&
        bytes[3] == 0x4F;
  }

  /// Mengecek apakah 4 byte pertama adalah header SFNT font yang valid (TTF atau OTF).
  static bool _hasValidSfntHeader(Uint8List bytes) {
    if (bytes.length < 12) return false;
    final b0 = bytes[0];
    final b1 = bytes[1];
    final b2 = bytes[2];
    final b3 = bytes[3];
    // TrueType (0x00010000), Apple TrueType ('true'), OpenType CFF ('OTTO')
    final isTtf = (b0 == 0x00 && b1 == 0x01 && b2 == 0x00 && b3 == 0x00) ||
        (b0 == 0x74 && b1 == 0x72 && b2 == 0x75 && b3 == 0x65);
    final isOtf = isCffOpenType(bytes);
    if (!isTtf && !isOtf) return false;

    final numTables = (bytes[4] << 8) | bytes[5];
    return numTables > 0 && bytes.length >= 12 + numTables * 16;
  }

  /// Memvalidasi dan menyimpan file font (.ttf / .otf) ke penyimpanan lokal.
  /// Melempar [FormatException] jika format file tidak valid atau terlalu besar.
  static Future<StoredBackdropFont> saveFont({
    required String fileName,
    required Uint8List bytes,
  }) async {
    final lower = fileName.toLowerCase();
    if (!lower.endsWith('.ttf') && !lower.endsWith('.otf')) {
      throw const FormatException('Format file harus .ttf atau .otf');
    }
    if (bytes.isEmpty) {
      throw const FormatException('File font kosong.');
    }
    if (bytes.length > maxFontFileBytes) {
      throw const FormatException('Ukuran file font maksimal 3 MB.');
    }
    if (!_hasValidSfntHeader(bytes)) {
      throw const FormatException(
        'File font tidak valid. Pastikan file adalah font TrueType (.ttf) atau OpenType (.otf) yang tidak rusak.',
      );
    }

    // Untuk TrueType (.ttf), validasi tambahan dengan parser PDF TrueType.
    // Untuk OpenType CFF (.otf / 'OTTO'), validasi SFNT header cukup karena dirender via Flutter Engine.
    if (!isCffOpenType(bytes)) {
      try {
        final probeDoc = PdfDocument();
        final builtFont = PdfTtfFont(probeDoc, ByteData.sublistView(bytes));
        builtFont.stringMetrics('A');
      } catch (_) {
        throw const FormatException(
          'File font TrueType tidak dapat dibaca. Coba gunakan file .ttf atau .otf lain yang valid.',
        );
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final existing = await listFonts();

    final cleanName = _formatDisplayName(fileName);
    final id = 'font_${DateTime.now().microsecondsSinceEpoch}';
    final entry = StoredBackdropFont(
      id: id,
      name: cleanName,
      fileName: fileName,
      sizeBytes: bytes.length,
      addedAtIso: DateTime.now().toIso8601String(),
    );

    final encodedBytes = base64Encode(bytes);
    final savedBytes = await prefs.setString('$_bytesPrefix$id', encodedBytes);
    if (!savedBytes) {
      throw const FormatException(
        'Gagal menyimpan font. Ruang penyimpanan lokal mungkin penuh, coba hapus font lama yang tidak dipakai.',
      );
    }

    final updated = [entry, ...existing];
    await prefs.setString(
      _indexKey,
      jsonEncode(updated.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(_lastFontIdKey, id);
    return entry;
  }

  /// Membaca bytes mentah font berdasarkan [id].
  static Future<Uint8List?> loadFontBytes(String id) async {
    final prefs = await SharedPreferences.getInstance();
    final encoded = prefs.getString('$_bytesPrefix$id');
    if (encoded == null || encoded.isEmpty) return null;
    try {
      return base64Decode(encoded);
    } catch (_) {
      return null;
    }
  }

  /// Menghapus font lokal dari penyimpanan.
  static Future<void> deleteFont(String id) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_bytesPrefix$id');

    final existing = await listFonts();
    final updated = existing.where((f) => f.id != id).toList();
    await prefs.setString(
      _indexKey,
      jsonEncode(updated.map((e) => e.toJson()).toList()),
    );

    final lastId = prefs.getString(_lastFontIdKey);
    if (lastId == id) {
      if (updated.isNotEmpty) {
        await prefs.setString(_lastFontIdKey, updated.first.id);
      } else {
        await prefs.remove(_lastFontIdKey);
      }
    }
  }

  static Future<String?> getLastSelectedFontId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString(_lastFontIdKey);
  }

  static Future<void> setLastSelectedFontId(String? id) async {
    final prefs = await SharedPreferences.getInstance();
    if (id == null || id.isEmpty) {
      await prefs.remove(_lastFontIdKey);
    } else {
      await prefs.setString(_lastFontIdKey, id);
    }
  }

  static Future<double> getLastFontSizePt({double fallback = 420}) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getDouble(_lastFontSizeKey) ?? fallback;
  }

  static Future<void> setLastFontSizePt(double fontSizePt) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(_lastFontSizeKey, fontSizePt);
  }

  static String _formatDisplayName(String fileName) {
    final withoutExt = fileName.replaceAll(RegExp(r'\.(ttf|otf)$', caseSensitive: false), '');
    final spaced = withoutExt.replaceAll(RegExp(r'[_-]+'), ' ').trim();
    return spaced.isEmpty ? fileName : spaced;
  }
}
