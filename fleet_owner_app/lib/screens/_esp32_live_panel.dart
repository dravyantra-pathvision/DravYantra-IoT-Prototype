// _esp32_live_panel.dart
// Live hardware telemetry dashboard component with real-time calculations
// Computed directly from physical ESP32 (NEO-6M GPS + MPU6050 6-DOF IMU)

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../core/theme.dart';

class Esp32LivePanel extends StatefulWidget {
  const Esp32LivePanel({super.key});

  @override
  State<Esp32LivePanel> createState() => _Esp32LivePanelState();
}

class _Esp32LivePanelState extends State<Esp32LivePanel> {
  static const _deviceId = 'DRV_ESP32_001';
  static const _apiUrl   = 'http://localhost:3000/api/telemetry/live?deviceId=$_deviceId';
  static const _pollMs   = 5000; // Matches ESP32 send interval

  Timer? _timer;
  bool _loading = true;
  bool _connected = false;
  String? _lastPacket;
  String _uptime = '--';
  int _totalPackets = 0;
  double _totalDistanceKm = 0.0;
  double _maxSpeed = 0.0;
  double _avgSpeed = 0.0;
  double _avgVibration = 0.0;

  // Real-time sensor readings & calculations
  double? _lat, _lng, _speed, _vibration;
  double? _accelX, _accelY, _accelZ;
  double? _totalAccel, _gForce, _pitch, _roll;
  String _roadQuality = 'Smooth';
  String _motionStatus = 'Stationary';
  String _status = 'idle';

  // Last 15 vibration readings for sparkline
  final List<double> _vibHistory = [];

  @override
  void initState() {
    super.initState();
    _fetchData();
    _timer = Timer.periodic(const Duration(milliseconds: _pollMs), (_) => _fetchData());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _fetchData() async {
    try {
      final resp = await http.get(Uri.parse(_apiUrl)).timeout(const Duration(seconds: 4));
      if (!mounted) return;
      if (resp.statusCode == 200) {
        final data    = jsonDecode(resp.body) as Map<String, dynamic>;
        final v       = data['vehicle'] as Map<String, dynamic>?;
        final stats   = data['stats'] as Map<String, dynamic>? ?? {};
        final history = (data['history'] as List?) ?? [];

        setState(() {
          _loading         = false;
          _connected       = data['connected'] == true;
          _lastPacket      = data['lastPacketAt'] as String?;
          _uptime          = data['uptimeFormatted'] as String? ?? '--';
          _totalPackets    = (stats['totalPackets'] as num?)?.toInt() ?? 0;
          _totalDistanceKm = (stats['totalDistanceKm'] as num?)?.toDouble() ?? 0.0;
          _maxSpeed        = (stats['maxSpeed'] as num?)?.toDouble() ?? 0.0;
          _avgSpeed        = (stats['avgSpeed'] as num?)?.toDouble() ?? 0.0;
          _avgVibration    = (stats['avgVibration'] as num?)?.toDouble() ?? 0.0;

          if (v != null) {
            _lat          = (v['lat'] as num?)?.toDouble();
            _lng          = (v['lng'] as num?)?.toDouble();
            _speed        = (v['speed'] as num?)?.toDouble();
            _vibration    = (v['vibration'] as num?)?.toDouble();
            _accelX       = (v['accelX'] as num?)?.toDouble();
            _accelY       = (v['accelY'] as num?)?.toDouble();
            _accelZ       = (v['accelZ'] as num?)?.toDouble();
            _totalAccel   = (v['totalAccel'] as num?)?.toDouble();
            _gForce       = (v['gForce'] as num?)?.toDouble();
            _pitch        = (v['pitch'] as num?)?.toDouble();
            _roll         = (v['roll'] as num?)?.toDouble();
            _roadQuality  = (v['roadQuality'] as String?) ?? 'Smooth';
            _motionStatus = (v['motionStatus'] as String?) ?? 'Stationary';
            _status       = (v['status'] as String?) ?? 'idle';
          }

          // Build vibration sparkline history
          _vibHistory.clear();
          final reversed = history.reversed.toList();
          for (final h in reversed) {
            final vib = (h['vibration'] as num?)?.toDouble();
            if (vib != null) _vibHistory.add(vib);
            if (_vibHistory.length >= 15) break;
          }
        });
      }
    } catch (_) {
      if (mounted) setState(() { _loading = false; _connected = false; });
    }
  }

  String _formatTime(String? iso) {
    if (iso == null) return '--';
    try {
      return DateFormat('HH:mm:ss').format(DateTime.parse(iso).toLocal());
    } catch (_) {
      return '--';
    }
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: _connected ? AppTheme.success.withOpacity(0.35) : Colors.grey.shade200,
          width: 1.5,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // ── HEADER ────────────────────────────────────────────────────────
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: const Color(0xFF0F172A),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.memory_rounded, color: Colors.cyanAccent, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Text(
                          'ESP32 Live Hardware Feed',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.bold,
                            color: AppTheme.textPrimary,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: const Text(
                            'LIVE SENSORS',
                            style: TextStyle(color: Colors.cyanAccent, fontSize: 9, fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Node: $_deviceId  •  Vehicle: KA 33 ESP 001  •  Hardware: ESP32 + NEO-6M GPS + MPU6050',
                      style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
              ),
              // Connection status pill
              AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(
                  color: (_connected ? AppTheme.success : Colors.grey.shade400).withOpacity(0.12),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: _connected ? AppTheme.success : Colors.grey.shade400,
                    width: 1.2,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: _connected ? AppTheme.success : Colors.grey.shade400,
                        shape: BoxShape.circle,
                        boxShadow: _connected
                            ? [BoxShadow(color: AppTheme.success.withOpacity(0.6), blurRadius: 6, spreadRadius: 1)]
                            : null,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _connected ? 'ONLINE (5s POLL)' : 'OFFLINE',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _connected ? AppTheme.success : Colors.grey.shade600,
                        letterSpacing: 0.4,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          const SizedBox(height: 8),
          Row(
            children: [
              const Icon(Icons.timer_outlined, size: 13, color: AppTheme.textSecondary),
              const SizedBox(width: 5),
              Text(
                'ESP32 Uptime: $_uptime  •  Processed: $_totalPackets packets  •  Last Packet: ${_formatTime(_lastPacket)}',
                style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w500),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // ── KINEMATICS & SENSOR CALCULATIONS ─────────────────────────────
          if (_loading)
            const Center(
              child: Padding(
                padding: EdgeInsets.symmetric(vertical: 28),
                child: CircularProgressIndicator(strokeWidth: 2.5),
              ),
            )
          else ...[
            LayoutBuilder(
              builder: (ctx, constraints) {
                final isDesktop = constraints.maxWidth > 900;
                final tiles = [
                  // 1. GPS Location Tile
                  _HardwareCard(
                    icon: Icons.my_location_rounded,
                    iconColor: const Color(0xFF2563EB),
                    title: 'GPS POSITION (NEO-6M)',
                    badge: 'FIXED 3D',
                    badgeColor: const Color(0xFF2563EB),
                    primaryValue: _lat != null ? '${_lat!.toStringAsFixed(6)}° N' : '--',
                    subValue: _lng != null ? '${_lng!.toStringAsFixed(6)}° E' : '--',
                    metricLabel: 'Geo Coordinates',
                    footerText: 'Distance Traveled: ${_totalDistanceKm.toStringAsFixed(3)} km',
                  ),

                  // 2. Speed & Motion Dynamics
                  _HardwareCard(
                    icon: Icons.speed_rounded,
                    iconColor: const Color(0xFF059669),
                    title: 'SPEED & MOTION',
                    badge: _motionStatus.toUpperCase(),
                    badgeColor: _speed != null && _speed! > 0.5 ? AppTheme.success : AppTheme.textSecondary,
                    primaryValue: _speed != null ? '${_speed!.toStringAsFixed(2)} km/h' : '0.00 km/h',
                    subValue: 'Status: ${_status.toUpperCase()}',
                    metricLabel: 'GPS Ground Speed',
                    footerText: 'Max Speed: ${_maxSpeed.toStringAsFixed(1)} km/h  •  Avg: ${_avgSpeed.toStringAsFixed(1)} km/h',
                  ),

                  // 3. Dynamic Vibration & Road Quality (Calculated from MPU6050)
                  _HardwareCard(
                    icon: Icons.vibration_rounded,
                    iconColor: _vibration != null && _vibration! > 1.5 ? AppTheme.danger : const Color(0xFFD97706),
                    title: 'VIBRATION CALCULATION',
                    badge: _roadQuality.toUpperCase(),
                    badgeColor: _vibration != null && _vibration! > 1.5 ? AppTheme.danger : const Color(0xFFD97706),
                    primaryValue: _vibration != null ? '${_vibration!.toStringAsFixed(3)} m/s²' : '--',
                    subValue: 'Formula: ||a| - 9.80665|',
                    metricLabel: 'Dynamic Net Shock',
                    sparkline: _vibHistory,
                    footerText: 'Avg Shock: ${_avgVibration.toStringAsFixed(3)} m/s²',
                  ),

                  // 4. IMU 3-Axis & G-Force
                  _HardwareCard(
                    icon: Icons.explore_rounded,
                    iconColor: const Color(0xFF7C3AED),
                    title: 'TRI-AXIS ACCELEROMETER',
                    badge: _gForce != null ? '${_gForce!.toStringAsFixed(2)} G' : '1.00 G',
                    badgeColor: const Color(0xFF7C3AED),
                    primaryValue: _totalAccel != null ? '${_totalAccel!.toStringAsFixed(2)} m/s²' : '9.81 m/s²',
                    subValue: 'Pitch: ${_pitch?.toStringAsFixed(1) ?? "0.0"}°  •  Roll: ${_roll?.toStringAsFixed(1) ?? "0.0"}°',
                    metricLabel: 'Magnitude: √(ax²+ay²+az²)',
                    footerText: 'ax: ${_accelX?.toStringAsFixed(2) ?? "--"}  |  ay: ${_accelY?.toStringAsFixed(2) ?? "--"}  |  az: ${_accelZ?.toStringAsFixed(2) ?? "--"}',
                  ),
                ];

                if (isDesktop) {
                  return Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (int i = 0; i < tiles.length; i++) ...[
                        Expanded(child: tiles[i]),
                        if (i < tiles.length - 1) const SizedBox(width: 14),
                      ],
                    ],
                  );
                } else {
                  return Column(
                    children: [
                      for (int i = 0; i < tiles.length; i++) ...[
                        tiles[i],
                        if (i < tiles.length - 1) const SizedBox(height: 12),
                      ],
                    ],
                  );
                }
              },
            ),

            const SizedBox(height: 16),

            // ── BOTTOM ACTION BAR ──────────────────────────────────────────
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xFFF8FAFC),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Row(
                children: [
                  const Icon(Icons.pin_drop_rounded, size: 18, color: AppTheme.danger),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Live Pin: ${_lat?.toStringAsFixed(7) ?? "13.2864"}, ${_lng?.toStringAsFixed(7) ?? "77.5948"} (Bengaluru / Chikkaballapura)',
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  ElevatedButton.icon(
                    onPressed: () => context.go('/live-tracking'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryBlue,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      elevation: 0,
                    ),
                    icon: const Icon(Icons.map_rounded, size: 15),
                    label: const Text('View On Live Map', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ── HARDWARE METRIC CARD ─────────────────────────────────────────────────────
class _HardwareCard extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String title;
  final String badge;
  final Color badgeColor;
  final String primaryValue;
  final String subValue;
  final String metricLabel;
  final String footerText;
  final List<double> sparkline;

  const _HardwareCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.badge,
    required this.badgeColor,
    required this.primaryValue,
    required this.subValue,
    required this.metricLabel,
    required this.footerText,
    this.sparkline = const [],
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: iconColor.withOpacity(0.03),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: iconColor.withOpacity(0.18)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top title + badge
          Row(
            children: [
              Icon(icon, size: 17, color: iconColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textSecondary,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: badgeColor.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  badge,
                  style: TextStyle(
                    fontSize: 9,
                    fontWeight: FontWeight.bold,
                    color: badgeColor,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          // Primary Value
          Text(
            primaryValue,
            style: const TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary,
              letterSpacing: -0.2,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            subValue,
            style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w500),
          ),

          if (sparkline.length >= 2) ...[
            const SizedBox(height: 10),
            SizedBox(
              height: 26,
              width: double.infinity,
              child: CustomPaint(
                painter: _VibrationSparklinePainter(sparkline, iconColor),
              ),
            ),
          ] else ...[
            const SizedBox(height: 8),
          ],

          const Divider(height: 16),

          // Footer calculation text
          Row(
            children: [
              Expanded(
                child: Text(
                  footerText,
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: iconColor.withOpacity(0.85),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ── SPARKLINE PAINTER ────────────────────────────────────────────────────────
class _VibrationSparklinePainter extends CustomPainter {
  final List<double> data;
  final Color color;

  _VibrationSparklinePainter(this.data, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    if (data.length < 2) return;

    final minV  = data.reduce((a, b) => a < b ? a : b);
    final maxV  = data.reduce((a, b) => a > b ? a : b);
    final range = (maxV - minV).abs();

    double xOf(int i) => (i / (data.length - 1)) * size.width;
    double yOf(double v) {
      if (range == 0) return size.height / 2;
      return size.height - ((v - minV) / range) * (size.height * 0.8) - (size.height * 0.1);
    }

    final fill = Path()..moveTo(xOf(0), size.height);
    fill.lineTo(xOf(0), yOf(data[0]));
    for (int i = 1; i < data.length; i++) {
      fill.lineTo(xOf(i), yOf(data[i]));
    }
    fill.lineTo(xOf(data.length - 1), size.height);
    fill.close();

    canvas.drawPath(fill, Paint()..color = color.withOpacity(0.08)..style = PaintingStyle.fill);

    final line = Path()..moveTo(xOf(0), yOf(data[0]));
    for (int i = 1; i < data.length; i++) {
      line.lineTo(xOf(i), yOf(data[i]));
    }

    canvas.drawPath(
      line,
      Paint()
        ..color = color.withOpacity(0.85)
        ..strokeWidth = 1.8
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    canvas.drawCircle(
      Offset(xOf(data.length - 1), yOf(data.last)),
      3.5,
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_VibrationSparklinePainter old) =>
      old.data.length != data.length ||
      (data.isNotEmpty && old.data.last != data.last);
}
