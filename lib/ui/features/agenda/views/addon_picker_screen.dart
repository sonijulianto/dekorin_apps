import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:dekorin_apps/config/theme/app_theme.dart';
import 'package:dekorin_apps/data/services/master_service.dart';
import 'package:dekorin_apps/domain/models/decoration_addon.dart';
import 'package:dekorin_apps/ui/core/formatters/thousands_separator_input_formatter.dart';

/// Model pembungkus untuk item tambahan beserta jumlah (kuantitas) yang dipesan.
class SelectedAddonItem {
  SelectedAddonItem({required this.addon, this.quantity = 1});

  final DecorationAddon addon;
  int quantity;

  double get totalPrice => addon.price * quantity;
}

/// Screen untuk memilih item tambahan (addon) dengan kuantitas (qty) dan fitur pencarian.
/// Mengembalikan `List<SelectedAddonItem>` ke caller via [Navigator.pop].
class AddonPickerScreen extends ConsumerStatefulWidget {
  const AddonPickerScreen({super.key, required this.initiallySelectedAddons});

  final List<SelectedAddonItem> initiallySelectedAddons;

  @override
  ConsumerState<AddonPickerScreen> createState() => _AddonPickerScreenState();
}

class _AddonPickerScreenState extends ConsumerState<AddonPickerScreen> {
  // Map menyimpan key: addon.id -> SelectedAddonItem
  late final Map<String, SelectedAddonItem> _selectedMap;
  final _searchController = TextEditingController();
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _selectedMap = {
      for (final item in widget.initiallySelectedAddons)
        item.addon.id: SelectedAddonItem(addon: item.addon, quantity: item.quantity),
    };
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _incrementQty(DecorationAddon addon) {
    setState(() {
      if (_selectedMap.containsKey(addon.id)) {
        _selectedMap[addon.id]!.quantity += 1;
      } else {
        _selectedMap[addon.id] = SelectedAddonItem(addon: addon, quantity: 1);
      }
    });
  }

  void _decrementQty(DecorationAddon addon) {
    setState(() {
      if (_selectedMap.containsKey(addon.id)) {
        if (_selectedMap[addon.id]!.quantity > 1) {
          _selectedMap[addon.id]!.quantity -= 1;
        } else {
          _selectedMap.remove(addon.id);
        }
      }
    });
  }

  Future<void> _showAddManualAddonDialog() async {
    final formKey = GlobalKey<FormState>();
    final nameController = TextEditingController();
    final priceController = TextEditingController();
    int qty = 1;
    bool saveToMaster = false;
    bool isSaving = false;

    final result = await showDialog<SelectedAddonItem>(
      context: context,
      barrierDismissible: !isSaving,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: Text(
                'Tambah Item Manual',
                style: AppTypography.titleMedium.copyWith(fontWeight: FontWeight.bold),
              ),
              content: SingleChildScrollView(
                child: Form(
                  key: formKey,
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextFormField(
                        controller: nameController,
                        textCapitalization: TextCapitalization.words,
                        style: AppTypography.bodyMedium,
                        decoration: InputDecoration(
                          labelText: 'Nama Item Tambahan',
                          labelStyle: AppTypography.bodySmall,
                          hintText: 'Mis. Kursi Tiffany, Lighting Tambahan',
                          hintStyle: AppTypography.bodySmall.copyWith(color: AppTheme.textLight),
                          filled: true,
                          fillColor: AppTheme.backgroundLight,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        ),
                        validator: (val) {
                          if (val == null || val.trim().isEmpty) {
                            return 'Nama item wajib diisi';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: priceController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          ThousandsSeparatorInputFormatter(),
                        ],
                        style: AppTypography.bodyMedium,
                        decoration: InputDecoration(
                          labelText: 'Harga Satuan',
                          labelStyle: AppTypography.bodySmall,
                          prefixText: 'Rp ',
                          prefixStyle: AppTypography.bodyMedium.copyWith(fontWeight: FontWeight.w600),
                          hintText: '0',
                          hintStyle: AppTypography.bodySmall.copyWith(color: AppTheme.textLight),
                          filled: true,
                          fillColor: AppTheme.backgroundLight,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                          contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
                        ),
                        validator: (val) {
                          final digits = (val ?? '').replaceAll(RegExp(r'[^0-9]'), '');
                          final parsed = double.tryParse(digits) ?? 0;
                          if (parsed <= 0) {
                            return 'Harga satuan harus lebih dari 0';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 14),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Jumlah (Qty)',
                            style: AppTypography.labelLarge.copyWith(fontWeight: FontWeight.w600),
                          ),
                          Container(
                            height: 36,
                            decoration: BoxDecoration(
                              color: AppTheme.backgroundLight,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.grey.shade300),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                InkWell(
                                  onTap: isSaving || qty <= 1
                                      ? null
                                      : () => setDialogState(() => qty -= 1),
                                  borderRadius: const BorderRadius.horizontal(left: Radius.circular(9)),
                                  child: Container(
                                    width: 36,
                                    height: 36,
                                    alignment: Alignment.center,
                                    child: Icon(
                                      Icons.remove,
                                      size: 16,
                                      color: qty > 1 ? AppTheme.textDark : AppTheme.textLight,
                                    ),
                                  ),
                                ),
                                Container(
                                  constraints: const BoxConstraints(minWidth: 36),
                                  alignment: Alignment.center,
                                  child: Text(
                                    '$qty',
                                    style: AppTypography.labelLarge.copyWith(fontWeight: FontWeight.bold),
                                  ),
                                ),
                                InkWell(
                                  onTap: isSaving ? null : () => setDialogState(() => qty += 1),
                                  borderRadius: const BorderRadius.horizontal(right: Radius.circular(9)),
                                  child: Container(
                                    width: 36,
                                    height: 36,
                                    alignment: Alignment.center,
                                    child: const Icon(Icons.add, size: 16, color: AppTheme.primaryGold),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      CheckboxListTile(
                        value: saveToMaster,
                        onChanged: isSaving
                            ? null
                            : (val) => setDialogState(() => saveToMaster = val ?? false),
                        activeColor: AppTheme.primaryGold,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        dense: true,
                        title: Text(
                          'Simpan juga ke katalog master',
                          style: AppTypography.bodySmall.copyWith(
                            color: AppTheme.textDark,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.of(dialogContext).pop(),
                  child: Text(
                    'Batal',
                    style: AppTypography.labelLarge.copyWith(color: AppTheme.textLight),
                  ),
                ),
                ElevatedButton(
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (!(formKey.currentState?.validate() ?? false)) return;
                          final name = nameController.text.trim();
                          final digits = priceController.text.replaceAll(RegExp(r'[^0-9]'), '');
                          final price = double.tryParse(digits) ?? 0.0;

                          if (!saveToMaster) {
                            final manualAddon = DecorationAddon(
                              id: 'manual_${DateTime.now().microsecondsSinceEpoch}',
                              name: name,
                              price: price,
                            );
                            Navigator.of(dialogContext).pop(
                              SelectedAddonItem(addon: manualAddon, quantity: qty),
                            );
                            return;
                          }

                          setDialogState(() => isSaving = true);
                          try {
                            final created = await ref.read(masterServiceProvider).createAddon(
                                  name: name,
                                  price: price,
                                );
                            ref.invalidate(addonsProvider);
                            if (dialogContext.mounted) {
                              Navigator.of(dialogContext).pop(
                                SelectedAddonItem(addon: created, quantity: qty),
                              );
                            }
                          } catch (e) {
                            if (dialogContext.mounted) {
                              setDialogState(() => isSaving = false);
                              ScaffoldMessenger.of(dialogContext).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    'Gagal menyimpan ke katalog master: $e',
                                    style: AppTypography.bodySmall.copyWith(color: Colors.white),
                                  ),
                                  backgroundColor: AppTheme.errorRed,
                                ),
                              );
                            }
                          }
                        },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGold,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                        )
                      : Text('Tambahkan', style: AppTypography.button.copyWith(fontSize: 13)),
                ),
              ],
            );
          },
        );
      },
    );

    nameController.dispose();
    priceController.dispose();

    if (result != null && mounted) {
      setState(() {
        _selectedMap[result.addon.id] = result;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final addonsAsync = ref.watch(addonsProvider);
    final currencyFormatter = NumberFormat.currency(locale: 'id_ID', symbol: 'Rp ', decimalDigits: 0);

    final totalSelectedPrice = _selectedMap.values.fold<double>(0.0, (sum, item) => sum + item.totalPrice);

    final totalItemsCount = _selectedMap.values.fold<int>(0, (sum, item) => sum + item.quantity);

    return Scaffold(
      backgroundColor: AppTheme.backgroundLight,
      appBar: AppBar(
        backgroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_ios_new_rounded, color: AppTheme.textDark),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(
          'Pilih Item Tambahan',
          style: AppTypography.titleLarge.copyWith(color: AppTheme.textDark, fontWeight: FontWeight.bold, fontSize: 18),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: TextButton.icon(
              onPressed: _showAddManualAddonDialog,
              icon: const Icon(Icons.add, size: 18, color: AppTheme.primaryGold),
              label: Text(
                'Manual',
                style: AppTypography.labelLarge.copyWith(
                  color: AppTheme.primaryGold,
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
              ),
              style: TextButton.styleFrom(
                backgroundColor: AppTheme.primaryGold.withValues(alpha: 0.1),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Container(color: Colors.grey.shade100, height: 1),
        ),
      ),
      body: Column(
        children: [
          // ── Search Field Bar ──
          Container(
            color: Colors.white,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: TextField(
              controller: _searchController,
              onChanged: (val) {
                setState(() {
                  _searchQuery = val.trim().toLowerCase();
                });
              },
              decoration: InputDecoration(
                hintText: 'Cari nama item addon...',
                hintStyle: AppTypography.bodyMedium.copyWith(fontSize: 13, color: AppTheme.textLight),
                prefixIcon: const Icon(Icons.search, size: 20, color: AppTheme.textLight),
                suffixIcon: _searchQuery.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18, color: AppTheme.textLight),
                        onPressed: () {
                          _searchController.clear();
                          setState(() {
                            _searchQuery = '';
                          });
                        },
                      )
                    : null,
                contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                filled: true,
                fillColor: AppTheme.backgroundLight,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: Colors.grey.shade200),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: const BorderSide(color: AppTheme.primaryGold, width: 1.5),
                ),
              ),
            ),
          ),

          // ── Grid & Content Area ──
          Expanded(
            child: addonsAsync.when(
              loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.primaryGold)),
              error: (e, _) => Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.error_outline, size: 48, color: AppTheme.errorRed),
                      const SizedBox(height: 12),
                      Text(
                        'Gagal memuat item addon: $e',
                        textAlign: TextAlign.center,
                        style: AppTypography.bodyMedium.copyWith(color: AppTheme.textLight),
                      ),
                      const SizedBox(height: 16),
                      ElevatedButton(
                        onPressed: () => ref.refresh(addonsProvider),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.primaryGold,
                          minimumSize: const Size(0, 44),
                        ),
                        child: Text('Coba Lagi', style: AppTypography.button),
                      ),
                    ],
                  ),
                ),
              ),
              data: (addons) {
                final masterIds = addons.map((a) => a.id).toSet();
                final manualAddons = _selectedMap.values
                    .where((sel) => !masterIds.contains(sel.addon.id))
                    .map((sel) => sel.addon)
                    .toList();

                if (addons.isEmpty && manualAddons.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(20),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryGold.withValues(alpha: 0.1),
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(Icons.extension_off_outlined, size: 56, color: AppTheme.primaryGold),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Belum Ada Item Tambahan',
                            style: AppTypography.titleMedium.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textDark,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Belum ada katalog item tambahan. Ketuk tombol "+ Manual" di kanan atas untuk menambah item secara manual.',
                            textAlign: TextAlign.center,
                            style: AppTypography.bodyMedium.copyWith(fontSize: 13, color: AppTheme.textLight),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                // Filter berdasarkan query pencarian
                final filteredMasterAddons = _searchQuery.isEmpty
                    ? addons
                    : addons.where((item) {
                        return item.name.toLowerCase().contains(_searchQuery) ||
                            item.description.toLowerCase().contains(_searchQuery);
                      }).toList();

                final filteredManualAddons = _searchQuery.isEmpty
                    ? manualAddons
                    : manualAddons.where((item) {
                        return item.name.toLowerCase().contains(_searchQuery);
                      }).toList();

                final combinedAddons = [...filteredMasterAddons, ...filteredManualAddons];

                if (combinedAddons.isEmpty) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.search_off_rounded, size: 56, color: AppTheme.textLight),
                          const SizedBox(height: 14),
                          Text(
                            'Tidak Ditemukan',
                            style: AppTypography.titleMedium.copyWith(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textDark,
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Tidak ada item tambahan yang sesuai kata kunci "$_searchQuery"',
                            textAlign: TextAlign.center,
                            style: AppTypography.bodyMedium.copyWith(fontSize: 13, color: AppTheme.textLight),
                          ),
                        ],
                      ),
                    ),
                  );
                }

                return GridView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    childAspectRatio: 0.65,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                  ),
                  itemCount: combinedAddons.length,
                  itemBuilder: (context, index) {
                    final addon = combinedAddons[index];
                    final currentSelected = _selectedMap[addon.id];
                    final qty = currentSelected?.quantity ?? 0;
                    final isManual = !masterIds.contains(addon.id);

                    return _AddonCardWithQty(
                      addon: addon,
                      quantity: qty,
                      isManual: isManual,
                      currencyFormatter: currencyFormatter,
                      onAdd: () => _incrementQty(addon),
                      onRemove: () => _decrementQty(addon),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Colors.white,
          boxShadow: [
            BoxShadow(color: Colors.black.withValues(alpha: 0.06), blurRadius: 10, offset: const Offset(0, -3)),
          ],
        ),
        child: SafeArea(
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_selectedMap.length} Jenis ($totalItemsCount Item)',
                      style: AppTypography.titleSmall.copyWith(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textDark,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      currencyFormatter.format(totalSelectedPrice),
                      style: AppTypography.titleMedium.copyWith(
                        fontSize: 16,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primaryGold,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 16),
              ElevatedButton(
                onPressed: () {
                  Navigator.of(context).pop(_selectedMap.values.toList());
                },
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryGold,
                  foregroundColor: Colors.white,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                ),
                child: Text(
                  'Terapkan',
                  style: AppTypography.labelLarge.copyWith(
                    fontWeight: FontWeight.bold,
                    fontSize: 14,
                    color: Colors.white,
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

class _AddonCardWithQty extends StatelessWidget {
  const _AddonCardWithQty({
    required this.addon,
    required this.quantity,
    required this.currencyFormatter,
    required this.onAdd,
    required this.onRemove,
    this.isManual = false,
  });

  final DecorationAddon addon;
  final int quantity;
  final NumberFormat currencyFormatter;
  final VoidCallback onAdd;
  final VoidCallback onRemove;
  final bool isManual;

  static const _cardColors = [
    Color(0xFFFFF8E7),
    Color(0xFFF0F7FF),
    Color(0xFFF5F0FF),
    Color(0xFFF0FFF5),
    Color(0xFFFFF0F5),
  ];

  static const _cardIcons = [
    Icons.add_shopping_cart,
    Icons.flare_rounded,
    Icons.lightbulb_outline,
    Icons.filter_vintage_outlined,
    Icons.chair_outlined,
  ];

  @override
  Widget build(BuildContext context) {
    final isSelected = quantity > 0;
    final colorIndex = addon.id.hashCode.abs() % _cardColors.length;
    final bgColor = _cardColors[colorIndex];
    final icon = _cardIcons[colorIndex];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: isSelected ? AppTheme.primaryGold : Colors.grey.shade200,
          width: isSelected ? 2.5 : 1,
        ),
        boxShadow: [
          BoxShadow(
            color: isSelected ? AppTheme.primaryGold.withValues(alpha: 0.2) : Colors.black.withValues(alpha: 0.04),
            blurRadius: isSelected ? 10 : 6,
            offset: const Offset(0, 2),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Gambar / Ilustrasi + Badge Qty jika terpilih
          Stack(
            children: [
              ClipRRect(
                borderRadius: const BorderRadius.vertical(top: Radius.circular(13)),
                child: addon.imageUrl.isNotEmpty
                    ? Image.network(
                        addon.imageUrl,
                        height: 100,
                        width: double.infinity,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => _buildIllustration(bgColor, icon),
                      )
                    : _buildIllustration(bgColor, icon),
              ),
              if (isManual)
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.textDark.withValues(alpha: 0.78),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Text(
                      'Manual',
                      style: AppTypography.caption.copyWith(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              if (isSelected)
                Positioned(
                  top: 8,
                  right: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryGold,
                      borderRadius: BorderRadius.circular(12),
                      boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.15), blurRadius: 4)],
                    ),
                    child: Text(
                      '${quantity}x',
                      style: AppTypography.caption.copyWith(
                        color: Colors.white,
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                ),
            ],
          ),

          // Detail Addon (Nama, Deskripsi, Harga Satuan)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 8, 10, 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    addon.name,
                    style: AppTypography.labelMedium.copyWith(
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.textDark,
                      height: 1.2,
                    ),
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${currencyFormatter.format(addon.price)} / unit',
                    style: AppTypography.caption.copyWith(
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                      color: AppTheme.primaryGold,
                    ),
                  ),
                  const Spacer(),

                  // Counter Qty ( - 0 + ) atau tombol Tambah
                  if (!isSelected)
                    InkWell(
                      onTap: onAdd,
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(vertical: 6),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryGold.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: AppTheme.primaryGold.withValues(alpha: 0.3)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Icon(Icons.add, size: 14, color: AppTheme.primaryGold),
                            SizedBox(width: 4),
                            Text(
                              'Tambah',
                              style: AppTypography.caption.copyWith(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryGold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    Container(
                      height: 32,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade100,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: Colors.grey.shade300),
                      ),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          InkWell(
                            onTap: onRemove,
                            borderRadius: const BorderRadius.horizontal(left: Radius.circular(7)),
                            child: Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              child: const Icon(Icons.remove, size: 16, color: AppTheme.textDark),
                            ),
                          ),
                          Text(
                            '$quantity',
                            style: AppTypography.labelMedium.copyWith(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: AppTheme.textDark,
                            ),
                          ),
                          InkWell(
                            onTap: onAdd,
                            borderRadius: const BorderRadius.horizontal(right: Radius.circular(7)),
                            child: Container(
                              width: 32,
                              height: 32,
                              alignment: Alignment.center,
                              child: const Icon(Icons.add, size: 16, color: AppTheme.primaryGold),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildIllustration(Color bgColor, IconData icon) {
    return Container(
      height: 100,
      width: double.infinity,
      color: bgColor,
      child: Center(child: Icon(icon, size: 40, color: AppTheme.primaryGold)),
    );
  }
}
