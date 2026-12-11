import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';
import '../../inventory/domain/inventory_models.dart';

enum PosDocumentType {
  boleta('03', 'Boleta', 'B001'),
  factura('01', 'Factura', 'F001'),
  notaVenta('NV', 'Nota de Venta', 'NV01');

  const PosDocumentType(this.apiCode, this.label, this.defaultSeries);

  final String apiCode;
  final String label;
  final String defaultSeries;
}

class CashRegisterStatus {
  const CashRegisterStatus({
    required this.isOpen,
    this.sessionId,
    this.openedAt,
  });

  final bool isOpen;
  final String? sessionId;
  final DateTime? openedAt;

  factory CashRegisterStatus.fromJson(Map<String, dynamic> json) {
    return CashRegisterStatus(
      isOpen: json['is_open'] == true,
      sessionId: json['session_id']?.toString(),
      openedAt: DateTime.tryParse(json['opened_at']?.toString() ?? ''),
    );
  }
}

class CustomerItem {
  const CustomerItem({
    required this.id,
    required this.docType,
    required this.docNumber,
    required this.name,
    this.phone,
    required this.vehicles,
  });

  final String id;
  final String docType;
  final String docNumber;
  final String name;
  final String? phone;
  final List<String> vehicles;

  factory CustomerItem.fromJson(Map<String, dynamic> json) {
    final rawVehicles = json['vehicles'] as List<dynamic>? ?? const [];
    return CustomerItem(
      id: json['id']?.toString() ?? '',
      docType: json['doc_type']?.toString() ?? 'DNI',
      docNumber: json['doc_number']?.toString() ?? '',
      name: json['name']?.toString() ?? '',
      phone: json['phone']?.toString(),
      vehicles: rawVehicles.map((v) => v.toString()).toList(),
    );
  }
}

class PosCartLine {
  PosCartLine({
    required this.item,
    required this.qty,
    required this.unitPrice,
    required this.taxAffectation,
  });

  final CatalogItem item;
  Decimal qty;
  Decimal unitPrice;
  TaxAffectation taxAffectation;

  ({Decimal subtotal, Decimal igv, Decimal total}) get totals =>
      DecimalUtils.calculateLineTotals(
        unitPrice: unitPrice,
        qty: qty,
        taxAffectation: taxAffectation,
      );

  Map<String, dynamic> toApiJson() => {
        'catalog_item_id': item.catalogItemId,
        'description': item.name,
        'is_service': item.isService,
        'qty': qty.toString(),
        'unit_price': unitPrice.toStringAsFixed(2),
        'tax_affectation': taxAffectation.apiCode,
      };
}

class PosSaleReceipt {
  const PosSaleReceipt({
    required this.saleId,
    this.electronicDocumentId,
    this.outboxEventId,
    required this.grandTotal,
  });

  final String saleId;
  final String? electronicDocumentId;
  final String? outboxEventId;
  final Decimal grandTotal;

  factory PosSaleReceipt.fromJson(Map<String, dynamic> json) {
    return PosSaleReceipt(
      saleId: json['sale_id']?.toString() ?? '',
      electronicDocumentId: json['electronic_document_id']?.toString(),
      outboxEventId: json['outbox_event_id']?.toString(),
      grandTotal: DecimalUtils.parse(json['grand_total']),
    );
  }
}
