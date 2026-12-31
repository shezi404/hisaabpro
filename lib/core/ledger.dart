/// Pure ledger logic for HisaabPro. Money is always integer paisa.
/// No floating point money anywhere (blueprint section 5 rule).

int rupeesToPaisa(num rupees) => (rupees * 100).round();

String formatRs(int paisa) {
  final neg = paisa < 0;
  final abs = paisa.abs();
  final rupees = abs ~/ 100;
  final rem = abs % 100;
  final grouped = _group(rupees.toString());
  final base = rem == 0
      ? 'Rs $grouped'
      : 'Rs $grouped.${rem.toString().padLeft(2, '0')}';
  return neg ? '-$base' : base;
}

String _group(String digits) {
  // Pakistani grouping: last 3, then pairs (1,23,456).
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

class SaleLine {
  final String itemId;
  final String itemName;
  final int qtyMilli; // quantity x1000 so kg/g decimals stay exact
  final int unitPricePaisa;
  final int costPricePaisa;
  const SaleLine({
    required this.itemId,
    required this.itemName,
    required this.qtyMilli,
    required this.unitPricePaisa,
    required this.costPricePaisa,
  });
  int get totalPaisa => (qtyMilli * unitPricePaisa + 500) ~/ 1000;
  int get costTotalPaisa => (qtyMilli * costPricePaisa + 500) ~/ 1000;
}

class SaleTotals {
  final int subtotalPaisa;
  final int discountPaisa;
  final int totalPaisa;
  final int paidPaisa;
  final int duePaisa;
  final int profitPaisa;
  const SaleTotals(
    this.subtotalPaisa,
    this.discountPaisa,
    this.totalPaisa,
    this.paidPaisa,
    this.duePaisa,
    this.profitPaisa,
  );
}

/// Validates and totals a sale. Throws ArgumentError on any bad input so a
/// wrong entry can never silently save (zero-mistake rule).
SaleTotals totalSale(
  List<SaleLine> lines, {
  int discountPaisa = 0,
  required int paidPaisa,
}) {
  if (lines.isEmpty)
    throw ArgumentError('Sale mein kam az kam aik item lazmi hai');
  for (final l in lines) {
    if (l.qtyMilli <= 0)
      throw ArgumentError('${l.itemName}: quantity zero se zyada ho');
    if (l.unitPricePaisa < 0)
      throw ArgumentError('${l.itemName}: price negative nahi ho sakti');
  }
  final subtotal = lines.fold<int>(0, (s, l) => s + l.totalPaisa);
  if (discountPaisa < 0 || discountPaisa > subtotal) {
    throw ArgumentError('Discount total se zyada nahi ho sakta');
  }
  final total = subtotal - discountPaisa;
  if (paidPaisa < 0 || paidPaisa > total) {
    throw ArgumentError('Paid amount total se zyada nahi ho sakta');
  }
  final cost = lines.fold<int>(0, (s, l) => s + l.costTotalPaisa);
  return SaleTotals(
    subtotal,
    discountPaisa,
    total,
    paidPaisa,
    total - paidPaisa,
    total - cost,
  );
}

enum Health { green, yellow, red }

/// Udhaar health from balance age and size (blueprint 8.1, phase-2 simple form;
/// promise history joins in a later phase).
Health healthFor({
  required int balancePaisa,
  required int creditLimitPaisa,
  required int daysSinceLastPayment,
}) {
  if (balancePaisa <= 0) return Health.green;
  if (creditLimitPaisa > 0 && balancePaisa > creditLimitPaisa)
    return Health.red;
  if (daysSinceLastPayment > 30) return Health.red;
  if (daysSinceLastPayment > 10) return Health.yellow;
  return Health.green;
}

String healthReason(Health h, int daysSinceLastPayment) {
  switch (h) {
    case Health.green:
      return 'Theek hai, waqt par deta hai';
    case Health.yellow:
      return '$daysSinceLastPayment din se payment nahi aayi, yaad dilayen';
    case Health.red:
      return 'Bohat din ho gaye, pehle baqaya wasool karen';
  }
}

/// Stock after a sale; throws if it would go negative.
int stockAfterSale(int stockMilli, int soldMilli, String itemName) {
  final left = stockMilli - soldMilli;
  if (left < 0) throw ArgumentError('$itemName ka stock itna nahi hai');
  return left;
}

bool isLowStock(int stockMilli, int reorderMilli) =>
    reorderMilli > 0 && stockMilli <= reorderMilli;
