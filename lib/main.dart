import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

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
    } catch (e) {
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
          _buildEventsTab(),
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

  Widget _buildLiveTab(bool online, int age) {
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

    final lidStatus = distMm < 0 ? 'NO TOF' : (distMm > 120 ? 'OPEN' : 'CLOSED');

    return RefreshIndicator(
      onRefresh: _fetchState,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        children: [
          Text(
            _error != null
                ? 'Offline: $_error'
                : (age >= 0
                    ? 'Synced ${age}s ago · Uptime ${_state?['up_s'] ?? 0}s · Mumbai Cloud Run'
                    : 'Waiting for first gateway push...'),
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
              child: Padding(
                padding: EdgeInsets.all(18),
                child: Text(
                  'Waiting for VKxx BLE beacons from Nicla Sense ME...',
                  style: TextStyle(color: Color(0xFF94A3B8)),
                ),
              ),
            )
          else
            ...kits.map((raw) {
              final k = raw as Map<String, dynamic>;
              final tempC = (k['temp_c'] as num?)?.toDouble() ?? 0.0;
              final hum = (k['hum'] as num?)?.toInt() ?? 0;
              final press = (k['press'] as num?)?.toInt() ?? 0;
              final rssi = (k['rssi'] as num?)?.toInt() ?? 0;
              final ageS = (k['age_s'] as num?)?.toInt() ?? 0;
              final tamper = (k['tamper'] as bool?) ?? false;
              final status = online ? (k['status']?.toString() ?? 'OFFLINE') : 'OFFLINE';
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
                      _pill(
                        lidStatus == 'NO TOF' ? 'NO TOF' : 'LID $lidStatus',
                        _statusColor(lidStatus),
                      ),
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
                      Expanded(child: _kpi('Lid Range (ToF)', distMm >= 0 ? '$distMm mm' : 'N/A')),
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

  Widget _buildEventsTab() {
    final logs = ((_state?['logs'] as List?) ?? []).reversed.toList();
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
                    Text(
                      _state?['server_rx_iso']?.toString() ?? '--',
                      style: const TextStyle(fontSize: 11, color: Color(0xFF94A3B8)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                if (logs.isEmpty)
                  const Text('No events recorded yet.',
                      style: TextStyle(color: Color(0xFF94A3B8)))
                else
                  ...logs.map(
                    (e) => Padding(
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      child: Text(
                        e.toString(),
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
                  child: FilledButton(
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
                const SizedBox(height: 8),
                Text(
                  'CSV Export URL:\n$_baseUrl/api/export.csv',
                  style: const TextStyle(fontSize: 12, color: Color(0xFF94A3B8)),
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

    // Safe band (2.0 C to maxSafeC)
    final yMax = yFor(maxSafeC);
    final yMin = yFor(2.0);
    canvas.drawRect(
      Rect.fromLTRB(leftPad, yMax, size.width - 8, yMin),
      Paint()..color = const Color(0xFF2DD4BF).withOpacity(0.14),
    );

    // Room ambient line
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

    // Vaccine box line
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

    // Y-axis min/max labels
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
