import 'package:decimal/decimal.dart';

/// Afectaciones tributarias IGV Perú (SUNAT) soportadas por Paomar Motor's E.I.R.L.
enum TaxAffectation {
  gravado10('Gravado10', 'Gravado (IGV 18%)'),
  exoneradoAmazonia20('ExoneradoAmazonia20', 'Exonerado Amazonía (0%)'),
  inafecto30('Inafecto30', 'Inafecto (0%)');

  const TaxAffectation(this.apiCode, this.label);

  final String apiCode;
  final String label;

  static TaxAffectation fromApi(String? value) {
    switch (value) {
      case 'ExoneradoAmazonia20':
        return TaxAffectation.exoneradoAmazonia20;
      case 'Inafecto30':
        return TaxAffectation.inafecto30;
      case 'Gravado10':
      default:
        return TaxAffectation.gravado10;
    }
  }
}

/// Utilidades estrictas con [Decimal] para evitar errores de punto flotante (`double`).
class DecimalUtils {
  DecimalUtils._();

  static final Decimal zero = Decimal.zero;
  static final Decimal one = Decimal.one;
  static final Decimal igvRate = Decimal.parse('0.18');
  static final Decimal igvFactor = Decimal.parse('1.18');

  /// Parsea de forma segura un valor JSON (`String`, `int`, `num`) a [Decimal].
  static Decimal parse(Object? value, {Decimal? fallback}) {
    if (value == null) return fallback ?? Decimal.zero;
    if (value is Decimal) return value;
    final parsed = Decimal.tryParse(value.toString().trim());
    return parsed ?? (fallback ?? Decimal.zero);
  }

  /// Redondea un [Decimal] a [scale] decimales (2 por defecto para moneda PEN).
  static Decimal round(Decimal value, {int scale = 2}) {
    return Decimal.parse(value.toStringAsFixed(scale));
  }

  /// Formatea un monto en soles peruanos: `S/ 125.50`.
  static String formatPen(Decimal value) {
    return 'S/ ${value.toStringAsFixed(2)}';
  }

  /// Formatea cantidades de stock (elimina ceros decimales innecesarios si es entero).
  static String formatQty(Decimal value) {
    if (value == value.truncate()) {
      return value.toBigInt().toString();
    }
    return value.toStringAsFixed(2);
  }

  /// Calcula base imponible e IGV a partir de un total de línea (precio unitario con IGV incluido si es Gravado10).
  static ({Decimal subtotal, Decimal igv, Decimal total}) calculateLineTotals({
    required Decimal unitPrice,
    required Decimal qty,
    required TaxAffectation taxAffectation,
  }) {
    final total = round(unitPrice * qty);
    if (taxAffectation != TaxAffectation.gravado10) {
      return (subtotal: total, igv: Decimal.zero, total: total);
    }
    // Base = Total / 1.18 (usando Rational de decimal y redondeando a 2 decimales)
    final baseRational = total / igvFactor;
    final subtotal = round(
      baseRational.toDecimal(scaleOnInfinitePrecision: 6),
    );
    final igv = round(total - subtotal);
    return (subtotal: subtotal, igv: igv, total: total);
  }
}
