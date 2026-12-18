// _esp32_live_panel.dart
// Live hardware telemetry dashboard component with real-time calculations
// Computed directly from physical ESP32 (NEO-6M GPS + MPU6050 6-DOF IMU)

import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../core/config.dart';
import '../core/theme.dart';

class Esp32LivePanel extends StatefulWidget {
  const Esp32LivePanel({super.key});

  @override
  State<Esp32LivePanel> createState() => _Esp32LivePanelState();
}

class _Esp32LivePanelState extends State<Esp32LivePanel> {
  static const List<String> _availableDevices = ['DRAV-001', 'DRV_ESP32_001'];
  String _deviceId = 'DRAV-001';
  static const _pollMs = 5000;

  String get _apiUrl => '${AppConfig.apiBaseUrl}/api/telemetry/live?deviceId=$_deviceId';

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
  bool _gpsFix = false;
  int? _gpsSats;
  bool _vibrationMoving = false;
  Map<String, dynamic>? _fuelSensor;
  Map<String, dynamic>? _analytics;

  // Legacy MPU6050 fields (kept for DRV_ESP32_001 compatibility)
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
        final fuelMap = data['fuelSensor'] as Map<String, dynamic>?;
        final analyticsMap = data['analytics'] as Map<String, dynamic>?;

        setState(() {
          _loading         = false;
          _connected       = data['connected'] == true;
          _lastPacket      = data['lastPacketAt'] as String?;
          _uptime          = data['uptimeFormatted'] as String? ?? '--';
          _gpsFix          = data['gpsFixBool'] == true || data['gpsFix'] == 'fixed' || data['gpsFix'] == true;
          _gpsSats         = (data['gpsSats'] as num?)?.toInt();
          _vibrationMoving = data['vibrationMoving'] == true;
          _fuelSensor      = fuelMap;
          _analytics       = analyticsMap;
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
          } else {
            _lat = null;
            _lng = null;
            _speed = null;
            _vibration = null;
            _status = 'idle';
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
    return LayoutBuilder(
      builder: (context, panelConstraints) {
        final panelWidth = panelConstraints.maxWidth;
        final isMobile = panelWidth < 600;
        final isCompactBar = panelWidth < 520;

        final headerIcon = Container(
          padding: EdgeInsets.all(isMobile ? 9 : 10),
          decoration: BoxDecoration(
            color: const Color(0xFF0F172A),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(Icons.memory_rounded, color: Colors.cyanAccent, size: isMobile ? 20 : 22),
        );

        final titleBlock = Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  'ESP32 Live Hardware Feed',
                  style: TextStyle(
                    fontSize: isMobile ? 15.5 : 17,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                    letterSpacing: -0.3,
                  ),
                ),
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
            const SizedBox(height: 4),
            Text(
              _deviceId == 'DRAV-001'
                  ? 'Node: $_deviceId  •  Hardware: ESP32 + GPS + ADXL345 + BLE Fuel'
                  : 'Node: $_deviceId  •  Vehicle: KA 33 ESP 001  •  Hardware: ESP32 + NEO-6M GPS + MPU6050',
              style: TextStyle(fontSize: isMobile ? 11.5 : 12, color: AppTheme.textSecondary),
            ),
          ],
        );

        final deviceDropdown = Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
          decoration: BoxDecoration(
            color: const Color(0xFFF1F5F9),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: Colors.grey.shade300),
          ),
          child: DropdownButtonHideUnderline(
            child: DropdownButton<String>(
              value: _deviceId,
              isDense: true,
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: AppTheme.textPrimary),
              items: _availableDevices
                  .map((id) => DropdownMenuItem(value: id, child: Text(id)))
                  .toList(),
              onChanged: (val) {
                if (val == null || val == _deviceId) return;
                setState(() {
                  _deviceId = val;
                  _loading = true;
                  _fuelSensor = null;
                });
                _fetchData();
              },
            ),
          ),
        );

        final statusPill = AnimatedContainer(
          duration: const Duration(milliseconds: 300),
          padding: EdgeInsets.symmetric(horizontal: isMobile ? 12 : 14, vertical: 6),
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
        );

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
          padding: EdgeInsets.all(isMobile ? 14 : 22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── HEADER ────────────────────────────────────────────────────
              if (isMobile) ...[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    headerIcon,
                    const SizedBox(width: 12),
                    Expanded(child: titleBlock),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    deviceDropdown,
                    statusPill,
                  ],
                ),
              ] else
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    headerIcon,
                    const SizedBox(width: 14),
                    Expanded(child: titleBlock),
                    const SizedBox(width: 12),
                    deviceDropdown,
                    const SizedBox(width: 10),
                    statusPill,
                  ],
                ),

              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Padding(
                    padding: EdgeInsets.only(top: 1),
                    child: Icon(Icons.timer_outlined, size: 13, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(width: 5),
                  Expanded(
                    child: Text(
                      'ESP32 Uptime: $_uptime  •  Processed: $_totalPackets packets  •  Last Packet: ${_formatTime(_lastPacket)}',
                      style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w500),
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 18),

              // ── KINEMATICS & SENSOR CALCULATIONS ──────────────────────────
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
                    final isTablet = constraints.maxWidth >= 560 && constraints.maxWidth <= 900;
                    final tiles = [
                      // 1. GPS Location Tile
                      _HardwareCard(
                        icon: Icons.my_location_rounded,
                        iconColor: const Color(0xFF2563EB),
                        title: 'GPS POSITION (NEO-6M)',
                        badge: _gpsFix
                            ? 'FIX (${_gpsSats ?? '--'} SATS)'
                            : 'NO FIX (${_gpsSats ?? 0} SATS)',
                        badgeColor: _gpsFix ? const Color(0xFF2563EB) : const Color(0xFFD97706),
                        primaryValue: _lat != null ? '${_lat!.toStringAsFixed(6)}° N' : (_connected ? 'Waiting for fix' : '--'),
                        subValue: _lng != null ? '${_lng!.toStringAsFixed(6)}° E' : 'Sats: ${_gpsSats ?? 0}',
                        metricLabel: 'Geo Coordinates',
                        footerText: 'Distance Traveled: ${_totalDistanceKm.toStringAsFixed(3)} km',
                      ),

                      // 2. Speed & Motion Dynamics
                      _HardwareCard(
                        icon: Icons.speed_rounded,
                        iconColor: const Color(0xFF059669),
                        title: 'SPEED & MOTION',
                        badge: _motionStatus.toUpperCase(),
                        badgeColor: (_speed != null && _speed! > 0.5) || _vibrationMoving
                            ? AppTheme.success
                            : AppTheme.textSecondary,
                        primaryValue: _speed != null ? '${_speed!.toStringAsFixed(1)} km/h' : '0.0 km/h',
                        subValue: 'Status: ${_status.toUpperCase()}',
                        metricLabel: 'GPS Ground Speed',
                        footerText: 'Max Speed: ${_maxSpeed.toStringAsFixed(1)} km/h  •  Avg: ${_avgSpeed.toStringAsFixed(1)} km/h',
                      ),

                      // 3. Dynamic Vibration (ADXL345 / MPU6050)
                      _HardwareCard(
                        icon: Icons.vibration_rounded,
                        iconColor: _vibration != null && _vibration! > 1.5 ? AppTheme.danger : const Color(0xFFD97706),
                        title: _deviceId == 'DRAV-001' ? 'VIBRATION (ADXL345)' : 'VIBRATION CALCULATION',
                        badge: _deviceId == 'DRAV-001'
                            ? (_vibrationMoving ? 'MOVING' : 'STILL')
                            : _roadQuality.toUpperCase(),
                        badgeColor: (_vibration != null && _vibration! > 1.5) || _vibrationMoving
                            ? const Color(0xFFD97706)
                            : AppTheme.textSecondary,
                        primaryValue: _vibration != null ? '${_vibration!.toStringAsFixed(2)} m/s²' : '--',
                        subValue: _deviceId == 'DRAV-001'
                            ? 'Road: $_roadQuality'
                            : 'Formula: ||a| - 9.80665|',
                        metricLabel: 'Dynamic Net Shock',
                        sparkline: _vibHistory,
                        footerText: 'Avg Shock: ${_avgVibration.toStringAsFixed(3)} m/s²',
                      ),

                      // 4. BLE Fuel Sensor (or Legacy Tri-Axis IMU)
                      if (_fuelSensor != null || _deviceId == 'DRAV-001')
                        _buildFuelCard()
                      else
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
                    } else if (isTablet) {
                      return Column(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: tiles[0]),
                              const SizedBox(width: 12),
                              Expanded(child: tiles[1]),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: tiles[2]),
                              const SizedBox(width: 12),
                              Expanded(child: tiles[3]),
                            ],
                          ),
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

                // ── BACKEND FUEL, LOSS, MILEAGE & CARBON ANALYTICS ─────────
                _buildAnalyticsStrip(context),

                const SizedBox(height: 16),

                // ── BOTTOM ACTION BAR ──────────────────────────────────────
                Container(
                  padding: EdgeInsets.symmetric(horizontal: isCompactBar ? 12 : 16, vertical: 12),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF8FAFC),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.grey.shade200),
                  ),
                  child: isCompactBar
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                const Icon(Icons.pin_drop_rounded, size: 18, color: AppTheme.danger),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _lat != null && _lng != null
                                        ? 'Live Pin: ${_lat!.toStringAsFixed(6)}, ${_lng!.toStringAsFixed(6)}'
                                        : 'Live Pin: Waiting for GPS fix from $_deviceId...',
                                    style: const TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: AppTheme.textPrimary,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            ElevatedButton.icon(
                              onPressed: () => context.go('/live-tracking'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppTheme.primaryBlue,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                                elevation: 0,
                              ),
                              icon: const Icon(Icons.map_rounded, size: 15),
                              label: const Text('View On Live Map', style: TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            const Icon(Icons.pin_drop_rounded, size: 18, color: AppTheme.danger),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _lat != null && _lng != null
                                    ? 'Live Pin: ${_lat!.toStringAsFixed(6)}, ${_lng!.toStringAsFixed(6)}'
                                    : 'Live Pin: Waiting for GPS fix from $_deviceId...',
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
      },
    );
  }

  Widget _buildAnalyticsStrip(BuildContext context) {
    final a = _analytics ?? {};
    final fuelLevelL = (a['fuelLevelLiters'] as num?)?.toDouble() ?? 0.0;
    final tankCapL = (a['tankCapacityL'] as num?)?.toDouble() ?? 100.0;
    final consumedL = (a['fuelConsumedL'] as num?)?.toDouble() ?? 0.0;
    final totalSpend = (a['fuelCostRupees'] as num?)?.toDouble() ?? 0.0;
    final lossL = (a['totalLossLiters'] as num?)?.toDouble() ?? 0.0;
    final lossRs = (a['totalLossRupees'] as num?)?.toDouble() ?? 0.0;
    final avgMil = (a['avgMileageKmL'] as num?)?.toDouble() ?? 0.0;
    final co2Emitted = (a['co2EmittedKg'] as num?)?.toDouble() ?? 0.0;
    final co2Avoided = (a['co2AvoidedKg'] as num?)?.toDouble() ?? 0.0;
    final carbonReduced = (a['carbonReducedKg'] as num?)?.toDouble() ?? 0.0;
    final suspectCount = (a['suspectLogCount'] as num?)?.toInt() ?? 0;
    final fuelPricePerL = (a['fuelPricePerLiter'] as num?)?.toDouble();
    final fuelPriceSource = (a['fuelPriceSource'] as String?) ?? 'OpenFuel';

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text(
                'BACKEND TELEMETRY CALCULATIONS (LIVE)',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.bold,
                  color: AppTheme.textSecondary,
                  letterSpacing: 0.5,
                ),
              ),
              if (fuelPricePerL != null && fuelPricePerL > 0)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    'Rate: ₹${fuelPricePerL.toStringAsFixed(2)}/L ($fuelPriceSource)',
                    style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          LayoutBuilder(
            builder: (context, constraints) {
              final maxW = constraints.maxWidth;
              final isNarrow = maxW < 520;
              final halfW = isNarrow ? ((maxW - 10) / 2).clamp(120.0, maxW) : null;
              return Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  _MiniCalcChip(
                    label: 'Fuel Level',
                    value: '${fuelLevelL.toStringAsFixed(1)} / ${tankCapL.toStringAsFixed(0)} L',
                    color: const Color(0xFF0891B2),
                    minWidth: halfW,
                    maxWidth: maxW,
                    onTap: () => context.go('/fuel'),
                  ),
                  _MiniCalcChip(
                    label: 'Consumed / Spend',
                    value: '${consumedL.toStringAsFixed(2)} L • ₹${totalSpend.toStringAsFixed(0)}',
                    color: AppTheme.primaryBlue,
                    minWidth: halfW,
                    maxWidth: maxW,
                    onTap: () => context.go('/fuel-consumed'),
                  ),
                  _MiniCalcChip(
                    label: 'Fuel Loss',
                    value: '${lossL.toStringAsFixed(2)} L • ₹${lossRs.toStringAsFixed(0)}',
                    color: AppTheme.danger,
                    minWidth: halfW,
                    maxWidth: maxW,
                    onTap: () => context.go('/fuel-loss'),
                  ),
                  _MiniCalcChip(
                    label: 'Avg Mileage',
                    value: '${avgMil.toStringAsFixed(2)} km/L',
                    color: Colors.deepPurple,
                    minWidth: halfW,
                    maxWidth: maxW,
                    onTap: () => context.go('/fuel'),
                  ),
                  _MiniCalcChip(
                    label: 'CO₂ & Carbon',
                    value: '${co2Emitted.toStringAsFixed(2)} kg CO₂ • ${co2Avoided.toStringAsFixed(2)} kg saved (${carbonReduced.toStringAsFixed(2)} kg C)',
                    color: AppTheme.success,
                    minWidth: isNarrow ? maxW : null,
                    maxWidth: maxW,
                    onTap: () => context.go('/carbon-analytics'),
                  ),
                  _MiniCalcChip(
                    label: 'Suspect Logs',
                    value: '$suspectCount flagged',
                    color: suspectCount > 0 ? AppTheme.danger : AppTheme.textSecondary,
                    minWidth: isNarrow ? maxW : null,
                    maxWidth: maxW,
                    onTap: () => context.go('/fuel'),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _buildFuelCard() {
    final fs = _fuelSensor;
    final a = _analytics;
    final online = fs?['online'] == true;
    final percent = (fs?['percent'] as num?)?.toDouble();
    final liters = (a?['fuelLevelLiters'] as num?)?.toDouble();
    final smoothed = (fs?['smoothed'] as num?)?.toDouble();
    final raw = (fs?['raw'] as num?)?.toInt();
    final batteryV = (fs?['batteryV'] as num?)?.toDouble();
    final tempC = (fs?['tempC'] as num?)?.toInt();
    final tilt = (fs?['tilt'] as num?)?.toInt();
    final ageS = (fs?['ageS'] as num?)?.toInt();

    return _HardwareCard(
      icon: Icons.local_gas_station_rounded,
      iconColor: online ? const Color(0xFF0891B2) : Colors.grey.shade600,
      title: 'BLE FUEL SENSOR',
      badge: online ? 'ONLINE' : (fs != null ? 'STALE (${ageS ?? "--"}s)' : 'WAITING'),
      badgeColor: online ? AppTheme.success : const Color(0xFFD97706),
      primaryValue: percent != null
          ? '${percent.toStringAsFixed(1)} %${liters != null ? " (${liters.toStringAsFixed(1)} L)" : ""}'
          : '-- %',
      subValue: smoothed != null
          ? 'Smoothed: ${smoothed.toStringAsFixed(1)}  •  Raw: ${raw ?? "--"}'
          : 'Waiting for BLE beacon',
      metricLabel: 'BLE Fuel Level',
      footerText: 'Batt: ${batteryV?.toStringAsFixed(1) ?? "--"}V  |  Temp: ${tempC ?? "--"}°C  |  Tilt: ${tilt ?? "--"}°',
    );
  }
}

class _MiniCalcChip extends StatelessWidget {
  final String label;
  final String value;
  final Color color;
  final double? minWidth;
  final double? maxWidth;
  final VoidCallback? onTap;

  const _MiniCalcChip({
    required this.label,
    required this.value,
    required this.color,
    this.minWidth,
    this.maxWidth,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          minWidth: minWidth ?? 0,
          maxWidth: maxWidth ?? double.infinity,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: color.withOpacity(0.25)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 2),
              Text(
                value,
                style: TextStyle(fontSize: 12, color: color, fontWeight: FontWeight.bold),
              ),
            ],
          ),
        ),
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
