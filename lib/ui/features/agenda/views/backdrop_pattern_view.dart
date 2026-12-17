import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

import 'package:dekorin_apps/config/theme/app_colors.dart';
import 'package:dekorin_apps/config/theme/app_typography.dart';
import 'package:dekorin_apps/data/services/agenda_service.dart';
import 'package:dekorin_apps/data/services/backdrop_font_storage.dart';
import 'package:dekorin_apps/domain/models/agenda.dart';
import 'package:dekorin_apps/ui/features/agenda/view_models/agenda_view_model.dart';
import 'package:dekorin_apps/ui/features/agenda/views/backdrop_pattern_pdf_helper.dart';
import 'package:dekorin_apps/ui/features/login/view_models/global_auth_provider.dart';

/// Halaman Generator Pola Nama Backdrop A4 (Auto-Compact + Hitam Solid).
/// Khusus Owner & Admin. Bisa diakses dari Detail Agenda (otomatis mengisi 'Nama di Backdrop'
/// dan menyimpan hasil PDF ke agenda untuk diunduh Staf) maupun dari Profil.
class BackdropPatternView extends ConsumerStatefulWidget {
  const BackdropPatternView({
    super.key,
    this.agenda,
  });

  final AgendaItem? agenda;

  @override
  ConsumerState<BackdropPatternView> createState() => _BackdropPatternViewState();
}

class _BackdropPatternViewState extends ConsumerState<BackdropPatternView> {
  late final TextEditingController _textController;
  late final TextEditingController _fontSizeController;

  AgendaItem? _latestAgenda;
  List<StoredBackdropFont> _fonts = [];
  StoredBackdropFont? _selectedFont;
  Uint8List? _selectedFontBytes;

  double _fontSizePt = 420;
  bool _showGuides = false;
  bool _isLoadingInit = true;
  bool _isUploadingFont = false;
  bool _isSavingPdf = false;
  int _layoutRequestSeq = 0;
  String? _layoutError;
  BackdropLayoutResult? _layoutResult;

  static const List<double> _quickSizePresets = [250, 350, 450, 550, 700];

  @override
  void initState() {
    super.initState();
    _latestAgenda = widget.agenda;
    final agenda = widget.agenda;
    final initialText = agenda == null
        ? ''
        : (agenda.backdropTitle.trim().isNotEmpty
            ? agenda.backdropTitle.trim()
            : agenda.clientName.trim());
    _textController = TextEditingController(text: initialText);
    _fontSizeController = TextEditingController(text: _fontSizePt.toStringAsFixed(0));
    _loadInitialData();
  }

  @override
  void dispose() {
    _textController.dispose();
    _fontSizeController.dispose();
    super.dispose();
  }

  Future<void> _loadInitialData() async {
    final fonts = await BackdropFontStorage.listFonts();
    final lastFontId = await BackdropFontStorage.getLastSelectedFontId();
    final lastSize = await BackdropFontStorage.getLastFontSizePt(fallback: 420);

    StoredBackdropFont? picked;
    if (fonts.isNotEmpty) {
      picked = fonts.firstWhere(
        (f) => f.id == lastFontId,
        orElse: () => fonts.first,
      );
    }

    Uint8List? bytes;
    if (picked != null) {
      bytes = await BackdropFontStorage.loadFontBytes(picked.id);
    }

    if (!mounted) return;
    setState(() {
      _fonts = fonts;
      _selectedFont = picked;
      _selectedFontBytes = bytes;
      _fontSizePt = lastSize.clamp(40, 2000).toDouble();
      _fontSizeController.text = _fontSizePt.toStringAsFixed(0);
      _isLoadingInit = false;
    });

    _recomputeLayout();
  }

  Future<void> _recomputeLayout() async {
    final bytes = _selectedFontBytes;
    final text = _textController.text.trim();
    final seq = ++_layoutRequestSeq;

    if (bytes == null || text.isEmpty || _fontSizePt <= 0) {
      if (!mounted) return;
      setState(() {
        _layoutResult = null;
        _layoutError = null;
      });
      return;
    }

    try {
      final result = await BackdropPatternPdfHelper.computeCompactLayoutAsync(
        rawText: text,
        fontBytes: bytes,
        fontSizePt: _fontSizePt,
      );
      if (!mounted || seq != _layoutRequestSeq) return;
      setState(() {
        _layoutResult = result;
        _layoutError = null;
      });
    } catch (e) {
      if (!mounted || seq != _layoutRequestSeq) return;
      setState(() {
        _layoutResult = null;
        _layoutError = 'Gagal menghitung layout font: $e';
      });
    }
  }

  Future<void> _selectFont(StoredBackdropFont font) async {
    final bytes = await BackdropFontStorage.loadFontBytes(font.id);
    await BackdropFontStorage.setLastSelectedFontId(font.id);
    if (!mounted) return;
    setState(() {
      _selectedFont = font;
      _selectedFontBytes = bytes;
    });
    _recomputeLayout();
  }

  Future<void> _uploadFont() async {
    setState(() => _isUploadingFont = true);
    try {
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['ttf', 'otf'],
      );

      if (files.isEmpty) {
        return;
      }

      final file = files.first;
      final bytes = await file.xFile.readAsBytes();
      if (bytes.isEmpty) {
        _showSnack('Gagal membaca isi file font. Coba pilih ulang file .ttf / .otf.');
        return;
      }

      final saved = await BackdropFontStorage.saveFont(
        fileName: file.name,
        bytes: bytes,
      );
      final updatedList = await BackdropFontStorage.listFonts();

      if (!mounted) return;
      setState(() {
        _fonts = updatedList;
        _selectedFont = saved;
        _selectedFontBytes = bytes;
      });
      _recomputeLayout();
      _showSnack('Font "${saved.name}" berhasil disimpan secara lokal.');
    } on FormatException catch (e) {
      _showSnack(e.message);
    } catch (e) {
      _showSnack('Gagal mengunggah font: $e');
    } finally {
      if (mounted) {
        setState(() => _isUploadingFont = false);
      }
    }
  }

  Future<void> _confirmDeleteFont(StoredBackdropFont font) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'Hapus Font Lokal?',
          style: AppTypography.titleMedium.copyWith(color: AppColors.textDark),
        ),
        content: Text(
          'Font "${font.name}" akan dihapus dari penyimpanan perangkat ini.',
          style: AppTypography.bodyMedium.copyWith(color: AppColors.textLight),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text(
              'Batal',
              style: AppTypography.labelLarge.copyWith(color: AppColors.textLight),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.red.shade600,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(
              'Hapus',
              style: AppTypography.button.copyWith(fontSize: 13, color: Colors.white),
            ),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    await BackdropFontStorage.deleteFont(font.id);
    final updated = await BackdropFontStorage.listFonts();
    StoredBackdropFont? nextSelected;
    Uint8List? nextBytes;

    if (updated.isNotEmpty) {
      nextSelected = _selectedFont?.id == font.id
          ? updated.first
          : updated.firstWhere(
              (f) => f.id == _selectedFont?.id,
              orElse: () => updated.first,
            );
      nextBytes = await BackdropFontStorage.loadFontBytes(nextSelected.id);
    }

    if (!mounted) return;
    setState(() {
      _fonts = updated;
      _selectedFont = nextSelected;
      _selectedFontBytes = nextBytes;
    });
    _recomputeLayout();
  }

  void _updateFontSize(double nextPt, {bool updateTextField = true}) {
    final clamped = nextPt.clamp(40.0, 2000.0).toDouble();
    setState(() {
      _fontSizePt = clamped;
      if (updateTextField) {
        _fontSizeController.text = clamped.toStringAsFixed(0);
      }
    });
    BackdropFontStorage.setLastFontSizePt(clamped);
    _recomputeLayout();
  }

  String _buildPdfFileName(String rawText) {
    final safeName = rawText
        .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    return 'Pola_Backdrop_${safeName.isEmpty ? 'Dekorin' : safeName}.pdf';
  }

  Future<void> _generateAndHandle({required bool openPreview}) async {
    final bytes = _selectedFontBytes;
    final text = _textController.text.trim();
    if (text.isEmpty) {
      _showSnack('Masukkan teks nama backdrop terlebih dahulu.');
      return;
    }
    if (bytes == null || _selectedFont == null) {
      _showSnack('Upload dan pilih file font (.ttf / .otf) terlebih dahulu.');
      return;
    }

    final targetAgenda = _latestAgenda ?? widget.agenda;

    if (targetAgenda == null) {
      if (!openPreview) return;
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _BackdropPatternPdfPreviewScreen(
            rawText: text,
            fontName: _selectedFont!.name,
            fontBytes: bytes,
            fontSizePt: _fontSizePt,
            showGuides: _showGuides,
            totalPages: _layoutResult?.totalPages ?? 1,
          ),
        ),
      );
      return;
    }

    setState(() => _isSavingPdf = true);
    try {
      final pdfBytes = await BackdropPatternPdfHelper.generatePatternPdf(
        rawText: text,
        fontBytes: bytes,
        fontSizePt: _fontSizePt,
        showGuides: _showGuides,
      );

      final updated = await ref.read(agendaServiceProvider).uploadBackdropPatternPdf(
            agendaId: targetAgenda.id,
            pdfBytes: pdfBytes,
            filename: _buildPdfFileName(text),
          );
      ref.invalidate(agendaViewModelProvider);

      if (!mounted) return;
      setState(() {
        _latestAgenda = updated;
        _isSavingPdf = false;
      });

      if (!openPreview) {
        _showSnack('Pola PDF tersimpan di Agenda — Staf sudah bisa langsung download.');
        return;
      }

      _showSnack('Pola PDF otomatis tersimpan di Agenda untuk Staf.');
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => _BackdropPatternPdfPreviewScreen(
            rawText: text,
            fontName: _selectedFont!.name,
            fontBytes: bytes,
            fontSizePt: _fontSizePt,
            showGuides: _showGuides,
            totalPages: _layoutResult?.totalPages ?? 1,
            precomputedPdfBytes: pdfBytes,
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _isSavingPdf = false);
      _showSnack('Gagal menyimpan pola ke agenda: $e');
      if (openPreview) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => _BackdropPatternPdfPreviewScreen(
              rawText: text,
              fontName: _selectedFont!.name,
              fontBytes: bytes,
              fontSizePt: _fontSizePt,
              showGuides: _showGuides,
              totalPages: _layoutResult?.totalPages ?? 1,
            ),
          ),
        );
      }
    }
  }

  void _showSnack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: AppTypography.bodySmall.copyWith(color: Colors.white),
        ),
        backgroundColor: AppColors.textDark,
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(globalAuthProvider).value;
    final canDesign = user?.canDesignBackdropPattern ?? false;
    if (user != null && !canDesign) {
      return Scaffold(
        backgroundColor: const Color(0xFFFAFAFA),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textDark),
            onPressed: () => Navigator.pop(context),
          ),
          title: Text(
            'Pola Nama Backdrop A4',
            style: AppTypography.titleMedium.copyWith(
              color: AppColors.textDark,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SvgPicture.asset(
                  'assets/icons/lock.svg',
                  width: 44,
                  height: 44,
                  colorFilter: const ColorFilter.mode(AppColors.primaryGold, BlendMode.srcIn),
                ),
                const SizedBox(height: 14),
                Text(
                  'Khusus Owner & Admin',
                  style: AppTypography.titleMedium.copyWith(color: AppColors.textDark),
                ),
                const SizedBox(height: 6),
                Text(
                  'Pembuatan desain pola nama hanya dapat dilakukan oleh Owner atau Admin. Staf dapat langsung mengunduh hasilnya di halaman Detail Agenda.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(color: AppColors.textLight),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final layout = _layoutResult;
    final canGenerate = !_isSavingPdf &&
        _selectedFontBytes != null &&
        _textController.text.trim().isNotEmpty &&
        layout != null &&
        layout.totalPages > 0;
    final hasAgendaTarget = (_latestAgenda ?? widget.agenda) != null;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          Navigator.pop(context, _latestAgenda);
        }
      },
      child: Scaffold(
        backgroundColor: const Color(0xFFFAFAFA),
        appBar: AppBar(
          backgroundColor: Colors.white,
          elevation: 0,
          centerTitle: true,
          leading: IconButton(
            icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textDark),
            onPressed: () => Navigator.pop(context, _latestAgenda),
          ),
          title: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Pola Nama Backdrop A4',
                style: AppTypography.titleMedium.copyWith(
                  color: AppColors.textDark,
                  fontWeight: FontWeight.bold,
                ),
              ),
              Text(
                widget.agenda?.clientName.isNotEmpty == true
                    ? widget.agenda!.clientName
                    : 'Auto-Compact • Hitam Solid',
                style: AppTypography.caption.copyWith(
                  color: AppColors.primaryGold,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
        body: _isLoadingInit
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.primaryGold),
              )
            : ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 120),
                children: [
                  if (_latestAgenda?.hasBackdropPattern == true) ...[
                    _buildSavedStatusBanner(_latestAgenda!),
                    const SizedBox(height: 14),
                  ],
                  _buildTextCard(),
                  const SizedBox(height: 14),
                  _buildFontCard(),
                  const SizedBox(height: 14),
                  _buildSizeAndOptionsCard(layout),
                  const SizedBox(height: 14),
                  if (_layoutError != null) _buildErrorBanner(_layoutError!),
                  if (layout != null && layout.totalPages > 0) ...[
                    _buildDimensionSummaryCard(layout),
                    const SizedBox(height: 14),
                    _buildSchematicPreviewCard(layout),
                  ],
                ],
              ),
        bottomNavigationBar: SafeArea(
          child: Container(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
            decoration: BoxDecoration(
              color: Colors.white,
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.06),
                  blurRadius: 12,
                  offset: const Offset(0, -3),
                ),
              ],
            ),
            child: hasAgendaTarget
                ? Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: SizedBox(
                          height: 48,
                          child: OutlinedButton(
                            onPressed: canGenerate
                                ? () => _generateAndHandle(openPreview: false)
                                : null,
                            style: OutlinedButton.styleFrom(
                              side: BorderSide(
                                color: canGenerate ? AppColors.primaryGold : Colors.grey.shade300,
                                width: 1.5,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                            child: Text(
                              _isSavingPdf ? 'Menyimpan...' : 'Simpan ke Agenda',
                              textAlign: TextAlign.center,
                              style: AppTypography.button.copyWith(
                                fontSize: 13,
                                color: canGenerate ? AppColors.secondaryGold : Colors.grey.shade400,
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 3,
                        child: SizedBox(
                          height: 48,
                          child: ElevatedButton.icon(
                            onPressed: canGenerate
                                ? () => _generateAndHandle(openPreview: true)
                                : null,
                            icon: _isSavingPdf
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : SvgPicture.asset(
                                    'assets/icons/print.svg',
                                    width: 18,
                                    height: 18,
                                    colorFilter: ColorFilter.mode(
                                      canGenerate ? Colors.white : Colors.grey.shade400,
                                      BlendMode.srcIn,
                                    ),
                                  ),
                            label: Text(
                              _isSavingPdf
                                  ? 'Memproses...'
                                  : canGenerate
                                      ? 'Preview & Cetak (${layout.totalPages} Hal)'
                                      : 'Pilih Font & Teks',
                              style: AppTypography.button.copyWith(
                                fontSize: 13,
                                color: canGenerate ? Colors.white : Colors.grey.shade500,
                              ),
                            ),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppColors.primaryGold,
                              disabledBackgroundColor: Colors.grey.shade200,
                              elevation: 0,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  )
                : SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: canGenerate
                          ? () => _generateAndHandle(openPreview: true)
                          : null,
                      icon: SvgPicture.asset(
                        'assets/icons/print.svg',
                        width: 18,
                        height: 18,
                        colorFilter: ColorFilter.mode(
                          canGenerate ? Colors.white : Colors.grey.shade400,
                          BlendMode.srcIn,
                        ),
                      ),
                      label: Text(
                        canGenerate
                            ? 'Preview & Cetak PDF A4 (${layout.totalPages} Lembar)'
                            : 'Upload Font & Isi Teks Dulu',
                        style: AppTypography.button.copyWith(
                          fontSize: 14,
                          color: canGenerate ? Colors.white : Colors.grey.shade500,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppColors.primaryGold,
                        disabledBackgroundColor: Colors.grey.shade200,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }

  Widget _buildSavedStatusBanner(AgendaItem agenda) {
    final updater = agenda.backdropPatternUpdatedBy.isNotEmpty
        ? ' oleh ${agenda.backdropPatternUpdatedBy}'
        : '';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.green.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.green.shade200),
      ),
      child: Row(
        children: [
          Icon(Icons.check_circle_rounded, color: Colors.green.shade700, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Pola PDF sudah tersimpan di Agenda$updater dan siap didownload Staf.',
              style: AppTypography.caption.copyWith(
                color: Colors.green.shade900,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCard({required List<Widget> children}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: children,
      ),
    );
  }

  Widget _buildSectionTitle({
    required String iconAsset,
    required String title,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(7),
          decoration: BoxDecoration(
            color: AppColors.goldLight,
            borderRadius: BorderRadius.circular(8),
          ),
          child: SvgPicture.asset(
            iconAsset,
            width: 16,
            height: 16,
            colorFilter: const ColorFilter.mode(AppColors.primaryGold, BlendMode.srcIn),
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            title,
            style: AppTypography.titleSmall.copyWith(
              color: AppColors.textDark,
              fontWeight: FontWeight.bold,
            ),
          ),
        ),
        ?trailing,
      ],
    );
  }

  Widget _buildTextCard() {
    return _buildCard(
      children: [
        _buildSectionTitle(
          iconAsset: 'assets/icons/edit.svg',
          title: 'Teks Nama di Backdrop',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _textController,
          maxLines: 2,
          minLines: 1,
          style: AppTypography.titleMedium.copyWith(color: AppColors.textDark),
          decoration: InputDecoration(
            hintText: 'Contoh: Haris & Juli',
            hintStyle: AppTypography.bodyMedium.copyWith(color: AppColors.textLight),
            filled: true,
            fillColor: const Color(0xFFF8F8F8),
            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: Colors.grey.shade300),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: const BorderSide(color: AppColors.primaryGold, width: 1.5),
            ),
          ),
          onChanged: (_) => _recomputeLayout(),
        ),
        const SizedBox(height: 8),
        Text(
          widget.agenda != null
              ? 'Otomatis diambil dari Agenda. Kamu bisa edit sementara di sini (misal tambah "&") tanpa mengubah data Agenda.'
              : 'Ketik teks nama backdrop bebas (misal "Haris & Juli"). Tiap kata otomatis disusun compact di kertas A4.',
          style: AppTypography.caption.copyWith(color: AppColors.textLight),
        ),
      ],
    );
  }

  Widget _buildFontCard() {
    return _buildCard(
      children: [
        _buildSectionTitle(
          iconAsset: 'assets/icons/ai-magic.svg',
          title: 'Font Pola (.ttf / .otf)',
          trailing: TextButton(
            onPressed: _isUploadingFont ? null : _uploadFont,
            style: TextButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              backgroundColor: AppColors.goldLight,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
            ),
            child: Text(
              _isUploadingFont ? 'Memproses...' : '+ Upload Font',
              style: AppTypography.labelMedium.copyWith(
                color: AppColors.secondaryGold,
                fontWeight: FontWeight.bold,
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (_fonts.isEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: AppColors.goldLight.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.35)),
            ),
            child: Column(
              children: [
                Text(
                  'Belum ada font lokal tersimpan',
                  style: AppTypography.titleSmall.copyWith(color: AppColors.textDark),
                ),
                const SizedBox(height: 4),
                Text(
                  'Upload file font favoritmu dari Corel (.ttf atau .otf). Cukup upload sekali, tersimpan lokal di perangkat ini.',
                  textAlign: TextAlign.center,
                  style: AppTypography.bodySmall.copyWith(color: AppColors.textLight),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _isUploadingFont ? null : _uploadFont,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryGold,
                    elevation: 0,
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: Text(
                    _isUploadingFont ? 'Mengunggah...' : 'Pilih File Font (.ttf / .otf)',
                    style: AppTypography.button.copyWith(fontSize: 13, color: Colors.white),
                  ),
                ),
              ],
            ),
          )
        else
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _fonts.map((font) {
              final isSelected = _selectedFont?.id == font.id;
              return GestureDetector(
                onTap: () => _selectFont(font),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: isSelected ? AppColors.primaryGold : const Color(0xFFF6F6F6),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: isSelected ? AppColors.primaryGold : Colors.grey.shade300,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 180),
                        child: Text(
                          font.name,
                          overflow: TextOverflow.ellipsis,
                          style: AppTypography.labelMedium.copyWith(
                            color: isSelected ? Colors.white : AppColors.textDark,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      InkWell(
                        onTap: () => _confirmDeleteFont(font),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.all(2),
                          child: Icon(
                            Icons.close_rounded,
                            size: 15,
                            color: isSelected ? Colors.white70 : AppColors.textLight,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }).toList(),
          ),
      ],
    );
  }

  Widget _buildSizeAndOptionsCard(BackdropLayoutResult? layout) {
    return _buildCard(
      children: [
        _buildSectionTitle(
          iconAsset: 'assets/icons/print.svg',
          title: 'Ukuran Font (pt) & Opsi A4',
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            _stepButton('-50', () => _updateFontSize(_fontSizePt - 50)),
            const SizedBox(width: 6),
            _stepButton('-10', () => _updateFontSize(_fontSizePt - 10)),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _fontSizeController,
                textAlign: TextAlign.center,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                style: AppTypography.titleMedium.copyWith(
                  color: AppColors.textDark,
                  fontWeight: FontWeight.bold,
                ),
                decoration: InputDecoration(
                  suffixText: 'pt',
                  suffixStyle: AppTypography.bodySmall.copyWith(
                    color: AppColors.textLight,
                    fontWeight: FontWeight.w600,
                  ),
                  filled: true,
                  fillColor: const Color(0xFFF8F8F8),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: BorderSide(color: Colors.grey.shade300),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: AppColors.primaryGold, width: 1.5),
                  ),
                ),
                onChanged: (val) {
                  final parsed = double.tryParse(val);
                  if (parsed != null && parsed >= 40 && parsed <= 2000) {
                    _updateFontSize(parsed, updateTextField: false);
                  }
                },
              ),
            ),
            const SizedBox(width: 8),
            _stepButton('+10', () => _updateFontSize(_fontSizePt + 10)),
            const SizedBox(width: 6),
            _stepButton('+50', () => _updateFontSize(_fontSizePt + 50)),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: _quickSizePresets.map((preset) {
            final isActive = (_fontSizePt - preset).abs() < 1;
            return InkWell(
              onTap: () => _updateFontSize(preset),
              borderRadius: BorderRadius.circular(8),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: isActive ? AppColors.goldLight : const Color(0xFFF6F6F6),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: isActive ? AppColors.primaryGold : Colors.grey.shade300,
                  ),
                ),
                child: Text(
                  '${preset.toInt()} pt',
                  style: AppTypography.caption.copyWith(
                    color: isActive ? AppColors.secondaryGold : AppColors.textDark,
                    fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                  ),
                ),
              ),
            );
          }).toList(),
        ),
        const SizedBox(height: 12),
        const Divider(height: 1),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Garis Bantu Sambungan',
                    style: AppTypography.labelLarge.copyWith(color: AppColors.textDark),
                  ),
                  Text(
                    'Tampilkan garis potong tipis & nomor halaman (default polos bersih)',
                    style: AppTypography.caption.copyWith(color: AppColors.textLight),
                  ),
                ],
              ),
            ),
            Switch(
              value: _showGuides,
              activeThumbColor: AppColors.primaryGold,
              onChanged: (v) => setState(() => _showGuides = v),
            ),
          ],
        ),
      ],
    );
  }

  Widget _stepButton(String label, VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 10),
        decoration: BoxDecoration(
          color: AppColors.goldLight,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.35)),
        ),
        child: Text(
          label,
          style: AppTypography.caption.copyWith(
            color: AppColors.secondaryGold,
            fontWeight: FontWeight.bold,
          ),
        ),
      ),
    );
  }

  Widget _buildErrorBanner(String error) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.red.shade50,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade200),
      ),
      child: Text(
        error,
        style: AppTypography.bodySmall.copyWith(color: Colors.red.shade800),
      ),
    );
  }

  Widget _buildDimensionSummaryCard(BackdropLayoutResult layout) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.goldLight,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hasil Auto-Compact A4',
                      style: AppTypography.caption.copyWith(
                        color: AppColors.secondaryGold,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${layout.totalPages} Lembar A4',
                      style: AppTypography.h3.copyWith(
                        color: AppColors.textDark,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              if (layout.savedPages > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: Colors.green.shade600,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    'Hemat ${layout.savedPages} lembar',
                    style: AppTypography.caption.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Tinggi huruf maks: ${layout.maxWordHeightCm.toStringAsFixed(1)} cm  •  Panjang lurus: ${layout.totalLinearWidthCm.toStringAsFixed(1)} cm',
            style: AppTypography.bodySmall.copyWith(
              color: AppColors.textDark,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: layout.wordMetrics.map((m) {
              final tileBadge = m.tileCount > 1 ? ' (${m.tileCount} bag.)' : '';
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.3)),
                ),
                child: Text(
                  '"${m.word}" ${m.widthCm.toStringAsFixed(1)}×${m.heightCm.toStringAsFixed(1)} cm$tileBadge',
                  style: AppTypography.caption.copyWith(
                    color: AppColors.textDark,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _buildSchematicPreviewCard(BackdropLayoutResult layout) {
    return _buildCard(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              'Skema Susunan Kertas A4',
              style: AppTypography.titleSmall.copyWith(
                color: AppColors.textDark,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'Auto-Putar 0°/90°',
              style: AppTypography.caption.copyWith(
                color: AppColors.primaryGold,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          'Ketuk tombol cetak di bawah untuk melihat hasil huruf asli (hitam solid vector) dan print.',
          style: AppTypography.caption.copyWith(color: AppColors.textLight),
        ),
        const SizedBox(height: 12),
        SizedBox(
          height: 215,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: layout.pages.length,
            separatorBuilder: (_, _) => const SizedBox(width: 12),
            itemBuilder: (context, index) {
              final page = layout.pages[index];
              return Column(
                children: [
                  Container(
                    width: 132,
                    height: 186, // Proporsi A4 210:297
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: Colors.grey.shade300),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 6,
                          offset: const Offset(0, 2),
                        ),
                      ],
                    ),
                    child: CustomPaint(
                      painter: _A4SchematicPainter(
                        page: page,
                        pageWidthPt: layout.pageWidthPt,
                        pageHeightPt: layout.pageHeightPt,
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Hal ${index + 1}/${layout.totalPages}',
                    style: AppTypography.caption.copyWith(
                      color: AppColors.textDark,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Painter skema kotak-kotak potongan kata pada mini kertas A4 agar user langsung melihat
/// bagaimana sistem memutar & memepetkan kata di setiap lembar secara instan.
class _A4SchematicPainter extends CustomPainter {
  const _A4SchematicPainter({
    required this.page,
    required this.pageWidthPt,
    required this.pageHeightPt,
  });

  final BackdropLayoutPage page;
  final double pageWidthPt;
  final double pageHeightPt;

  @override
  void paint(Canvas canvas, Size size) {
    final scaleX = size.width / pageWidthPt;
    final scaleY = size.height / pageHeightPt;

    final fillPaint = Paint()
      ..color = AppColors.goldLight
      ..style = PaintingStyle.fill;
    final borderPaint = Paint()
      ..color = AppColors.primaryGold
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.0;

    for (final piece in page.pieces) {
      // Konversi koordinat PDF (origin kiri-bawah, Y naik) ke Flutter Canvas (origin kiri-atas, Y turun)
      final left = piece.pageX * scaleX;
      final top = (pageHeightPt - (piece.pageY + piece.placedH)) * scaleY;
      final width = piece.placedW * scaleX;
      final height = piece.placedH * scaleY;

      final rect = Rect.fromLTWH(left, top, width, height);
      canvas.drawRect(rect, fillPaint);
      canvas.drawRect(rect, borderPaint);

      final rotTag = piece.rotated90 ? ' ↻' : '';
      final tileTag = piece.isTiled
          ? ' [${(piece.tileRow * piece.tileCols) + piece.tileCol + 1}/${piece.tileCols * piece.tileRows}]'
          : '';
      final label = '${piece.word}$tileTag$rotTag';

      final tp = TextPainter(
        text: TextSpan(
          text: label,
          style: AppTypography.caption.copyWith(
            fontSize: 8.5,
            fontWeight: FontWeight.bold,
            color: AppColors.textDark,
          ),
        ),
        textDirection: TextDirection.ltr,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: (width - 4).clamp(12.0, size.width));

      canvas.save();
      canvas.clipRect(rect);
      tp.paint(
        canvas,
        Offset(
          left + (width - tp.width) / 2,
          top + (height - tp.height) / 2,
        ),
      );
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _A4SchematicPainter oldDelegate) {
    return oldDelegate.page != page ||
        oldDelegate.pageWidthPt != pageWidthPt ||
        oldDelegate.pageHeightPt != pageHeightPt;
  }
}

/// Layar Preview PDF Vector A4 penuh siap Print & Share (menggunakan package printing).
class _BackdropPatternPdfPreviewScreen extends StatelessWidget {
  const _BackdropPatternPdfPreviewScreen({
    required this.rawText,
    required this.fontName,
    required this.fontBytes,
    required this.fontSizePt,
    required this.showGuides,
    required this.totalPages,
    this.precomputedPdfBytes,
  });

  final String rawText;
  final String fontName;
  final Uint8List fontBytes;
  final double fontSizePt;
  final bool showGuides;
  final int totalPages;
  final Uint8List? precomputedPdfBytes;

  @override
  Widget build(BuildContext context) {
    final safeName = rawText
        .replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')
        .replaceAll(RegExp(r'^_+|_+$'), '');
    final fileName = 'Pola_Backdrop_${safeName.isEmpty ? 'Dekorin' : safeName}.pdf';

    return Scaffold(
      backgroundColor: const Color(0xFF2C2C2C),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textDark),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Preview PDF Pola ($totalPages Lembar A4)',
              style: AppTypography.titleSmall.copyWith(
                color: AppColors.textDark,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              '$fontName • ${fontSizePt.toStringAsFixed(0)} pt',
              style: AppTypography.caption.copyWith(
                color: AppColors.primaryGold,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      body: PdfPreview(
        build: (format) async {
          if (precomputedPdfBytes != null) {
            return precomputedPdfBytes!;
          }
          return BackdropPatternPdfHelper.generatePatternPdf(
            rawText: rawText,
            fontBytes: fontBytes,
            fontSizePt: fontSizePt,
            showGuides: showGuides,
          );
        },
        initialPageFormat: PdfPageFormat.a4,
        allowPrinting: false,
        allowSharing: false,
        canChangePageFormat: false,
        canChangeOrientation: false,
        canDebug: false,
        pdfFileName: fileName,
        actionBarTheme: const PdfActionBarTheme(
          backgroundColor: AppColors.primaryGold,
          iconColor: Colors.white,
        ),
        actions: [
          PdfPrintAction(
            icon: SvgPicture.asset(
              'assets/icons/print.svg',
              width: 20,
              height: 20,
              colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
            ),
            jobName: fileName,
          ),
          PdfShareAction(
            icon: SvgPicture.asset(
              'assets/icons/share.svg',
              width: 20,
              height: 20,
              colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
            ),
            filename: fileName,
          ),
        ],
        loadingWidget: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: AppColors.primaryGold),
              const SizedBox(height: 14),
              Text(
                'Menyiapkan PDF Pola Nama A4...',
                style: AppTypography.bodyMedium.copyWith(color: Colors.white70),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Layar Download / Cetak PDF Pola Nama Backdrop A4 untuk Staf (Crew) maupun Owner/Admin.
/// Mengambil file PDF yang sudah disimpan Owner/Admin di server Agenda.
class BackdropPatternDownloadView extends StatefulWidget {
  const BackdropPatternDownloadView({
    super.key,
    required this.agenda,
  });

  final AgendaItem agenda;

  @override
  State<BackdropPatternDownloadView> createState() => _BackdropPatternDownloadViewState();
}

class _BackdropPatternDownloadViewState extends State<BackdropPatternDownloadView> {
  Uint8List? _pdfBytes;
  String? _error;
  bool _isLoading = true;

  @override
  void initState() {
    super.initState();
    _downloadPdf();
  }

  Future<void> _downloadPdf() async {
    final url = widget.agenda.backdropPatternUrl.trim();
    if (url.isEmpty) {
      setState(() {
        _isLoading = false;
        _error = 'File pola nama belum tersedia.';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _error = null;
    });

    try {
      final response = await http.get(Uri.parse(url)).timeout(const Duration(seconds: 30));
      if (response.statusCode >= 200 && response.statusCode < 300 && response.bodyBytes.isNotEmpty) {
        if (!mounted) return;
        setState(() {
          _pdfBytes = response.bodyBytes;
          _isLoading = false;
        });
      } else {
        throw Exception('Server mengembalikan status ${response.statusCode}');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _isLoading = false;
        _error = 'Gagal mengunduh file PDF pola nama: $e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final fileName = widget.agenda.backdropPatternFilename.trim().isNotEmpty
        ? widget.agenda.backdropPatternFilename.trim()
        : 'Pola_Backdrop_${widget.agenda.clientName.replaceAll(RegExp(r'[^a-zA-Z0-9]+'), '_')}.pdf';

    return Scaffold(
      backgroundColor: const Color(0xFF2C2C2C),
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        centerTitle: true,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppColors.textDark),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Pola Nama Backdrop A4',
              style: AppTypography.titleSmall.copyWith(
                color: AppColors.textDark,
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              widget.agenda.backdropTitle.isNotEmpty
                  ? widget.agenda.backdropTitle
                  : widget.agenda.clientName,
              style: AppTypography.caption.copyWith(
                color: AppColors.primaryGold,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
      body: _isLoading
          ? Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(color: AppColors.primaryGold),
                  const SizedBox(height: 14),
                  Text(
                    'Mengunduh PDF Pola Nama A4...',
                    style: AppTypography.bodyMedium.copyWith(color: Colors.white70),
                  ),
                ],
              ),
            )
          : _error != null || _pdfBytes == null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.cloud_off_rounded, size: 48, color: Colors.white60),
                        const SizedBox(height: 12),
                        Text(
                          _error ?? 'File PDF tidak ditemukan.',
                          textAlign: TextAlign.center,
                          style: AppTypography.bodyMedium.copyWith(color: Colors.white70),
                        ),
                        const SizedBox(height: 16),
                        ElevatedButton(
                          onPressed: _downloadPdf,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppColors.primaryGold,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(10),
                            ),
                          ),
                          child: Text(
                            'Coba Unduh Ulang',
                            style: AppTypography.button.copyWith(fontSize: 13, color: Colors.white),
                          ),
                        ),
                      ],
                    ),
                  ),
                )
              : PdfPreview(
                  build: (_) async => _pdfBytes!,
                  initialPageFormat: PdfPageFormat.a4,
                  allowPrinting: false,
                  allowSharing: false,
                  canChangePageFormat: false,
                  canChangeOrientation: false,
                  canDebug: false,
                  pdfFileName: fileName,
                  actionBarTheme: const PdfActionBarTheme(
                    backgroundColor: AppColors.primaryGold,
                    iconColor: Colors.white,
                  ),
                  actions: [
                    PdfPrintAction(
                      icon: SvgPicture.asset(
                        'assets/icons/print.svg',
                        width: 20,
                        height: 20,
                        colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
                      ),
                      jobName: fileName,
                    ),
                    PdfShareAction(
                      icon: SvgPicture.asset(
                        'assets/icons/share.svg',
                        width: 20,
                        height: 20,
                        colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
                      ),
                      filename: fileName,
                    ),
                  ],
                ),
    );
  }
}
