import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:dekorin_apps/data/services/backdrop_font_storage.dart';
import 'package:dekorin_apps/domain/models/agenda.dart';
import 'package:dekorin_apps/domain/models/user.dart';
import 'package:dekorin_apps/ui/features/agenda/views/backdrop_pattern_pdf_helper.dart';

Uint8List? _findTestTtfBytes() {
  final candidates = <String>[
    '/System/Library/Fonts/Supplemental/Arial.ttf',
    '/System/Library/Fonts/Supplemental/Georgia.ttf',
    '/System/Library/Fonts/Helvetica.ttc',
    '/usr/share/fonts/truetype/dejavu/DejaVuSans.ttf',
    '/usr/share/fonts/truetype/liberation/LiberationSans-Regular.ttf',
    'C:\\Windows\\Fonts\\arial.ttf',
  ];

  for (final path in candidates) {
    final f = File(path);
    if (f.existsSync() && path.toLowerCase().endsWith('.ttf')) {
      return f.readAsBytesSync();
    }
  }
  return null;
}

void main() {
  final ttfBytes = _findTestTtfBytes();

  group('BackdropPatternPdfHelper', () {
    test('empty text returns 0 pages safely', () {
      if (ttfBytes == null) return;
      final res = BackdropPatternPdfHelper.computeCompactLayout(
        rawText: '   ',
        fontBytes: ttfBytes,
        fontSizePt: 400,
      );
      expect(res.totalPages, 0);
      expect(res.wordMetrics, isEmpty);
    });

    test('compact 2D packing fits words without overlapping and stays within A4 bounds', () {
      if (ttfBytes == null) return;
      final res = BackdropPatternPdfHelper.computeCompactLayout(
        rawText: 'Haris & Juli',
        fontBytes: ttfBytes,
        fontSizePt: 260,
      );

      expect(res.totalPages, greaterThan(0));
      expect(res.wordMetrics.length, 3);
      expect(res.maxWordHeightCm, greaterThan(3.0));

      for (final page in res.pages) {
        for (var i = 0; i < page.pieces.length; i++) {
          final a = page.pieces[i];
          // Harus berada di dalam batas kertas A4
          expect(a.pageX, greaterThanOrEqualTo(0));
          expect(a.pageY, greaterThanOrEqualTo(0));
          expect(a.pageX + a.placedW, lessThanOrEqualTo(res.pageWidthPt + 0.5));
          expect(a.pageY + a.placedH, lessThanOrEqualTo(res.pageHeightPt + 0.5));

          // Tidak boleh overlap dengan potongan lain di halaman yang sama
          for (var j = i + 1; j < page.pieces.length; j++) {
            final b = page.pieces[j];
            final separated = (a.pageX + a.placedW <= b.pageX + 0.1) ||
                (b.pageX + b.placedW <= a.pageX + 0.1) ||
                (a.pageY + a.placedH <= b.pageY + 0.1) ||
                (b.pageY + b.placedH <= a.pageY + 0.1);
            expect(separated, isTrue, reason: 'Pieces ${a.word} and ${b.word} overlapped on page ${page.pageIndex}');
          }
        }
      }
    });

    test('oversized word automatically tiles across pages and generates valid PDF bytes', () async {
      if (ttfBytes == null) return;
      final res = BackdropPatternPdfHelper.computeCompactLayout(
        rawText: 'Haris & Juli',
        fontBytes: ttfBytes,
        fontSizePt: 650,
      );

      expect(res.totalPages, greaterThanOrEqualTo(2));
      expect(res.wordMetrics.any((m) => m.tileCount > 1), isTrue);

      final pdfPlain = await BackdropPatternPdfHelper.generatePatternPdf(
        rawText: 'Haris & Juli',
        fontBytes: ttfBytes,
        fontSizePt: 650,
        showGuides: false,
      );
      expect(pdfPlain.length, greaterThan(1000));
      expect(String.fromCharCodes(pdfPlain.take(5)), '%PDF-');

      final pdfWithGuides = await BackdropPatternPdfHelper.generatePatternPdf(
        rawText: 'Haris & Juli',
        fontBytes: ttfBytes,
        fontSizePt: 650,
        showGuides: true,
      );
      expect(pdfWithGuides.length, greaterThan(1000));
      expect(String.fromCharCodes(pdfWithGuides.take(5)), '%PDF-');
    });
  });

  group('BackdropFontStorage', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('saves, lists, loads, and deletes local custom TTF font', () async {
      if (ttfBytes == null) return;

      final saved = await BackdropFontStorage.saveFont(
        fileName: 'Hello_Honey-Script.ttf',
        bytes: ttfBytes,
      );
      expect(saved.name, 'Hello Honey Script');

      final list = await BackdropFontStorage.listFonts();
      expect(list.length, 1);
      expect(list.first.id, saved.id);

      final loadedBytes = await BackdropFontStorage.loadFontBytes(saved.id);
      expect(loadedBytes, isNotNull);
      expect(loadedBytes!.length, ttfBytes.length);

      await BackdropFontStorage.deleteFont(saved.id);
      final afterDelete = await BackdropFontStorage.listFonts();
      expect(afterDelete, isEmpty);
    });

    test('detects OpenType CFF (OTTO) header vs TrueType header', () {
      final otfHeader = Uint8List.fromList([
        0x4F, 0x54, 0x54, 0x4F, // 'OTTO'
        0x00, 0x01, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        ...List.filled(16, 0),
      ]);
      expect(BackdropFontStorage.isCffOpenType(otfHeader), isTrue);
      if (ttfBytes != null) {
        expect(BackdropFontStorage.isCffOpenType(ttfBytes), isFalse);
      }
    });

    test('rejects invalid non-font extension', () async {
      await expectLater(
        () => BackdropFontStorage.saveFont(
          fileName: 'bukan_font.png',
          bytes: Uint8List.fromList([1, 2, 3, 4]),
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('Role access & AgendaItem backdrop pattern fields', () {
    test('only owner, admin, and superadmin can design backdrop patterns', () {
      expect(const User(id: '1', name: 'Owner', role: 'owner').canDesignBackdropPattern, isTrue);
      expect(const User(id: '2', name: 'Admin', role: 'admin').canDesignBackdropPattern, isTrue);
      expect(const User(id: '3', name: 'SA', role: 'superadmin').canDesignBackdropPattern, isTrue);
      expect(const User(id: '4', name: 'Crew', role: 'crew').canDesignBackdropPattern, isFalse);
      expect(const User(id: '5', name: 'Couple', role: 'couple').canDesignBackdropPattern, isFalse);
    });

    test('AgendaItem defensively parses backdrop pattern fields', () {
      final legacyAgenda = AgendaItem.fromJson({
        'id': 'ag_legacy',
        'client_name': 'Rian',
        'backdrop_title': 'Rian & Nisa',
      });
      expect(legacyAgenda.hasBackdropPattern, isFalse);
      expect(legacyAgenda.backdropPatternUrl, '');

      final withPattern = AgendaItem.fromJson({
        'id': 'ag_new',
        'client_name': 'Haris',
        'backdrop_title': 'Haris & Juli',
        'backdrop_pattern_url': 'https://dekorin.my.id/uploads/backdrop_patterns/ag_new/pola.pdf',
        'backdrop_pattern_filename': 'Pola_Haris_Juli.pdf',
        'backdrop_pattern_updated_by': 'Soni Owner',
      });
      expect(withPattern.hasBackdropPattern, isTrue);
      expect(withPattern.backdropPatternFilename, 'Pola_Haris_Juli.pdf');
      expect(withPattern.backdropPatternUpdatedBy, 'Soni Owner');
    });
  });
}
