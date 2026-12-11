import 'package:decimal/decimal.dart';

import '../../../core/utils/decimal_utils.dart';

/// Producto/repuesto/lubricante retornado por `/api/v1/inventory/search`,
/// `/resolve-code` y `/recognize-image`.
class CatalogItem {
  const CatalogItem({
    required this.catalogItemId,
    required this.sku,
    this.oemCode,
    required this.name,
    required this.itemType,
    this.shelfLocation,
    required this.salePrice,
    required this.defaultTaxAffectation,
    required this.physicalQty,
    required this.reservedQty,
    required this.availableQty,
  });

  final String catalogItemId;
  final String sku;
  final String? oemCode;
  final String name;
  final String itemType;
  final String? shelfLocation;
  final Decimal salePrice;
  final TaxAffectation defaultTaxAffectation;
  final Decimal physicalQty;
  final Decimal reservedQty;
  final Decimal availableQty;

  bool get isService => itemType.toUpperCase() == 'SERVICE';

  factory CatalogItem.fromJson(Map<String, dynamic> json) {
    return CatalogItem(
      catalogItemId: json['catalog_item_id']?.toString() ?? '',
      sku: json['sku']?.toString() ?? '',
      oemCode: json['oem_code']?.toString(),
      name: json['name']?.toString() ?? '',
      itemType: json['item_type']?.toString() ?? 'PRODUCT',
      shelfLocation: json['shelf_location']?.toString(),
      salePrice: DecimalUtils.parse(json['sale_price']),
      defaultTaxAffectation: TaxAffectation.fromApi(
        json['default_tax_affectation']?.toString(),
      ),
      physicalQty: DecimalUtils.parse(json['physical_qty']),
      reservedQty: DecimalUtils.parse(json['reserved_qty']),
      availableQty: DecimalUtils.parse(json['available_qty']),
    );
  }
}

class ResolveCodeResult {
  const ResolveCodeResult({
    this.exactMatch,
    required this.suggestions,
  });

  final CatalogItem? exactMatch;
  final List<CatalogItem> suggestions;

  factory ResolveCodeResult.fromJson(Map<String, dynamic> json) {
    final exact = json['exact_match'];
    final rawSuggestions = json['suggestions'] as List<dynamic>? ?? const [];
    return ResolveCodeResult(
      exactMatch: exact is Map<String, dynamic>
          ? CatalogItem.fromJson(exact)
          : null,
      suggestions: rawSuggestions
          .whereType<Map<String, dynamic>>()
          .map(CatalogItem.fromJson)
          .toList(),
    );
  }
}

class RecognizedCandidate {
  const RecognizedCandidate({
    required this.item,
    required this.confidence,
  });

  final CatalogItem item;
  final double confidence; // Porcentaje de confianza ML (no financiero)

  int get confidencePercent => (confidence * 100).round().clamp(0, 100);

  factory RecognizedCandidate.fromJson(Map<String, dynamic> json) {
    return RecognizedCandidate(
      item: CatalogItem.fromJson(json['item'] as Map<String, dynamic>),
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class InventoryCountSession {
  const InventoryCountSession({
    required this.countId,
    required this.status,
    required this.startedAt,
  });

  final String countId;
  final String status;
  final DateTime startedAt;

  factory InventoryCountSession.fromJson(Map<String, dynamic> json) {
    return InventoryCountSession(
      countId: json['count_id']?.toString() ?? '',
      status: json['status']?.toString() ?? 'OPEN',
      startedAt: DateTime.tryParse(json['started_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}

class CountItemResult {
  const CountItemResult({
    required this.itemId,
    required this.systemQty,
    required this.countedQty,
    required this.difference,
  });

  final String itemId;
  final Decimal systemQty;
  final Decimal countedQty;
  final Decimal difference;

  factory CountItemResult.fromJson(Map<String, dynamic> json) {
    return CountItemResult(
      itemId: json['item_id']?.toString() ?? '',
      systemQty: DecimalUtils.parse(json['system_qty']),
      countedQty: DecimalUtils.parse(json['counted_qty']),
      difference: DecimalUtils.parse(json['difference']),
    );
  }
}

class FinalizeCountResult {
  const FinalizeCountResult({
    required this.countId,
    required this.adjustmentsCreated,
    required this.finalizedAt,
  });

  final String countId;
  final int adjustmentsCreated;
  final DateTime finalizedAt;

  factory FinalizeCountResult.fromJson(Map<String, dynamic> json) {
    return FinalizeCountResult(
      countId: json['count_id']?.toString() ?? '',
      adjustmentsCreated: (json['adjustments_created'] as num?)?.toInt() ?? 0,
      finalizedAt: DateTime.tryParse(json['finalized_at']?.toString() ?? '') ??
          DateTime.now(),
    );
  }
}
