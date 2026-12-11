import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/decimal_utils.dart';
import '../../../auth/presentation/auth_controller.dart';
import '../../data/inventory_repository.dart';
import '../../domain/inventory_models.dart';

/// Buscador interactivo en tiempo real de productos con debounce de 150ms.
class ProductSearchSheet extends ConsumerStatefulWidget {
  const ProductSearchSheet({super.key});

  static Future<CatalogItem?> show(BuildContext context) {
    return showModalBottomSheet<CatalogItem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const ProductSearchSheet(),
    );
  }

  @override
  ConsumerState<ProductSearchSheet> createState() => _ProductSearchSheetState();
}

class _ProductSearchSheetState extends ConsumerState<ProductSearchSheet> {
  final _searchCtrl = TextEditingController();
  Timer? _debounce;
  List<CatalogItem> _results = const [];
  bool _loading = false;
  String? _error;

  @override
  void dispose() {
    _debounce?.cancel();
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), () {
      _runSearch(value.trim());
    });
  }

  Future<void> _runSearch(String query) async {
    if (query.isEmpty) {
      setState(() {
        _results = const [];
        _error = null;
      });
      return;
    }

    final opCtx = ref.read(authControllerProvider).valueOrNull?.context;
    if (opCtx == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final items = await ref.read(inventoryRepositoryProvider).search(
            branchId: opCtx.branchId,
            warehouseId: opCtx.warehouseId,
            query: query,
          );
      if (mounted) setState(() => _results = items);
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.5,
      maxChildSize: 0.95,
      builder: (ctx, scrollCtrl) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            children: [
              TextField(
                controller: _searchCtrl,
                autofocus: true,
                onChanged: _onQueryChanged,
                decoration: const InputDecoration(
                  hintText: 'Buscar por nombre, SKU o código OEM...',
                  prefixIcon: Icon(Icons.search),
                ),
              ),
              const SizedBox(height: 12),
              if (_loading) const LinearProgressIndicator(),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    _error!,
                    style: const TextStyle(color: PaomarColors.error),
                  ),
                ),
              Expanded(
                child: _results.isEmpty && !_loading
                    ? const Center(
                        child: Text(
                          'Escribe para buscar repuestos o lubricantes',
                          style: TextStyle(color: PaomarColors.steelMuted),
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        itemCount: _results.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, index) {
                          final item = _results[index];
                          final stockColor = item.availableQty <= DecimalUtils.zero
                              ? PaomarColors.error
                              : item.availableQty <= DecimalUtils.parse('3')
                                  ? PaomarColors.warning
                                  : PaomarColors.success;

                          return Card(
                            child: ListTile(
                              title: Text(
                                item.name,
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                'SKU: ${item.sku}'
                                '${item.oemCode != null ? ' • OEM: ${item.oemCode}' : ''}\n'
                                'Anaquel: ${item.shelfLocation ?? 'Sin asignar'}',
                              ),
                              isThreeLine: true,
                              trailing: Column(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Text(
                                    DecimalUtils.formatPen(item.salePrice),
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 15,
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    'Disp: ${DecimalUtils.formatQty(item.availableQty)}',
                                    style: TextStyle(
                                      color: stockColor,
                                      fontWeight: FontWeight.w600,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                              onTap: () => Navigator.of(context).pop(item),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}
