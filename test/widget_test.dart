import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:paomar_motors_app/core/utils/decimal_utils.dart';

void main() {
  test('DecimalUtils calculates IGV 18% and Exonerado Amazonía 0% accurately', () {
    final gravado = DecimalUtils.calculateLineTotals(
      unitPrice: Decimal.parse('118.00'),
      qty: Decimal.parse('1'),
      taxAffectation: TaxAffectation.gravado10,
    );
    expect(gravado.subtotal, Decimal.parse('100.00'));
    expect(gravado.igv, Decimal.parse('18.00'));
    expect(gravado.total, Decimal.parse('118.00'));

    final exonerado = DecimalUtils.calculateLineTotals(
      unitPrice: Decimal.parse('85.50'),
      qty: Decimal.parse('2'),
      taxAffectation: TaxAffectation.exoneradoAmazonia20,
    );
    expect(exonerado.subtotal, Decimal.parse('171.00'));
    expect(exonerado.igv, Decimal.zero);
    expect(exonerado.total, Decimal.parse('171.00'));
  });
}
