import 'dart:async';

import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../inventory/domain/inventory_models.dart';
import '../../inventory/presentation/widgets/product_search_sheet.dart';
import '../../scanner/presentation/product_vision_scanner.dart';
import '../data/pos_repository.dart';
import '../domain/pos_models.dart';

/// Venta Rápida POS Móvil con cámara, cálculo exacto Decimal de IGV y validación de caja abierta.
class PosScreen extends ConsumerStatefulWidget {
  const PosScreen({super.key});

  @override
  ConsumerState<PosScreen> createState() => _PosScreenState();
}

class _PosScreenState extends ConsumerState<PosScreen> {
  final _uuid = const Uuid();
  CashRegisterStatus? _cashStatus;
  bool _checkingCash = true;
  bool _submitting = false;

  PosDocumentType _docType = PosDocumentType.boleta;
  CustomerItem _customer = const CustomerItem(
    id: 'generic',
    docType: 'DNI',
    docNumber: '00000000',
    name: 'CLIENTES VARIOS',
    vehicles: [],
  );

  final List<PosCartLine> _cart = [];

  @override
  void initState() {
    super.initState();
    _checkCashRegister();
  }

  Future<void> _checkCashRegister() async {
    final opCtx = ref.read(authControllerProvider).valueOrNull?.context;
    if (opCtx == null) return;
    setState(() => _checkingCash = true);
    try {
      final status = await ref
          .read(posRepositoryProvider)
          .getCashRegisterStatus(branchId: opCtx.branchId);
      if (mounted) setState(() => _cashStatus = status);
    } catch (_) {
      if (mounted) {
        setState(() => _cashStatus = const CashRegisterStatus(isOpen: false));
      }
    } finally {
      if (mounted) setState(() => _checkingCash = false);
    }
  }

  void _addProductToCart(CatalogItem item) {
    setState(() {
      final idx =
          _cart.indexWhere((l) => l.item.catalogItemId == item.catalogItemId);
      if (idx >= 0) {
        _cart[idx].qty = _cart[idx].qty + Decimal.one;
      } else {
        _cart.add(
          PosCartLine(
            item: item,
            qty: Decimal.one,
            unitPrice: item.salePrice,
            taxAffectation: item.defaultTaxAffectation,
          ),
        );
      }
    });
  }

  ({Decimal gravado, Decimal exonerado, Decimal inafecto, Decimal igv, Decimal total})
      get _summary {
    Decimal gravado = Decimal.zero;
    Decimal exonerado = Decimal.zero;
    Decimal inafecto = Decimal.zero;
    Decimal igv = Decimal.zero;
    Decimal total = Decimal.zero;

    for (final line in _cart) {
      final t = line.totals;
      switch (line.taxAffectation) {
        case TaxAffectation.gravado10:
          gravado += t.subtotal;
          igv += t.igv;
          break;
        case TaxAffectation.exoneradoAmazonia20:
          exonerado += t.total;
          break;
        case TaxAffectation.inafecto30:
          inafecto += t.total;
          break;
      }
      total += t.total;
    }

    return (
      gravado: DecimalUtils.round(gravado),
      exonerado: DecimalUtils.round(exonerado),
      inafecto: DecimalUtils.round(inafecto),
      igv: DecimalUtils.round(igv),
      total: DecimalUtils.round(total),
    );
  }

  Future<void> _openScanner() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ProductVisionScanner(
          title: 'Agregar al Carrito POS',
          initialBurstMode: true,
          enableBurstToggle: true,
          onProductResolved: _addProductToCart,
        ),
      ),
    );
  }

  Future<void> _openCustomerSearch() async {
    final selected = await showModalBottomSheet<CustomerItem>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => const _CustomerSearchSheet(),
    );
    if (selected != null) {
      setState(() => _customer = selected);
    }
  }

  Future<void> _emitSale() async {
    if (_cashStatus?.isOpen != true) {
      _showSnack('El turno de caja está cerrado. No se puede emitir.', isError: true);
      return;
    }
    if (_cart.isEmpty) return;

    final opCtx = ref.read(authControllerProvider).valueOrNull?.context;
    if (opCtx == null) return;

    setState(() => _submitting = true);
    try {
      final receipt = await ref.read(posRepositoryProvider).emitPosSale(
            branchId: opCtx.branchId,
            warehouseId: opCtx.warehouseId,
            customerDocType: _customer.docType,
            customerDocNumber: _customer.docNumber,
            customerName: _customer.name,
            documentType: _docType,
            series: _docType.defaultSeries,
            correlative: 0, // El backend asigna el correlativo atómico
            idempotencyKey: _uuid.v4(),
            lines: _cart,
          );
      setState(() => _cart.clear());
      if (mounted) {
        await _showReceiptDialog(receipt);
      }
    } on ApiException catch (e) {
      if (e.isCashSessionClosed) {
        setState(() => _cashStatus = const CashRegisterStatus(isOpen: false));
      }
      _showSnack(e.message, isError: true);
    } catch (e) {
      _showSnack(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  Future<void> _showReceiptDialog(PosSaleReceipt receipt) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Row(
          children: [
            Icon(Icons.check_circle, color: PaomarColors.success),
            SizedBox(width: 8),
            Text('Comprobante Emitido'),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Venta ID: ${receipt.saleId}'),
            const SizedBox(height: 6),
            Text(
              'Total Cobrado: ${DecimalUtils.formatPen(receipt.grandTotal)}',
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
            ),
          ],
        ),
        actions: [
          OutlinedButton.icon(
            onPressed: () async {
              try {
                final pdf = await ref
                    .read(posRepositoryProvider)
                    .downloadTicket(saleId: receipt.saleId, format: 'pdf');
                await Share.shareXFiles(
                  [XFile(pdf.path)],
                  text: "Comprobante de venta - Paomar Motor's E.I.R.L.",
                );
              } catch (e) {
                _showSnack(e.toString(), isError: true);
              }
            },
            icon: const Icon(Icons.share),
            label: const Text('WhatsApp PDF'),
          ),
          ElevatedButton.icon(
            onPressed: () async {
              try {
                await ref
                    .read(posRepositoryProvider)
                    .downloadTicket(saleId: receipt.saleId, format: 'escpos');
                _showSnack('Ticket 80mm listo para impresora térmica Bluetooth.');
              } catch (e) {
                _showSnack(e.toString(), isError: true);
              }
            },
            icon: const Icon(Icons.print),
            label: const Text('Imprimir 80mm'),
          ),
        ],
      ),
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: isError ? PaomarColors.error : PaomarColors.success,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final summary = _summary;
    final cashClosed = !_checkingCash && _cashStatus?.isOpen != true;

    return Column(
      children: [
        // Aviso de estado de caja
        if (cashClosed)
          Container(
            width: double.infinity,
            color: PaomarColors.error.withValues(alpha: 0.16),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            child: Row(
              children: [
                const Icon(Icons.lock_outline, color: PaomarColors.error),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text(
                    'Turno de caja cerrado. Abre caja en mostrador para emitir ventas.',
                    style: TextStyle(
                      color: PaomarColors.error,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _checkCashRegister,
                  child: const Text('Reintentar'),
                ),
              ],
            ),
          ),

        // Selector de Comprobante y Cliente
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Column(
            children: [
              SegmentedButton<PosDocumentType>(
                segments: PosDocumentType.values
                    .map(
                      (d) => ButtonSegment<PosDocumentType>(
                        value: d,
                        label: Text(d.label, style: const TextStyle(fontSize: 12)),
                      ),
                    )
                    .toList(),
                selected: {_docType},
                onSelectionChanged: (s) => setState(() => _docType = s.first),
              ),
              const SizedBox(height: 8),
              Card(
                margin: EdgeInsets.zero,
                child: ListTile(
                  dense: true,
                  leading: const Icon(Icons.person_search_outlined),
                  title: Text(
                    _customer.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text('${_customer.docType}: ${_customer.docNumber}'),
                  trailing: const Text('Cambiar'),
                  onTap: _openCustomerSearch,
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: _openScanner,
                      icon: const Icon(Icons.qr_code_scanner),
                      label: const Text('ESCANEAR'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      final item = await ProductSearchSheet.show(context);
                      if (item != null) _addProductToCart(item);
                    },
                    icon: const Icon(Icons.search),
                    label: const Text('Buscar'),
                  ),
                ],
              ),
            ],
          ),
        ),

        // Carrito de productos
        Expanded(
          child: _cart.isEmpty
              ? const Center(
                  child: Text(
                    'Escanea o busca productos para armar la venta',
                    style: TextStyle(color: PaomarColors.steelMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  itemCount: _cart.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final line = _cart[idx];
                    return Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(10),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    line.item.name,
                                    style: const TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline, size: 20),
                                  onPressed: () => setState(() => _cart.removeAt(idx)),
                                ),
                              ],
                            ),
                            Row(
                              children: [
                                // Afectación IGV por ítem
                                Expanded(
                                  child: DropdownButton<TaxAffectation>(
                                    value: line.taxAffectation,
                                    isExpanded: true,
                                    underline: const SizedBox.shrink(),
                                    items: TaxAffectation.values
                                        .map(
                                          (t) => DropdownMenuItem(
                                            value: t,
                                            child: Text(
                                              t.label,
                                              style: const TextStyle(fontSize: 12),
                                            ),
                                          ),
                                        )
                                        .toList(),
                                    onChanged: (v) {
                                      if (v != null) {
                                        setState(() => line.taxAffectation = v);
                                      }
                                    },
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline),
                                  onPressed: () {
                                    setState(() {
                                      if (line.qty > Decimal.one) {
                                        line.qty = line.qty - Decimal.one;
                                      } else {
                                        _cart.removeAt(idx);
                                      }
                                    });
                                  },
                                ),
                                Text(
                                  DecimalUtils.formatQty(line.qty),
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline),
                                  onPressed: () => setState(
                                    () => line.qty = line.qty + Decimal.one,
                                  ),
                                ),
                                Text(
                                  DecimalUtils.formatPen(line.totals.total),
                                  style: const TextStyle(fontWeight: FontWeight.bold),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),

        // Resumen tributario (Decimal exacto) y botón de emisión
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: Theme.of(context).cardTheme.color,
            border: Border(
              top: BorderSide(color: Theme.of(context).colorScheme.outline),
            ),
          ),
          child: Column(
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Gravado: ${DecimalUtils.formatPen(summary.gravado)}  •  IGV 18%: ${DecimalUtils.formatPen(summary.igv)}',
                    style: const TextStyle(fontSize: 12, color: PaomarColors.steelMuted),
                  ),
                  if (summary.exonerado > Decimal.zero)
                    Text(
                      'Exon: ${DecimalUtils.formatPen(summary.exonerado)}',
                      style: const TextStyle(fontSize: 12, color: PaomarColors.success),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    'TOTAL A COBRAR',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                  ),
                  Text(
                    DecimalUtils.formatPen(summary.total),
                    style: const TextStyle(
                      fontWeight: FontWeight.bold,
                      fontSize: 22,
                      color: PaomarColors.primaryAction,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              ElevatedButton.icon(
                onPressed: (_submitting || _cart.isEmpty || cashClosed)
                    ? null
                    : _emitSale,
                icon: const Icon(Icons.receipt_long_outlined),
                label: Text(
                  _submitting
                      ? 'EMITIENDO...'
                      : 'EMITIR ${_docType.label.toUpperCase()}',
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Buscador interactivo en tiempo real de clientes (DNI/RUC/Nombre/Placa) con debounce de 150ms.
class _CustomerSearchSheet extends ConsumerStatefulWidget {
  const _CustomerSearchSheet();

  @override
  ConsumerState<_CustomerSearchSheet> createState() =>
      _CustomerSearchSheetState();
}

class _CustomerSearchSheetState extends ConsumerState<_CustomerSearchSheet> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  List<CustomerItem> _results = const [];
  bool _loading = false;

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 150), () async {
      final q = value.trim();
      if (q.isEmpty) {
        if (mounted) setState(() => _results = const []);
        return;
      }
      setState(() => _loading = true);
      try {
        final items =
            await ref.read(posRepositoryProvider).searchCustomers(q);
        if (mounted) setState(() => _results = items);
      } catch (_) {
        // Ignorar error silencioso en tipeo rápido
      } finally {
        if (mounted) setState(() => _loading = false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(
        16,
        16,
        16,
        MediaQuery.of(context).viewInsets.bottom + 16,
      ),
      child: SizedBox(
        height: 440,
        child: Column(
          children: [
            TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: _onChanged,
              decoration: const InputDecoration(
                hintText: 'Buscar cliente por DNI, RUC, nombre o placa...',
                prefixIcon: Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 10),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: ListView.builder(
                itemCount: _results.length,
                itemBuilder: (_, idx) {
                  final c = _results[idx];
                  return ListTile(
                    title: Text(c.name),
                    subtitle: Text(
                      '${c.docType}: ${c.docNumber}'
                      '${c.vehicles.isNotEmpty ? ' • Placas: ${c.vehicles.join(", ")}' : ''}',
                    ),
                    onTap: () => Navigator.of(context).pop(c),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
