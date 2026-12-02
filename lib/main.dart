import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

void main() {
  runApp(const VaccineMonitorApp());
}

class VaccineMonitorApp extends StatelessWidget {
  const VaccineMonitorApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Cold-Chain Monitor',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B1120),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF2DD4BF),
          secondary: Color(0xFF3B82F6),
          surface: Color(0xFF111827),
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFF111827),
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0xFF1F2937)),
          ),
        ),
      ),
      home: const TelemetryHomePage(),
    );
  }
}

class TelemetryHomePage extends StatefulWidget {
  const TelemetryHomePage({super.key});

  @override
  State<TelemetryHomePage> createState() => _TelemetryHomePageState();
}

class _TelemetryHomePageState extends State<TelemetryHomePage> {
  String _baseUrl = 'https://vaccine-console-1093678942930.asia-south1.run.app';
  final TextEditingController _urlCtrl = TextEditingController(
    text: 'https://vaccine-console-1093678942930.asia-south1.run.app',
  );

  int _tabIndex = 0;
  int _pollMs = 1500;
  Timer? _timer;
  Map<String, dynamic>? _state;
  String? _error;
  bool _sendingCmd = false;
  bool _downloadingCsv = false;

  // Tracks dismissed log entries so "Clear Log" works instantaneously
  final Set<String> _clearedLogs = {};

  @override
  void initState() {
    super.initState();
    _fetchState();
    _startPolling();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _urlCtrl.dispose();
    super.dispose();
  }

  void _startPolling() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(milliseconds: _pollMs), (_) => _fetchState());
  }

  Future<void> _fetchState() async {
    try {
      final res = await http
          .get(Uri.parse('$_baseUrl/api/state'))
          .timeout(const Duration(seconds: 4));
      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        if (!mounted) return;
        setState(() {
          _state = data;
          _error = null;
        });
      } else {
        if (!mounted) return;
        setState(() => _error = 'HTTP ${res.statusCode}');
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Connection error');
    }
  }

  Future<void> _sendCmd(String cmd, String label) async {
    setState(() => _sendingCmd = true);
    try {
      final res = await http
          .post(Uri.parse('$_baseUrl/api/cmd?cmd=$cmd'))
          .timeout(const Duration(seconds: 4));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            res.statusCode == 200
                ? '$label queued — applies on next gateway sync'
                : 'Command failed (HTTP ${res.statusCode})',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
      await _fetchState();
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not reach Google Cloud Run')),
      );
    } finally {
      if (mounted) setState(() => _sendingCmd = false);
    }
  }

  Future<void> _downloadCsvLocal() async {
    setState(() => _downloadingCsv = true);
    try {
      final res = await http
          .get(Uri.parse('$_baseUrl/api/export.csv'))
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) {
        throw Exception('HTTP ${res.statusCode}');
      }

      final now = DateTime.now();
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}_${now.hour.toString().padLeft(2, '0')}${now.minute.toString().padLeft(2, '0')}';
      final fileName = 'vaccine_coldchain_$stamp.csv';

      // Save locally into app documents/cache and open Android Save/Share sheet
      final dir = await getApplicationDocumentsDirectory();
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(res.bodyBytes);

      // Also attempt direct copy into Android Downloads folder when permitted
      String savedNote = 'Saved $fileName';
      try {
        final dlDir = Directory('/storage/emulated/0/Download');
        if (await dlDir.exists()) {
          final dlFile = File('${dlDir.path}/$fileName');
          await dlFile.writeAsBytes(res.bodyBytes);
          savedNote = 'Saved to Downloads/$fileName';
        }
      } catch (_) {}

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(savedNote), duration: const Duration(seconds: 3)),
      );

      await Share.shareXFiles(
        [XFile(file.path, mimeType: 'text/csv')],
        subject: 'Vaccine Cold-Chain Log ($stamp)',
        text: 'Vaccine cold-chain telemetry CSV export',
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('CSV download failed: $e')),
      );
    } finally {
      if (mounted) setState(() => _downloadingCsv = false);
    }
  }

  void _clearLogs() {
    final logs = ((_state?['logs'] as List?) ?? []).map((e) => e.toString());
    setState(() {
      _clearedLogs.addAll(logs);
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Event log cleared'),
        duration: Duration(seconds: 2),
      ),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'SAFE':
      case 'CLOSED':
        return const Color(0xFF0F766E);
      case 'OVER_TEMP':
        return const Color(0xFFB91C1C);
      case 'FREEZE':
        return const Color(0xFF1D4ED8);
      case 'OPEN':
        return const Color(0xFFD97706);
      default:
        return const Color(0xFF475569);
    }
  }

  @override
  Widget build(BuildContext context) {
    final age = (_state?['cloud_age_s'] as num?)?.toInt() ?? -1;
    final online = _error == null && age >= 0 && age < 30;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B1120),
        surfaceTintColor: Colors.transparent,
        title: Row(
          children: [
            Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: online ? const Color(0xFF2DD4BF) : const Color(0xFFEF4444),
                boxShadow: [
                  BoxShadow(
                    color: (online ? const Color(0xFF2DD4BF) : const Color(0xFFEF4444))
                        .withOpacity(0.6),
                    blurRadius: 8,
                  ),
                ],
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Cold-Chain Monitor',
              style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Download CSV to phone',
            onPressed: _downloadingCsv ? null : _downloadCsvLocal,
            icon: _downloadingCsv
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.download_rounded),
          ),
          IconButton(
            tooltip: 'Refresh now',
            onPressed: _fetchState,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: IndexedStack(
        index: _tabIndex,
        children: [
          _buildLiveTab(online, age),
          _buildEventsTab(online),
          _buildSettingsTab(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF111827),
        indicatorColor: const Color(0xFF0F766E).withOpacity(0.35),
        selectedIndex: _tabIndex,
        onDestinationSelected: (i) => setState(() => _tabIndex = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.sensors), label: 'Live'),
          NavigationDestination(icon: Icon(Icons.list_alt), label: 'Events'),
          NavigationDestination(icon: Icon(Icons.tune), label: 'Controls'),
        ],
      ),
    );
  }

  Widget _buildOfflinePrompt(int age) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFFEF4444).withOpacity(0.15),
                  ),
                  child: const Icon(
                    Icons.power_settings_new_rounded,
                    size: 44,
                    color: Color(0xFFEF4444),
                  ),
                ),
                const SizedBox(height: 18),
                const Text(
                  'Target Device Offline',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 10),
                Text(
                  _error != null
                      ? 'Unable to reach Google Cloud ($_error). Check your phone internet connection.'
                      : 'Please turn on your Portenta H7 gateway and Nicla Sense ME sensor node, and ensure the gateway has Wi-Fi/4G connectivity.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 14, color: Color(0xFF94A3B8), height: 1.45),
                ),
                if (age >= 30) ...[
                  const SizedBox(height: 10),
                  Text(
                    'Last signal received ${age}s ago',
                    style: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                  ),
                ],
                const SizedBox(height: 22),
                FilledButton.icon(
                  onPressed: _fetchState,
                  icon: const Icon(Icons.refresh),
                  label: const Text('Check Connection'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildLiveTab(bool online, int age) {
    // When gateway is offline, show NO stale sensor data
    if (!online) {
      return _buildOfflinePrompt(age);
    }

    final kits = (_state?['kits'] as List?) ?? [];
    final roomC = (_state?['room_c'] as num?)?.toDouble() ?? 0.0;
    final roomH = (_state?['room_h'] as num?)?.toDouble() ?? 0.0;
    final distMm = (_state?['dist_mm'] as num?)?.toInt() ?? -1;
    final maxSafe = (_state?['max_safe_c'] as num?)?.toDouble() ?? 8.0;
    final muted = (_state?['muted'] as bool?) ?? false;
    final wifiRssi = (_state?['wifi_rssi'] as num?)?.toInt() ?? 0;
    final kitHist = ((_state?['kit_hist'] as List?) ?? [])
        .map((e) => (e as num).toDouble())
        .toList();
    final roomHist = ((_state?['room_hist'] as List?) ?? [])
        .map((e) => (e as num).toDouble())
        .toList();

    // ToF logic: permanently LID OPEN when connected; LID CLOSED only when object is within 120 mm
    final bool lidClosed = distMm >= 0 && distMm <= 120;
    final String lidStatus = lidClosed ? 'CLOSED' : 'OPEN';
    final String lidRangeText = distMm >= 0 ? '$distMm mm' : 'Clear (Open)';

    return RefreshIndicator(
      onRefresh: _fetchState,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(
            'Synced ${age}s ago · Uptime ${_state?['up_s'] ?? 0}s · Mumbai Cloud Run',
            style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
          ),
          const SizedBox(height: 12),

          // Quick remote action bar
          Row(
            children: [
              Expanded(
                child: _actionBtn(
                  muted ? 'Unmute' : 'Mute',
                  muted ? Icons.volume_off : Icons.volume_up,
                  () => _sendCmd('mute', 'Toggle mute'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _actionBtn(
                  'Clear Tamper',
                  Icons.verified_user_outlined,
                  () => _sendCmd('clear', 'Clear tamper'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _actionBtn(
                  'Reset 8°C',
                  Icons.restart_alt,
                  () => _sendCmd('reset', 'Reset 8.0°C'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Vaccine Kit Cards
          if (kits.isEmpty)
            const Card(
              margin: EdgeInsets.only(bottom: 14),
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Row(
                  children: [
                    Icon(Icons.bluetooth_searching, color: Color(0xFF94A3B8)),
                    SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        'Gateway online — turn on your Nicla Sense ME vaccine sensor node to begin streaming.',
                        style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            ...kits.map((raw) {
              final k = raw as Map<String, dynamic>;
              final status = k['status']?.toString() ?? 'OFFLINE';

              // If this specific Nicla node is offline, hide its stale numbers
              if (status == 'OFFLINE') {
                return Card(
                  margin: const EdgeInsets.only(bottom: 14),
                  child: Padding(
                    padding: const EdgeInsets.all(18),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${k['id']} · ${k['mac']}',
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF94A3B8),
                              ),
                            ),
                            _pill('OFFLINE', _statusColor('OFFLINE')),
                          ],
                        ),
                        const SizedBox(height: 14),
                        const Row(
                          children: [
                            Icon(Icons.sensors_off, color: Color(0xFFEF4444), size: 22),
                            SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                'Sensor node offline. Please turn on the Nicla Sense ME or move it within BLE range.',
                                style: TextStyle(color: Color(0xFFCBD5E1), fontSize: 13),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }

              final tempC = (k['temp_c'] as num?)?.toDouble() ?? 0.0;
              final hum = (k['hum'] as num?)?.toInt() ?? 0;
              final press = (k['press'] as num?)?.toInt() ?? 0;
              final rssi = (k['rssi'] as num?)?.toInt() ?? 0;
              final ageS = (k['age_s'] as num?)?.toInt() ?? 0;
              final tamper = (k['tamper'] as bool?) ?? false;
              final deltaT = tempC - roomC;

              return Card(
                margin: const EdgeInsets.only(bottom: 14),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '${k['id']} · ${k['mac']}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: Color(0xFF94A3B8),
                            ),
                          ),
                          _pill(status, _statusColor(status)),
                        ],
                      ),
                      if (tamper) ...[
                        const SizedBox(height: 10),
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                          decoration: BoxDecoration(
                            color: const Color(0xFFA855F7).withOpacity(0.18),
                            border: Border.all(color: const Color(0xFFA855F7)),
                            borderRadius: BorderRadius.circular(10),
                          ),
                          child: const Text(
                            'DROP / SHOCK TAMPER DETECTED',
                            style: TextStyle(
                              color: Color(0xFFE9D5FF),
                              fontWeight: FontWeight.w700,
                              fontSize: 12,
                            ),
                          ),
                        ),
                      ],
                      const SizedBox(height: 8),
                      Text(
                        '${tempC.toStringAsFixed(1)}°C',
                        style: const TextStyle(
                          fontSize: 52,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -2,
                          height: 1.05,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(child: _kpi('Box Humidity', '$hum %')),
                          const SizedBox(width: 8),
                          Expanded(child: _kpi('Pressure', '$press hPa')),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _kpi(
                              'ΔT vs Room',
                              '${deltaT >= 0 ? '+' : ''}${deltaT.toStringAsFixed(1)} °C',
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: _kpi('BLE Signal / Age', '$rssi dBm · ${ageS}s')),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),

          // Gateway Environment Card
          Card(
            margin: const EdgeInsets.only(bottom: 14),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text(
                        'CLINIC / GATEWAY ENVIRONMENT',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF94A3B8),
                        ),
                      ),
                      _pill('LID $lidStatus', _statusColor(lidStatus)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(child: _kpi('Room Temp', '${roomC.toStringAsFixed(1)} °C')),
                      const SizedBox(width: 8),
                      Expanded(child: _kpi('Room Humidity', '${roomH.toStringAsFixed(0)} %')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _kpi('Lid Range (ToF)', lidRangeText)),
                      const SizedBox(width: 8),
                      Expanded(child: _kpi('Safe Window', '2.0–${maxSafe.toStringAsFixed(1)} °C')),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: _kpi('Buzzer Alarm', muted ? 'MUTED' : 'ACTIVE')),
                      const SizedBox(width: 8),
                      Expanded(child: _kpi('Gateway Wi-Fi', '$wifiRssi dBm')),
                    ],
                  ),
                ],
              ),
            ),
          ),

          // Live Dual-Line Thermal Chart
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'REAL-TIME THERMAL TREND',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF94A3B8),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    height: 160,
                    width: double.infinity,
                    child: CustomPaint(
                      painter: _ThermalChartPainter(
                        kitHist: kitHist,
                        roomHist: roomHist,
                        maxSafeC: maxSafe,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Row(
                    children: [
                      _LegendDot(color: Color(0xFF2DD4BF), label: 'Vaccine Box'),
                      SizedBox(width: 14),
                      _LegendDot(color: Color(0xFF94A3B8), label: 'Room Ambient'),
                      SizedBox(width: 14),
                      _LegendDot(color: Color(0xFF0F766E), label: 'Safe Band'),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEventsTab(bool online) {
    final rawLogs = online ? ((_state?['logs'] as List?) ?? []) : [];
    final visibleLogs = rawLogs
        .map((e) => e.toString())
        .where((e) => !_clearedLogs.contains(e))
        .toList()
        .reversed
        .toList();

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Text(
                      'LIVE EVENT LOG',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF94A3B8),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: visibleLogs.isEmpty ? null : _clearLogs,
                      icon: const Icon(Icons.delete_outline, size: 16),
                      label: const Text('Clear Log', style: TextStyle(fontSize: 12)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (!online)
                  const Text(
                    'Device offline — turn on your Portenta H7 to view live events.',
                    style: TextStyle(color: Color(0xFF94A3B8)),
                  )
                else if (visibleLogs.isEmpty)
                  const Text(
                    'No events recorded yet.',
                    style: TextStyle(color: Color(0xFF94A3B8)),
                  )
                else
                  ...visibleLogs.map(
                    (e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        e,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          color: Color(0xFFCBD5E1),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildSettingsTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          margin: const EdgeInsets.only(bottom: 14),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'LOCAL DATA EXPORT',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 10),
                const Text(
                  'Download the full cold-chain temperature & tamper history as a .csv file directly to your phone.',
                  style: TextStyle(fontSize: 13, color: Color(0xFFCBD5E1)),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: _downloadingCsv ? null : _downloadCsvLocal,
                    icon: const Icon(Icons.download_rounded),
                    label: Text(_downloadingCsv ? 'Downloading CSV...' : 'Download CSV to Phone'),
                  ),
                ),
              ],
            ),
          ),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'GOOGLE CLOUD RUN ENDPOINT',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: _urlCtrl,
                  decoration: const InputDecoration(
                    border: OutlineInputBorder(),
                    isDense: true,
                    hintText: 'https://vaccine-console-....run.app',
                  ),
                ),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: () {
                      final cleaned = _urlCtrl.text.trim().replaceAll(RegExp(r'/$'), '');
                      if (cleaned.startsWith('http')) {
                        setState(() => _baseUrl = cleaned);
                        _fetchState();
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('Cloud endpoint updated')),
                        );
                      }
                    },
                    child: const Text('Save Endpoint'),
                  ),
                ),
                const SizedBox(height: 18),
                Text(
                  'Poll interval: ${(_pollMs / 1000).toStringAsFixed(1)} s',
                  style: const TextStyle(fontSize: 13, color: Color(0xFFCBD5E1)),
                ),
                Slider(
                  value: _pollMs.toDouble(),
                  min: 1000,
                  max: 5000,
                  divisions: 8,
                  label: '${(_pollMs / 1000).toStringAsFixed(1)}s',
                  onChanged: (v) {
                    setState(() => _pollMs = v.round());
                    _startPolling();
                  },
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _actionBtn(String label, IconData icon, VoidCallback onTap) {
    return OutlinedButton.icon(
      onPressed: _sendingCmd ? null : onTap,
      icon: Icon(icon, size: 16),
      label: Text(label, style: const TextStyle(fontSize: 12), overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: Colors.white,
        backgroundColor: const Color(0xFF1E293B),
        side: const BorderSide(color: Color(0xFF334155)),
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
    );
  }

  Widget _pill(String text, Color bg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        text,
        style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white),
      ),
    );
  }

  Widget _kpi(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF1F2937)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
          const SizedBox(height: 3),
          Text(value, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendDot({required this.color, required this.label});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 10, height: 4, color: color),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8))),
      ],
    );
  }
}

class _ThermalChartPainter extends CustomPainter {
  final List<double> kitHist;
  final List<double> roomHist;
  final double maxSafeC;

  _ThermalChartPainter({
    required this.kitHist,
    required this.roomHist,
    required this.maxSafeC,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (kitHist.length < 2) {
      final tp = TextPainter(
        text: const TextSpan(
          text: 'Collecting live samples...',
          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(12, size.height / 2 - 8));
      return;
    }

    final all = <double>[...kitHist, ...roomHist, 2.0, maxSafeC];
    final minV = all.reduce(math.min) - 2.0;
    final maxV = all.reduce(math.max) + 2.0;
    final span = math.max(1.0, maxV - minV);

    const leftPad = 34.0;
    final plotW = size.width - leftPad - 8;
    final plotH = size.height - 20;

    double yFor(double v) => 10 + plotH * (1.0 - (v - minV) / span);
    double xFor(int i, int n) => leftPad + (i / (n - 1)) * plotW;

    final yMax = yFor(maxSafeC);
    final yMin = yFor(2.0);
    canvas.drawRect(
      Rect.fromLTRB(leftPad, yMax, size.width - 8, yMin),
      Paint()..color = const Color(0xFF2DD4BF).withOpacity(0.14),
    );

    if (roomHist.length >= 2) {
      final pRoom = Path();
      for (int i = 0; i < roomHist.length; i++) {
        final x = xFor(i, roomHist.length);
        final y = yFor(roomHist[i]);
        if (i == 0) pRoom.moveTo(x, y); else pRoom.lineTo(x, y);
      }
      canvas.drawPath(
        pRoom,
        Paint()
          ..color = const Color(0xFF94A3B8)
          ..strokeWidth = 1.6
          ..style = PaintingStyle.stroke,
      );
    }

    final pKit = Path();
    for (int i = 0; i < kitHist.length; i++) {
      final x = xFor(i, kitHist.length);
      final y = yFor(kitHist[i]);
      if (i == 0) pKit.moveTo(x, y); else pKit.lineTo(x, y);
    }
    canvas.drawPath(
      pKit,
      Paint()
        ..color = const Color(0xFF2DD4BF)
        ..strokeWidth = 2.6
        ..style = PaintingStyle.stroke,
    );

    for (final entry in [
      (maxV.toStringAsFixed(0), 6.0),
      (minV.toStringAsFixed(0), size.height - 18.0),
    ]) {
      final tp = TextPainter(
        text: TextSpan(
          text: '${entry.$1}°',
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 11),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(2, entry.$2));
    }
  }

  @override
  bool shouldRepaint(covariant _ThermalChartPainter old) => true;
}
