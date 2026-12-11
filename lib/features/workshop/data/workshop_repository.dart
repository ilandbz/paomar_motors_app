import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';

class WorkshopRepository {
  WorkshopRepository(this._client);

  final DioClient _client;

  /// Emite un Vale de Consumo inmediato en bahía respetando el flujo mixto sin doble descuento.
  Future<void> emitConsumptionVoucher({
    required String branchId,
    required String warehouseId,
    required String workOrderId,
    required String workOrderItemId,
    required String voucherNumber,
    required String receivedByName,
  }) async {
    await _client.post<Map<String, dynamic>>(
      '/workshop/vouchers',
      data: {
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'work_order_id': workOrderId,
        'work_order_item_id': workOrderItemId,
        'voucher_number': voucherNumber,
        'received_by_name': receivedByName,
      },
    );
  }
}

final workshopRepositoryProvider = Provider<WorkshopRepository>((ref) {
  return WorkshopRepository(ref.watch(dioClientProvider));
});
