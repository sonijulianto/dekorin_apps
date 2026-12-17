import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/painting.dart'
    show Color, FontStyle, FontWeight, Offset, Paint, Rect, TextDirection, TextPainter, TextSpan;
import 'package:flutter/rendering.dart' show Matrix4;
import 'package:flutter/services.dart' show ByteData, FontLoader, Uint8List;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'package:dekorin_apps/config/theme/app_typography.dart';
import 'package:dekorin_apps/data/services/backdrop_font_storage.dart';

/// Info dimensi fisik (dalam pt dan cm) untuk satu kata dari teks backdrop.
class BackdropWordMetric {
  const BackdropWordMetric({
    required this.word,
    required this.tightWidthPt,
    required this.tightHeightPt,
    required this.textLocalX,
    required this.textLocalY,
    required this.tileCount,
  });

  final String word;
  final double tightWidthPt;
  final double tightHeightPt;

  /// Offset gambar teks di dalam kotak ketat:
  /// - Untuk TrueType PDF vector: koordinat baseline (Y naik).
  /// - Untuk OpenType CFF (.otf): koordinat paint Flutter (Y turun).
  final double textLocalX;
  final double textLocalY;
  final int tileCount;

  double get widthCm => tightWidthPt / PdfPageFormat.cm;
  double get heightCm => tightHeightPt / PdfPageFormat.cm;
}

/// Satu potongan kata (utuh atau hasil tiling) yang sudah ditempatkan di halaman A4.
class BackdropPlacedPiece {
  const BackdropPlacedPiece({
    required this.word,
    required this.wordIndex,
    required this.wordTightW,
    required this.wordTightH,
    required this.textLocalX,
    required this.textLocalY,
    required this.srcX,
    required this.srcY,
    required this.srcW,
    required this.srcH,
    required this.pageX,
    required this.pageY,
    required this.placedW,
    required this.placedH,
    required this.rotated90,
    required this.tileCol,
    required this.tileRow,
    required this.tileCols,
    required this.tileRows,
  });

  final String word;
  final int wordIndex;
  final double wordTightW;
  final double wordTightH;
  final double textLocalX;
  final double textLocalY;

  /// Koordinat potongan di ruang lokal tight-box kata (dalam pt, Y naik).
  final double srcX;
  final double srcY;
  final double srcW;
  final double srcH;

  /// Koordinat penempatan sudut kiri-bawah pada halaman A4 penuh (dalam pt, Y naik ke atas).
  final double pageX;
  final double pageY;

  /// Ukuran kotak setelah rotasi pada halaman A4 (dalam pt).
  final double placedW;
  final double placedH;

  /// True jika diputar 90° CCW di halaman A4.
  final bool rotated90;

  /// Info posisi tile jika kata dipecah ke lebih dari 1 potongan.
  final int tileCol;
  final int tileRow;
  final int tileCols;
  final int tileRows;

  bool get isTiled => tileCols > 1 || tileRows > 1;
}

/// Representasi 1 lembar kertas A4 berisi potongan-potongan kata yang sudah di-compact.
class BackdropLayoutPage {
  const BackdropLayoutPage({
    required this.pageIndex,
    required this.pieces,
  });

  final int pageIndex;
  final List<BackdropPlacedPiece> pieces;
}

/// Hasil lengkap perhitungan Auto-Compact Layout untuk pola nama backdrop A4.
class BackdropLayoutResult {
  const BackdropLayoutResult({
    required this.pages,
    required this.wordMetrics,
    required this.fontSizePt,
    required this.pageWidthPt,
    required this.pageHeightPt,
    required this.marginPt,
    required this.unpackedEstimatedPages,
    this.isOtfRasterMode = false,
  });

  final List<BackdropLayoutPage> pages;
  final List<BackdropWordMetric> wordMetrics;
  final double fontSizePt;
  final double pageWidthPt;
  final double pageHeightPt;
  final double marginPt;

  /// Estimasi jumlah halaman jika dicetak lurus 1 baris tanpa compact (untuk info penghematan).
  final int unpackedEstimatedPages;

  /// True jika font berformat OpenType CFF (.otf / 'OTTO') dan dirender via Flutter Engine.
  final bool isOtfRasterMode;

  int get totalPages => pages.length;

  int get savedPages => math.max(0, unpackedEstimatedPages - totalPages);

  double get maxWordHeightCm {
    if (wordMetrics.isEmpty) return 0;
    return wordMetrics.map((w) => w.heightCm).reduce(math.max);
  }

  double get totalLinearWidthCm {
    if (wordMetrics.isEmpty) return 0;
    return wordMetrics.fold<double>(0, (sum, w) => sum + w.widthCm) +
        (wordMetrics.length - 1) * (fontSizePt * 0.25 / PdfPageFormat.cm);
  }
}

/// Engine Auto-Compact (2D MaxRects Bin Packing + Auto-Rotate 0°/90° + Multi-Page Tiling)
/// dan generator PDF A4 hitam solid untuk pola nama backdrop.
///
/// Mendukung penuh:
/// - Font TrueType (`.ttf` / `.otf` bertabel `glyf`) -> PDF Vector murni.
/// - Font OpenType CFF (`.otf` ber-header `OTTO`) -> Render via Flutter Engine (220 DPI) ke PDF A4.
class BackdropPatternPdfHelper {
  BackdropPatternPdfHelper._();

  static const double a4WidthPt = 21.0 * PdfPageFormat.cm; // 595.28 pt
  static const double a4HeightPt = 29.7 * PdfPageFormat.cm; // 841.89 pt

  /// Margin aman printer A4 (8 mm di setiap sisi).
  static const double defaultMarginPt = 8.0 * PdfPageFormat.mm;

  /// Jarak antar potongan kata yang berbeda di dalam 1 kertas (4 mm) agar mudah digunting.
  static const double pieceGapPt = 4.0 * PdfPageFormat.mm;

  /// Padding tipis di sekeliling glyph bounding box agar kurva/serif tidak terpotong.
  static const double glyphSafetyPadPt = 2.0;

  /// Resolusi cetak untuk font OpenType CFF (.otf) -> 220 DPI (~1818x2572 px per A4),
  /// sangat tajam untuk pola cetak sambil tetap hemat memori di iOS/Android.
  static const double _otfRenderDpi = 220.0;

  static final Set<String> _loadedFlutterFonts = <String>{};

  /// Memastikan font bytes sudah dimuat ke Flutter Engine [FontLoader] dan mengembalikan nama family uniknya.
  static Future<String> _ensureFlutterFontLoaded(Uint8List fontBytes) async {
    final hash = _fastBytesFingerprint(fontBytes);
    final familyName = 'backdrop_custom_$hash';
    if (_loadedFlutterFonts.contains(familyName)) {
      return familyName;
    }
    final loader = FontLoader(familyName)
      ..addFont(Future<ByteData>.value(ByteData.sublistView(fontBytes)));
    await loader.load();
    _loadedFlutterFonts.add(familyName);
    return familyName;
  }

  static String _fastBytesFingerprint(Uint8List bytes) {
    var h = 2166136261;
    final step = math.max(1, bytes.length ~/ 256);
    for (var i = 0; i < bytes.length; i += step) {
      h ^= bytes[i];
      h = (h * 16777619) & 0x7fffffff;
    }
    return '${bytes.length}_$h';
  }

  /// Menghitung layout Auto-Compact untuk semua jenis font (`.ttf` maupun `.otf` CFF).
  static Future<BackdropLayoutResult> computeCompactLayoutAsync({
    required String rawText,
    required Uint8List fontBytes,
    required double fontSizePt,
    double marginPt = defaultMarginPt,
  }) async {
    if (!BackdropFontStorage.isCffOpenType(fontBytes)) {
      return computeCompactLayout(
        rawText: rawText,
        fontBytes: fontBytes,
        fontSizePt: fontSizePt,
        marginPt: marginPt,
      );
    }

    final words = _splitWords(rawText);
    if (words.isEmpty || fontSizePt <= 0) {
      return _emptyResult(fontSizePt, marginPt, isOtfRasterMode: true);
    }

    final familyName = await _ensureFlutterFontLoaded(fontBytes);
    final measuredWords = <_MeasuredWord>[];

    for (final word in words) {
      final m = await _measureOtfWordTightBounds(
        word: word,
        familyName: familyName,
        fontSizePt: fontSizePt,
      );
      measuredWords.add(m);
    }

    return _packMeasuredWords(
      measuredWords: measuredWords,
      fontSizePt: fontSizePt,
      marginPt: marginPt,
      isOtfRasterMode: true,
    );
  }

  /// Menghitung layout Auto-Compact secara sinkron (khusus font TrueType `.ttf`).
  static BackdropLayoutResult computeCompactLayout({
    required String rawText,
    required Uint8List fontBytes,
    required double fontSizePt,
    double marginPt = defaultMarginPt,
  }) {
    final words = _splitWords(rawText);
    if (words.isEmpty || fontSizePt <= 0) {
      return _emptyResult(fontSizePt, marginPt);
    }

    final probeDoc = PdfDocument();
    final builtFont = PdfTtfFont(probeDoc, ByteData.sublistView(fontBytes));
    final measuredWords = <_MeasuredWord>[];

    for (final word in words) {
      final metrics = builtFont.stringMetrics(word);
      final left = metrics.left * fontSizePt;
      final right = metrics.right * fontSizePt;
      // Catatan: di package `pdf` (PdfFontMetrics), `top` adalah batas bawah (descender, biasanya <= 0)
      // dan `bottom` adalah batas atas (ascender, positif), dengan `height = bottom - top`.
      final minY = metrics.top * fontSizePt;
      final maxY = metrics.bottom * fontSizePt;

      final rawW = math.max(1.0, right - left);
      final rawH = math.max(1.0, maxY - minY);

      measuredWords.add(_MeasuredWord(
        word: word,
        tightW: rawW + 2 * glyphSafetyPadPt,
        tightH: rawH + 2 * glyphSafetyPadPt,
        textLocalX: glyphSafetyPadPt - left,
        textLocalY: glyphSafetyPadPt - minY,
      ));
    }

    return _packMeasuredWords(
      measuredWords: measuredWords,
      fontSizePt: fontSizePt,
      marginPt: marginPt,
      isOtfRasterMode: false,
    );
  }

  /// Mengukur tight ink bounds kata berfont `.otf` CFF menggunakan probe raster Flutter
  /// agar swash/ekor kaligrafi tidak pernah terpotong dan tidak ada ruang kosong terbuang.
  static Future<_MeasuredWord> _measureOtfWordTightBounds({
    required String word,
    required String familyName,
    required double fontSizePt,
  }) async {
    const double probeSize = 110.0;
    final tp = TextPainter(
      text: TextSpan(
        text: word,
        style: AppTypography.bodyMedium.copyWith(
          fontFamily: familyName,
          fontSize: probeSize,
          color: const Color(0xFF000000),
          height: 1.0,
          fontWeight: FontWeight.normal,
          fontStyle: FontStyle.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();

    final padX = (probeSize * 0.9).ceilToDouble();
    final padY = (probeSize * 0.7).ceilToDouble();
    final canvasW = (tp.width + padX * 2).ceil().clamp(16, 4096);
    final canvasH = (tp.height + padY * 2).ceil().clamp(16, 2048);

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    tp.paint(canvas, Offset(padX, padY));
    final picture = recorder.endRecording();
    final img = await picture.toImage(canvasW, canvasH);
    picture.dispose();

    final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
    img.dispose();

    final scale = fontSizePt / probeSize;

    if (byteData == null) {
      return _MeasuredWord(
        word: word,
        tightW: math.max(1.0, tp.width * scale) + 2 * glyphSafetyPadPt,
        tightH: math.max(1.0, tp.height * scale) + 2 * glyphSafetyPadPt,
        textLocalX: glyphSafetyPadPt,
        textLocalY: glyphSafetyPadPt,
      );
    }

    final pixels = byteData.buffer.asUint8List();
    int minX = canvasW;
    int maxX = -1;
    int minY = canvasH;
    int maxY = -1;

    for (var y = 0; y < canvasH; y++) {
      final rowOffset = y * canvasW * 4;
      for (var x = 0; x < canvasW; x++) {
        final alpha = pixels[rowOffset + x * 4 + 3];
        if (alpha > 12) {
          if (x < minX) minX = x;
          if (x > maxX) maxX = x;
          if (y < minY) minY = y;
          if (y > maxY) maxY = y;
        }
      }
    }

    if (maxX < minX || maxY < minY) {
      // Fallback jika semua karakter tidak memiliki piksel (misal spasi/karakter tak didukung)
      return _MeasuredWord(
        word: word,
        tightW: math.max(1.0, tp.width * scale) + 2 * glyphSafetyPadPt,
        tightH: math.max(1.0, tp.height * scale) + 2 * glyphSafetyPadPt,
        textLocalX: glyphSafetyPadPt,
        textLocalY: glyphSafetyPadPt,
      );
    }

    final rawW = (maxX - minX + 1) * scale;
    final rawH = (maxY - minY + 1) * scale;
    final tightW = rawW + 2 * glyphSafetyPadPt;
    final tightH = rawH + 2 * glyphSafetyPadPt;

    // Offset paint Flutter relatif terhadap sudut kiri-atas kotak ketat (Y turun)
    final paintX = glyphSafetyPadPt - (minX - padX) * scale;
    final paintY = glyphSafetyPadPt - (minY - padY) * scale;

    return _MeasuredWord(
      word: word,
      tightW: tightW,
      tightH: tightH,
      textLocalX: paintX,
      textLocalY: paintY,
    );
  }

  static List<String> _splitWords(String rawText) {
    return rawText
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
  }

  static BackdropLayoutResult _emptyResult(
    double fontSizePt,
    double marginPt, {
    bool isOtfRasterMode = false,
  }) {
    return BackdropLayoutResult(
      pages: const [],
      wordMetrics: const [],
      fontSizePt: fontSizePt,
      pageWidthPt: a4WidthPt,
      pageHeightPt: a4HeightPt,
      marginPt: marginPt,
      unpackedEstimatedPages: 0,
      isOtfRasterMode: isOtfRasterMode,
    );
  }

  static BackdropLayoutResult _packMeasuredWords({
    required List<_MeasuredWord> measuredWords,
    required double fontSizePt,
    required double marginPt,
    required bool isOtfRasterMode,
  }) {
    final printableW = a4WidthPt - (2 * marginPt);
    final printableH = a4HeightPt - (2 * marginPt);

    final wordMetrics = <BackdropWordMetric>[];
    final itemsToPack = <_PackCandidate>[];

    double totalLinearW = 0;
    double maxWordH = 0;

    for (var i = 0; i < measuredWords.length; i++) {
      final mw = measuredWords[i];
      totalLinearW += mw.tightW + (i > 0 ? fontSizePt * 0.25 : 0);
      if (mw.tightH > maxWordH) maxWordH = mw.tightH;

      final fitsNormal = mw.tightW <= printableW && mw.tightH <= printableH;
      final fitsRotated = mw.tightH <= printableW && mw.tightW <= printableH;

      if (fitsNormal || fitsRotated) {
        wordMetrics.add(BackdropWordMetric(
          word: mw.word,
          tightWidthPt: mw.tightW,
          tightHeightPt: mw.tightH,
          textLocalX: mw.textLocalX,
          textLocalY: mw.textLocalY,
          tileCount: 1,
        ));
        itemsToPack.add(_PackCandidate(
          word: mw.word,
          wordIndex: i,
          wordTightW: mw.tightW,
          wordTightH: mw.tightH,
          textLocalX: mw.textLocalX,
          textLocalY: mw.textLocalY,
          srcX: 0,
          srcY: 0,
          srcW: mw.tightW,
          srcH: mw.tightH,
          tileCol: 0,
          tileRow: 0,
          tileCols: 1,
          tileRows: 1,
        ));
      } else {
        // Kata lebih besar dari 1 lembar A4 -> pecah menjadi tile menyambung.
        final cols0 = (mw.tightW / printableW).ceil();
        final rows0 = (mw.tightH / printableH).ceil();
        final tiles0 = cols0 * rows0;

        final cols90 = (mw.tightW / printableH).ceil();
        final rows90 = (mw.tightH / printableW).ceil();
        final tiles90 = cols90 * rows90;

        final useRotatedTiling = tiles90 < tiles0;
        final maxSliceW = useRotatedTiling ? printableH : printableW;
        final maxSliceH = useRotatedTiling ? printableW : printableH;
        final tileCols = useRotatedTiling ? cols90 : cols0;
        final tileRows = useRotatedTiling ? rows90 : rows0;

        wordMetrics.add(BackdropWordMetric(
          word: mw.word,
          tightWidthPt: mw.tightW,
          tightHeightPt: mw.tightH,
          textLocalX: mw.textLocalX,
          textLocalY: mw.textLocalY,
          tileCount: tileCols * tileRows,
        ));

        for (var r = 0; r < tileRows; r++) {
          final sliceY = r * maxSliceH;
          final sliceH = math.min(maxSliceH, mw.tightH - sliceY);
          for (var c = 0; c < tileCols; c++) {
            final sliceX = c * maxSliceW;
            final sliceW = math.min(maxSliceW, mw.tightW - sliceX);
            if (sliceW <= 0.1 || sliceH <= 0.1) continue;

            itemsToPack.add(_PackCandidate(
              word: mw.word,
              wordIndex: i,
              wordTightW: mw.tightW,
              wordTightH: mw.tightH,
              textLocalX: mw.textLocalX,
              textLocalY: mw.textLocalY,
              srcX: sliceX,
              srcY: sliceY,
              srcW: sliceW,
              srcH: sliceH,
              tileCol: c,
              tileRow: r,
              tileCols: tileCols,
              tileRows: tileRows,
            ));
          }
        }
      }
    }

    // Urutkan dari luas terbesar (Best Fit Decreasing) agar potongan kecil bisa mengisi ruang sisa.
    itemsToPack.sort((a, b) {
      final areaCmp = (b.srcW * b.srcH).compareTo(a.srcW * a.srcH);
      if (areaCmp != 0) return areaCmp;
      return math.max(b.srcW, b.srcH).compareTo(math.max(a.srcW, a.srcH));
    });

    final bins = <_MaxRectsBin>[];

    for (final item in itemsToPack) {
      _Placement? bestPlacement;
      _MaxRectsBin? bestBin;

      for (final bin in bins) {
        final candidate = bin.findBestPosition(
          item.srcW,
          item.srcH,
          gap: pieceGapPt,
        );
        if (candidate != null) {
          if (bestPlacement == null || candidate.score < bestPlacement.score) {
            bestPlacement = candidate;
            bestBin = bin;
          }
        }
      }

      if (bestPlacement == null || bestBin == null) {
        final newBin = _MaxRectsBin(printableW, printableH);
        bins.add(newBin);
        bestBin = newBin;
        bestPlacement = newBin.findBestPosition(
          item.srcW,
          item.srcH,
          gap: pieceGapPt,
        );

        bestPlacement ??= _Placement(
          x: 0,
          y: 0,
          width: item.srcW <= printableW ? item.srcW : item.srcH,
          height: item.srcW <= printableW ? item.srcH : item.srcW,
          rotated90: item.srcW > printableW,
          score: 0,
        );
      }

      bestBin.commitPlacement(bestPlacement, gap: pieceGapPt);
      bestBin.pieces.add(BackdropPlacedPiece(
        word: item.word,
        wordIndex: item.wordIndex,
        wordTightW: item.wordTightW,
        wordTightH: item.wordTightH,
        textLocalX: item.textLocalX,
        textLocalY: item.textLocalY,
        srcX: item.srcX,
        srcY: item.srcY,
        srcW: item.srcW,
        srcH: item.srcH,
        pageX: marginPt + bestPlacement.x,
        pageY: marginPt + bestPlacement.y,
        placedW: bestPlacement.width,
        placedH: bestPlacement.height,
        rotated90: bestPlacement.rotated90,
        tileCol: item.tileCol,
        tileRow: item.tileRow,
        tileCols: item.tileCols,
        tileRows: item.tileRows,
      ));
    }

    final pages = <BackdropLayoutPage>[
      for (var i = 0; i < bins.length; i++)
        BackdropLayoutPage(pageIndex: i, pieces: bins[i].pieces),
    ];

    final linearCols = (totalLinearW / printableW).ceil();
    final linearRows = (maxWordH / printableH).ceil();
    final unpackedEstimate = math.max(pages.length, linearCols * linearRows);

    return BackdropLayoutResult(
      pages: pages,
      wordMetrics: wordMetrics,
      fontSizePt: fontSizePt,
      pageWidthPt: a4WidthPt,
      pageHeightPt: a4HeightPt,
      marginPt: marginPt,
      unpackedEstimatedPages: unpackedEstimate,
      isOtfRasterMode: isOtfRasterMode,
    );
  }

  /// Menghasilkan file PDF A4 hitam solid siap cetak.
  /// Otomatis menggunakan PDF vector untuk `.ttf` dan render Flutter Engine 220 DPI untuk `.otf` CFF.
  static Future<Uint8List> generatePatternPdf({
    required String rawText,
    required Uint8List fontBytes,
    required double fontSizePt,
    required bool showGuides,
    double marginPt = defaultMarginPt,
  }) async {
    final isOtf = BackdropFontStorage.isCffOpenType(fontBytes);
    final layout = await computeCompactLayoutAsync(
      rawText: rawText,
      fontBytes: fontBytes,
      fontSizePt: fontSizePt,
      marginPt: marginPt,
    );

    final pdf = pw.Document(
      title: 'Pola Nama Backdrop - $rawText',
      author: 'Dekorin',
    );

    if (layout.pages.isEmpty) {
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          build: (_) => pw.Center(
            child: pw.Text('Teks pola nama masih kosong.'),
          ),
        ),
      );
      return pdf.save();
    }

    final guideFont = pw.Font.helvetica();

    if (isOtf) {
      final familyName = await _ensureFlutterFontLoaded(fontBytes);
      for (final pageData in layout.pages) {
        final pngBytes = await _renderOtfPageToPng(
          pageData: pageData,
          familyName: familyName,
          fontSizePt: fontSizePt,
        );
        final pageImage = pw.MemoryImage(pngBytes);

        pdf.addPage(
          pw.Page(
            pageFormat: PdfPageFormat.a4,
            margin: pw.EdgeInsets.zero,
            build: (pw.Context context) {
              final rawGuideFont = guideFont.getFont(context);
              return pw.Stack(
                children: [
                  pw.Positioned.fill(
                    child: pw.Image(pageImage, fit: pw.BoxFit.fill),
                  ),
                  if (showGuides)
                    pw.CustomPaint(
                      size: const PdfPoint(a4WidthPt, a4HeightPt),
                      painter: (PdfGraphics canvas, PdfPoint size) {
                        for (final piece in pageData.pieces) {
                          _drawPieceGuides(canvas, rawGuideFont, piece);
                        }
                        _drawPageFooterGuide(
                          canvas,
                          rawGuideFont,
                          pageIndex: pageData.pageIndex,
                          totalPages: layout.totalPages,
                          pageWidth: size.x,
                        );
                      },
                    ),
                ],
              );
            },
          ),
        );
      }
      return pdf.save();
    }

    // Jalur PDF Vector murni untuk font TrueType (.ttf)
    final customFont = pw.Font.ttf(ByteData.sublistView(fontBytes));

    for (final pageData in layout.pages) {
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: pw.EdgeInsets.zero,
          build: (pw.Context context) {
            final rawPdfFont = customFont.getFont(context);
            final rawGuideFont = guideFont.getFont(context);

            return pw.CustomPaint(
              size: const PdfPoint(a4WidthPt, a4HeightPt),
              painter: (PdfGraphics canvas, PdfPoint size) {
                // Latar belakang putih bersih
                canvas
                  ..setFillColor(PdfColors.white)
                  ..drawRect(0, 0, size.x, size.y)
                  ..fillPath();

                // Gambar setiap potongan huruf hitam solid dengan presisi vector
                for (final piece in pageData.pieces) {
                  canvas.saveContext();

                  canvas
                    ..drawRect(
                      piece.pageX,
                      piece.pageY,
                      piece.placedW,
                      piece.placedH,
                    )
                    ..clipPath();

                  canvas.setFillColor(PdfColors.black);

                  if (!piece.rotated90) {
                    final drawX = piece.pageX - piece.srcX + piece.textLocalX;
                    final drawY = piece.pageY - piece.srcY + piece.textLocalY;
                    canvas.drawString(
                      rawPdfFont,
                      fontSizePt,
                      piece.word,
                      drawX,
                      drawY,
                    );
                  } else {
                    final matrix = Matrix4.translationValues(
                          piece.pageX + piece.srcH,
                          piece.pageY,
                          0,
                        ) *
                        Matrix4.rotationZ(math.pi / 2) *
                        Matrix4.translationValues(
                          -piece.srcX,
                          -piece.srcY,
                          0,
                        );
                    canvas.setTransform(matrix);
                    canvas.drawString(
                      rawPdfFont,
                      fontSizePt,
                      piece.word,
                      piece.textLocalX,
                      piece.textLocalY,
                    );
                  }

                  canvas.restoreContext();

                  if (showGuides) {
                    _drawPieceGuides(canvas, rawGuideFont, piece);
                  }
                }

                if (showGuides) {
                  _drawPageFooterGuide(
                    canvas,
                    rawGuideFont,
                    pageIndex: pageData.pageIndex,
                    totalPages: layout.totalPages,
                    pageWidth: size.x,
                  );
                }
              },
            );
          },
        ),
      );
    }

    return pdf.save();
  }

  /// Merender 1 halaman A4 untuk font OpenType CFF (.otf) menggunakan Flutter Canvas (220 DPI)
  /// menjadi PNG putih-hitam tajam siap masuk ke PDF.
  static Future<Uint8List> _renderOtfPageToPng({
    required BackdropLayoutPage pageData,
    required String familyName,
    required double fontSizePt,
  }) async {
    const double dpiScale = _otfRenderDpi / 72.0;
    final pixelW = (a4WidthPt * dpiScale).round();
    final pixelH = (a4HeightPt * dpiScale).round();

    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);

    // Latar belakang putih bersih
    canvas.drawRect(
      Rect.fromLTWH(0, 0, pixelW.toDouble(), pixelH.toDouble()),
      Paint()..color = const Color(0xFFFFFFFF),
    );

    // Skala dari unit pt (595.28 x 841.89) ke piksel 220 DPI
    canvas.scale(dpiScale, dpiScale);

    // Cache TextPainter per kata agar kata yang di-tile tidak perlu layout ulang
    final painterCache = <String, TextPainter>{};

    for (final piece in pageData.pieces) {
      final tp = painterCache.putIfAbsent(piece.word, () {
        return TextPainter(
          text: TextSpan(
            text: piece.word,
            style: AppTypography.bodyMedium.copyWith(
              fontFamily: familyName,
              fontSize: fontSizePt,
              color: const Color(0xFF000000),
              height: 1.0,
              fontWeight: FontWeight.normal,
              fontStyle: FontStyle.normal,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout();
      });

      // Konversi koordinat PDF (Y naik) ke Flutter Canvas (Y turun)
      final fLeft = piece.pageX;
      final fTop = a4HeightPt - (piece.pageY + piece.placedH);
      final fSrcY = piece.wordTightH - (piece.srcY + piece.srcH);

      canvas.save();
      canvas.clipRect(Rect.fromLTWH(fLeft, fTop, piece.placedW, piece.placedH));

      if (!piece.rotated90) {
        canvas.translate(fLeft - piece.srcX, fTop - fSrcY);
        tp.paint(canvas, Offset(piece.textLocalX, piece.textLocalY));
      } else {
        // Rotasi 90° CCW (-pi/2 di koordinat Flutter Y-turun)
        canvas.translate(fLeft, fTop + piece.srcW);
        canvas.rotate(-math.pi / 2);
        canvas.translate(-piece.srcX, -fSrcY);
        tp.paint(canvas, Offset(piece.textLocalX, piece.textLocalY));
      }

      canvas.restore();
    }

    final picture = recorder.endRecording();
    final image = await picture.toImage(pixelW, pixelH);
    picture.dispose();

    final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();

    if (byteData == null) {
      throw StateError('Gagal merender halaman PDF untuk font OTF.');
    }
    return byteData.buffer.asUint8List();
  }

  static void _drawPieceGuides(
    PdfGraphics canvas,
    PdfFont guideFont,
    BackdropPlacedPiece piece,
  ) {
    canvas.saveContext();
    canvas
      ..setStrokeColor(PdfColors.grey400)
      ..setLineWidth(0.5)
      ..setLineDashPattern([3, 3]);

    canvas
      ..drawRect(piece.pageX, piece.pageY, piece.placedW, piece.placedH)
      ..strokePath();

    if (piece.isTiled) {
      canvas
        ..setLineDashPattern([])
        ..setStrokeColor(PdfColors.grey600)
        ..setLineWidth(0.7);
      const tick = 5.0;
      final corners = [
        (piece.pageX, piece.pageY),
        (piece.pageX + piece.placedW, piece.pageY),
        (piece.pageX, piece.pageY + piece.placedH),
        (piece.pageX + piece.placedW, piece.pageY + piece.placedH),
      ];
      for (final (cx, cy) in corners) {
        canvas
          ..moveTo(cx - tick, cy)
          ..lineTo(cx + tick, cy)
          ..moveTo(cx, cy - tick)
          ..lineTo(cx, cy + tick)
          ..strokePath();
      }

      final tileNumber = (piece.tileRow * piece.tileCols) + piece.tileCol + 1;
      final totalTiles = piece.tileCols * piece.tileRows;
      final label = '${piece.word} [$tileNumber/$totalTiles]';
      canvas
        ..setFillColor(PdfColors.grey600)
        ..drawString(guideFont, 7.5, label, piece.pageX + 3, piece.pageY + 3);
    }

    canvas.restoreContext();
  }

  static void _drawPageFooterGuide(
    PdfGraphics canvas,
    PdfFont guideFont, {
    required int pageIndex,
    required int totalPages,
    required double pageWidth,
  }) {
    canvas.saveContext();
    final label = 'Hal ${pageIndex + 1} / $totalPages';
    canvas
      ..setFillColor(PdfColors.grey600)
      ..drawString(guideFont, 8, label, pageWidth - 62, 8);
    canvas.restoreContext();
  }
}

class _MeasuredWord {
  const _MeasuredWord({
    required this.word,
    required this.tightW,
    required this.tightH,
    required this.textLocalX,
    required this.textLocalY,
  });

  final String word;
  final double tightW;
  final double tightH;
  final double textLocalX;
  final double textLocalY;
}

class _PackCandidate {
  const _PackCandidate({
    required this.word,
    required this.wordIndex,
    required this.wordTightW,
    required this.wordTightH,
    required this.textLocalX,
    required this.textLocalY,
    required this.srcX,
    required this.srcY,
    required this.srcW,
    required this.srcH,
    required this.tileCol,
    required this.tileRow,
    required this.tileCols,
    required this.tileRows,
  });

  final String word;
  final int wordIndex;
  final double wordTightW;
  final double wordTightH;
  final double textLocalX;
  final double textLocalY;
  final double srcX;
  final double srcY;
  final double srcW;
  final double srcH;
  final int tileCol;
  final int tileRow;
  final int tileCols;
  final int tileRows;
}

class _FreeRect {
  const _FreeRect(this.x, this.y, this.w, this.h);

  final double x;
  final double y;
  final double w;
  final double h;

  bool contains(_FreeRect other) {
    const eps = 0.01;
    return other.x >= x - eps &&
        other.y >= y - eps &&
        (other.x + other.w) <= (x + w) + eps &&
        (other.y + other.h) <= (y + h) + eps;
  }
}

class _Placement {
  const _Placement({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.rotated90,
    required this.score,
  });

  final double x;
  final double y;
  final double width;
  final double height;
  final bool rotated90;
  final double score;
}

/// Implementasi ringan MaxRects 2D Bin Packing (Best Short Side Fit) dengan auto-rotate 0°/90°.
class _MaxRectsBin {
  _MaxRectsBin(this.binWidth, this.binHeight)
      : freeRects = [_FreeRect(0, 0, binWidth, binHeight)];

  final double binWidth;
  final double binHeight;
  final List<_FreeRect> freeRects;
  final List<BackdropPlacedPiece> pieces = [];

  _Placement? findBestPosition(double itemW, double itemH, {required double gap}) {
    _Placement? best;
    const eps = 0.01;

    for (final rect in freeRects) {
      if (itemW <= rect.w + eps && itemH <= rect.h + eps) {
        final leftoverX = (rect.w - itemW).abs();
        final leftoverY = (rect.h - itemH).abs();
        final shortSide = math.min(leftoverX, leftoverY);
        final longSide = math.max(leftoverX, leftoverY);
        final score = shortSide * 10000 + longSide;
        if (best == null || score < best.score) {
          best = _Placement(
            x: rect.x,
            y: rect.y,
            width: itemW,
            height: itemH,
            rotated90: false,
            score: score,
          );
        }
      }

      if (itemH <= rect.w + eps && itemW <= rect.h + eps) {
        final leftoverX = (rect.w - itemH).abs();
        final leftoverY = (rect.h - itemW).abs();
        final shortSide = math.min(leftoverX, leftoverY);
        final longSide = math.max(leftoverX, leftoverY);
        final score = shortSide * 10000 + longSide + 0.5;
        if (best == null || score < best.score) {
          best = _Placement(
            x: rect.x,
            y: rect.y,
            width: itemH,
            height: itemW,
            rotated90: true,
            score: score,
          );
        }
      }
    }

    return best;
  }

  void commitPlacement(_Placement p, {required double gap}) {
    final usedX = p.x;
    final usedY = p.y;
    final usedW = math.min(binWidth - usedX, p.width + gap);
    final usedH = math.min(binHeight - usedY, p.height + gap);

    final nextFree = <_FreeRect>[];
    for (final free in freeRects) {
      if (!_intersects(free, usedX, usedY, usedW, usedH)) {
        nextFree.add(free);
        continue;
      }

      if (usedX > free.x && usedX < free.x + free.w) {
        nextFree.add(_FreeRect(free.x, free.y, usedX - free.x, free.h));
      }
      if (usedX + usedW < free.x + free.w) {
        nextFree.add(_FreeRect(
          usedX + usedW,
          free.y,
          (free.x + free.w) - (usedX + usedW),
          free.h,
        ));
      }
      if (usedY > free.y && usedY < free.y + free.h) {
        nextFree.add(_FreeRect(free.x, free.y, free.w, usedY - free.y));
      }
      if (usedY + usedH < free.y + free.h) {
        nextFree.add(_FreeRect(
          free.x,
          usedY + usedH,
          free.w,
          (free.y + free.h) - (usedY + usedH),
        ));
      }
    }

    freeRects
      ..clear()
      ..addAll(_pruneContained(nextFree));
  }

  bool _intersects(_FreeRect r, double x, double y, double w, double h) {
    return !(x >= r.x + r.w ||
        x + w <= r.x ||
        y >= r.y + r.h ||
        y + h <= r.y);
  }

  List<_FreeRect> _pruneContained(List<_FreeRect> rects) {
    final kept = <_FreeRect>[];
    for (var i = 0; i < rects.length; i++) {
      final a = rects[i];
      if (a.w <= 0.5 || a.h <= 0.5) continue;
      var contained = false;
      for (var j = 0; j < rects.length; j++) {
        if (i == j) continue;
        if (rects[j].contains(a)) {
          contained = true;
          break;
        }
      }
      if (!contained) kept.add(a);
    }
    return kept;
  }
}
