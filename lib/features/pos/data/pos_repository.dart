import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/network/dio_client.dart';
import '../domain/pos_models.dart';

class PosRepository {
  PosRepository(this._client);

  final DioClient _client;

  Future<CashRegisterStatus> getCashRegisterStatus({
    required String branchId,
  }) async {
    final response = await _client.get<Map<String, dynamic>>(
      '/cash-register/status',
      queryParameters: {'branch_id': branchId},
    );
    return CashRegisterStatus.fromJson(response.data ?? const {});
  }

  Future<List<CustomerItem>> searchCustomers(String query) async {
    final response = await _client.get<List<dynamic>>(
      '/customers/search',
      queryParameters: {'q': query},
    );
    return (response.data ?? const [])
        .whereType<Map<String, dynamic>>()
        .map(CustomerItem.fromJson)
        .toList();
  }

  Future<PosSaleReceipt> emitPosSale({
    required String branchId,
    required String warehouseId,
    required String customerDocType,
    required String customerDocNumber,
    required String customerName,
    required PosDocumentType documentType,
    required String series,
    required int correlative,
    required String idempotencyKey,
    required List<PosCartLine> lines,
  }) async {
    final response = await _client.post<Map<String, dynamic>>(
      '/sales/pos',
      idempotencyKey: idempotencyKey,
      data: {
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'customer_doc_type': customerDocType,
        'customer_doc_number': customerDocNumber,
        'customer_name': customerName,
        'document_type': documentType.apiCode,
        'series': series,
        'correlative': correlative,
        'idempotency_key': idempotencyKey,
        'lines': lines.map((l) => l.toApiJson()).toList(),
      },
    );
    return PosSaleReceipt.fromJson(response.data!);
  }

  Future<File> downloadTicket({
    required String saleId,
    required String format, // 'pdf' o 'escpos'
  }) async {
    final response = await _client.get<List<int>>(
      '/sales/$saleId/ticket',
      queryParameters: {'format': format},
      options: Options(responseType: ResponseType.bytes),
    );
    final dir = await getTemporaryDirectory();
    final ext = format == 'pdf' ? 'pdf' : 'bin';
    final file = File(p.join(dir.path, 'comprobante_$saleId.$ext'));
    await file.writeAsBytes(response.data ?? const []);
    return file;
  }
}

final posRepositoryProvider = Provider<PosRepository>((ref) {
  return PosRepository(ref.watch(dioClientProvider));
});
