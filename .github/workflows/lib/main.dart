import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:network_info_plus/network_info_plus.dart';
import 'package:wifi_scan/wifi_scan.dart';
import 'package:router_os_client/router_os_client.dart';
import 'package:dartssh2/dartssh2.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';

void main() => runApp(const TajApp());

class TajApp extends StatelessWidget {
  const TajApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'تاج',
      debugShowCheckedModeBanner: false,
      theme: ThemeData.dark().copyWith(
        scaffoldBackgroundColor: const Color(0xFF0F172A),
        primaryColor: const Color(0xFFF59E0B),
        textTheme: GoogleFonts.cairoTextTheme(ThemeData.dark().textTheme),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFFF59E0B),
          secondary: Color(0xFF38BDF8),
          surface: Color(0xFF1E293B),
        ),
      ),
      home: const Directionality(textDirection: TextDirection.rtl, child: MainScreen()),
    );
  }
}

class NetworkDevice {
  final String id, name, type, ip, username, password;
  NetworkDevice({
    required this.id,
    required this.name,
    required this.type,
    required this.ip,
    required this.username,
    required this.password,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'name': name,
        'type': type,
        'ip': ip,
        'username': username,
        'password': password,
      };

  factory NetworkDevice.fromMap(Map<String, dynamic> m) => NetworkDevice(
        id: m['id'],
        name: m['name'],
        type: m['type'],
        ip: m['ip'],
        username: m['username'],
        password: m['password'],
      );
}

class DeviceStorage {
  static const _key = 'taj_devices_v1';
  static Future<List<NetworkDevice>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null) return [];
    return (jsonDecode(raw) as List).map((e) => NetworkDevice.fromMap(e)).toList();
  }

  static Future<void> save(List<NetworkDevice> list) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(list.map((e) => e.toMap()).toList()));
  }
}

class MainScreen extends StatefulWidget {
  const MainScreen({super.key});
  @override
  State<MainScreen> createState() => _MainScreenState();
}

class _MainScreenState extends State<MainScreen> {
  int _index = 0;
  final _pages = const [WifiRadarTab(), MikrotikTab(), UbiquitiTab(), DevicesTab()];
  final _titles = const ['تاج - الواي فاي', 'تاج - ميكروتك', 'تاج - يوبيكويتي', 'تاج - الأجهزة'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF1E293B),
        title: Row(
          children: [
            const Icon(Icons.wifi_tethering, color: Color(0xFFF59E0B)),
            const SizedBox(width: 8),
            Text(_titles[_index], style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 19)),
          ],
        ),
      ),
      body: _pages[_index],
      bottomNavigationBar: BottomNavigationBar(
        currentIndex: _index,
        onTap: (i) => setState(() => _index = i),
        type: BottomNavigationBarType.fixed,
        backgroundColor: const Color(0xFF1E293B),
        selectedItemColor: const Color(0xFFF59E0B),
        unselectedItemColor: Colors.grey,
        items: const [
          BottomNavigationBarItem(icon: Icon(Icons.radar), label: 'الواي فاي'),
          BottomNavigationBarItem(icon: Icon(Icons.router), label: 'ميكروتك'),
          BottomNavigationBarItem(icon: Icon(Icons.cell_tower), label: 'يوبيكويتي'),
          BottomNavigationBarItem(icon: Icon(Icons.dns), label: 'الأجهزة'),
        ],
      ),
    );
  }
}

// 1. تبويب الواي فاي والـ Ping
class WifiRadarTab extends StatefulWidget {
  const WifiRadarTab({super.key});
  @override
  State<WifiRadarTab> createState() => _WifiRadarTabState();
}

class _WifiRadarTabState extends State<WifiRadarTab> {
  final _pingCtrl = TextEditingController(text: '192.168.88.1');
  String _ssid = '---', _ip = '---', _gw = '---', _pingOut = '';
  bool _scanning = false;
  List<WiFiAccessPoint> _aps = [];

  @override
  void initState() {
    super.initState();
    _loadInfo();
  }

  Future<void> _loadInfo() async {
    final info = NetworkInfo();
    final name = await info.getWifiName();
    final ip = await info.getWifiIP();
    final gw = await info.getWifiGatewayIP();
    if (!mounted) return;
    setState(() {
      _ssid = (name ?? 'غير متصل').replaceAll('"', '');
      _ip = ip ?? '---';
      _gw = gw ?? '---';
      if (_gw != '---') _pingCtrl.text = _gw;
    });
  }

  Future<void> _ping() async {
    final host = _pingCtrl.text.trim();
    if (host.isEmpty) return;
    setState(() => _pingOut = 'جاري الفحص...');
    final sw = Stopwatch()..start();
    try {
      final s = await Socket.connect(host, 80, timeout: const Duration(seconds: 2));
      sw.stop();
      s.destroy();
      setState(() => _pingOut = 'متصل ($host) • الزمن: ${sw.elapsedMilliseconds} ms');
    } catch (_) {
      setState(() => _pingOut = 'لا يوجد رد على المنفذ 80 ($host)');
    }
  }

  Future<void> _scan() async {
    setState(() => _scanning = true);
    try {
      if (await WiFiScan.instance.canStartScan(askPermissions: true) == CanStartScan.yes) {
        await WiFiScan.instance.startScan();
        await Future.delayed(const Duration(milliseconds: 600));
      }
      final list = await WiFiScan.instance.getScannedResults();
      list.sort((a, b) => b.level.compareTo(a.level));
      if (!mounted) return;
      setState(() {
        _aps = list;
        _scanning = false;
      });
    } catch (_) {
      if (mounted) setState(() => _scanning = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          color: const Color(0xFF1E293B),
          child: ListTile(
            title: Text(_ssid, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            subtitle: Text('IP: $_ip  |  Gateway: $_gw', style: const TextStyle(color: Color(0xFF38BDF8))),
            trailing: IconButton(icon: const Icon(Icons.refresh, color: Color(0xFFF59E0B)), onPressed: _loadInfo),
          ),
        ),
        const SizedBox(height: 10),
        Card(
          color: const Color(0xFF1E293B),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: TextField(controller: _pingCtrl, decoration: const InputDecoration(hintText: 'IP للفحص'))),
                    const SizedBox(width: 8),
                    ElevatedButton(onPressed: _ping, child: const Text('Ping')),
                  ],
                ),
                if (_pingOut.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(_pingOut)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFF59E0B), foregroundColor: Colors.black),
          onPressed: _scanning ? null : _scan,
          icon: const Icon(Icons.radar),
          label: Text(_scanning ? 'جاري مسح الشبكات...' : 'فحص شبكات الواي فاي المحيطة'),
        ),
        const SizedBox(height: 10),
        ..._aps.map((ap) => Card(
              color: const Color(0xFF1E293B),
              child: ListTile(
                title: Text(ap.ssid.isEmpty ? '[شبكة مخفية]' : ap.ssid),
                subtitle: Text('${ap.bssid} • ${ap.frequency} MHz'),
                trailing: Text('${ap.level} dBm', style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF10B981))),
              ),
            )),
      ],
    );
  }
}

// 2. تبويب ميكروتك
class MikrotikTab extends StatefulWidget {
  const MikrotikTab({super.key});
  @override
  State<MikrotikTab> createState() => _MikrotikTabState();
}

class _MikrotikTabState extends State<MikrotikTab> {
  List<NetworkDevice> _servers = [];
  NetworkDevice? _selected;
  List> _secrets = [];
  Set<String> _activeNames = {};
  bool _loading = false;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final all = await DeviceStorage.load();
    final list = all.where((d) => d.type == 'mikrotik').toList();
    setState(() {
      _servers = list;
      if (list.isNotEmpty) _selected = list.first;
    });
    if (_selected != null) _fetch();
  }

  Future<void> _fetch() async {
    if (_selected == null) return;
    setState(() => _loading = true);
    final client = RouterOSClient(address: _selected!.ip, user: _selected!.username, password: _selected!.password, verbose: false);
    try {
      await client.login();
      final sec = await client.talk(['/ppp/secret/print']);
      final act = await client.talk(['/ppp/active/print']);
      client.close();
      if (!mounted) return;
      setState(() {
        _secrets = sec;
        _activeNames = act.map((e) => e['name'] ?? '').toSet();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _toggleUser(Map<String, String> u) async {
    if (_selected == null) return;
    final disabled = u['disabled'] == 'true';
    final client = RouterOSClient(address: _selected!.ip, user: _selected!.username, password: _selected!.password, verbose: false);
    await client.login();
    await client.talk(['/ppp/secret/set', '=.id=${u['.id']}', '=disabled=${disabled ? 'no' : 'yes'}']);
    client.close();
    _fetch();
  }

  Future<void> _newCard() async {
    if (_selected == null) return;
    const chars = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';
    final code = List.generate(6, (_) => chars[Random().nextInt(chars.length)]).join();
    final client = RouterOSClient(address: _selected!.ip, user: _selected!.username, password: _selected!.password, verbose: false);
    await client.login();
    await client.talk(['/ip/hotspot/user/add', '=name=$code', '=password=$code', '=comment=TajApp']);
    client.close();
    await Clipboard.setData(ClipboardData(text: code));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم إنشاء ونسخ الكرت: $code')));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_servers.isEmpty) return const Center(child: Text('أضف سيرفر MikroTik أولاً من تبويب الأجهزة'));
    final filtered = _secrets.where((u) => (u['name'] ?? '').toLowerCase().contains(_query.toLowerCase())).toList();

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: const Color(0xFFF59E0B),
        foregroundColor: Colors.black,
        onPressed: _newCard,
        icon: const Icon(Icons.confirmation_number),
        label: const Text('كرت سريع'),
      ),
      body: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButton<NetworkDevice>(
                    isExpanded: true,
                    value: _selected,
                    items: _servers.map((s) => DropdownMenuItem(value: s, child: Text('${s.name} (${s.ip})'))).toList(),
                    onChanged: (v) {
                      setState(() => _selected = v);
                      _fetch();
                    },
                  ),
                ),
                IconButton(icon: const Icon(Icons.sync, color: Color(0xFFF59E0B)), onPressed: _fetch),
              ],
            ),
            TextField(
              onChanged: (v) => setState(() => _query = v),
              decoration: const InputDecoration(hintText: 'بحث عن مشترك...', prefixIcon: Icon(Icons.search)),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      itemCount: filtered.length,
                      itemBuilder: (_, i) {
                        final u = filtered[i];
                        final name = u['name'] ?? '';
                        final online = _activeNames.contains(name);
                        final enabled = u['disabled'] != 'true';
                        return Card(
                          color: const Color(0xFF1E293B),
                          child: ListTile(
                            leading: Icon(Icons.circle, size: 14, color: online ? const Color(0xFF10B981) : Colors.grey),
                            title: Text(name, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('الباقة: ${u['profile'] ?? 'default'}'),
                            trailing: Switch(value: enabled, onChanged: (_) => _toggleUser(u)),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

// 3. تبويب توجيه يوبيكويتي
class UbiquitiTab extends StatefulWidget {
  const UbiquitiTab({super.key});
  @override
  State<UbiquitiTab> createState() => _UbiquitiTabState();
}

class _UbiquitiTabState extends State<UbiquitiTab> {
  List<NetworkDevice> _dishes = [];
  NetworkDevice? _selected;
  Timer? _timer;
  bool _running = false;
  int _signal = -99;
  String _ccq = '--';

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    final all = await DeviceStorage.load();
    final list = all.where((d) => d.type == 'ubiquiti').toList();
    setState(() {
      _dishes = list;
      if (list.isNotEmpty) _selected = list.first;
    });
  }

  void _toggle() {
    if (_selected == null) return;
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
    } else {
      setState(() => _running = true);
      _poll();
      _timer = Timer.periodic(const Duration(seconds: 2), (_) => _poll());
    }
  }

  Future<void> _poll() async {
    if (_selected == null) return;
    try {
      final socket = await SSHSocket.connect(_selected!.ip, 22, timeout: const Duration(seconds: 3));
      final client = SSHClient(socket, username: _selected!.username, onPasswordRequest: () => _selected!.password);
      final out = utf8.decode(await client.run('mca-status | grep -E "signal|ccq"'));
      client.close();
      final sMatch = RegExp(r'signal=(-?\d+)').firstMatch(out);
      final cMatch = RegExp(r'ccq=(\d+)').firstMatch(out);
      if (sMatch != null && mounted) {
        final nextSig = int.parse(sMatch.group(1)!);
        if (nextSig > _signal && _signal != -99) FlutterRingtonePlayer().playNotification();
        setState(() {
          _signal = nextSig;
          if (cMatch != null) _ccq = '${(int.parse(cMatch.group(1)!) / 10).toStringAsFixed(1)}%';
        });
      }
    } catch (_) {}
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_dishes.isEmpty) return const Center(child: Text('أضف صحن Ubiquiti أولاً من تبويب الأجهزة'));
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        children: [
          DropdownButton<NetworkDevice>(
            isExpanded: true,
            value: _selected,
            items: _dishes.map((d) => DropdownMenuItem(value: d, child: Text('${d.name} (${d.ip})'))).toList(),
            onChanged: (v) => setState(() => _selected = v),
          ),
          const Spacer(),
          Text(_signal == -99 ? '--' : '$_signal dBm', style: const TextStyle(fontSize: 52, fontWeight: FontWeight.bold, color: Color(0xFF10B981))),
          Text('CCQ: $_ccq', style: const TextStyle(fontSize: 18)),
          const Spacer(),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(backgroundColor: _running ? Colors.redAccent : const Color(0xFFF59E0B), foregroundColor: Colors.black, padding: const EdgeInsets.all(16)),
              onPressed: _toggle,
              icon: Icon(_running ? Icons.stop : Icons.play_arrow),
              label: Text(_running ? 'إيقاف التوجيه' : 'بدء توجيه الصحن بالصوت', style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
        ],
      ),
    );
  }
}

// 4. تبويب الأجهزة المحفوظة
class DevicesTab extends StatefulWidget {
  const DevicesTab({super.key});
  @override
  State<DevicesTab> createState() => _DevicesTabState();
}

class _DevicesTabState extends State<DevicesTab> {
  List<NetworkDevice> _list = [];

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final data = await DeviceStorage.load();
    if (mounted) setState(() => _list = data);
  }

  void _addDialog() {
    final name = TextEditingController();
    final ip = TextEditingController(text: '192.168.');
    final user = TextEditingController(text: 'ubnt');
    final pass = TextEditingController();
    String type = 'ubiquiti';

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (_, setS) => AlertDialog(
          backgroundColor: const Color(0xFF1E293B),
          title: const Text('إضافة جهاز'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButton<String>(
                  value: type,
                  isExpanded: true,
                  items: const [
                    DropdownMenuItem(value: 'ubiquiti', child: Text('Ubiquiti (صحن/برج)')),
                    DropdownMenuItem(value: 'mikrotik', child: Text('MikroTik (سيرفر)')),
                  ],
                  onChanged: (v) => setS(() {
                    type = v!;
                    user.text = type == 'mikrotik' ? 'admin' : 'ubnt';
                  }),
                ),
                TextField(controller: name, decoration: const InputDecoration(labelText: 'الاسم')),
                TextField(controller: ip, decoration: const InputDecoration(labelText: 'IP')),
                TextField(controller: user, decoration: const InputDecoration(labelText: 'المستخدم')),
                TextField(controller: pass, obscureText: true, decoration: const InputDecoration(labelText: 'كلمة المرور')),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('إلغاء')),
            ElevatedButton(
              onPressed: () async {
                if (name.text.isEmpty || ip.text.isEmpty) return;
                _list.add(NetworkDevice(
                  id: DateTime.now().millisecondsSinceEpoch.toString(),
                  name: name.text,
                  type: type,
                  ip: ip.text,
                  username: user.text,
                  password: pass.text,
                ));
                await DeviceStorage.save(_list);
                if (mounted) Navigator.pop(ctx);
                _refresh();
              },
              child: const Text('حفظ'),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        backgroundColor: const Color(0xFFF59E0B),
        foregroundColor: Colors.black,
        onPressed: _addDialog,
        child: const Icon(Icons.add),
      ),
      body: ListView.builder(
        padding: const EdgeInsets.all(16),
        itemCount: _list.length,
        itemBuilder: (_, i) {
          final d = _list[i];
          return Card(
            color: const Color(0xFF1E293B),
            child: ListTile(
              leading: Icon(d.type == 'mikrotik' ? Icons.router : Icons.cell_tower, color: const Color(0xFFF59E0B)),
              title: Text(d.name),
              subtitle: Text('${d.ip} • ${d.username}'),
              trailing: IconButton(
                icon: const Icon(Icons.delete, color: Colors.redAccent),
                onPressed: () async {
                  _list.removeAt(i);
                  await DeviceStorage.save(_list);
                  _refresh();
                },
              ),
            ),
          );
        },
      ),
    );
  }
}
