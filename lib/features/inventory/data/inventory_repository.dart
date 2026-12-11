import 'dart:io';

import 'package:decimal/decimal.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/dio_client.dart';
import '../domain/inventory_models.dart';

class InventoryRepository {
  InventoryRepository(this._client);

  final DioClient _client;

  Future<List<CatalogItem>> search({
    required String branchId,
    required String warehouseId,
    required String query,
  }) async {
    final response = await _client.get<List<dynamic>>(
      '/inventory/search',
      queryParameters: {
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'q': query,
      },
    );
    return (response.data ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(CatalogItem.fromJson)
        .toList();
  }

  Future<ResolveCodeResult> resolveCode({
    required String branchId,
    required String warehouseId,
    required String code,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/inventory/resolve-code',
      queryParameters: {
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'code': code,
      },
    );
    return ResolveCodeResult.fromJson(response.data ?? const {});
  }

  Future<List<RecognizedCandidate>> recognizeImage({
    required String branchId,
    required String warehouseId,
    required File imageFile,
  }) async {
    final formData = FormData.fromMap({
      'branch_id': branchId,
      'warehouse_id': warehouseId,
      'image': await MultipartFile.fromFile(
        imageFile.path,
        filename: 'part_capture.jpg',
      ),
    });

    final response = await _client.post<Map<String, dynamic>>(
      '/inventory/recognize-image',
      data: formData,
      options: Options(contentType: 'multipart/form-data'),
    );

    final raw = response.data?['candidates'] as List<dynamic>? ?? const [];
    return raw
        .whereType<Map<String, dynamic>>()
        .map(RecognizedCandidate.fromJson)
        .take(3)
        .toList();
  }

  Future<InventoryCountSession> createCount({
    required String branchId,
    required String warehouseId,
    required String notes,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/inventory/counts',
      data: {
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'notes': notes,
      },
    );
    return InventoryCountSession.fromJson(response.data!);
  }

  Future<CountItemResult> recordCountItem({
    required String countId,
    required String catalogItemId,
    required Decimal countedQty,
    String? shelfLocation,
    required String idempotencyKey,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/inventory/counts/$countId/items',
      idempotencyKey: idempotencyKey,
      data: {
        'catalog_item_id': catalogItemId,
        'counted_qty': countedQty.toString(),
        if (shelfLocation != null && shelfLocation.trim().isNotEmpty)
          'shelf_location': shelfLocation.trim(),
        'idempotency_key': idempotencyKey,
      },
    );
    return CountItemResult.fromJson(response.data!);
  }

  Future<FinalizeCountResult> finalizeCount({
    required String countId,
    required String idempotencyKey,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/inventory/counts/$countId/finalize',
      idempotencyKey: idempotencyKey,
      data: {'idempotency_key': idempotencyKey},
    );
    return FinalizeCountResult.fromJson(response.data!);
  }
}

final inventoryRepositoryProvider = Provider<InventoryRepository>((ref) {
  return InventoryRepository(ref.watch(dioClientProvider));
});
