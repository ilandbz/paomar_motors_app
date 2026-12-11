import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/app_theme.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../inventory/domain/inventory_models.dart';
import '../../scanner/presentation/product_vision_scanner.dart';
import '../data/workshop_repository.dart';

/// Emisión rápida de Vale de Consumo en bahía de taller.
class WorkshopVoucherScreen extends ConsumerStatefulWidget {
  const WorkshopVoucherScreen({super.key});

  @override
  ConsumerState<WorkshopVoucherScreen> createState() =>
      _WorkshopVoucherScreenState();
}

class _WorkshopVoucherScreenState extends ConsumerState<WorkshopVoucherScreen> {
  final _formKey = GlobalKey<FormState>();
  final _workOrderCtrl = TextEditingController();
  final _workOrderItemCtrl = TextEditingController();
  final _voucherNumberCtrl = TextEditingController();
  final _receivedByCtrl = TextEditingController();

  CatalogItem? _scannedItem;
  bool _submitting = false;

  @override
  void dispose() {
    _workOrderCtrl.dispose();
    _workOrderItemCtrl.dispose();
    _voucherNumberCtrl.dispose();
    _receivedByCtrl.dispose();
    super.dispose();
  }

  Future<void> _scanPart() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ProductVisionScanner(
          title: 'Escanear Repuesto para Taller',
          initialBurstMode: false,
          enableBurstToggle: false,
          onProductResolved: (item) {
            setState(() => _scannedItem = item);
          },
        ),
      ),
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final opCtx = ref.read(authControllerProvider).valueOrNull?.context;
    if (opCtx == null) return;

    setState(() => _submitting = true);
    try {
      await ref.read(workshopRepositoryProvider).emitConsumptionVoucher(
            branchId: opCtx.branchId,
            warehouseId: opCtx.warehouseId,
            workOrderId: _workOrderCtrl.text.trim(),
            workOrderItemId: _workOrderItemCtrl.text.trim(),
            voucherNumber: _voucherNumberCtrl.text.trim(),
            receivedByName: _receivedByCtrl.text.trim(),
          );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Vale de consumo registrado en bahía correctamente.'),
            backgroundColor: PaomarColors.success,
          ),
        );
        _voucherNumberCtrl.clear();
        setState(() => _scannedItem = null);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            backgroundColor: PaomarColors.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _submitting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ElevatedButton.icon(
              onPressed: _scanPart,
              icon: const Icon(Icons.qr_code_scanner),
              label: const Text('ESCANEAR REPUESTO / LUBRICANTE'),
            ),
            if (_scannedItem != null) ...[
              const SizedBox(height: 12),
              Card(
                child: ListTile(
                  leading: const Icon(
                    Icons.check_circle_outline,
                    color: PaomarColors.success,
                  ),
                  title: Text(_scannedItem!.name),
                  subtitle: Text('SKU: ${_scannedItem!.sku}'),
                ),
              ),
            ],
            const SizedBox(height: 16),
            TextFormField(
              controller: _workOrderCtrl,
              decoration: const InputDecoration(
                labelText: 'ID Orden de Trabajo (OT)',
                prefixIcon: Icon(Icons.assignment_outlined),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Requerido' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _workOrderItemCtrl,
              decoration: const InputDecoration(
                labelText: 'ID Ítem de Orden de Trabajo',
                prefixIcon: Icon(Icons.list_alt_outlined),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Requerido' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _voucherNumberCtrl,
              decoration: const InputDecoration(
                labelText: 'Número de Vale de Consumo',
                prefixIcon: Icon(Icons.confirmation_number_outlined),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Requerido' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _receivedByCtrl,
              decoration: const InputDecoration(
                labelText: 'Recibido por (Técnico / Mecánico)',
                prefixIcon: Icon(Icons.engineering_outlined),
              ),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Requerido' : null,
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: _submitting ? null : _submit,
              icon: const Icon(Icons.send_outlined),
              label: Text(
                _submitting ? 'REGISTRANDO...' : 'EMITIR VALE DE CONSUMO',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
