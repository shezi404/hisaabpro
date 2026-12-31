import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/ledger.dart';

String hashPin(String pin, String salt) =>
    sha256.convert(utf8.encode('$salt:$pin')).toString();

class Item {
  final int id;
  final String name;
  final String unit;
  final int costPaisa;
  final int pricePaisa;
  final int stockMilli;
  final int reorderMilli;
  final String barcode;
  final String category;
  const Item(
    this.id,
    this.name,
    this.unit,
    this.costPaisa,
    this.pricePaisa,
    this.stockMilli,
    this.reorderMilli, [this.barcode = '', this.category = '']);
  factory Item.fromRow(Map<String, Object?> r) => Item(
    r['id'] as int,
    r['name'] as String,
    r['unit'] as String,
    r['cost_paisa'] as int,
    r['price_paisa'] as int,
    r['stock_milli'] as int,
    r['reorder_milli'] as int,
    (r['barcode'] as String?) ?? '',
    (r['category'] as String?) ?? '',
  );
}

class Customer {
  final int id;
  final String name;
  final String phone;
  final int creditLimitPaisa;
  final int balancePaisa;
  final int? lastPaymentMs;
  const Customer(
    this.id,
    this.name,
    this.phone,
    this.creditLimitPaisa,
    this.balancePaisa,
    this.lastPaymentMs,
  );
}

class Store {
  Database? _db;
  Future<Database> get db async {
    _db ??= await openDatabase(
      p.join(await getDatabasesPath(), 'hisaabpro.db'),
      version: 2,
      onUpgrade: (d, oldV, newV) async { await _createV2(d); },
      onCreate: (d, v) async {
        final b = d.batch();
        b.execute('CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)');
        b.execute(
          'CREATE TABLE items(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, unit TEXT NOT NULL DEFAULT \'pcs\', cost_paisa INTEGER NOT NULL DEFAULT 0, price_paisa INTEGER NOT NULL DEFAULT 0, stock_milli INTEGER NOT NULL DEFAULT 0, reorder_milli INTEGER NOT NULL DEFAULT 0, barcode TEXT NOT NULL DEFAULT '', category TEXT NOT NULL DEFAULT '', deleted INTEGER NOT NULL DEFAULT 0)',
        );
        b.execute(
          'CREATE TABLE customers(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT NOT NULL DEFAULT \'\', credit_limit_paisa INTEGER NOT NULL DEFAULT 0, deleted INTEGER NOT NULL DEFAULT 0)',
        );
        b.execute(
          'CREATE TABLE sales(id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER, total_paisa INTEGER NOT NULL, paid_paisa INTEGER NOT NULL, due_paisa INTEGER NOT NULL, discount_paisa INTEGER NOT NULL DEFAULT 0, profit_paisa INTEGER NOT NULL DEFAULT 0, created_ms INTEGER NOT NULL, voided INTEGER NOT NULL DEFAULT 0)',
        );
        b.execute(
          'CREATE TABLE sale_items(id INTEGER PRIMARY KEY AUTOINCREMENT, sale_id INTEGER NOT NULL, item_id INTEGER NOT NULL, item_name TEXT NOT NULL, qty_milli INTEGER NOT NULL, unit_price_paisa INTEGER NOT NULL, cost_paisa INTEGER NOT NULL)',
        );
        b.execute(
          'CREATE TABLE payments(id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER NOT NULL, amount_paisa INTEGER NOT NULL, method TEXT NOT NULL DEFAULT \'cash\', created_ms INTEGER NOT NULL, voided INTEGER NOT NULL DEFAULT 0)',
        );
        b.execute(
          'CREATE TABLE expenses(id INTEGER PRIMARY KEY AUTOINCREMENT, category TEXT NOT NULL, amount_paisa INTEGER NOT NULL, created_ms INTEGER NOT NULL, voided INTEGER NOT NULL DEFAULT 0)',
        );
        b.execute(
          'CREATE TABLE audit(id INTEGER PRIMARY KEY AUTOINCREMENT, action TEXT NOT NULL, detail TEXT NOT NULL, created_ms INTEGER NOT NULL)',
        );
        b.execute('CREATE INDEX idx_sales_created ON sales(created_ms)');
        b.execute(
          'CREATE INDEX idx_payments_customer ON payments(customer_id)',
        );
        await b.commit(noResult: true);
        await _createV2(d);
      },
    );
    return _db!;
  }

  Future<String?> setting(String key) async {
    final r = await (await db).query(
      'settings',
      where: 'key=?',
      whereArgs: [key],
    );
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> setSetting(String key, String value) async => (await db).insert(
    'settings',
    {'key': key, 'value': value},
    conflictAlgorithm: ConflictAlgorithm.replace,
  );

  Future<void> audit(String action, String detail) async =>
      (await db).insert('audit', {
        'action': action,
        'detail': detail,
        'created_ms': DateTime.now().millisecondsSinceEpoch,
      });

  Future<List<Item>> items() async {
    final r = await (await db).query(
      'items',
      where: 'deleted=0',
      orderBy: 'name',
    );
    return r.map(Item.fromRow).toList();
  }

  Future<int> addItem(
    String name,
    String unit,
    int costPaisa,
    int pricePaisa,
    int stockMilli,
    int reorderMilli,
  ) async {
    final id = await (await db).insert('items', {
      'name': name,
      'unit': unit,
      'cost_paisa': costPaisa,
      'price_paisa': pricePaisa,
      'stock_milli': stockMilli,
      'reorder_milli': reorderMilli,
    });
    await audit('item_add', '$name stock ${stockMilli / 1000} $unit');
    return id;
  }

  Future<List<Customer>> customers() async {
    final d = await db;
    final rows = await d.rawQuery('''
      SELECT c.*, COALESCE((SELECT SUM(due_paisa) FROM sales s WHERE s.customer_id=c.id AND s.voided=0),0)
        - COALESCE((SELECT SUM(amount_paisa) FROM payments p WHERE p.customer_id=c.id AND p.voided=0),0) AS balance,
        (SELECT MAX(created_ms) FROM payments p WHERE p.customer_id=c.id AND p.voided=0) AS last_pay
      FROM customers c WHERE c.deleted=0 ORDER BY balance DESC, c.name''');
    return rows
        .map(
          (r) => Customer(
            r['id'] as int,
            r['name'] as String,
            r['phone'] as String,
            r['credit_limit_paisa'] as int,
            (r['balance'] as num).toInt(),
            r['last_pay'] as int?,
          ),
        )
        .toList();
  }

  Future<int> addCustomer(
    String name,
    String phone,
    int creditLimitPaisa,
  ) async {
    final id = await (await db).insert('customers', {
      'name': name,
      'phone': phone,
      'credit_limit_paisa': creditLimitPaisa,
    });
    await audit('customer_add', name);
    return id;
  }

  /// Saves a sale in ONE transaction: stock check + decrement + sale rows.
  /// Any failure rolls everything back, so data can never half-save.
  Future<int> saveSale({
    required List<SaleLine> lines,
    required int discountPaisa,
    required int paidPaisa,
    int? customerId,
  }) async {
    final totals = totalSale(
      lines,
      discountPaisa: discountPaisa,
      paidPaisa: paidPaisa,
    );
    if (totals.duePaisa > 0 && customerId == null) {
      throw ArgumentError('Udhaar ke liye customer chunna lazmi hai');
    }
    final d = await db;
    return d.transaction((txn) async {
      for (final l in lines) {
        final rows = await txn.query(
          'items',
          where: 'id=? AND deleted=0',
          whereArgs: [int.parse(l.itemId)],
        );
        if (rows.isEmpty)
          throw ArgumentError('${l.itemName} stock mein nahi mila');
        final stock = rows.first['stock_milli'] as int;
        final left = stockAfterSale(stock, l.qtyMilli, l.itemName);
        await txn.update(
          'items',
          {'stock_milli': left},
          where: 'id=?',
          whereArgs: [int.parse(l.itemId)],
        );
      }
      final saleId = await txn.insert('sales', {
        'customer_id': customerId,
        'total_paisa': totals.totalPaisa,
        'paid_paisa': totals.paidPaisa,
        'due_paisa': totals.duePaisa,
        'discount_paisa': discountPaisa,
        'profit_paisa': totals.profitPaisa,
        'created_ms': DateTime.now().millisecondsSinceEpoch,
      });
      for (final l in lines) {
        await txn.insert('sale_items', {
          'sale_id': saleId,
          'item_id': int.parse(l.itemId),
          'item_name': l.itemName,
          'qty_milli': l.qtyMilli,
          'unit_price_paisa': l.unitPricePaisa,
          'cost_paisa': l.costPricePaisa,
        });
      }
      await txn.insert('audit', {
        'action': 'sale',
        'detail':
            'Sale #$saleId ${formatRs(totals.totalPaisa)} due ${formatRs(totals.duePaisa)}',
        'created_ms': DateTime.now().millisecondsSinceEpoch,
      });
      return saleId;
    });
  }

  /// Undo last sale: restore stock, void the sale. Never deletes history.
  Future<bool> undoLastSale() async {
    final d = await db;
    final sales = await d.query(
      'sales',
      where: 'voided=0',
      orderBy: 'id DESC',
      limit: 1,
    );
    if (sales.isEmpty) return false;
    final saleId = sales.first['id'] as int;
    await d.transaction((txn) async {
      final lines = await txn.query(
        'sale_items',
        where: 'sale_id=?',
        whereArgs: [saleId],
      );
      for (final l in lines) {
        await txn.rawUpdate(
          'UPDATE items SET stock_milli = stock_milli + ? WHERE id=?',
          [l['qty_milli'], l['item_id']],
        );
      }
      await txn.update(
        'sales',
        {'voided': 1},
        where: 'id=?',
        whereArgs: [saleId],
      );
      await txn.insert('audit', {
        'action': 'sale_undo',
        'detail': 'Sale #$saleId wapis',
        'created_ms': DateTime.now().millisecondsSinceEpoch,
      });
    });
    return true;
  }

  Future<void> addPayment(
    int customerId,
    int amountPaisa,
    String method,
  ) async {
    if (amountPaisa <= 0) throw ArgumentError('Payment zero se zyada ho');
    await (await db).insert('payments', {
      'customer_id': customerId,
      'amount_paisa': amountPaisa,
      'method': method,
      'created_ms': DateTime.now().millisecondsSinceEpoch,
    });
    await audit(
      'payment',
      'Customer $customerId ${formatRs(amountPaisa)} $method',
    );
  }

  Future<void> addExpense(String category, int amountPaisa) async {
    if (amountPaisa <= 0) throw ArgumentError('Kharcha zero se zyada ho');
    await (await db).insert('expenses', {
      'category': category,
      'amount_paisa': amountPaisa,
      'created_ms': DateTime.now().millisecondsSinceEpoch,
    });
    await audit('expense', '$category ${formatRs(amountPaisa)}');
  }

  Future<Map<String, int>> dashboard() async {
    final d = await db;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).millisecondsSinceEpoch;
    Future<int> one(String sql, [List<Object?> args = const []]) async {
      final r = await d.rawQuery(sql, args);
      final v = r.first.values.first;
      return v == null ? 0 : (v as num).toInt();
    }

    final todaySales = await one(
      'SELECT COALESCE(SUM(total_paisa),0) FROM sales WHERE voided=0 AND created_ms>=?',
      [start],
    );
    final todayCash = await one(
      'SELECT COALESCE(SUM(paid_paisa),0) FROM sales WHERE voided=0 AND created_ms>=?',
      [start],
    );
    final todayPayments = await one(
      'SELECT COALESCE(SUM(amount_paisa),0) FROM payments WHERE voided=0 AND created_ms>=?',
      [start],
    );
    final todayExpenses = await one(
      'SELECT COALESCE(SUM(amount_paisa),0) FROM expenses WHERE voided=0 AND created_ms>=?',
      [start],
    );
    final totalDue = await one('''SELECT COALESCE((SELECT SUM(due_paisa) FROM sales WHERE voided=0 AND customer_id IS NOT NULL),0)
      - COALESCE((SELECT SUM(amount_paisa) FROM payments WHERE voided=0),0)''');
    final low = await one(
      'SELECT COUNT(*) FROM items WHERE deleted=0 AND reorder_milli>0 AND stock_milli<=reorder_milli',
    );
    return {
      'todaySales': todaySales,
      'cashInHand': todayCash + todayPayments - todayExpenses,
      'totalDue': totalDue,
      'lowStock': low,
      'todayExpenses': todayExpenses,
    };
  }

  Future<List<Map<String, Object?>>> timeline(int customerId) async {
    final d = await db;
    final sales = await d.query(
      'sales',
      where: 'customer_id=? AND voided=0',
      whereArgs: [customerId],
      orderBy: 'created_ms DESC',
    );
    final pays = await d.query(
      'payments',
      where: 'customer_id=? AND voided=0',
      whereArgs: [customerId],
      orderBy: 'created_ms DESC',
    );
    final all = <Map<String, Object?>>[
      for (final s in sales)
        {
          'kind': 'sale',
          'amount': s['total_paisa'],
          'due': s['due_paisa'],
          'ms': s['created_ms'],
        },
      for (final p in pays)
        {
          'kind': 'payment',
          'amount': p['amount_paisa'],
          'due': 0,
          'ms': p['created_ms'],
        },
    ]..sort((a, b) => (b['ms'] as int).compareTo(a['ms'] as int));
    return all;
  }

  Future<List<Map<String, Object?>>> history() async =>
      (await db).query('audit', orderBy: 'id DESC', limit: 100);
}

Future<void> _createV2(Database d) async {
  final stmts = [
    "CREATE TABLE IF NOT EXISTS suppliers(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT NOT NULL DEFAULT '', deleted INTEGER NOT NULL DEFAULT 0)",
    "CREATE TABLE IF NOT EXISTS supplier_purchases(id INTEGER PRIMARY KEY AUTOINCREMENT, supplier_id INTEGER NOT NULL, total_paisa INTEGER NOT NULL, paid_paisa INTEGER NOT NULL, due_paisa INTEGER NOT NULL, note TEXT NOT NULL DEFAULT '', created_ms INTEGER NOT NULL, voided INTEGER NOT NULL DEFAULT 0)",
    "CREATE TABLE IF NOT EXISTS supplier_payments(id INTEGER PRIMARY KEY AUTOINCREMENT, supplier_id INTEGER NOT NULL, amount_paisa INTEGER NOT NULL, created_ms INTEGER NOT NULL, voided INTEGER NOT NULL DEFAULT 0)",
    "CREATE TABLE IF NOT EXISTS promises(id INTEGER PRIMARY KEY AUTOINCREMENT, customer_id INTEGER NOT NULL, amount_paisa INTEGER NOT NULL, promised_ms INTEGER NOT NULL, status TEXT NOT NULL DEFAULT 'open', created_ms INTEGER NOT NULL)",
    "CREATE TABLE IF NOT EXISTS repairs(id INTEGER PRIMARY KEY AUTOINCREMENT, customer_name TEXT NOT NULL, phone TEXT NOT NULL DEFAULT '', device TEXT NOT NULL, imei TEXT NOT NULL DEFAULT '', fault TEXT NOT NULL DEFAULT '', estimate_paisa INTEGER NOT NULL DEFAULT 0, advance_paisa INTEGER NOT NULL DEFAULT 0, final_paisa INTEGER NOT NULL DEFAULT 0, parts_paisa INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'received', created_ms INTEGER NOT NULL)",
    "CREATE TABLE IF NOT EXISTS phone_units(id INTEGER PRIMARY KEY AUTOINCREMENT, imei TEXT NOT NULL UNIQUE, model TEXT NOT NULL, cost_paisa INTEGER NOT NULL DEFAULT 0, status TEXT NOT NULL DEFAULT 'in_stock', warranty_months INTEGER NOT NULL DEFAULT 0, sold_ms INTEGER, customer_name TEXT NOT NULL DEFAULT '', warranty_end_ms INTEGER)",
    "CREATE TABLE IF NOT EXISTS used_phones(id INTEGER PRIMARY KEY AUTOINCREMENT, seller_name TEXT NOT NULL, seller_phone TEXT NOT NULL DEFAULT '', imei TEXT NOT NULL, model TEXT NOT NULL, price_paisa INTEGER NOT NULL, created_ms INTEGER NOT NULL)",
    "CREATE TABLE IF NOT EXISTS load_wallet(id INTEGER PRIMARY KEY AUTOINCREMENT, network TEXT NOT NULL, opening_paisa INTEGER NOT NULL, loaded_paisa INTEGER NOT NULL, sold_paisa INTEGER NOT NULL, created_ms INTEGER NOT NULL)",
    "CREATE TABLE IF NOT EXISTS cash_days(id INTEGER PRIMARY KEY AUTOINCREMENT, day_ms INTEGER NOT NULL, opening_paisa INTEGER NOT NULL, expected_paisa INTEGER NOT NULL, counted_paisa INTEGER NOT NULL, difference_paisa INTEGER NOT NULL, created_ms INTEGER NOT NULL)",
    "CREATE TABLE IF NOT EXISTS voice_aliases(id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, entity_id INTEGER NOT NULL, alias TEXT NOT NULL, weight INTEGER NOT NULL DEFAULT 1, UNIQUE(kind, entity_id, alias))",
    "CREATE TABLE IF NOT EXISTS returns(id INTEGER PRIMARY KEY AUTOINCREMENT, sale_id INTEGER, item_id INTEGER NOT NULL, qty_milli INTEGER NOT NULL, amount_paisa INTEGER NOT NULL, created_ms INTEGER NOT NULL)",
  ];
  for (final q in stmts) {
    await d.execute(q);
  }
  // v1 -> v2 column adds (ignore if already present)
  for (final q in [
    "ALTER TABLE items ADD COLUMN barcode TEXT NOT NULL DEFAULT ''",
    "ALTER TABLE items ADD COLUMN category TEXT NOT NULL DEFAULT ''",
    "ALTER TABLE expenses ADD COLUMN personal INTEGER NOT NULL DEFAULT 0",
  ]) {
    try {
      await d.execute(q);
    } catch (_) {}
  }
}

extension StoreV2 on Store {
  Future<List<Map<String, Object?>>> suppliers() async {
    final d = await db;
    return d.rawQuery('''SELECT s.*,
      COALESCE((SELECT SUM(due_paisa) FROM supplier_purchases p WHERE p.supplier_id=s.id AND p.voided=0),0)
      - COALESCE((SELECT SUM(amount_paisa) FROM supplier_payments p WHERE p.supplier_id=s.id AND p.voided=0),0) AS balance
      FROM suppliers s WHERE s.deleted=0 ORDER BY balance DESC, s.name''');
  }

  Future<int> addSupplier(String name, String phone) async {
    final id = await (await db)
        .insert('suppliers', {'name': name, 'phone': phone});
    await audit('supplier_add', name);
    return id;
  }

  /// Maal liya: purchase + stock barhao, aik transaction mein.
  Future<void> supplierPurchase({
    required int supplierId,
    required int totalPaisa,
    required int paidPaisa,
    int? itemId,
    int qtyMilli = 0,
    String note = '',
  }) async {
    if (totalPaisa <= 0 || paidPaisa < 0 || paidPaisa > totalPaisa) {
      throw ArgumentError('Purchase amount theek likhen');
    }
    final d = await db;
    await d.transaction((txn) async {
      await txn.insert('supplier_purchases', {
        'supplier_id': supplierId,
        'total_paisa': totalPaisa,
        'paid_paisa': paidPaisa,
        'due_paisa': totalPaisa - paidPaisa,
        'note': note,
        'created_ms': DateTime.now().millisecondsSinceEpoch,
      });
      if (itemId != null && qtyMilli > 0) {
        await txn.rawUpdate(
            'UPDATE items SET stock_milli = stock_milli + ? WHERE id=?',
            [qtyMilli, itemId]);
      }
      await txn.insert('audit', {
        'action': 'supplier_purchase',
        'detail': 'Supplier $supplierId ${formatRs(totalPaisa)}',
        'created_ms': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  Future<void> supplierPayment(int supplierId, int amountPaisa) async {
    if (amountPaisa <= 0) throw ArgumentError('Payment zero se zyada ho');
    await (await db).insert('supplier_payments', {
      'supplier_id': supplierId,
      'amount_paisa': amountPaisa,
      'created_ms': DateTime.now().millisecondsSinceEpoch,
    });
    await audit('supplier_payment', 'Supplier $supplierId ${formatRs(amountPaisa)}');
  }

  Future<Item?> itemByBarcode(String barcode) async {
    final r = await (await db).query('items',
        where: 'barcode=? AND deleted=0', whereArgs: [barcode.trim()]);
    return r.isEmpty ? null : Item.fromRow(r.first);
  }

  Future<void> setBarcode(int itemId, String barcode) async =>
      (await db).update('items', {'barcode': barcode.trim()},
          where: 'id=?', whereArgs: [itemId]);

  Future<List<Item>> reorderList() async {
    final all = await items();
    return all.where((i) => isLowStock(i.stockMilli, i.reorderMilli)).toList();
  }

  /// Reports: profit = sale profit - expenses (personal withdrawal alag).
  Future<Map<String, int>> report(int fromMs, int toMs) async {
    final d = await db;
    Future<int> one(String sql) async {
      final r = await d.rawQuery(sql, [fromMs, toMs]);
      final v = r.first.values.first;
      return v == null ? 0 : (v as num).toInt();
    }

    final sales = await one(
        'SELECT COALESCE(SUM(total_paisa),0) FROM sales WHERE voided=0 AND created_ms>=? AND created_ms<?');
    final gross = await one(
        'SELECT COALESCE(SUM(profit_paisa),0) FROM sales WHERE voided=0 AND created_ms>=? AND created_ms<?');
    final expenses = await one(
        'SELECT COALESCE(SUM(amount_paisa),0) FROM expenses WHERE voided=0 AND personal=0 AND created_ms>=? AND created_ms<?');
    final personal = await one(
        'SELECT COALESCE(SUM(amount_paisa),0) FROM expenses WHERE voided=0 AND personal=1 AND created_ms>=? AND created_ms<?');
    final sv = await d.rawQuery(
        'SELECT COALESCE(SUM(stock_milli*cost_paisa/1000),0) AS v FROM items WHERE deleted=0');
    final stockValue = (sv.first['v'] as num?)?.toInt() ?? 0;
    return {
      'sales': sales,
      'grossProfit': gross,
      'expenses': expenses,
      'personal': personal,
      'netProfit': gross - expenses,
      'stockValue': stockValue,
    };
  }

  Future<List<Map<String, Object?>>> bestSellers() async =>
      (await db).rawQuery('''SELECT si.item_name AS name, SUM(si.qty_milli) AS qty,
        SUM(si.qty_milli*si.unit_price_paisa/1000) AS amount
        FROM sale_items si JOIN sales s ON s.id=si.sale_id WHERE s.voided=0
        GROUP BY si.item_name ORDER BY amount DESC LIMIT 10''');

  Future<List<Map<String, Object?>>> deadStock(int days) async {
    final since =
        DateTime.now().millisecondsSinceEpoch - days * 86400000;
    return (await db).rawQuery('''SELECT i.name, i.stock_milli FROM items i
      WHERE i.deleted=0 AND i.stock_milli>0 AND NOT EXISTS
      (SELECT 1 FROM sale_items si JOIN sales s ON s.id=si.sale_id
       WHERE si.item_id=i.id AND s.voided=0 AND s.created_ms>=?)
      ORDER BY i.name''', [since]);
  }

  Future<void> addPromise(int customerId, int amountPaisa, int promisedMs) async {
    await (await db).insert('promises', {
      'customer_id': customerId,
      'amount_paisa': amountPaisa,
      'promised_ms': promisedMs,
      'created_ms': DateTime.now().millisecondsSinceEpoch,
    });
    await audit('promise', 'Customer $customerId ${formatRs(amountPaisa)}');
  }

  Future<List<Map<String, Object?>>> promises({bool openOnly = true}) async =>
      (await db).rawQuery('''SELECT p.*, c.name AS customer_name FROM promises p
        JOIN customers c ON c.id=p.customer_id
        ${openOnly ? "WHERE p.status='open'" : ''} ORDER BY p.promised_ms''');

  Future<void> setPromiseStatus(int id, String status) async =>
      (await db).update('promises', {'status': status},
          where: 'id=?', whereArgs: [id]);

  Future<int> brokenPromises(int customerId) async {
    final r = await (await db).rawQuery(
        "SELECT COUNT(*) AS c FROM promises WHERE customer_id=? AND status='broken'",
        [customerId]);
    return (r.first['c'] as num).toInt();
  }

  Future<List<int>> paymentTimes(int customerId) async {
    final r = await (await db).query('payments',
        columns: ['created_ms'],
        where: 'customer_id=? AND voided=0',
        whereArgs: [customerId]);
    return r.map((e) => e['created_ms'] as int).toList();
  }

  // Mobile module
  Future<void> addPhoneUnit(String imei, String model, int costPaisa,
      int warrantyMonths) async {
    await (await db).insert('phone_units', {
      'imei': imei.trim(),
      'model': model,
      'cost_paisa': costPaisa,
      'warranty_months': warrantyMonths,
    });
    await audit('phone_add', '$model $imei');
  }

  Future<List<Map<String, Object?>>> phoneUnits() async =>
      (await db).query('phone_units', orderBy: 'id DESC');

  Future<Map<String, Object?>?> warrantyLookup(String imei) async {
    final r = await (await db)
        .query('phone_units', where: 'imei=?', whereArgs: [imei.trim()]);
    return r.isEmpty ? null : r.first;
  }

  Future<void> sellPhoneUnit(int id, String customerName) async {
    final rows =
        await (await db).query('phone_units', where: 'id=?', whereArgs: [id]);
    if (rows.isEmpty) throw ArgumentError('Phone nahi mila');
    final months = rows.first['warranty_months'] as int;
    final now = DateTime.now();
    await (await db).update(
        'phone_units',
        {
          'status': 'sold',
          'customer_name': customerName,
          'sold_ms': now.millisecondsSinceEpoch,
          'warranty_end_ms':
              DateTime(now.year, now.month + months, now.day)
                  .millisecondsSinceEpoch,
        },
        where: 'id=?',
        whereArgs: [id]);
    await audit('phone_sold', '${rows.first['model']} -> $customerName');
  }

  Future<void> addRepair(Map<String, Object?> r) async {
    await (await db).insert('repairs', {
      ...r,
      'created_ms': DateTime.now().millisecondsSinceEpoch,
    });
    await audit('repair_add', '${r['device']} ${r['customer_name']}');
  }

  Future<List<Map<String, Object?>>> repairs() async =>
      (await db).query('repairs', orderBy: 'id DESC');

  Future<void> setRepairStatus(int id, String status,
      {int finalPaisa = 0, int partsPaisa = 0}) async {
    await (await db).update(
        'repairs',
        {
          'status': status,
          if (finalPaisa > 0) 'final_paisa': finalPaisa,
          if (partsPaisa > 0) 'parts_paisa': partsPaisa,
        },
        where: 'id=?',
        whereArgs: [id]);
    await audit('repair_status', 'Repair $id $status');
  }

  Future<void> addUsedPhone(String seller, String phone, String imei,
      String model, int pricePaisa) async {
    final d = await db;
    await d.transaction((txn) async {
      await txn.insert('used_phones', {
        'seller_name': seller,
        'seller_phone': phone,
        'imei': imei.trim(),
        'model': model,
        'price_paisa': pricePaisa,
        'created_ms': DateTime.now().millisecondsSinceEpoch,
      });
      await txn.insert(
          'phone_units',
          {
            'imei': imei.trim(),
            'model': model,
            'cost_paisa': pricePaisa,
            'status': 'in_stock',
            'warranty_months': 0,
          },
          conflictAlgorithm: ConflictAlgorithm.ignore);
      await txn.insert('audit', {
        'action': 'used_phone',
        'detail': '$model $imei ${formatRs(pricePaisa)}',
        'created_ms': DateTime.now().millisecondsSinceEpoch,
      });
    });
  }

  Future<void> addLoad(String network, int opening, int loaded, int sold) async {
    await (await db).insert('load_wallet', {
      'network': network,
      'opening_paisa': opening,
      'loaded_paisa': loaded,
      'sold_paisa': sold,
      'created_ms': DateTime.now().millisecondsSinceEpoch,
    });
    await audit('load_wallet', network);
  }

  Future<List<Map<String, Object?>>> loadWallet() async =>
      (await db).query('load_wallet', orderBy: 'id DESC', limit: 30);

  Future<void> nightClosing(int opening, int counted) async {
    final dash = await dashboard();
    final expected = opening + dash['cashInHand']!;
    await (await db).insert('cash_days', {
      'day_ms': DateTime.now().millisecondsSinceEpoch,
      'opening_paisa': opening,
      'expected_paisa': expected,
      'counted_paisa': counted,
      'difference_paisa': counted - expected,
      'created_ms': DateTime.now().millisecondsSinceEpoch,
    });
    await audit('night_closing',
        'Expected ${formatRs(expected)} counted ${formatRs(counted)}');
  }

  Future<void> learnAlias(String kind, int entityId, String alias) async {
    await (await db).rawInsert(
        '''INSERT INTO voice_aliases(kind, entity_id, alias, weight) VALUES(?,?,?,1)
           ON CONFLICT(kind, entity_id, alias) DO UPDATE SET weight=weight+1''',
        [kind, entityId, alias.toLowerCase().trim()]);
  }

  Future<Map<String, int>> aliases(String kind, List<int> idsInOrder) async {
    final r = await (await db)
        .query('voice_aliases', where: 'kind=?', whereArgs: [kind]);
    final out = <String, int>{};
    for (final row in r) {
      final idx = idsInOrder.indexOf(row['entity_id'] as int);
      if (idx >= 0) out[row['alias'] as String] = idx;
    }
    return out;
  }

  /// Full backup JSON (all tables). Restore replaces in ONE transaction.
  Future<String> exportJson() async {
    final d = await db;
    final tables = [
      'settings', 'items', 'customers', 'sales', 'sale_items', 'payments',
      'expenses', 'audit', 'suppliers', 'supplier_purchases',
      'supplier_payments', 'promises', 'repairs', 'phone_units',
      'used_phones', 'load_wallet', 'cash_days', 'voice_aliases', 'returns'
    ];
    final out = <String, Object?>{'app': 'hisaabpro', 'version': 2};
    for (final t in tables) {
      out[t] = await d.query(t);
    }
    return jsonEncode(out);
  }

  Future<void> importJson(String text) async {
    final j = jsonDecode(text) as Map<String, dynamic>;
    if (j['app'] != 'hisaabpro') {
      throw const FormatException('Ye HisaabPro ka data nahi hai');
    }
    final d = await db;
    await d.transaction((txn) async {
      for (final t in j.keys.where((k) => k != 'app' && k != 'version')) {
        await txn.delete(t);
        for (final row in (j[t] as List)) {
          await txn.insert(
              t, Map<String, Object?>.from(row as Map),
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
    });
  }
}
