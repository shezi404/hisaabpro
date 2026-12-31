import 'package:flutter_test/flutter_test.dart';
import 'package:hisaabpro/core/ledger.dart';

void main() {
  test('money formatting Pakistani grouping', () {
    expect(formatRs(1245000), 'Rs 12,450');
    expect(formatRs(123456700), 'Rs 12,34,567');
    expect(formatRs(150), 'Rs 1.50');
    expect(formatRs(-50000), '-Rs 500');
  });
  test('cash sale totals and profit', () {
    final t = totalSale([
      const SaleLine(
        itemId: '1',
        itemName: 'Doodh',
        qtyMilli: 2000,
        unitPricePaisa: 12000,
        costPricePaisa: 10000,
      ),
      const SaleLine(
        itemId: '2',
        itemName: 'Bread',
        qtyMilli: 1000,
        unitPricePaisa: 8000,
        costPricePaisa: 6000,
      ),
    ], paidPaisa: 32000);
    expect(t.totalPaisa, 32000);
    expect(t.duePaisa, 0);
    expect(t.profitPaisa, 6000);
  });
  test('udhaar sale due', () {
    final t = totalSale([
      const SaleLine(
        itemId: '1',
        itemName: 'Chawal',
        qtyMilli: 500,
        unitPricePaisa: 18000,
        costPricePaisa: 15000,
      ),
    ], paidPaisa: 0);
    expect(t.totalPaisa, 9000);
    expect(t.duePaisa, 9000);
  });
  test('bad entries rejected', () {
    expect(() => totalSale([], paidPaisa: 0), throwsArgumentError);
    expect(
      () => totalSale([
        const SaleLine(
          itemId: '1',
          itemName: 'X',
          qtyMilli: 1000,
          unitPricePaisa: 100,
          costPricePaisa: 50,
        ),
      ], paidPaisa: 200),
      throwsArgumentError,
    );
    expect(() => stockAfterSale(1000, 2000, 'Doodh'), throwsArgumentError);
  });
  test('health colors', () {
    expect(
      healthFor(balancePaisa: 0, creditLimitPaisa: 0, daysSinceLastPayment: 99),
      Health.green,
    );
    expect(
      healthFor(
        balancePaisa: 100,
        creditLimitPaisa: 0,
        daysSinceLastPayment: 15,
      ),
      Health.yellow,
    );
    expect(
      healthFor(
        balancePaisa: 100,
        creditLimitPaisa: 0,
        daysSinceLastPayment: 40,
      ),
      Health.red,
    );
    expect(
      healthFor(
        balancePaisa: 200,
        creditLimitPaisa: 100,
        daysSinceLastPayment: 1,
      ),
      Health.red,
    );
  });
}
