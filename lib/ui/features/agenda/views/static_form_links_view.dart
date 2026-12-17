import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:intl/intl.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:dekorin_apps/config/theme/app_colors.dart';
import 'package:dekorin_apps/config/theme/app_typography.dart';
import 'package:dekorin_apps/data/services/agenda_service.dart';
import 'package:dekorin_apps/data/services/form_config_service.dart';
import 'package:dekorin_apps/domain/models/agenda.dart';
import 'package:dekorin_apps/domain/models/company_profile.dart';
import 'package:dekorin_apps/domain/models/form_config.dart';
import 'package:dekorin_apps/ui/core/widgets/loading_overlay_dialog.dart';
import 'package:dekorin_apps/ui/features/agenda/view_models/agenda_view_model.dart';
import 'package:dekorin_apps/ui/features/profile/views/form_config_view.dart';

class StaticFormLinksView extends ConsumerStatefulWidget {
  const StaticFormLinksView({super.key, this.initialTabIndex = 0});

  final int initialTabIndex;

  @override
  ConsumerState<StaticFormLinksView> createState() => _StaticFormLinksViewState();
}

class _StaticFormLinksViewState extends ConsumerState<StaticFormLinksView>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  bool _isLoadingLinks = true;
  bool _isLoadingOrders = true;
  bool _isSavingSetting = false;
  String? _linksError;
  String? _ordersError;

  StaticFormLinksResponse? _linksResponse;
  String _selectedBrandId = '';
  String _selectedEventType = FormTemplateSummary.builtInDefaults.first.eventType;
  List<FormTemplateSummary> _templates = FormTemplateSummary.builtInDefaults;
  List<AgendaItem> _incomingOrders = [];

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 1),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAll();
    });
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _loadAll() async {
    await Future.wait([
      _loadStaticLinks(),
      _loadIncomingOrders(),
    ]);
  }

  Future<void> _loadStaticLinks() async {
    setState(() {
      _isLoadingLinks = true;
      _linksError = null;
    });
    try {
      final res = await ref.read(agendaServiceProvider).getStaticFormLinks();
      if (!mounted) return;
      final brandIds = res.brands.map((b) => b.brandId).toSet();
      final effectiveBrand = brandIds.contains(_selectedBrandId) ? _selectedBrandId : '';
      setState(() {
        _linksResponse = res;
        _selectedBrandId = effectiveBrand;
        _isLoadingLinks = false;
      });
      await _loadTemplates();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _linksError = e.toString();
        _isLoadingLinks = false;
      });
    }
  }

  Future<void> _loadTemplates() async {
    final list = await ref
        .read(formConfigServiceProvider)
        .getFormTemplates(brandId: _selectedBrandId);
    if (!mounted) return;
    setState(() {
      _templates = list.isNotEmpty ? list : FormTemplateSummary.builtInDefaults;
      if (!_templates.any((t) => t.eventType == _selectedEventType)) {
        _selectedEventType = _templates.first.eventType;
      }
    });
  }

  Future<void> _loadIncomingOrders() async {
    setState(() {
      _isLoadingOrders = true;
      _ordersError = null;
    });
    try {
      final list = await ref.read(agendaServiceProvider).getIncomingOrders();
      if (!mounted) return;
      setState(() {
        _incomingOrders = list;
        _isLoadingOrders = false;
      });
      ref.invalidate(incomingOrdersCountProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ordersError = e.toString();
        _isLoadingOrders = false;
      });
    }
  }

  StaticFormLinkItem? get _activeLinkItem {
    final res = _linksResponse;
    if (res == null) return null;
    if (_selectedBrandId.isEmpty) return res.company;
    return res.brands.firstWhere(
      (b) => b.brandId == _selectedBrandId,
      orElse: () => res.company,
    );
  }

  String _buildActiveUrl() {
    final res = _linksResponse;
    final item = _activeLinkItem;
    if (res == null || item == null) return '';
    final base = item.url.isNotEmpty
        ? item.url
        : '${res.baseUrl}/order/${item.formSlug}';
    if (_selectedEventType.isNotEmpty) {
      return '$base/${Uri.encodeComponent(_selectedEventType)}';
    }
    return base;
  }

  void _showSnack(String message, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          message,
          style: AppTypography.bodySmall.copyWith(color: Colors.white),
        ),
        backgroundColor: isError ? AppColors.errorRed : AppColors.primaryGold,
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _copyLink(String url) async {
    if (url.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: url));
    _showSnack('Link form static berhasil disalin!');
  }

  Future<void> _shareToWhatsApp(String url, String brandName) async {
    if (url.isEmpty) return;
    final msg =
        'Halo Kak, silakan isi data acara Anda melalui tautan pemesanan resmi $brandName berikut ya:\n\n$url\n\nTerima kasih!';
    final waUri = Uri.parse('https://wa.me/?text=${Uri.encodeComponent(msg)}');
    if (await canLaunchUrl(waUri)) {
      await launchUrl(waUri, mode: LaunchMode.externalApplication);
    } else {
      await _copyLink(url);
    }
  }

  Future<void> _openPreview(String url) async {
    if (url.isEmpty) return;
    final uri = Uri.tryParse(url);
    if (uri != null && await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } else {
      _showSnack('Tidak dapat membuka tautan preview.', isError: true);
    }
  }

  Future<void> _toggleStaticFormEnabled(bool enabled) async {
    final item = _activeLinkItem;
    if (item == null || _isSavingSetting) return;

    setState(() => _isSavingSetting = true);
    try {
      final updated = await ref.read(agendaServiceProvider).updateStaticFormSettings(
            brandId: item.brandId,
            formSlug: item.formSlug,
            enabled: enabled,
          );
      if (!mounted) return;
      _applyUpdatedLinkItem(updated);
      _showSnack(
        enabled
            ? 'Form static diaktifkan kembali.'
            : 'Form static ditutup sementara.',
      );
    } catch (e) {
      _showSnack('Gagal memperbarui status form: $e', isError: true);
    } finally {
      if (mounted) setState(() => _isSavingSetting = false);
    }
  }

  void _applyUpdatedLinkItem(StaticFormLinkItem updated) {
    final current = _linksResponse;
    if (current == null) return;
    if (updated.brandId.isEmpty) {
      setState(() {
        _linksResponse = StaticFormLinksResponse(
          baseUrl: current.baseUrl,
          company: updated,
          brands: current.brands,
          incomingCount: current.incomingCount,
        );
      });
    } else {
      final updatedBrands = current.brands
          .map((b) => b.brandId == updated.brandId ? updated : b)
          .toList();
      setState(() {
        _linksResponse = StaticFormLinksResponse(
          baseUrl: current.baseUrl,
          company: current.company,
          brands: updatedBrands,
          incomingCount: current.incomingCount,
        );
      });
    }
  }

  Future<void> _showEditSlugDialog() async {
    final item = _activeLinkItem;
    if (item == null) return;
    final controller = TextEditingController(text: item.formSlug);
    String? dialogError;
    bool isSubmitting = false;

    await showDialog<void>(
      context: context,
      builder: (dialogCtx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) {
            return AlertDialog(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              title: Text(
                'Ubah Slug Link Static',
                style: AppTypography.titleMedium.copyWith(fontWeight: FontWeight.bold),
              ),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Slug digunakan sebagai alamat permanen formulir untuk ${item.name}. Gunakan huruf kecil, angka, atau tanda hubung (-).',
                    style: AppTypography.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: controller,
                    style: AppTypography.bodyMedium,
                    decoration: InputDecoration(
                      labelText: 'Slug URL',
                      labelStyle: AppTypography.labelMedium.copyWith(color: AppColors.textLight),
                      prefixText: '/order/',
                      prefixStyle: AppTypography.bodyMedium.copyWith(
                        color: AppColors.secondaryGold,
                        fontWeight: FontWeight.w600,
                      ),
                      hintText: 'contoh: studio-dekor-ku',
                      hintStyle: AppTypography.bodySmall,
                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                        borderSide: const BorderSide(color: AppColors.primaryGold, width: 1.5),
                      ),
                    ),
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      dialogError!,
                      style: AppTypography.caption.copyWith(color: AppColors.errorRed),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: isSubmitting ? null : () => Navigator.pop(dialogCtx),
                  child: Text(
                    'Batal',
                    style: AppTypography.labelLarge.copyWith(color: AppColors.textLight),
                  ),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primaryGold,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                  onPressed: isSubmitting
                      ? null
                      : () async {
                          final rawSlug = controller.text.trim();
                          if (rawSlug.length < 3) {
                            setDialogState(() {
                              dialogError = 'Slug minimal 3 karakter.';
                            });
                            return;
                          }
                          setDialogState(() {
                            isSubmitting = true;
                            dialogError = null;
                          });
                          try {
                            final updated = await ref
                                .read(agendaServiceProvider)
                                .updateStaticFormSettings(
                                  brandId: item.brandId,
                                  formSlug: rawSlug,
                                  enabled: item.staticFormEnabled,
                                );
                            if (!mounted) return;
                            _applyUpdatedLinkItem(updated);
                            if (dialogCtx.mounted) Navigator.pop(dialogCtx);
                            _showSnack('Slug link static berhasil diperbarui!');
                          } catch (e) {
                            setDialogState(() {
                              isSubmitting = false;
                              dialogError = e.toString().replaceFirst('Exception: ', '');
                            });
                          }
                        },
                  child: isSubmitting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                        )
                      : Text('Simpan', style: AppTypography.button),
                ),
              ],
            );
          },
        );
      },
    );
    controller.dispose();
  }

  Future<void> _approveOrder(AgendaItem order) async {
    final confirmed = await DekorinConfirmActionDialog.show(
      context,
      title: 'Terima ke Agenda Aktif?',
      message:
          'Pesanan atas nama "${order.clientName}" akan dipindahkan ke daftar Agenda aktif dan jadwal produksi.',
      confirmLabel: 'Terima Pesanan',
      confirmColor: AppColors.successGreen,
      onConfirm: () async {
        await ref.read(agendaServiceProvider).approveIncomingOrder(order.id);
      },
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _incomingOrders.removeWhere((x) => x.id == order.id);
    });
    ref.invalidate(incomingOrdersCountProvider);
    ref.read(agendaViewModelProvider.notifier).refresh();
    _showSnack('Pesanan ${order.clientName} berhasil diterima ke Agenda!');
  }

  Future<void> _rejectOrder(AgendaItem order) async {
    final confirmed = await DekorinConfirmActionDialog.show(
      context,
      title: 'Tolak & Hapus Pesanan?',
      message:
          'Data pesanan masuk dari "${order.clientName}" akan dihapus permanen. Lanjutkan?',
      confirmLabel: 'Hapus',
      confirmColor: AppColors.errorRed,
      onConfirm: () async {
        await ref.read(agendaServiceProvider).deleteAgenda(order.id);
      },
    );
    if (!confirmed || !mounted) return;
    setState(() {
      _incomingOrders.removeWhere((x) => x.id == order.id);
    });
    ref.invalidate(incomingOrdersCountProvider);
    _showSnack('Pesanan masuk telah dihapus.');
  }

  Future<void> _chatClientWhatsApp(AgendaItem order) async {
    final raw = order.clientPhone.replaceAll(RegExp(r'[^0-9]'), '');
    if (raw.isEmpty) {
      _showSnack('Nomor WhatsApp client tidak tersedia.', isError: true);
      return;
    }
    final normalized = raw.startsWith('0') ? '62${raw.substring(1)}' : raw;
    final msg =
        'Halo Kak ${order.clientName}, kami dari admin sudah menerima detail pesanan Anda. Berikut konfirmasi jadwal dan rinciannya ya.';
    final uri = Uri.parse('https://wa.me/$normalized?text=${Uri.encodeComponent(msg)}');
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  String _formatRupiah(double val) {
    final formatter = NumberFormat.currency(
      locale: 'id_ID',
      symbol: 'Rp ',
      decimalDigits: 0,
    );
    return formatter.format(val);
  }

  double _computeEstimatedTotal(AgendaItem item) {
    final decorSubtotal = item.packagePrice +
        item.modelAdditionalPrice +
        (item.clientForm?.addonsPrice ?? 0.0);
    final discount = AgendaItem.calculateDiscountAmount(
      decorSubtotal: decorSubtotal,
      discountType: item.discountType,
      discountValue: item.discountValue,
    );
    final net = (decorSubtotal - discount).clamp(0.0, double.infinity);
    return net + item.transportFee;
  }

  void _openOrderDetailSheet(AgendaItem order) {
    final estTotal = _computeEstimatedTotal(order);
    final customAnswers = order.clientForm?.customAnswers ?? const <CustomFormAnswer>[];
    final refPhoto = order.clientForm?.referencePhotoUrl ?? '';
    final dateText = DateFormat('EEEE, dd MMM yyyy • HH:mm', 'id_ID').format(order.eventDateTime);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetCtx) {
        return Container(
          height: MediaQuery.of(sheetCtx).size.height * 0.82,
          decoration: const BoxDecoration(
            color: AppColors.surfaceLight,
            borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
          ),
          child: Column(
            children: [
              const SizedBox(height: 10),
              Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: AppColors.borderLight,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            order.clientName.isNotEmpty ? order.clientName : 'Calon Klien',
                            style: AppTypography.titleLarge.copyWith(fontWeight: FontWeight.bold),
                          ),
                          if (order.clientPhone.isNotEmpty)
                            Text(order.clientPhone, style: AppTypography.bodySmall),
                        ],
                      ),
                    ),
                    if (order.clientPhone.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => _chatClientWhatsApp(order),
                        style: OutlinedButton.styleFrom(
                          side: const BorderSide(color: AppColors.successGreen),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                        icon: SvgPicture.asset(
                          'assets/icons/wa.svg',
                          width: 16,
                          height: 16,
                        ),
                        label: Text(
                          'Chat WA',
                          style: AppTypography.labelMedium.copyWith(
                            color: AppColors.successGreen,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const Divider(height: 1, color: AppColors.dividerColor),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    _detailRow('Jadwal Acara', dateText),
                    if (order.displayEventLabel.isNotEmpty)
                      _detailRow('Jenis Acara', order.displayEventLabel),
                    if (order.brandName.isNotEmpty)
                      _detailRow('Sub-Brand', order.brandName),
                    if (order.backdropTitle.isNotEmpty)
                      _detailRow('Judul / Nama Acara', order.backdropTitle),
                    if (order.displayAddress.isNotEmpty)
                      _detailRow('Lokasi / Alamat', order.displayAddress),
                    if (order.mapsUrl.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: InkWell(
                          onTap: () => _openPreview(order.mapsUrl),
                          child: Row(
                            children: [
                              Image.asset(
                                'assets/icons/google-maps-icon.webp',
                                width: 20,
                                height: 20,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  'Buka Titik Google Maps',
                                  style: AppTypography.labelMedium.copyWith(
                                    color: AppColors.infoBlue,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (order.packageName.isNotEmpty && order.packageName != 'Belum Dipilih')
                      _detailRow(
                        'Paket Dipilih',
                        '${order.packageName} (${_formatRupiah(order.packagePrice)})',
                      ),
                    if (order.modelName.isNotEmpty)
                      _detailRow(
                        'Model Dekorasi',
                        order.modelAdditionalPrice > 0
                            ? '${order.modelName} (+${_formatRupiah(order.modelAdditionalPrice)})'
                            : order.modelName,
                      ),
                    if ((order.clientForm?.selectedAddons ?? '').isNotEmpty)
                      _detailRow('Add-on Tambahan', order.clientForm!.selectedAddons),
                    if (estTotal > 0)
                      _detailRow('Estimasi Total', _formatRupiah(estTotal)),
                    if (order.notes.isNotEmpty)
                      _detailRow('Catatan Client', order.notes),
                    if (customAnswers.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text(
                        'Detail Isian Formulir',
                        style: AppTypography.titleSmall.copyWith(color: AppColors.secondaryGold),
                      ),
                      const SizedBox(height: 8),
                      ...customAnswers
                          .where((a) =>
                              a.key != 'client_name' &&
                              a.key != 'client_phone' &&
                              a.key != 'event_date_time' &&
                              a.key != 'event_address' &&
                              a.key != 'maps_url' &&
                              a.key != 'package_id' &&
                              a.key != 'model_id' &&
                              a.key != 'addons' &&
                              a.key != 'notes' &&
                              a.key != 'reference_photo_url')
                          .map((a) => _detailRow(a.label, a.value)),
                    ],
                    if (refPhoto.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Text('Foto Referensi', style: AppTypography.labelMedium),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          refPhoto,
                          height: 180,
                          width: double.infinity,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Text(
                            refPhoto,
                            style: AppTypography.caption,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: EdgeInsets.fromLTRB(
                  20,
                  12,
                  20,
                  16 + MediaQuery.of(sheetCtx).padding.bottom,
                ),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: AppColors.dividerColor)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _rejectOrder(order);
                        },
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          side: const BorderSide(color: AppColors.errorRed),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
                          'Hapus',
                          style: AppTypography.labelLarge.copyWith(color: AppColors.errorRed),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: ElevatedButton(
                        onPressed: () {
                          Navigator.pop(sheetCtx);
                          _approveOrder(order);
                        },
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 13),
                          backgroundColor: AppColors.primaryGold,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                        child: Text('Terima ke Agenda', style: AppTypography.button),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _detailRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: AppTypography.caption),
          const SizedBox(height: 2),
          Text(value, style: AppTypography.bodyMedium),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final incomingCount = _incomingOrders.length;

    return Scaffold(
      backgroundColor: AppColors.backgroundLight,
      appBar: AppBar(
        title: Text(
          'Link Form Static',
          style: AppTypography.titleLarge.copyWith(fontWeight: FontWeight.bold),
        ),
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.primaryGold,
          labelColor: AppColors.secondaryGold,
          unselectedLabelColor: AppColors.textLight,
          labelStyle: AppTypography.labelLarge,
          unselectedLabelStyle: AppTypography.labelMedium,
          tabs: [
            const Tab(text: 'Link Static'),
            Tab(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Pesanan Masuk'),
                  if (incomingCount > 0) ...[
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppColors.errorRed,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$incomingCount',
                        style: AppTypography.caption.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.bold,
                          fontSize: 10,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          _buildStaticLinkTab(),
          _buildIncomingOrdersTab(),
        ],
      ),
    );
  }

  Widget _buildStaticLinkTab() {
    if (_isLoadingLinks) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primaryGold));
    }
    if (_linksError != null || _linksResponse == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Gagal memuat link form static.',
                style: AppTypography.titleSmall,
              ),
              const SizedBox(height: 6),
              Text(
                _linksError ?? '',
                textAlign: TextAlign.center,
                style: AppTypography.bodySmall,
              ),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadStaticLinks,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryGold,
                  foregroundColor: Colors.white,
                ),
                child: Text('Coba Lagi', style: AppTypography.button),
              ),
            ],
          ),
        ),
      );
    }

    final res = _linksResponse!;
    final activeItem = _activeLinkItem!;
    final fullUrl = _buildActiveUrl();

    return RefreshIndicator(
      color: AppColors.primaryGold,
      onRefresh: _loadStaticLinks,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Info Banner
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.goldLight,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.35)),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SvgPicture.asset(
                  'assets/icons/share.svg',
                  width: 20,
                  height: 20,
                  colorFilter: const ColorFilter.mode(AppColors.secondaryGold, BlendMode.srcIn),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Link ini permanen & tidak berubah-ubah. Cocok dipasang di Bio Instagram atau balasan otomatis WhatsApp. Pesanan yang dikirim client akan masuk ke tab "Pesanan Masuk" untuk Anda konfirmasi terlebih dahulu.',
                    style: AppTypography.bodySmall.copyWith(color: AppColors.textDark, height: 1.45),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Pilihan Brand (jika punya sub-brand)
          if (res.brands.isNotEmpty) ...[
            Text('Pilih Identitas Usaha / Sub-Brand', style: AppTypography.titleSmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                _buildSelectorChip(
                  label: '${res.company.name} (Utama)',
                  selected: _selectedBrandId.isEmpty,
                  onTap: () {
                    setState(() => _selectedBrandId = '');
                    _loadTemplates();
                  },
                ),
                ...res.brands.map(
                  (b) => _buildSelectorChip(
                    label: b.name,
                    selected: _selectedBrandId == b.brandId,
                    onTap: () {
                      setState(() => _selectedBrandId = b.brandId);
                      _loadTemplates();
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
          ],

          // Pilihan Template Jenis Acara
          Text('Target Template Jenis Acara', style: AppTypography.titleSmall),
          const SizedBox(height: 4),
          Text(
            'Pilih jenis acara untuk menghasilkan tautan formulir langsung dengan daftar paket yang sesuai.',
            style: AppTypography.caption,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _templates.map((t) {
              return _buildSelectorChip(
                label: t.eventLabel,
                selected: _selectedEventType == t.eventType,
                onTap: () => setState(() => _selectedEventType = t.eventType),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),

          // Card Link Utama
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppColors.borderLight),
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
                          Text(activeItem.name, style: AppTypography.titleMedium),
                          const SizedBox(height: 2),
                          Text(
                            activeItem.staticFormEnabled
                                ? 'Status: Aktif menerima pesanan'
                                : 'Status: Nonaktif (Tutup sementara)',
                            style: AppTypography.caption.copyWith(
                              color: activeItem.staticFormEnabled
                                  ? AppColors.successGreen
                                  : AppColors.errorRed,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: activeItem.staticFormEnabled,
                      activeThumbColor: Colors.white,
                      activeTrackColor: AppColors.primaryGold,
                      onChanged: _isSavingSetting ? null : _toggleStaticFormEnabled,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.backgroundLight,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: AppColors.primaryGold.withValues(alpha: 0.3)),
                  ),
                  child: SelectableText(
                    fullUrl,
                    style: AppTypography.bodyMedium.copyWith(
                      fontWeight: FontWeight.w600,
                      color: AppColors.secondaryGold,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: _showEditSlugDialog,
                    icon: SvgPicture.asset(
                      'assets/icons/edit.svg',
                      width: 15,
                      height: 15,
                      colorFilter: const ColorFilter.mode(AppColors.secondaryGold, BlendMode.srcIn),
                    ),
                    label: Text(
                      'Ubah Slug (${activeItem.formSlug})',
                      style: AppTypography.labelMedium.copyWith(
                        color: AppColors.secondaryGold,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                const Divider(height: 20, color: AppColors.dividerColor),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _copyLink(fullUrl),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          side: const BorderSide(color: AppColors.primaryGold),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        icon: SvgPicture.asset(
                          'assets/icons/copy-alt.svg',
                          width: 16,
                          height: 16,
                          colorFilter: const ColorFilter.mode(
                            AppColors.secondaryGold,
                            BlendMode.srcIn,
                          ),
                        ),
                        label: Text(
                          'Salin Link',
                          style: AppTypography.labelMedium.copyWith(
                            color: AppColors.secondaryGold,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: ElevatedButton.icon(
                        onPressed: () => _shareToWhatsApp(fullUrl, activeItem.name),
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          backgroundColor: AppColors.successGreen,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          elevation: 0,
                        ),
                        icon: SvgPicture.asset(
                          'assets/icons/wa.svg',
                          width: 16,
                          height: 16,
                          colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcIn),
                        ),
                        label: Text('Bagikan WA', style: AppTypography.button),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: () => _openPreview(fullUrl),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      side: const BorderSide(color: AppColors.borderLight),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    icon: SvgPicture.asset(
                      'assets/icons/share.svg',
                      width: 15,
                      height: 15,
                      colorFilter: const ColorFilter.mode(AppColors.textDark, BlendMode.srcIn),
                    ),
                    label: Text(
                      'Buka Preview Form di Browser',
                      style: AppTypography.labelMedium.copyWith(fontWeight: FontWeight.w600),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          // Shortcut ke Pengaturan Form Link Client
          InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const FormConfigView()),
              ).then((_) => _loadTemplates());
            },
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.borderLight),
              ),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppColors.goldLight,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: SvgPicture.asset(
                      'assets/icons/edit.svg',
                      width: 18,
                      height: 18,
                      colorFilter: const ColorFilter.mode(AppColors.secondaryGold, BlendMode.srcIn),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Atur Daftar Pertanyaan Form', style: AppTypography.titleSmall),
                        const SizedBox(height: 2),
                        Text(
                          'Kustomisasi kolom wajib, jenis acara, dan tampilan harga',
                          style: AppTypography.caption,
                        ),
                      ],
                    ),
                  ),
                  Text('Atur >', style: AppTypography.labelMedium.copyWith(color: AppColors.secondaryGold)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectorChip({
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? AppColors.primaryGold : Colors.white,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: selected ? AppColors.primaryGold : AppColors.borderLight,
          ),
        ),
        child: Text(
          label,
          style: AppTypography.labelMedium.copyWith(
            color: selected ? Colors.white : AppColors.textDark,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          ),
        ),
      ),
    );
  }

  Widget _buildIncomingOrdersTab() {
    if (_isLoadingOrders) {
      return const Center(child: CircularProgressIndicator(color: AppColors.primaryGold));
    }
    if (_ordersError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Gagal memuat pesanan masuk.', style: AppTypography.titleSmall),
              const SizedBox(height: 6),
              Text(_ordersError!, textAlign: TextAlign.center, style: AppTypography.bodySmall),
              const SizedBox(height: 16),
              ElevatedButton(
                onPressed: _loadIncomingOrders,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.primaryGold,
                  foregroundColor: Colors.white,
                ),
                child: Text('Coba Lagi', style: AppTypography.button),
              ),
            ],
          ),
        ),
      );
    }

    if (_incomingOrders.isEmpty) {
      return RefreshIndicator(
        color: AppColors.primaryGold,
        onRefresh: _loadIncomingOrders,
        child: ListView(
          padding: const EdgeInsets.all(32),
          children: [
            const SizedBox(height: 60),
            Center(
              child: Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: AppColors.goldLight,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: SvgPicture.asset(
                  'assets/icons/calendar.svg',
                  width: 34,
                  height: 34,
                  colorFilter: const ColorFilter.mode(AppColors.secondaryGold, BlendMode.srcIn),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              'Belum Ada Pesanan Masuk',
              textAlign: TextAlign.center,
              style: AppTypography.titleMedium,
            ),
            const SizedBox(height: 6),
            Text(
              'Bagikan Link Form Static Anda kepada calon client. Setiap form yang dikirim client akan muncul di sini untuk Anda konfirmasi.',
              textAlign: TextAlign.center,
              style: AppTypography.bodySmall,
            ),
          ],
        ),
      );
    }

    return RefreshIndicator(
      color: AppColors.primaryGold,
      onRefresh: _loadIncomingOrders,
      child: ListView.separated(
        padding: const EdgeInsets.all(16),
        itemCount: _incomingOrders.length,
        separatorBuilder: (_, _) => const SizedBox(height: 12),
        itemBuilder: (context, index) {
          final order = _incomingOrders[index];
          final dateStr = DateFormat('dd MMM yyyy, HH:mm', 'id_ID').format(order.eventDateTime);
          final estTotal = _computeEstimatedTotal(order);

          return InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () => _openOrderDetailSheet(order),
            child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppColors.borderLight),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              order.clientName.isNotEmpty ? order.clientName : 'Calon Klien',
                              style: AppTypography.titleMedium.copyWith(fontWeight: FontWeight.bold),
                            ),
                            if (order.clientPhone.isNotEmpty)
                              Text(order.clientPhone, style: AppTypography.bodySmall),
                          ],
                        ),
                      ),
                      if (order.clientPhone.isNotEmpty)
                        IconButton(
                          tooltip: 'Chat WhatsApp',
                          onPressed: () => _chatClientWhatsApp(order),
                          icon: SvgPicture.asset('assets/icons/wa.svg', width: 20, height: 20),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      if (order.displayEventLabel.isNotEmpty)
                        _badgeChip(order.displayEventLabel, AppColors.goldLight, AppColors.secondaryGold),
                      if (order.brandName.isNotEmpty)
                        _badgeChip(order.brandName, AppColors.backgroundLight, AppColors.textDark),
                      _badgeChip('Menunggu Konfirmasi', const Color(0xFFFFF4E5), AppColors.warningAmber),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      SvgPicture.asset(
                        'assets/icons/calendar.svg',
                        width: 14,
                        height: 14,
                        colorFilter: const ColorFilter.mode(AppColors.textLight, BlendMode.srcIn),
                      ),
                      const SizedBox(width: 6),
                      Expanded(child: Text(dateStr, style: AppTypography.bodySmall)),
                    ],
                  ),
                  if (order.packageName.isNotEmpty && order.packageName != 'Belum Dipilih' ||
                      order.modelName.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      order.modelName.isNotEmpty && order.packageName.isNotEmpty
                          ? '${order.packageName} • ${order.modelName}'
                          : (order.packageName.isNotEmpty ? order.packageName : order.modelName),
                      style: AppTypography.bodyMedium.copyWith(fontWeight: FontWeight.w500),
                    ),
                  ],
                  if (estTotal > 0) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Estimasi: ${_formatRupiah(estTotal)}',
                      style: AppTypography.labelLarge.copyWith(color: AppColors.secondaryGold),
                    ),
                  ],
                  if (order.displayAddress.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(
                      order.displayAddress,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: AppTypography.caption,
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          onPressed: () => _rejectOrder(order),
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            side: const BorderSide(color: AppColors.errorRed),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                          ),
                          child: Text(
                            'Hapus',
                            style: AppTypography.labelMedium.copyWith(
                              color: AppColors.errorRed,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        flex: 2,
                        child: ElevatedButton(
                          onPressed: () => _approveOrder(order),
                          style: ElevatedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            backgroundColor: AppColors.primaryGold,
                            foregroundColor: Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                            elevation: 0,
                          ),
                          child: Text('Terima ke Agenda', style: AppTypography.button),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _badgeChip(String text, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: AppTypography.caption.copyWith(
          color: fg,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
