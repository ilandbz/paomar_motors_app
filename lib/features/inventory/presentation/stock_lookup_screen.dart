import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../scanner/presentation/product_vision_scanner.dart';
import '../domain/inventory_models.dart';
import 'widgets/product_search_sheet.dart';

/// Consulta rápida de stock, precio, ubicación en anaquel, reservas de taller e IGV.
class StockLookupScreen extends ConsumerStatefulWidget {
  const StockLookupScreen({super.key});

  @override
  ConsumerState<StockLookupScreen> createState() => _StockLookupScreenState();
}

class _StockLookupScreenState extends ConsumerState<StockLookupScreen> {
  CatalogItem? _selected;

  Future<void> _openScanner() async {
    await Navigator.of(context).push<CatalogItem>(
      MaterialPageRoute(
        builder: (_) => ProductVisionScanner(
          title: 'Consulta Rápida de Producto',
          initialBurstMode: false,
          enableBurstToggle: false,
          onProductResolved: (item) {
            setState(() => _selected = item);
          },
        ),
      ),
    );
  }

  Future<void> _openSearch() async {
    final item = await ProductSearchSheet.show(context);
    if (item != null) {
      setState(() => _selected = item);
    }
  }

  @override
  Widget build(BuildContext context) {
    final item = _selected;

    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _openScanner,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('ESCANEAR PRODUCTO'),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _openSearch,
                icon: const Icon(Icons.search),
                label: const Text('Buscar'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          if (item == null)
            const Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.inventory_2_outlined,
                      size: 64,
                      color: PaomarColors.steelMuted,
                    ),
                    SizedBox(height: 12),
                    Text(
                      'Escanea un código de barras, etiqueta OEM o toma una foto\npara ver precio, anaquel y stock disponible.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: PaomarColors.steelMuted),
                    ),
                  ],
                ),
              ),
            )
          else
            Expanded(
              child: SingleChildScrollView(
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          item.name,
                          style: const TextStyle(
                            fontSize: 19,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'SKU: ${item.sku}'
                          '${item.oemCode != null ? '  •  OEM: ${item.oemCode}' : ''}',
                          style: const TextStyle(color: PaomarColors.steelMuted),
                        ),
                        const Divider(height: 24),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Precio de Venta'),
                            Text(
                              DecimalUtils.formatPen(item.salePrice),
                              style: const TextStyle(
                                fontSize: 22,
                                fontWeight: FontWeight.bold,
                                color: PaomarColors.primaryAction,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Ubicación en Anaquel'),
                            Chip(
                              avatar: const Icon(Icons.location_on_outlined, size: 16),
                              label: Text(item.shelfLocation ?? 'Sin asignar'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            const Text('Afectación IGV'),
                            Text(
                              item.defaultTaxAffectation.label,
                              style: const TextStyle(fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                        const Divider(height: 24),
                        const Text(
                          'Disponibilidad en Almacén',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _StockBadge(
                              label: 'Físico',
                              value: DecimalUtils.formatQty(item.physicalQty),
                              color: PaomarColors.primaryAction,
                            ),
                            const SizedBox(width: 8),
                            _StockBadge(
                              label: 'Reservado Taller',
                              value: DecimalUtils.formatQty(item.reservedQty),
                              color: PaomarColors.warning,
                            ),
                            const SizedBox(width: 8),
                            _StockBadge(
                              label: 'Disponible',
                              value: DecimalUtils.formatQty(item.availableQty),
                              color: item.availableQty <= DecimalUtils.zero
                                  ? PaomarColors.error
                                  : PaomarColors.success,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _StockBadge extends StatelessWidget {
  const _StockBadge({
    required this.label,
    required this.value,
    required this.color,
  });

  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.14),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.6)),
        ),
        child: Column(
          children: [
            Text(
              value,
              style: TextStyle(
                color: color,
                fontSize: 20,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              label,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 11),
            ),
          ],
        ),
      ),
    );
  }
}
