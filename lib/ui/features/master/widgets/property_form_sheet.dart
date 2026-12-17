import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:dekorin_apps/config/theme/app_theme.dart';
import 'package:dekorin_apps/data/services/property_service.dart';
import 'package:dekorin_apps/domain/models/property.dart';

/// Bottom sheet form untuk menambah atau mengubah master properti & alat kerja.
/// Mengembalikan [Property] yang baru dibuat/diubah jika berhasil, atau null jika dibatalkan.
class PropertyFormSheet extends ConsumerStatefulWidget {
  const PropertyFormSheet({
    super.key,
    this.property,
    this.initialType = 'property',
  });

  final Property? property;
  final String initialType;

  static Future<Property?> show(
    BuildContext context, {
    Property? property,
    String initialType = 'property',
  }) {
    return showModalBottomSheet<Property>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => PropertyFormSheet(
        property: property,
        initialType: initialType,
      ),
    );
  }

  @override
  ConsumerState<PropertyFormSheet> createState() => _PropertyFormSheetState();
}

class _PropertyFormSheetState extends ConsumerState<PropertyFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _categoryController;
  late final TextEditingController _stockController;
  late final TextEditingController _unitController;
  late final TextEditingController _notesController;

  late String _selectedType;
  late bool _trackStock;
  bool _isSubmitting = false;

  bool get _isEditing => widget.property != null;

  @override
  void initState() {
    super.initState();
    final property = widget.property;
    _nameController = TextEditingController(text: property?.name ?? '');
    _categoryController = TextEditingController(text: property?.category ?? '');
    _stockController = TextEditingController(
      text: property != null ? property.totalStock.toString() : '1',
    );
    _unitController = TextEditingController(text: property?.unit ?? 'pcs');
    _notesController = TextEditingController(text: property?.notes ?? '');

    _selectedType = property?.type ?? widget.initialType;
    _trackStock = property?.trackStock ?? (_selectedType == 'property');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _categoryController.dispose();
    _stockController.dispose();
    _unitController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isSubmitting = true);

    final name = _nameController.text.trim();
    final category = _categoryController.text.trim().isNotEmpty
        ? _categoryController.text.trim()
        : (_selectedType == 'tool' ? 'Alat Kerja' : 'Lainnya');
    final unit = _unitController.text.trim().isNotEmpty ? _unitController.text.trim() : 'pcs';
    final totalStock = int.tryParse(_stockController.text.trim()) ?? 1;
    final notes = _notesController.text.trim();

    try {
      final service = ref.read(propertyServiceProvider);
      final Property savedProperty;
      if (_isEditing) {
        savedProperty = await service.updateProperty(
          widget.property!.id,
          name: name,
          category: category,
          type: _selectedType,
          trackStock: _trackStock,
          totalStock: totalStock,
          unit: unit,
          notes: notes,
        );
      } else {
        savedProperty = await service.createProperty(
          name: name,
          category: category,
          type: _selectedType,
          trackStock: _trackStock,
          totalStock: totalStock,
          unit: unit,
          notes: notes,
        );
      }

      ref.invalidate(propertiesProvider);
      if (mounted) {
        Navigator.pop(context, savedProperty);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Gagal menyimpan: $e', style: AppTypography.bodyMedium.copyWith(color: Colors.white)),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_isSubmitting,
      child: Container(
        padding: EdgeInsets.only(
          top: 20,
          left: 20,
          right: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 24,
        ),
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppColors.goldLight,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              _selectedType == 'tool' ? Icons.build_rounded : Icons.inventory_2_rounded,
                              color: AppColors.primaryGold,
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              _isEditing
                                  ? 'Ubah ${_selectedType == 'tool' ? 'Alat' : 'Properti'}'
                                  : 'Tambah ${_selectedType == 'tool' ? 'Alat Kerja' : 'Properti Baru'}',
                              style: AppTypography.titleMedium.copyWith(fontWeight: FontWeight.bold),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: AppColors.textLight),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Tipe Switcher
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: AppColors.backgroundLight,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _selectedType = 'property';
                              _trackStock = true;
                              if (_categoryController.text == 'Alat Kerja') {
                                _categoryController.text = 'Rangka / Backdrop';
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: _selectedType == 'property' ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: _selectedType == 'property'
                                  ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4)]
                                  : null,
                            ),
                            child: Center(
                              child: Text(
                                '📦 Properti Dekorasi',
                                style: AppTypography.labelMedium.copyWith(
                                  color: _selectedType == 'property' ? AppColors.textDark : AppColors.textLight,
                                  fontWeight: _selectedType == 'property' ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      Expanded(
                        child: InkWell(
                          onTap: () {
                            setState(() {
                              _selectedType = 'tool';
                              _trackStock = false;
                              if (_categoryController.text.isEmpty || _categoryController.text == 'Rangka / Backdrop') {
                                _categoryController.text = 'Alat Kerja';
                              }
                            });
                          },
                          borderRadius: BorderRadius.circular(10),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            decoration: BoxDecoration(
                              color: _selectedType == 'tool' ? Colors.white : Colors.transparent,
                              borderRadius: BorderRadius.circular(10),
                              boxShadow: _selectedType == 'tool'
                                  ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4)]
                                  : null,
                            ),
                            child: Center(
                              child: Text(
                                '🛠️ Alat Kerja',
                                style: AppTypography.labelMedium.copyWith(
                                  color: _selectedType == 'tool' ? AppColors.textDark : AppColors.textLight,
                                  fontWeight: _selectedType == 'tool' ? FontWeight.bold : FontWeight.normal,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),

                // Penjelasan singkat tipe
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: _selectedType == 'property' ? Colors.amber.shade50 : Colors.blue.shade50,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: _selectedType == 'property' ? Colors.amber.shade200 : Colors.blue.shade200,
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.info_outline,
                        size: 16,
                        color: _selectedType == 'property' ? Colors.amber.shade900 : Colors.blue.shade900,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _selectedType == 'property'
                              ? 'Stok dicek per tanggal event (mencegah bentrok di hari yang sama).'
                              : 'Alat kerja bebas dibawa & tidak membatasi stok per tanggal.',
                          style: AppTypography.caption.copyWith(
                            fontSize: 11,
                            color: _selectedType == 'property' ? Colors.amber.shade900 : Colors.blue.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Nama Properti / Alat
                Text('Nama Barang', style: AppTypography.labelMedium),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _nameController,
                  decoration: InputDecoration(
                    hintText: _selectedType == 'tool'
                        ? 'Contoh: Tangga Lipat 2M, Lem Tembak'
                        : 'Contoh: Lampu 50 Watt, Tiang Besi 3m',
                    filled: true,
                    fillColor: AppColors.backgroundLight,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.borderLight),
                    ),
                  ),
                  validator: (val) => val == null || val.trim().isEmpty ? 'Nama wajib diisi' : null,
                ),
                const SizedBox(height: 14),

                // Kategori & Satuan
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Kategori', style: AppTypography.labelMedium),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _categoryController,
                            decoration: InputDecoration(
                              hintText: _selectedType == 'tool' ? 'Alat Kerja' : 'Rangka / Lighting',
                              filled: true,
                              fillColor: AppColors.backgroundLight,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: AppColors.borderLight),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Satuan', style: AppTypography.labelMedium),
                          const SizedBox(height: 6),
                          TextFormField(
                            controller: _unitController,
                            decoration: InputDecoration(
                              hintText: 'pcs/unit/set',
                              filled: true,
                              fillColor: AppColors.backgroundLight,
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(12),
                                borderSide: const BorderSide(color: AppColors.borderLight),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                // Total Stok Fisik di Gudang
                Text('Total Stok Fisik di Gudang', style: AppTypography.labelMedium),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _stockController,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: InputDecoration(
                    hintText: 'Jumlah unit tersedia',
                    suffixText: _unitController.text.trim().isNotEmpty ? _unitController.text.trim() : 'unit',
                    suffixStyle: AppTypography.bodySmall,
                    filled: true,
                    fillColor: AppColors.backgroundLight,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.borderLight),
                    ),
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) return 'Total stok wajib diisi';
                    final n = int.tryParse(val.trim());
                    if (n == null || n < 0) return 'Stok tidak valid';
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // Catatan
                Text('Catatan Tambahan (Opsional)', style: AppTypography.labelMedium),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _notesController,
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'Keterangan kondisi, warna, atau tempat penyimpanan',
                    filled: true,
                    fillColor: AppColors.backgroundLight,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: const BorderSide(color: AppColors.borderLight),
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // Tombol Simpan
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    onPressed: _isSubmitting ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryGold,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                    ),
                    child: _isSubmitting
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                          )
                        : Text(
                            _isEditing ? 'Simpan Perubahan' : 'Tambah ke Inventaris',
                            style: AppTypography.button,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
