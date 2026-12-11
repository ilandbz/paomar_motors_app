import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:decimal/decimal.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/network/api_exception.dart';
import '../../../core/offline/offline_count_db.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/decimal_utils.dart';
import '../../auth/presentation/auth_controller.dart';
import '../../scanner/presentation/product_vision_scanner.dart';
import '../data/inventory_repository.dart';
import '../domain/inventory_models.dart';
import 'widgets/product_search_sheet.dart';

class _CountEntry {
  _CountEntry({
    required this.item,
    required this.countedQty,
    this.shelfLocation,
    this.synced = true,
  });

  final CatalogItem item;
  Decimal countedQty;
  String? shelfLocation;
  bool synced;
}

/// Inventariado y Conteo Físico Rápido con modo ráfaga y cola offline en SQLite (Drift).
class PhysicalCountScreen extends ConsumerStatefulWidget {
  const PhysicalCountScreen({super.key});

  @override
  ConsumerState<PhysicalCountScreen> createState() =>
      _PhysicalCountScreenState();
}

class _PhysicalCountScreenState extends ConsumerState<PhysicalCountScreen> {
  final _uuid = const Uuid();
  InventoryCountSession? _session;
  final Map<String, _CountEntry> _entries = {};
  int _pendingOfflineCount = 0;
  bool _busy = false;
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  @override
  void initState() {
    super.initState();
    _connSub = Connectivity().onConnectivityChanged.listen((results) {
      final hasNet = results.any((r) => r != ConnectivityResult.none);
      if (hasNet && _session != null && _pendingOfflineCount > 0) {
        _syncOfflineQueue();
      }
    });
  }

  @override
  void dispose() {
    _connSub?.cancel();
    super.dispose();
  }

  Future<void> _startSession() async {
    final opCtx = ref.read(authControllerProvider).valueOrNull?.context;
    if (opCtx == null) return;
    setState(() => _busy = true);
    try {
      final session = await ref.read(inventoryRepositoryProvider).createCount(
            branchId: opCtx.branchId,
            warehouseId: opCtx.warehouseId,
            notes: 'Conteo móvil ${DateTime.now().toIso8601String()}',
          );
      setState(() {
        _session = session;
        _entries.clear();
      });
    } catch (e) {
      _showSnack(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _addOrIncrementItem(CatalogItem item, {Decimal? exactQty, String? shelf}) async {
    if (_session == null) return;
    final existing = _entries[item.catalogItemId];
    final nextQty = exactQty ??
        ((existing?.countedQty ?? Decimal.zero) + Decimal.one);
    final nextShelf = shelf ?? existing?.shelfLocation ?? item.shelfLocation;

    setState(() {
      _entries[item.catalogItemId] = _CountEntry(
        item: item,
        countedQty: nextQty,
        shelfLocation: nextShelf,
        synced: false,
      );
    });

    final idempKey = _uuid.v4();
    try {
      await ref.read(inventoryRepositoryProvider).recordCountItem(
            countId: _session!.countId,
            catalogItemId: item.catalogItemId,
            countedQty: nextQty,
            shelfLocation: nextShelf,
            idempotencyKey: idempKey,
          );
      if (mounted) {
        setState(() => _entries[item.catalogItemId]?.synced = true);
      }
    } on ApiException catch (e) {
      if (e.isNetworkError) {
        await ref.read(offlineCountDbProvider).enqueueScan(
              countId: _session!.countId,
              catalogItemId: item.catalogItemId,
              itemName: item.name,
              sku: item.sku,
              countedQty: nextQty.toString(),
              shelfLocation: nextShelf,
              idempotencyKey: idempKey,
            );
        await _refreshOfflineCount();
        _showSnack('Guardado sin conexión. Se sincronizará al volver el Wi-Fi.');
      } else {
        _showSnack(e.message, isError: true);
      }
    }
  }

  Future<void> _refreshOfflineCount() async {
    if (_session == null) return;
    final pending =
        await ref.read(offlineCountDbProvider).getPendingScans(_session!.countId);
    if (mounted) setState(() => _pendingOfflineCount = pending.length);
  }

  Future<void> _syncOfflineQueue() async {
    if (_session == null) return;
    final db = ref.read(offlineCountDbProvider);
    final repo = ref.read(inventoryRepositoryProvider);
    final pending = await db.getPendingScans(_session!.countId);
    if (pending.isEmpty) return;

    int syncedNow = 0;
    for (final scan in pending) {
      try {
        await repo.recordCountItem(
          countId: scan.countId,
          catalogItemId: scan.catalogItemId,
          countedQty: DecimalUtils.parse(scan.countedQty),
          shelfLocation: scan.shelfLocation,
          idempotencyKey: scan.idempotencyKey,
        );
        await db.removeScan(scan.id);
        if (_entries.containsKey(scan.catalogItemId)) {
          _entries[scan.catalogItemId]!.synced = true;
        }
        syncedNow++;
      } catch (_) {
        break;
      }
    }
    await _refreshOfflineCount();
    if (syncedNow > 0 && mounted) {
      setState(() {});
      _showSnack('Se sincronizaron $syncedNow lecturas pendientes.');
    }
  }

  Future<void> _finalizeCount() async {
    if (_session == null) return;
    if (_pendingOfflineCount > 0) {
      await _syncOfflineQueue();
      if (_pendingOfflineCount > 0) {
        _showSnack(
          'Aún hay $_pendingOfflineCount lecturas pendientes de sincronizar.',
          isError: true,
        );
        return;
      }
    }

    setState(() => _busy = true);
    try {
      final result = await ref.read(inventoryRepositoryProvider).finalizeCount(
            countId: _session!.countId,
            idempotencyKey: _uuid.v4(),
          );
      _showSnack(
        'Conteo cerrado. Ajustes generados en Kardex: ${result.adjustmentsCreated}.',
      );
      setState(() {
        _session = null;
        _entries.clear();
      });
    } catch (e) {
      _showSnack(e.toString(), isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openBurstScanner() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => ProductVisionScanner(
          title: 'Conteo Físico (Modo Ráfaga)',
          initialBurstMode: true,
          enableBurstToggle: true,
          onProductResolved: (item) => _addOrIncrementItem(item),
        ),
      ),
    );
  }

  Future<void> _editEntry(_CountEntry entry) async {
    final qtyCtrl = TextEditingController(
      text: DecimalUtils.formatQty(entry.countedQty),
    );
    final shelfCtrl = TextEditingController(text: entry.shelfLocation ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(entry.item.name),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: qtyCtrl,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(labelText: 'Cantidad Contada'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: shelfCtrl,
              decoration:
                  const InputDecoration(labelText: 'Ubicación en Anaquel'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Guardar'),
          ),
        ],
      ),
    );

    if (saved == true) {
      final parsed = DecimalUtils.parse(qtyCtrl.text, fallback: entry.countedQty);
      await _addOrIncrementItem(
        entry.item,
        exactQty: parsed,
        shelf: shelfCtrl.text.trim(),
      );
    }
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
    if (_session == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(
                Icons.fact_check_outlined,
                size: 64,
                color: PaomarColors.primaryAction,
              ),
              const SizedBox(height: 12),
              const Text(
                'Conteo Físico de Almacén',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 6),
              const Text(
                'Escanea repuestos en ráfaga, ajusta ubicaciones en anaquel y genera el ajuste automático en Kardex.',
                textAlign: TextAlign.center,
                style: TextStyle(color: PaomarColors.steelMuted),
              ),
              const SizedBox(height: 24),
              ElevatedButton.icon(
                onPressed: _busy ? null : _startSession,
                icon: const Icon(Icons.play_arrow_rounded),
                label: Text(_busy ? 'INICIANDO...' : 'INICIAR CONTEO FÍSICO'),
              ),
            ],
          ),
        ),
      );
    }

    final list = _entries.values.toList();

    return Column(
      children: [
        if (_pendingOfflineCount > 0)
          Container(
            width: double.infinity,
            color: PaomarColors.warning.withValues(alpha: 0.2),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                const Icon(Icons.cloud_off, color: PaomarColors.warning, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '$_pendingOfflineCount lecturas en cola sin conexión',
                    style: const TextStyle(color: PaomarColors.warning),
                  ),
                ),
                TextButton(
                  onPressed: _syncOfflineQueue,
                  child: const Text('Sincronizar'),
                ),
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _openBurstScanner,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('ESCANEAR RÁFAGA'),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final item = await ProductSearchSheet.show(context);
                  if (item != null) await _addOrIncrementItem(item);
                },
                icon: const Icon(Icons.search),
                label: const Text('Buscar'),
              ),
            ],
          ),
        ),
        Expanded(
          child: list.isEmpty
              ? const Center(
                  child: Text(
                    'Escanea el primer producto para iniciar el conteo.',
                    style: TextStyle(color: PaomarColors.steelMuted),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final entry = list[idx];
                    final diff = entry.countedQty - entry.item.physicalQty;
                    final diffColor = diff == Decimal.zero
                        ? PaomarColors.success
                        : PaomarColors.warning;

                    return Card(
                      child: ListTile(
                        title: Text(
                          entry.item.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Text(
                          'Sistema: Fís ${DecimalUtils.formatQty(entry.item.physicalQty)} / '
                          'Res ${DecimalUtils.formatQty(entry.item.reservedQty)} / '
                          'Disp ${DecimalUtils.formatQty(entry.item.availableQty)}\n'
                          'Anaquel: ${entry.shelfLocation ?? 'Sin asignar'}',
                        ),
                        isThreeLine: true,
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              'Contado: ${DecimalUtils.formatQty(entry.countedQty)}',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              'Dif: ${diff > Decimal.zero ? '+' : ''}${DecimalUtils.formatQty(diff)}',
                              style: TextStyle(
                                color: diffColor,
                                fontWeight: FontWeight.w600,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                        onTap: () => _editEntry(entry),
                      ),
                    );
                  },
                ),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: PaomarColors.success,
            ),
            onPressed: _busy || list.isEmpty ? null : _finalizeCount,
            icon: const Icon(Icons.check_circle_outline),
            label: Text(
              _busy ? 'FINALIZANDO...' : 'CERRAR CONTEO Y AJUSTAR KARDEX',
            ),
          ),
        ),
      ],
    );
  }
}
