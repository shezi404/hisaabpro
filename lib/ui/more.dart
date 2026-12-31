import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/extra.dart';
import '../core/ledger.dart';
import '../core/voice.dart';
import '../data/store.dart';
import '../main.dart' show store, emerald, dec;

void snack(BuildContext c, String m) =>
    ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(m)));

Future<void> showText(BuildContext c, String title, String text) =>
    showDialog(
      context: c,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 600,
          child: SingleChildScrollView(child: SelectableText(text)),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: text));
              snack(c, 'Copy ho gaya');
            },
            child: const Text('Copy Karen'),
          ),
          TextButton(
              onPressed: () => Navigator.pop(c), child: const Text('Band')),
        ],
      ),
    );

int rs(TextEditingController c) =>
    rupeesToPaisa(double.tryParse(c.text.trim()) ?? 0);

class MorePage extends StatelessWidget {
  const MorePage({super.key});
  @override
  Widget build(BuildContext context) {
    final tiles = <(IconData, String, String, Widget)>[
      (Icons.mic, 'Voice Entry', 'Bol kar / likh kar hisaab', const VoicePage()),
      (Icons.local_shipping, 'Suppliers', 'Maal liya, supplier khata',
          const SuppliersPage()),
      (Icons.bar_chart, 'Reports', 'Profit, best sellers, dead stock',
          const ReportsPage()),
      (Icons.phone_android, 'Mobile Module', 'IMEI, warranty, repair, load',
          const MobilePage()),
      (Icons.handshake, 'Promises', 'Wada kab denge', const PromisesPage()),
      (Icons.nightlight, 'Night Closing', 'Cash gin kar band karen',
          const ClosingPage()),
      (Icons.backup, 'Backup / Export', 'Encrypted backup, CSV, Excel',
          const BackupPage()),
      (Icons.qr_code_scanner, 'Barcode', 'Code likhen/scan, item milega', const BarcodePage()),
      (Icons.settings, 'Settings', 'Helper PIN, roles', const SettingsPage()),
    ];
    return Scaffold(
      appBar: AppBar(title: const Text('More — Sab Features')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final t in tiles)
            Card(
              child: ListTile(
                leading: Icon(t.$1, color: emerald, size: 32),
                title: Text(t.$2,
                    style: const TextStyle(
                        fontSize: 18, fontWeight: FontWeight.w600)),
                subtitle: Text(t.$3),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                    context, MaterialPageRoute(builder: (_) => t.$4)),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------- Voice ----------------
class VoicePage extends StatefulWidget {
  const VoicePage({super.key});
  @override
  State<VoicePage> createState() => _VoicePageState();
}

class _VoicePageState extends State<VoicePage> {
  final heard = TextEditingController();
  VoiceDraft? draft;
  List<Item> items = [];
  List<Customer> customers = [];

  Future<void> parse() async {
    items = await store.items();
    customers = await store.customers();
    final ia = await store.aliases('item', items.map((e) => e.id).toList());
    final ca =
        await store.aliases('customer', customers.map((e) => e.id).toList());
    setState(() => draft = parseVoice(
          heard.text,
          items.map((e) => e.name).toList(),
          customers.map((e) => e.name).toList(),
          itemAliases: ia,
          customerAliases: ca,
        ));
  }

  Future<void> save() async {
    final d = draft!;
    try {
      if (d.intent == VoiceIntent.payment &&
          d.customerIndex != null &&
          d.amountRupees != null) {
        await store.addPayment(
            customers[d.customerIndex!].id, d.amountRupees! * 100, 'cash');
      } else if (d.intent == VoiceIntent.expense && d.amountRupees != null) {
        await store.addExpense('Voice kharcha', d.amountRupees! * 100);
      } else if ((d.intent == VoiceIntent.cashSale ||
              d.intent == VoiceIntent.creditSale) &&
          d.itemIndex != null) {
        final item = items[d.itemIndex!];
        final amount = d.amountRupees != null
            ? d.amountRupees! * 100
            : item.pricePaisa;
        await store.saveSale(
          lines: [
            SaleLine(
                itemId: '${item.id}',
                itemName: item.name,
                qtyMilli: 1000,
                unitPricePaisa: amount,
                costPricePaisa: item.costPaisa)
          ],
          discountPaisa: 0,
          paidPaisa: d.intent == VoiceIntent.cashSale ? amount : 0,
          customerId:
              d.customerIndex != null ? customers[d.customerIndex!].id : null,
        );
      } else {
        snack(context, 'Poori baat samajh nahi aayi, fields check karen');
        return;
      }
      // learning: remember heard words for this entity
      if (d.itemIndex != null) {
        await store.learnAlias('item', items[d.itemIndex!].id, heard.text);
      }
      if (mounted) snack(context, 'Save ho gaya ✅');
      setState(() => draft = null);
    } catch (e) {
      if (mounted) snack(context, '$e');
    }
  }

  @override
  Widget build(BuildContext context) {
    final d = draft;
    return Scaffold(
      appBar: AppBar(title: const Text('Voice Entry — Bol Kar Hisaab')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const CircleAvatar(
            radius: 44,
            backgroundColor: emerald,
            child: Icon(Icons.mic, size: 48, color: Colors.white)),
        const SizedBox(height: 10),
        const Text(
          'Offline voice model is build mein bundled nahi hai, is liye abhi boli hui baat yahan likhen ya keyboard ki voice typing use karen. Samajhne wala hissa (Urdu numbers, intent, naam matching) poora offline kaam karta hai.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: 16),
        TextField(
          controller: heard,
          decoration: dec('Misal: Ahmed ne paanch sau ka charger udhaar liya'),
          maxLines: 2,
        ),
        const SizedBox(height: 12),
        FilledButton(onPressed: parse, child: const Text('Samjhen (Parse)')),
        if (d != null) ...[
          const SizedBox(height: 20),
          Card(
            color: const Color(0xFFECFDF5),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Confirm karen — ye save hoga:',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold)),
                    Text('Kaam: ${d.intent.name}'),
                    if (d.customerIndex != null)
                      Text('Customer: ${customers[d.customerIndex!].name}'),
                    if (d.itemIndex != null)
                      Text('Item: ${items[d.itemIndex!].name}'),
                    if (d.amountRupees != null)
                      Text('Amount: ${formatRs(d.amountRupees! * 100)}'),
                    Text(
                        'Confidence: ${(d.confidence * 100).round()}%${d.needsChoice ? ' — check kar lein' : ''}'),
                  ]),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: save, child: const Text('Save Karen')),
        ],
      ]),
    );
  }
}

// ---------------- Suppliers ----------------
class SuppliersPage extends StatefulWidget {
  const SuppliersPage({super.key});
  @override
  State<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends State<SuppliersPage> {
  List<Map<String, Object?>> rows = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await store.suppliers();
    if (mounted) setState(() => rows = r);
  }

  Future<void> add() async {
    final name = TextEditingController(), phone = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: const Text('Naya Supplier'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: dec('Naam')),
          TextField(controller: phone, decoration: dec('Phone')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await store.addSupplier(name.text.trim(), phone.text.trim());
      load();
    }
  }

  Future<void> purchase(Map<String, Object?> s) async {
    final total = TextEditingController(), paid = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${s['name']} se maal liya'),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(
              controller: total,
              keyboardType: TextInputType.number,
              decoration: dec('Kul amount (Rs)')),
          TextField(
              controller: paid,
              keyboardType: TextInputType.number,
              decoration: dec('Abhi diye (Rs)')),
        ]),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await store.supplierPurchase(
            supplierId: s['id'] as int,
            totalPaisa: rs(total),
            paidPaisa: rs(paid));
        load();
      } catch (e) {
        if (mounted) snack(context, '$e');
      }
    }
  }

  Future<void> pay(Map<String, Object?> s) async {
    final amt = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${s['name']} ko payment'),
        content: TextField(
            controller: amt,
            keyboardType: TextInputType.number,
            decoration: dec('Amount (Rs)')),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok == true) {
      await store.supplierPayment(s['id'] as int, rs(amt));
      load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Suppliers')),
        floatingActionButton:
            FloatingActionButton(onPressed: add, child: const Icon(Icons.add)),
        body: ListView(children: [
          for (final s in rows)
            Card(
              child: ListTile(
                title: Text('${s['name']}',
                    style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(
                    'Dena hai: ${formatRs((s['balance'] as num).toInt())}'),
                trailing: Wrap(spacing: 4, children: [
                  IconButton(
                      icon: const Icon(Icons.shopping_bag),
                      tooltip: 'Maal liya',
                      onPressed: () => purchase(s)),
                  IconButton(
                      icon: const Icon(Icons.payments),
                      tooltip: 'Payment',
                      onPressed: () => pay(s)),
                ]),
              ),
            ),
          Padding(
            padding: const EdgeInsets.all(16),
            child: FilledButton(
              onPressed: () async {
                final low = await store.reorderList();
                if (!context.mounted) return;
                showText(
                    context,
                    'Reorder List (supplier ko bhejen)',
                    low.isEmpty
                        ? 'Koi item low nahi hai'
                        : low
                            .map((i) =>
                                '${i.name}: ${i.stockMilli / 1000} ${i.unit} baqi')
                            .join('\n'));
              },
              child: const Text('Reorder List Banayen'),
            ),
          ),
        ]),
      );
}

// ---------------- Reports ----------------
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  Map<String, int>? r;
  List<Map<String, Object?>> best = [], dead = [];
  int days = 30;
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final rep = await store.report(now - days * 86400000, now + 86400000);
    final b = await store.bestSellers();
    final d = await store.deadStock(30);
    if (mounted) {
      setState(() {
        r = rep;
        best = b;
        dead = d;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rep = r;
    return Scaffold(
      appBar: AppBar(title: const Text('Reports')),
      body: rep == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              SegmentedButton<int>(
                segments: const [
                  ButtonSegment(value: 1, label: Text('Aaj')),
                  ButtonSegment(value: 7, label: Text('7 din')),
                  ButtonSegment(value: 30, label: Text('30 din')),
                ],
                selected: {days},
                onSelectionChanged: (s) {
                  days = s.first;
                  load();
                },
              ),
              const SizedBox(height: 16),
              for (final e in [
                ('Kul Sale', rep['sales']!),
                ('Gross Profit', rep['grossProfit']!),
                ('Kharchay', rep['expenses']!),
                ('Net Profit (asal munafa)', rep['netProfit']!),
                ('Ghar kharcha (alag)', rep['personal']!),
                ('Stock ki qeemat', rep['stockValue']!),
              ])
                Card(
                    child: ListTile(
                        title: Text(e.$1),
                        trailing: Text(formatRs(e.$2),
                            style: const TextStyle(
                                fontSize: 17, fontWeight: FontWeight.bold)))),
              const SizedBox(height: 16),
              const Text('Best Sellers',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              for (final b in best)
                ListTile(
                    title: Text('${b['name']}'),
                    trailing:
                        Text(formatRs((b['amount'] as num).toInt()))),
              const Text('Dead Stock (30 din se nahi bika)',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
              for (final d in dead)
                ListTile(
                    title: Text('${d['name']}'),
                    trailing: Text('${(d['stock_milli'] as int) / 1000} baqi')),
            ]),
    );
  }
}

// ---------------- Mobile module ----------------
class MobilePage extends StatefulWidget {
  const MobilePage({super.key});
  @override
  State<MobilePage> createState() => _MobilePageState();
}

class _MobilePageState extends State<MobilePage> {
  List<Map<String, Object?>> phones = [], repairs = [], loads = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final p = await store.phoneUnits();
    final r = await store.repairs();
    final l = await store.loadWallet();
    if (mounted) {
      setState(() {
        phones = p;
        repairs = r;
        loads = l;
      });
    }
  }

  Future<Map<String, String>?> form(String title, List<String> fields) async {
    final ctrls = {for (final f in fields) f: TextEditingController()};
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            for (final f in fields)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: TextField(controller: ctrls[f], decoration: dec(f)),
              ),
          ]),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Save')),
        ],
      ),
    );
    if (ok != true) return null;
    return {for (final f in fields) f: ctrls[f]!.text.trim()};
  }

  int num(String? s) => rupeesToPaisa(double.tryParse(s ?? '') ?? 0);

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Mobile Module')),
        body: ListView(padding: const EdgeInsets.all(16), children: [
          Wrap(spacing: 8, runSpacing: 8, children: [
            FilledButton(
                onPressed: () async {
                  final f = await form('Naya Phone (IMEI)',
                      ['Model', 'IMEI', 'Cost Rs', 'Warranty months']);
                  if (f == null) return;
                  if (!validImei(f['IMEI']!)) {
                    if (mounted) {
                      snack(context, 'IMEI theek nahi lagta (15 digit check)');
                    }
                  }
                  await store.addPhoneUnit(f['IMEI']!, f['Model']!,
                      num(f['Cost Rs']), int.tryParse(f['Warranty months']!) ?? 0);
                  load();
                },
                child: const Text('Phone Add')),
            FilledButton(
                onPressed: () async {
                  final f = await form('Warranty Check', ['IMEI']);
                  if (f == null || !mounted) return;
                  final w = await store.warrantyLookup(f['IMEI']!);
                  showText(context, 'Warranty',
                      w == null ? 'Ye IMEI nahi mila' : '$w');
                },
                child: const Text('Warranty Check')),
            FilledButton(
                onPressed: () async {
                  final f = await form('Repair Job', [
                    'Customer', 'Phone', 'Device', 'IMEI', 'Fault',
                    'Estimate Rs', 'Advance Rs'
                  ]);
                  if (f == null) return;
                  await store.addRepair({
                    'customer_name': f['Customer'],
                    'phone': f['Phone'],
                    'device': f['Device'],
                    'imei': f['IMEI'],
                    'fault': f['Fault'],
                    'estimate_paisa': num(f['Estimate Rs']),
                    'advance_paisa': num(f['Advance Rs']),
                  });
                  load();
                },
                child: const Text('Repair Add')),
            FilledButton(
                onPressed: () async {
                  final f = await form('Used Phone Kharida', [
                    'Seller name', 'Seller phone', 'Model', 'IMEI', 'Price Rs'
                  ]);
                  if (f == null) return;
                  await store.addUsedPhone(f['Seller name']!,
                      f['Seller phone']!, f['IMEI']!, f['Model']!,
                      num(f['Price Rs']));
                  load();
                  if (mounted) {
                    snack(context,
                        'Note: device stolen/blocked na ho, pehle verify karen');
                  }
                },
                child: const Text('Used Phone')),
            FilledButton(
                onPressed: () async {
                  final f = await form('Load Wallet',
                      ['Network', 'Opening Rs', 'Loaded Rs', 'Sold Rs']);
                  if (f == null) return;
                  await store.addLoad(f['Network']!, num(f['Opening Rs']),
                      num(f['Loaded Rs']), num(f['Sold Rs']));
                  load();
                },
                child: const Text('Load Wallet')),
          ]),
          const SizedBox(height: 20),
          const Text('Phones (IMEI stock)',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          for (final p in phones)
            Card(
                child: ListTile(
              title: Text('${p['model']} — ${p['status']}'),
              subtitle: Text(
                  'IMEI ${p['imei']}${p['customer_name'] != '' ? ' • ${p['customer_name']}' : ''}'),
              trailing: p['status'] == 'in_stock'
                  ? TextButton(
                      onPressed: () async {
                        final f = await form('Phone Bika', ['Customer name']);
                        if (f != null) {
                          await store.sellPhoneUnit(
                              p['id'] as int, f['Customer name']!);
                          load();
                        }
                      },
                      child: const Text('Bika'))
                  : null,
            )),
          const Text('Repairs',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          for (final r in repairs)
            Card(
                child: ListTile(
              title: Text('${r['device']} — ${r['status']}'),
              subtitle: Text(
                  '${r['customer_name']} • ${r['fault']} • Advance ${formatRs(r['advance_paisa'] as int)}'),
              trailing: PopupMenuButton<String>(
                onSelected: (s) async {
                  await store.setRepairStatus(r['id'] as int, s);
                  load();
                },
                itemBuilder: (_) => [
                  for (final s in [
                    'received', 'in_repair', 'ready', 'delivered', 'cancelled'
                  ])
                    PopupMenuItem(value: s, child: Text(s)),
                ],
              ),
            )),
          const Text('Load Wallet',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
          for (final l in loads)
            ListTile(
              title: Text('${l['network']}'),
              subtitle: Text(
                  'Closing: ${formatRs((l['opening_paisa'] as int) + (l['loaded_paisa'] as int) - (l['sold_paisa'] as int))}'),
            ),
        ]),
      );
}

// ---------------- Promises ----------------
class PromisesPage extends StatefulWidget {
  const PromisesPage({super.key});
  @override
  State<PromisesPage> createState() => _PromisesPageState();
}

class _PromisesPageState extends State<PromisesPage> {
  List<Map<String, Object?>> rows = [];
  @override
  void initState() {
    super.initState();
    load();
  }

  Future<void> load() async {
    final r = await store.promises();
    if (mounted) setState(() => rows = r);
  }

  Future<void> add() async {
    final customers = await store.customers();
    if (!mounted || customers.isEmpty) {
      if (mounted) snack(context, 'Pehle customer add karen');
      return;
    }
    var sel = customers.first;
    final amt = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Wada (Promise to pay)'),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            DropdownButton<Customer>(
              value: sel,
              isExpanded: true,
              items: [
                for (final cu in customers)
                  DropdownMenuItem(value: cu, child: Text(cu.name))
              ],
              onChanged: (v) => setS(() => sel = v!),
            ),
            TextField(
                controller: amt,
                keyboardType: TextInputType.number,
                decoration: dec('Amount Rs (7 din baad)')),
          ]),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(c, true),
                child: const Text('Save')),
          ],
        ),
      ),
    );
    if (ok == true) {
      await store.addPromise(sel.id, rs(amt),
          DateTime.now().add(const Duration(days: 7)).millisecondsSinceEpoch);
      load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Promises — Waday')),
        floatingActionButton:
            FloatingActionButton(onPressed: add, child: const Icon(Icons.add)),
        body: ListView(children: [
          for (final p in rows)
            Card(
                child: ListTile(
              title: Text(
                  '${p['customer_name']} — ${formatRs(p['amount_paisa'] as int)}'),
              subtitle: Text(
                  'Date: ${DateTime.fromMillisecondsSinceEpoch(p['promised_ms'] as int).toString().substring(0, 10)}'),
              trailing: Wrap(children: [
                IconButton(
                    icon: const Icon(Icons.check, color: Colors.green),
                    tooltip: 'Wada poora',
                    onPressed: () async {
                      await store.setPromiseStatus(p['id'] as int, 'kept');
                      load();
                    }),
                IconButton(
                    icon: const Icon(Icons.close, color: Colors.red),
                    tooltip: 'Wada toota',
                    onPressed: () async {
                      await store.setPromiseStatus(p['id'] as int, 'broken');
                      load();
                    }),
              ]),
            )),
        ]),
      );
}

// ---------------- Night closing ----------------
class ClosingPage extends StatelessWidget {
  const ClosingPage({super.key});
  @override
  Widget build(BuildContext context) {
    final opening = TextEditingController(), counted = TextEditingController();
    return Scaffold(
      appBar: AppBar(title: const Text('Night Closing')),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(children: [
          TextField(
              controller: opening,
              keyboardType: TextInputType.number,
              decoration: dec('Subah ka cash (Opening Rs)')),
          const SizedBox(height: 12),
          TextField(
              controller: counted,
              keyboardType: TextInputType.number,
              decoration: dec('Ab gin kar cash (Counted Rs)')),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: () async {
              await store.nightClosing(rs(opening), rs(counted));
              if (context.mounted) snack(context, 'Closing save ho gayi ✅');
            },
            child: const Text('Closing Save Karen'),
          ),
        ]),
      ),
    );
  }
}

// ---------------- Backup / Export ----------------
class BackupPage extends StatelessWidget {
  const BackupPage({super.key});
  @override
  Widget build(BuildContext context) {
    final pass = TextEditingController();
    final restore = TextEditingController();
    return Scaffold(
      appBar: AppBar(title: const Text('Backup / Export')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        TextField(
            controller: pass,
            obscureText: true,
            decoration: dec('Backup password (PIN se alag rakhen)')),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            if (pass.text.length < 4) {
              snack(context, 'Password kam az kam 4 harf');
              return;
            }
            final enc = encryptBackup(await store.exportJson(), pass.text);
            if (context.mounted) {
              showText(context, 'Encrypted Backup (.hpbackup text)', enc);
            }
          },
          child: const Text('Encrypted Backup Banayen'),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            final items = await store.items();
            final rows = <List<Object?>>[
              ['name', 'unit', 'cost_rs', 'price_rs', 'stock', 'barcode'],
              for (final i in items)
                [i.name, i.unit, i.costPaisa / 100, i.pricePaisa / 100,
                 i.stockMilli / 1000, i.barcode]
            ];
            if (context.mounted) {
              showText(context, 'Items CSV (Excel mein khulegi)', toCsv(rows));
            }
          },
          child: const Text('Items CSV Export'),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            final customers = await store.customers();
            final rows = <List<Object?>>[
              ['name', 'phone', 'balance_rs'],
              for (final c in customers) [c.name, c.phone, c.balancePaisa / 100]
            ];
            if (context.mounted) {
              showText(context, 'Customers Excel (.xls text)',
                  toExcelXml('Customers', rows));
            }
          },
          child: const Text('Customers Excel Export'),
        ),
        const Divider(height: 32),
        const Text('Restore: backup text yahan paste karen, password oopar likhen',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        TextField(controller: restore, maxLines: 4, decoration: dec('Backup text')),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            try {
              final plain = decryptBackup(restore.text.trim(), pass.text);
              await store.importJson(plain);
              if (context.mounted) snack(context, 'Restore ho gaya ✅');
            } catch (e) {
              if (context.mounted) snack(context, '$e');
            }
          },
          child: const Text('Restore Karen'),
        ),
        const Divider(height: 32),
        const Text('CSV Import (items): har line name,unit,cost,price,stock',
            style: TextStyle(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        _CsvImport(),
      ]),
    );
  }
}

class _CsvImport extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final c = TextEditingController();
    return Column(children: [
      TextField(controller: c, maxLines: 4, decoration: dec('CSV paste karen')),
      const SizedBox(height: 8),
      FilledButton(
        onPressed: () async {
          var added = 0;
          for (final row in parseCsv(c.text)) {
            if (row.length < 5 || row[0].toLowerCase() == 'name') continue;
            await store.addItem(
              row[0].trim(),
              row[1].trim().isEmpty ? 'pcs' : row[1].trim(),
              rupeesToPaisa(double.tryParse(row[2]) ?? 0),
              rupeesToPaisa(double.tryParse(row[3]) ?? 0),
              ((double.tryParse(row[4]) ?? 0) * 1000).round(),
              0,
            );
            added++;
          }
          if (context.mounted) snack(context, '$added items import ho gaye');
        },
        child: const Text('Import Karen'),
      ),
    ]);
  }
}

// ---------------- Settings / roles ----------------
class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final helperPin = TextEditingController();
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Roles: Owner (sab kuch) / Helper (sirf sale + payment, '
            'profit aur settings nahi). Helper PIN set karen:'),
        const SizedBox(height: 12),
        TextField(
            controller: helperPin,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            decoration: dec('Helper PIN (4-6 number)')),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: () async {
            if (helperPin.text.length < 4) {
              snack(context, 'PIN 4 se 6 number');
              return;
            }
            final salt = DateTime.now().microsecondsSinceEpoch.toString();
            await store.setSetting('helper_salt', salt);
            await store.setSetting(
                'helper_pin_hash', hashPin(helperPin.text, salt));
            if (context.mounted) snack(context, 'Helper PIN set ho gaya');
          },
          child: const Text('Helper PIN Save'),
        ),
        const SizedBox(height: 20),
        const Text('App koi payment process nahi karti, paisa app mein nahi '
            'rakha jata. Data sirf is device par hai, internet nahi chahiye.'),
      ]),
    );
  }
}

// ---------------- Barcode (manual / USB scanner keyboard input) ----------------
class BarcodePage extends StatefulWidget {
  const BarcodePage({super.key});
  @override
  State<BarcodePage> createState() => _BarcodePageState();
}

class _BarcodePageState extends State<BarcodePage> {
  final code = TextEditingController();
  String result = '';
  Future<void> lookup() async {
    final item = await store.itemByBarcode(code.text);
    setState(() => result = item == null
        ? 'Is code ka item nahi mila. Neeche se item ko ye code de dein.'
        : '${item.name} — ${formatRs(item.pricePaisa)} — stock ${item.stockMilli / 1000} ${item.unit}');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Barcode')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(children: [
            const Text('Camera scan is build mein nahi hai; USB scanner '
                'keyboard ki tarah code likhta hai, ya code haath se likhen.'),
            const SizedBox(height: 12),
            TextField(
                controller: code,
                autofocus: true,
                decoration: dec('Barcode'),
                onSubmitted: (_) => lookup()),
            const SizedBox(height: 12),
            FilledButton(onPressed: lookup, child: const Text('Item Dhoonden')),
            const SizedBox(height: 16),
            Text(result, style: const TextStyle(fontSize: 17)),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: () async {
                final items = await store.items();
                if (!context.mounted || items.isEmpty) return;
                var sel = items.first;
                final ok = await showDialog<bool>(
                  context: context,
                  builder: (_) => StatefulBuilder(
                    builder: (c, setS) => AlertDialog(
                      title: const Text('Item ko barcode dein'),
                      content: DropdownButton<Item>(
                        value: sel,
                        isExpanded: true,
                        items: [
                          for (final i in items)
                            DropdownMenuItem(value: i, child: Text(i.name))
                        ],
                        onChanged: (v) => setS(() => sel = v!),
                      ),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(c, true),
                            child: const Text('Save')),
                      ],
                    ),
                  ),
                );
                if (ok == true && code.text.trim().isNotEmpty) {
                  await store.setBarcode(sel.id, code.text);
                  if (context.mounted) snack(context, 'Barcode lag gaya');
                }
              },
              child: const Text('Is Code Ko Item Se Joren'),
            ),
          ]),
        ),
      );
}
