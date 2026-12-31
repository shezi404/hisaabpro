import 'package:flutter/material.dart';

import 'core/ledger.dart';
import 'data/store.dart';
import 'ui/more.dart';
import 'package:flutter/services.dart';

final store = Store();
const emerald = Color(0xFF059669);
const deepGreen = Color(0xFF065F46);

void main() => runApp(const HisaabProApp());

class HisaabProApp extends StatelessWidget {
  const HisaabProApp({super.key});
  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'HisaabPro',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: emerald),
      scaffoldBackgroundColor: const Color(0xFFF4F7F5),
      useMaterial3: true,
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(48, 56),
          textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
        ),
      ),
    ),
    home: const Gate(),
  );
}

class Gate extends StatefulWidget {
  const Gate({super.key});
  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  bool? _setupDone;
  bool _unlocked = false;
  @override
  void initState() {
    super.initState();
    store
        .setting('pin_hash')
        .then((v) => setState(() => _setupDone = v != null));
  }

  @override
  Widget build(BuildContext context) {
    if (_setupDone == null)
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    if (!_setupDone!) {
      return Onboarding(
        onDone: () => setState(() {
          _setupDone = true;
          _unlocked = true;
        }),
      );
    }
    if (!_unlocked)
      return PinLock(onUnlock: () => setState(() => _unlocked = true));
    return const Home();
  }
}

InputDecoration dec(String label) => InputDecoration(
  labelText: label,
  border: const OutlineInputBorder(),
  filled: true,
  fillColor: Colors.white,
);

class Onboarding extends StatefulWidget {
  final VoidCallback onDone;
  const Onboarding({super.key, required this.onDone});
  @override
  State<Onboarding> createState() => _OnboardingState();
}

class _OnboardingState extends State<Onboarding> {
  final shop = TextEditingController();
  final owner = TextEditingController();
  final pin = TextEditingController();
  String type = 'kiryana';
  String? error;
  Future<void> save() async {
    if (shop.text.trim().isEmpty || owner.text.trim().isEmpty) {
      setState(() => error = 'Dukaan aur malik ka naam lazmi hai');
      return;
    }
    if (pin.text.length < 4 ||
        pin.text.length > 6 ||
        int.tryParse(pin.text) == null) {
      setState(() => error = 'PIN 4 se 6 numbers ka ho');
      return;
    }
    final salt = DateTime.now().microsecondsSinceEpoch.toString();
    await store.setSetting('shop_name', shop.text.trim());
    await store.setSetting('owner_name', owner.text.trim());
    await store.setSetting('shop_type', type);
    await store.setSetting('pin_salt', salt);
    await store.setSetting('pin_hash', hashPin(pin.text, salt));
    await store.audit('setup', shop.text.trim());
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const Icon(Icons.menu_book, size: 72, color: emerald),
          const Text(
            'HisaabPro',
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: 36,
              fontWeight: FontWeight.bold,
              color: deepGreen,
            ),
          ),
          const Text(
            'Roz ka hisaab, ab aasan. Internet ki zaroorat nahi.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: 28),
          TextField(
            controller: shop,
            decoration: dec('Dukaan ka naam (Shop name)'),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: owner,
            decoration: dec('Malik ka naam (Owner name)'),
          ),
          const SizedBox(height: 14),
          SegmentedButton<String>(
            segments: const [
              ButtonSegment(value: 'kiryana', label: Text('Kiryana')),
              ButtonSegment(value: 'mobile', label: Text('Mobile')),
              ButtonSegment(value: 'both', label: Text('Dono')),
            ],
            selected: {type},
            onSelectionChanged: (s) => setState(() => type = s.first),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: pin,
            keyboardType: TextInputType.number,
            obscureText: true,
            maxLength: 6,
            decoration: dec('PIN banayen (4-6 number)'),
          ),
          if (error != null)
            Text(error!, style: const TextStyle(color: Colors.red)),
          const SizedBox(height: 10),
          FilledButton(onPressed: save, child: const Text('Shuru Karen')),
        ],
      ),
    ),
  );
}

class PinLock extends StatefulWidget {
  final VoidCallback onUnlock;
  const PinLock({super.key, required this.onUnlock});
  @override
  State<PinLock> createState() => _PinLockState();
}

class _PinLockState extends State<PinLock> {
  final pin = TextEditingController();
  String? error;
  Future<void> tryUnlock() async {
    final salt = await store.setting('pin_salt') ?? '';
    final hash = await store.setting('pin_hash');
    if (hashPin(pin.text, salt) == hash) {
      widget.onUnlock();
    } else {
      setState(() => error = 'PIN ghalat hai, dobara likhen');
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    body: SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.lock, size: 64, color: emerald),
            const Text(
              'PIN likhen',
              style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: pin,
              keyboardType: TextInputType.number,
              obscureText: true,
              maxLength: 6,
              decoration: dec('PIN'),
              onSubmitted: (_) => tryUnlock(),
            ),
            if (error != null)
              Text(error!, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: tryUnlock,
                child: const Text('Kholein'),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class Home extends StatefulWidget {
  const Home({super.key});
  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  int tab = 0;
  @override
  Widget build(BuildContext context) {
    final pages = [
      const Dashboard(),
      const SalePage(),
      const CustomersPage(),
      const StockPage(),
      const HistoryPage(),
      const MorePage(),
    ];
    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i < 6; i++)
          SingleActivator(
                  [
                    LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2,
                    LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4,
                    LogicalKeyboardKey.digit5, LogicalKeyboardKey.digit6,
                  ][i],
                  control: true):
              () => setState(() => tab = i),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
      body: pages[tab],
      bottomNavigationBar: NavigationBar(
        selectedIndex: tab,
        onDestinationSelected: (i) => setState(() => tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.shopping_cart), label: 'Sale'),
          NavigationDestination(icon: Icon(Icons.people), label: 'Udhaar'),
          NavigationDestination(icon: Icon(Icons.inventory_2), label: 'Stock'),
          NavigationDestination(icon: Icon(Icons.history), label: 'History'),
          NavigationDestination(icon: Icon(Icons.apps), label: 'More'),
        ],
      ),
        ),
      ),
    );
  }
}

class Dashboard extends StatefulWidget {
  const Dashboard({super.key});
  @override
  State<Dashboard> createState() => _DashboardState();
}

class _DashboardState extends State<Dashboard> {
  Map<String, int>? d;
  String shop = '';
  String owner = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final data = await store.dashboard();
    final s = await store.setting('shop_name') ?? '';
    final o = await store.setting('owner_name') ?? '';
    if (mounted)
      setState(() {
        d = data;
        shop = s;
        owner = o;
      });
  }

  Future<void> _expense() async {
    final cat = TextEditingController();
    final amt = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Kharcha likhen'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: cat,
              decoration: dec('Kharcha kis cheez ka?'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: amt,
              keyboardType: TextInputType.number,
              decoration: dec('Raqam (Rs)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await store.addExpense(
          cat.text.trim().isEmpty ? 'Kharcha' : cat.text.trim(),
          rupeesToPaisa(num.parse(amt.text)),
        );
        await _load();
      } catch (e) {
        _msg(e.toString());
      }
    }
  }

  void _msg(String m) {
    if (mounted)
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
  }

  @override
  Widget build(BuildContext context) {
    if (d == null) return const Center(child: CircularProgressIndicator());
    return Scaffold(
      appBar: AppBar(
        title: const Text('HisaabPro'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Text(
              'Assalam-o-Alaikum, $owner',
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            Text('$shop • Offline mode, data phone mein safe hai'),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                color: deepGreen,
                borderRadius: BorderRadius.circular(20),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Aaj ki Sale (Today)',
                    style: TextStyle(color: Colors.white70),
                  ),
                  Text(
                    formatRs(d!['todaySales']!),
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 38,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _card(
                    'Cash in Hand',
                    'Naqd haath mein',
                    formatRs(d!['cashInHand']!),
                    Icons.wallet,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _card(
                    'Total Udhaar',
                    'Wasool karna hai',
                    formatRs(d!['totalDue']!),
                    Icons.book,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (d!['lowStock']! > 0)
              Card(
                color: const Color(0xFFFFF3E0),
                child: ListTile(
                  leading: const Icon(Icons.warning, color: Colors.orange),
                  title: Text(
                    'Low Stock Alert: ${d!['lowStock']} cheezein khatam hone wali hain',
                  ),
                ),
              ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _expense,
                    icon: const Icon(Icons.remove_circle),
                    label: const Text('Kharcha'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final done = await store.undoLastSale();
                      _msg(
                        done
                            ? 'Aakhri sale wapis ho gayi, stock bhi wapis'
                            : 'Wapis karne ke liye koi sale nahi',
                      );
                      await _load();
                    },
                    icon: const Icon(Icons.undo),
                    label: const Text('Undo Sale'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(18),
              ),
              child: const Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Bol kar hisaab likhen',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        Text('Voice entry agle phase mein aa rahi hai'),
                      ],
                    ),
                  ),
                  CircleAvatar(
                    radius: 30,
                    backgroundColor: emerald,
                    child: Icon(Icons.mic, color: Colors.white, size: 30),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _card(String t, String sub, String v, IconData icon) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: emerald),
          Text(t, style: const TextStyle(fontWeight: FontWeight.bold)),
          Text(sub, style: const TextStyle(color: Colors.grey, fontSize: 12)),
          Text(
            v,
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    ),
  );
}

class SalePage extends StatefulWidget {
  const SalePage({super.key});
  @override
  State<SalePage> createState() => _SalePageState();
}

class _SalePageState extends State<SalePage> {
  List<Item> items = [];
  List<Customer> customers = [];
  final Map<int, int> qty = {}; // itemId -> qtyMilli
  bool udhaar = false;
  int? customerId;
  String search = '';
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final i = await store.items();
    final c = await store.customers();
    if (mounted)
      setState(() {
        items = i;
        customers = c;
      });
  }

  List<SaleLine> get lines => [
    for (final it in items)
      if ((qty[it.id] ?? 0) > 0)
        SaleLine(
          itemId: '${it.id}',
          itemName: it.name,
          qtyMilli: qty[it.id]!,
          unitPricePaisa: it.pricePaisa,
          costPricePaisa: it.costPaisa,
        ),
  ];
  int get total => lines.fold(0, (s, l) => s + l.totalPaisa);

  Future<void> _save() async {
    try {
      if (udhaar && customerId == null)
        throw ArgumentError('Udhaar ke liye customer chunen');
      await store.saveSale(
        lines: lines,
        discountPaisa: 0,
        paidPaisa: udhaar ? 0 : total,
        customerId: udhaar ? customerId : null,
      );
      setState(() {
        qty.clear();
        udhaar = false;
        customerId = null;
      });
      await _load();
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('Sale save ho gayi ✓')));
    } catch (e) {
      if (mounted)
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.toString())));
    }
  }

  @override
  Widget build(BuildContext context) {
    final shown = items
        .where((i) => i.name.toLowerCase().contains(search.toLowerCase()))
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: const Text('Quick Sale • Nayi Sale'),
        actions: [
          IconButton(icon: const Icon(Icons.refresh), onPressed: _load),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: dec('Item dhoondein (Search)'),
              onChanged: (v) => setState(() => search = v),
            ),
          ),
          Expanded(
            child: shown.isEmpty
                ? const Center(
                    child: Text('Pehle Stock tab mein items add karen'),
                  )
                : GridView.builder(
                    padding: const EdgeInsets.all(12),
                    gridDelegate:
                        const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 2,
                          childAspectRatio: 1.15,
                          crossAxisSpacing: 10,
                          mainAxisSpacing: 10,
                        ),
                    itemCount: shown.length,
                    itemBuilder: (c, i) {
                      final it = shown[i];
                      final q = qty[it.id] ?? 0;
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                it.name,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.bold,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                              Text(
                                '${formatRs(it.pricePaisa)} / ${it.unit} • Stock ${(it.stockMilli / 1000).toStringAsFixed(it.stockMilli % 1000 == 0 ? 0 : 2)}',
                              ),
                              const Spacer(),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  IconButton.filledTonal(
                                    onPressed: () => setState(
                                      () => qty[it.id] = (q - 1000).clamp(
                                        0,
                                        1 << 30,
                                      ),
                                    ),
                                    icon: const Icon(Icons.remove),
                                  ),
                                  Text(
                                    '${q ~/ 1000}',
                                    style: const TextStyle(
                                      fontSize: 18,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  IconButton.filled(
                                    onPressed: () =>
                                        setState(() => qty[it.id] = q + 1000),
                                    icon: const Icon(Icons.add),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'Total (Kul):',
                        style: TextStyle(fontSize: 18),
                      ),
                      Text(
                        formatRs(total),
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.bold,
                          color: deepGreen,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  SegmentedButton<bool>(
                    segments: const [
                      ButtonSegment(
                        value: false,
                        label: Text('Cash (Naqd)'),
                        icon: Icon(Icons.payments),
                      ),
                      ButtonSegment(
                        value: true,
                        label: Text('Udhaar'),
                        icon: Icon(Icons.book),
                      ),
                    ],
                    selected: {udhaar},
                    onSelectionChanged: (s) => setState(() => udhaar = s.first),
                  ),
                  if (udhaar) ...[
                    const SizedBox(height: 8),
                    DropdownButtonFormField<int>(
                      decoration: dec('Customer chunen'),
                      items: [
                        for (final c in customers)
                          DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              '${c.name} • baqaya ${formatRs(c.balancePaisa)}',
                            ),
                          ),
                      ],
                      onChanged: (v) => setState(() => customerId = v),
                    ),
                  ],
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton(
                      onPressed: total > 0 ? _save : null,
                      child: Text('Save Sale • ${formatRs(total)}'),
                    ),
                  ),
                  const Text(
                    'Offline save ho jayega, internet nahi chahiye',
                    style: TextStyle(color: Colors.grey, fontSize: 12),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CustomersPage extends StatefulWidget {
  const CustomersPage({super.key});
  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  List<Customer> list = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await store.customers();
    if (mounted) setState(() => list = c);
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final limit = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Naya Customer'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: name, decoration: dec('Naam')),
            const SizedBox(height: 10),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: dec('Mobile number'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: limit,
              keyboardType: TextInputType.number,
              decoration: dec('Udhaar limit (Rs, khali = koi limit nahi)'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      await store.addCustomer(
        name.text.trim(),
        phone.text.trim(),
        limit.text.isEmpty ? 0 : rupeesToPaisa(num.parse(limit.text)),
      );
      await _load();
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Customers • Udhaar Khata')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _add,
      icon: const Icon(Icons.person_add),
      label: const Text('Naya Customer'),
    ),
    body: list.isEmpty
        ? const Center(
            child: Text('Abhi koi customer nahi. Naya Customer add karen.'),
          )
        : ListView.builder(
            itemCount: list.length,
            itemBuilder: (c, i) {
              final cu = list[i];
              final days = cu.lastPaymentMs == null
                  ? 999
                  : DateTime.now()
                        .difference(
                          DateTime.fromMillisecondsSinceEpoch(
                            cu.lastPaymentMs!,
                          ),
                        )
                        .inDays;
              final h = healthFor(
                balancePaisa: cu.balancePaisa,
                creditLimitPaisa: cu.creditLimitPaisa,
                daysSinceLastPayment:
                    cu.balancePaisa > 0 && cu.lastPaymentMs == null
                    ? 999
                    : days,
              );
              final color = h == Health.green
                  ? Colors.green
                  : h == Health.yellow
                  ? Colors.orange
                  : Colors.red;
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: color,
                    child: Text(
                      cu.name.isEmpty ? '?' : cu.name[0].toUpperCase(),
                      style: const TextStyle(color: Colors.white),
                    ),
                  ),
                  title: Text(
                    cu.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(cu.phone),
                  trailing: Text(
                    formatRs(cu.balancePaisa),
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.bold,
                      color: cu.balancePaisa > 0 ? Colors.red : Colors.green,
                    ),
                  ),
                  onTap: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => CustomerDetail(customer: cu),
                      ),
                    );
                    await _load();
                  },
                ),
              );
            },
          ),
  );
}

class CustomerDetail extends StatefulWidget {
  final Customer customer;
  const CustomerDetail({super.key, required this.customer});
  @override
  State<CustomerDetail> createState() => _CustomerDetailState();
}

class _CustomerDetailState extends State<CustomerDetail> {
  List<Map<String, Object?>> rows = [];
  @override
  void initState() {
    super.initState();
    store.timeline(widget.customer.id).then((r) => setState(() => rows = r));
  }

  Future<void> _payment() async {
    final amt = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Payment mili'),
        content: TextField(
          controller: amt,
          keyboardType: TextInputType.number,
          decoration: dec('Raqam (Rs)'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await store.addPayment(
          widget.customer.id,
          rupeesToPaisa(num.parse(amt.text)),
          'cash',
        );
        if (mounted) Navigator.pop(context);
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cu = widget.customer;
    return Scaffold(
      appBar: AppBar(title: const Text('Customer Detail • Grahak ki Tafseel')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            cu.name,
            style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold),
          ),
          Text(cu.phone),
          const SizedBox(height: 14),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Total Balance Due • Kul Udhaar (Lena hai)'),
                  Text(
                    formatRs(cu.balancePaisa),
                    style: const TextStyle(
                      fontSize: 36,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _payment,
                  icon: const Icon(Icons.payments),
                  label: const Text('Payment Received'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Reminder: Assalam-o-Alaikum ${cu.name}, aap ka baqaya ${formatRs(cu.balancePaisa)} hai. Shukriya.',
                      ),
                    ),
                  ),
                  icon: const Icon(Icons.message),
                  label: const Text('Send Reminder'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          const Text(
            'Hisaab Timeline',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
          for (final r in rows)
            ListTile(
              leading: Icon(
                r['kind'] == 'sale' ? Icons.shopping_bag : Icons.payments,
                color: r['kind'] == 'sale' ? Colors.red : Colors.green,
              ),
              title: Text(r['kind'] == 'sale' ? 'Sale' : 'Payment Received'),
              subtitle: Text(
                DateTime.fromMillisecondsSinceEpoch(r['ms'] as int)
                    .toString()
                    .substring(0, 16),
              ),
              trailing: Text(
                formatRs(r['amount'] as int),
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
            ),
        ],
      ),
    );
  }
}

class StockPage extends StatefulWidget {
  const StockPage({super.key});
  @override
  State<StockPage> createState() => _StockPageState();
}

class _StockPageState extends State<StockPage> {
  List<Item> list = [];
  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final i = await store.items();
    if (mounted) setState(() => list = i);
  }

  Future<void> _add() async {
    final name = TextEditingController();
    final cost = TextEditingController();
    final price = TextEditingController();
    final stock = TextEditingController();
    final reorder = TextEditingController();
    String unit = 'pcs';
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => StatefulBuilder(
        builder: (c, setS) => AlertDialog(
          title: const Text('Naya Item'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: name, decoration: dec('Item ka naam')),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: unit,
                  decoration: dec('Unit'),
                  items: [
                    for (final u in [
                      'pcs',
                      'kg',
                      'g',
                      'dozen',
                      'litre',
                      'packet',
                    ])
                      DropdownMenuItem(value: u, child: Text(u)),
                  ],
                  onChanged: (v) => setS(() => unit = v ?? 'pcs'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: cost,
                  keyboardType: TextInputType.number,
                  decoration: dec('Cost price (Rs)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: price,
                  keyboardType: TextInputType.number,
                  decoration: dec('Sale price (Rs)'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: stock,
                  keyboardType: TextInputType.number,
                  decoration: dec('Stock kitna hai'),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: reorder,
                  keyboardType: TextInputType.number,
                  decoration: dec('Low stock alert jab itna reh jaye'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Save'),
            ),
          ],
        ),
      ),
    );
    if (ok == true && name.text.trim().isNotEmpty) {
      try {
        await store.addItem(
          name.text.trim(),
          unit,
          rupeesToPaisa(num.tryParse(cost.text) ?? 0),
          rupeesToPaisa(num.tryParse(price.text) ?? 0),
          ((num.tryParse(stock.text) ?? 0) * 1000).round(),
          ((num.tryParse(reorder.text) ?? 0) * 1000).round(),
        );
        await _load();
      } catch (e) {
        if (mounted)
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Stock • Dukaan ka Maal')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _add,
      icon: const Icon(Icons.add),
      label: const Text('Naya Item'),
    ),
    body: list.isEmpty
        ? const Center(child: Text('Abhi koi item nahi. Naya Item add karen.'))
        : ListView.builder(
            itemCount: list.length,
            itemBuilder: (c, i) {
              final it = list[i];
              final low = isLowStock(it.stockMilli, it.reorderMilli);
              return Card(
                margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: ListTile(
                  leading: Icon(
                    Icons.inventory_2,
                    color: low ? Colors.orange : emerald,
                  ),
                  title: Text(
                    it.name,
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  subtitle: Text(
                    'Stock ${(it.stockMilli / 1000)} ${it.unit}${low ? ' • LOW STOCK' : ''}',
                  ),
                  trailing: Text(
                    formatRs(it.pricePaisa),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              );
            },
          ),
  );
}

class HistoryPage extends StatefulWidget {
  const HistoryPage({super.key});
  @override
  State<HistoryPage> createState() => _HistoryPageState();
}

class _HistoryPageState extends State<HistoryPage> {
  List<Map<String, Object?>> rows = [];
  @override
  void initState() {
    super.initState();
    store.history().then((r) => setState(() => rows = r));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('History • Har cheez ka record')),
    body: rows.isEmpty
        ? const Center(child: Text('Abhi koi history nahi'))
        : ListView.builder(
            itemCount: rows.length,
            itemBuilder: (c, i) => ListTile(
              leading: const Icon(Icons.receipt_long, color: emerald),
              title: Text(rows[i]['detail'] as String),
              subtitle: Text(
                DateTime.fromMillisecondsSinceEpoch(
                  rows[i]['created_ms'] as int,
                ).toString().substring(0, 16),
              ),
            ),
          ),
  );
}
