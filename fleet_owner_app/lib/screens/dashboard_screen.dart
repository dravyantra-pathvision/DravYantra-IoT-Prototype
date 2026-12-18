import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../models/engine.dart';
import 'compliance_details_screen.dart';
import 'driver_profile_screen.dart';
import '_esp32_live_panel.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checkProfileCompletion();
    });
  }

  void _checkProfileCompletion() async {
    if (!mounted) return;
    final engine = Provider.of<DataEngine>(context, listen: false);
    
    while (!engine.profileLoaded && mounted) {
      await Future.delayed(const Duration(milliseconds: 500));
    }
    if (!mounted) return;

    final bool isUserComplete = engine.user.isComplete;
    final bool isOrgComplete = engine.org.isComplete;
    
    if (!isUserComplete || !isOrgComplete) {
      final now = DateTime.now();
      final lastPrompted = engine.lastPromptedAt;
      
      if (lastPrompted == null || now.difference(lastPrompted).inHours >= 24) {
        String missing = '';
        if (!isUserComplete && !isOrgComplete) {
          missing = 'User Profile and Organization Profile';
        } else if (!isUserComplete) {
          missing = 'User Profile';
        } else {
          missing = 'Organization Profile';
        }

        showDialog(
          context: context,
          barrierDismissible: false,
          builder: (dialogCtx) {
            return AlertDialog(
              backgroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
              title: const Row(
                children: [
                  Icon(LucideIcons.alertTriangle, color: AppTheme.danger, size: 24),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Complete Profile Setup',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: AppTheme.textPrimary),
                    ),
                  ),
                ],
              ),
              content: Text(
                'Please complete your $missing in Settings to unlock all DravYantra Logistics features.',
                style: const TextStyle(fontSize: 14, color: AppTheme.textSecondary),
              ),
              actions: [
                TextButton(
                  onPressed: () {
                    engine.recordPromptTime();
                    Navigator.pop(dialogCtx);
                  },
                  child: const Text('Remind Me Later', style: TextStyle(color: AppTheme.textSecondary)),
                ),
                ElevatedButton(
                  onPressed: () {
                    engine.recordPromptTime();
                    Navigator.pop(dialogCtx);
                    context.go('/settings');
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryBlue,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                  ),
                  child: const Text('Go to Settings'),
                ),
              ],
            );
          },
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16.0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _PeriodSelector(),
          const SizedBox(height: 16),
          const _KpiGrid(),
          const SizedBox(height: 16),
          const _LiveFuelPriceCard(),
          const SizedBox(height: 16),
          const Esp32LivePanel(),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth > 1000) {
                return const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 1, child: _ActiveAlertsPanel()),
                    SizedBox(width: 16),
                    Expanded(flex: 1, child: _DriverLeaderboard()),
                  ],
                );
              } else {
                return const Column(
                  children: [
                    _ActiveAlertsPanel(),
                    SizedBox(height: 16),
                    _DriverLeaderboard(),
                  ],
                );
              }
            },
          ),
          const SizedBox(height: 16),
          LayoutBuilder(
            builder: (context, constraints) {
              if (constraints.maxWidth > 1000) {
                return const Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(flex: 2, child: _LiveFleetCard()),
                    SizedBox(width: 16),
                    Expanded(flex: 1, child: _CompliancePanel()),
                  ],
                );
              } else {
                return const Column(
                  children: [
                    _LiveFleetCard(),
                    SizedBox(height: 16),
                    _CompliancePanel(),
                  ],
                );
              }
            },
          ),
        ],
      ),
    );
  }
}

class _LiveFuelPriceCard extends StatelessWidget {
  const _LiveFuelPriceCard();

  String _formatSync(String? iso) {
    if (iso == null || iso.isEmpty) return 'Live Cache';
    return iso.replaceFirst('T', ' ').split('.').first;
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<DataEngine>();
    final diesel = engine.liveDieselPrice;
    final petrol = engine.livePetrolPrice;
    final natDiesel = engine.nationalAvgDiesel;
    final lowestState = engine.lowestDieselState;
    final lowestPrice = engine.lowestDieselPrice;
    final highestState = engine.highestDieselState;
    final highestPrice = engine.highestDieselPrice;
    final source = engine.fuelPriceSource;
    final updated = engine.fuelPriceUpdated;
    final stateCount = engine.fuelStateCount;
    final refreshing = engine.isRefreshingFuelPrice;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          gradient: LinearGradient(
            colors: [
              const Color(0xFF0F172A),
              const Color(0xFF1E3A8A).withOpacity(0.95),
            ],
            begin: Alignment.centerLeft,
            end: Alignment.centerRight,
          ),
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isMobile = constraints.maxWidth < 720;
            final titleRow = Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: Colors.amberAccent.withOpacity(0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Icon(LucideIcons.fuel, color: Colors.amberAccent, size: 20),
                ),
                const SizedBox(width: 12),
                Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Live Fuel Rate & All-State Comparison',
                        style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 14.5),
                      ),
                      Text(
                        'Bengaluru Live ($source • Synced ${_formatSync(updated)}) • Powers fleet spend, loss & savings',
                        style: const TextStyle(color: Colors.white70, fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final metricsWrap = Wrap(
              spacing: 10,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _FuelBadge(
                  label: 'BLR Diesel (Active)',
                  value: '₹${diesel.toStringAsFixed(2)}/L',
                  accent: Colors.amberAccent,
                ),
                _FuelBadge(
                  label: 'BLR Petrol',
                  value: '₹${petrol.toStringAsFixed(2)}/L',
                  accent: Colors.cyanAccent,
                ),
                if (natDiesel != null)
                  _FuelBadge(
                    label: 'India Avg',
                    value: '₹${natDiesel.toStringAsFixed(2)}/L',
                    accent: Colors.white,
                  ),
                if (lowestState != null && lowestPrice != null)
                  _FuelBadge(
                    label: 'Lowest ($lowestState)',
                    value: '₹${lowestPrice.toStringAsFixed(2)}/L',
                    accent: const Color(0xFF4ADE80),
                  ),
                if (highestState != null && highestPrice != null)
                  _FuelBadge(
                    label: 'Highest ($highestState)',
                    value: '₹${highestPrice.toStringAsFixed(2)}/L',
                    accent: const Color(0xFFFCA5A5),
                  ),
              ],
            );

            final actionBtns = Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                OutlinedButton.icon(
                  onPressed: refreshing ? null : () => engine.refreshFuelPrice(force: true),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withOpacity(0.35)),
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  icon: refreshing
                      ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                      : const Icon(LucideIcons.refreshCw, size: 14),
                  label: Text(refreshing ? 'Syncing...' : 'Sync OpenFuel', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
                ),
                ElevatedButton.icon(
                  onPressed: () => context.go('/fuel-prices'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Colors.amberAccent,
                    foregroundColor: const Color(0xFF0F172A),
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    elevation: 0,
                  ),
                  icon: const Icon(LucideIcons.barChart3, size: 15),
                  label: Text(
                    stateCount > 0 ? 'Compare $stateCount States' : 'Compare All States',
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            );

            if (isMobile) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  titleRow,
                  const SizedBox(height: 12),
                  metricsWrap,
                  const SizedBox(height: 12),
                  actionBtns,
                ],
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(child: titleRow),
                    const SizedBox(width: 12),
                    actionBtns,
                  ],
                ),
                const SizedBox(height: 12),
                metricsWrap,
              ],
            );
          },
        ),
      ),
    );
  }
}

class _FuelBadge extends StatelessWidget {
  final String label;
  final String value;
  final Color accent;

  const _FuelBadge({required this.label, required this.value, required this.accent});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withOpacity(0.1),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: Colors.white.withOpacity(0.16)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: const TextStyle(color: Colors.white70, fontSize: 10)),
          const SizedBox(height: 1),
          Text(value, style: TextStyle(color: accent, fontSize: 13, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

class _PeriodSelector extends StatelessWidget {
  const _PeriodSelector();

  String _periodLabel(String period, DataEngine engine) {
    switch (period) {
      case 'today':
        return 'Today';
      case 'week':
        return 'This Week';
      case 'month':
        return 'This Month';
      case 'last_month':
        return 'Last Month';
      case 'custom':
        if (engine.customPeriodStart != null && engine.customPeriodEnd != null) {
          final fmt = DateFormat('MMM d');
          return '${fmt.format(engine.customPeriodStart!)} - ${fmt.format(engine.customPeriodEnd!)}';
        }
        return 'Custom';
      default:
        return 'Today';
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<DataEngine>();
    final current = engine.selectedPeriod;

    final periods = [
      {'key': 'today', 'label': 'Today'},
      {'key': 'week', 'label': 'This Week'},
      {'key': 'month', 'label': 'This Month'},
      {'key': 'last_month', 'label': 'Last Month'},
      {'key': 'custom', 'label': 'Custom'},
    ];

    return Card(
      margin: EdgeInsets.zero,
      elevation: 1,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isSmall = constraints.maxWidth < 600;
            return Row(
              children: [
                const Icon(LucideIcons.calendar, size: 16, color: AppTheme.primaryBlue),
                const SizedBox(width: 8),
                Text(
                  isSmall ? 'Period:' : 'Filter Period:',
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: periods.map((p) {
                        final key = p['key']!;
                        final label = p['label']!;
                        final isSelected = current == key;

                        return Padding(
                          padding: const EdgeInsets.only(right: 8.0),
                          child: ChoiceChip(
                            label: Text(
                              key == 'custom' && isSelected ? _periodLabel('custom', engine) : label,
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                                color: isSelected ? Colors.white : AppTheme.textPrimary,
                              ),
                            ),
                            selected: isSelected,
                            selectedColor: AppTheme.primaryBlue,
                            backgroundColor: Colors.grey.shade100,
                            side: BorderSide.none,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                            onSelected: (selected) async {
                              if (!selected) return;
                              if (key == 'custom') {
                                final now = DateTime.now();
                                final range = await showDateRangePicker(
                                  context: context,
                                  firstDate: DateTime(2024, 1, 1),
                                  lastDate: now,
                                  initialDateRange: DateTimeRange(
                                    start: engine.customPeriodStart ?? now.subtract(const Duration(days: 7)),
                                    end: engine.customPeriodEnd ?? now,
                                  ),
                                );
                                if (range != null) {
                                  engine.setPeriod('custom', start: range.start, end: range.end);
                                }
                              } else {
                                engine.setPeriod(key);
                              }
                            },
                          ),
                        );
                      }).toList(),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid();

  String _inr(num n) {
    final value = n is int ? n.toString() : n.toStringAsFixed(2).replaceFirst(RegExp(r'\.00$'), '');
    final parts = value.split('.');
    final formattedInt = parts[0].replaceAllMapped(RegExp(r'(\d{1,3})(?=(\d{3})+(?!\d))'), (Match m) => '${m[1]},');
    return parts.length > 1 ? '₹$formattedInt.${parts[1]}' : '₹$formattedInt';
  }

  String _moneyWithLiters(num money, num liters) {
    final moneyStr = _inr(money);
    final String litersStr;
    if (liters == 0) {
      litersStr = '0 L';
    } else if (liters < 1) {
      litersStr = '${liters.toStringAsFixed(2)} L';
    } else if (liters == liters.toInt()) {
      litersStr = '${liters.toInt()} L';
    } else {
      litersStr = '${liters.toStringAsFixed(1)} L';
    }
    return '$moneyStr / $litersStr';
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<DataEngine>();
    final stats = engine.fleetStats;

    // Calculate total consumed fuel from in-memory trips as fallback if backend stats return 0
    final String todayDateStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    double inMemoryConsumedL = 0.0;
    for (final t in engine.trips) {
      if (engine.selectedPeriod == 'today' && t.date.isNotEmpty && !t.date.startsWith(todayDateStr)) {
        continue;
      }
      final vMil = engine.vehicles.where((v) => v.plate == t.vehicle).map((v) => v.mil).firstWhere((m) => m > 0, orElse: () => 4.0);
      final effectiveMil = vMil > 0 ? vMil : (t.defaultMileage > 0 ? t.defaultMileage : 4.0);
      final fUsed = t.fuelUsed > 0 ? t.fuelUsed : (t.distance > 0 ? t.distance / effectiveMil : 0.0);
      inMemoryConsumedL += fUsed;
    }

    final double activeFuelRate = stats?.fuelPricePerLiter ?? engine.liveDieselPrice;

    final double fuelConsumedL = (stats?.fuelConsumedL != null && stats!.fuelConsumedL > 0)
        ? stats.fuelConsumedL
        : (engine.spendLiters > 0 ? engine.spendLiters.toDouble() : inMemoryConsumedL);

    final double fuelSpend = (stats?.fuelCostRupees != null && stats!.fuelCostRupees > 0)
        ? stats.fuelCostRupees
        : (fuelConsumedL > 0 ? (fuelConsumedL * activeFuelRate) : engine.spend.toDouble());

    final double fuelSavedLiters = stats?.fuelSavedLiters ?? engine.savingsLiters.toDouble();
    final double verifiedSavingsRupees = (stats?.verifiedSavingsRupees != null && stats!.verifiedSavingsRupees > 0)
        ? stats.verifiedSavingsRupees
        : (fuelSavedLiters > 0 ? (fuelSavedLiters * activeFuelRate) : engine.savings.toDouble());

    final double totalLossLiters = stats?.totalLossLiters ?? engine.lossLiters.toDouble();
    final double totalLossRupees = (stats?.totalLossRupees != null && stats!.totalLossRupees > 0)
        ? stats.totalLossRupees
        : (totalLossLiters > 0 ? (totalLossLiters * activeFuelRate) : engine.loss);

    final double co2Avoided = stats?.co2AvoidedKg ?? (fuelSavedLiters * 2.68);
    final double carbonReduced = stats?.carbonReducedKg ?? (co2Avoided * (12.0 / 44.0));

    final totalVehicles = engine.vehicles.where((v) => v.isActive).length;
    final assignedVehicles = engine.vehicles.where((v) => v.isActive && v.driver.isNotEmpty && v.driver != 'Unassigned').length;

    final totalDrivers = engine.drivers.where((d) => d.isActive).length;
    final activeDrivers = engine.drivers.where((d) => d.isActive && (d.vehicle.isNotEmpty || d.status == 'on_duty')).length;
    final runningVehicles = engine.vehicles.where((v) => v.isActive && v.status == 'running').length;
    final idleVehicles = engine.vehicles.where((v) => v.isActive && v.status == 'idle').length;
    final offlineVehicles = engine.vehicles.where((v) => v.isActive && v.status != 'running' && v.status != 'idle').length;

    final periodTitle = _getPeriodDisplayTitle(engine.selectedPeriod);

    final double screenWidth = MediaQuery.of(context).size.width;
    final int crossCount = screenWidth > 1200 ? 3 : (screenWidth > 750 ? 2 : 1);
    final double aspect = screenWidth > 1200 ? 2.2 : (screenWidth > 750 ? 2.0 : (screenWidth < 400 ? 2.25 : 2.15));

    return GridView.count(
      crossAxisCount: crossCount,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      crossAxisSpacing: 12,
      mainAxisSpacing: 12,
      childAspectRatio: aspect,
      children: [
        // 1. Savings Wallet Card
        _buildKpiCard(
          title: 'Savings Wallet',
          value: _inr(verifiedSavingsRupees),
          subtitle: '${fuelSavedLiters.toStringAsFixed(1)} L Saved • $periodTitle',
          icon: LucideIcons.wallet,
          color: AppTheme.success,
          badgeText: 'Verified Savings',
          onTap: () => context.go('/savings-wallet'),
        ),

        // 2. Fuel Consumed Card
        _buildKpiCard(
          title: 'Fuel Consumed',
          value: _moneyWithLiters(fuelSpend, fuelConsumedL),
          subtitle: 'Live rate ₹${activeFuelRate.toStringAsFixed(2)}/L • $periodTitle',
          icon: LucideIcons.fuel,
          color: AppTheme.primaryBlue,
          badgeText: '$periodTitle',
          onTap: () => context.go('/fuel-consumed'),
        ),

        // 3. Fuel Loss Card
        _buildKpiCard(
          title: 'Fuel Loss',
          value: _moneyWithLiters(totalLossRupees, totalLossLiters),
          subtitle: 'Idling, Speeding & Theft • $periodTitle',
          icon: LucideIcons.trendingDown,
          color: AppTheme.danger,
          badgeText: 'Loss Breakdown',
          onTap: () => context.go('/fuel-loss'),
        ),

        // 4. CO2 Avoided & Carbon Reduced Card
        _buildKpiCard(
          title: 'CO₂ & Carbon Reduction',
          value: '${co2Avoided.toStringAsFixed(1)} kg CO₂',
          subtitle: '${carbonReduced.toStringAsFixed(1)} kg Carbon (C) Reduced',
          icon: LucideIcons.leaf,
          color: AppTheme.success,
          badgeText: 'From Fuel Saved',
          onTap: () => context.go('/carbon-analytics'),
        ),

        // 5. Active Vehicles Card
        _buildKpiCard(
          title: 'Active Vehicles',
          value: '$assignedVehicles / $totalVehicles',
          subtitle: '$runningVehicles Running • $idleVehicles Idle • $offlineVehicles Offline',
          icon: LucideIcons.truck,
          color: AppTheme.primaryBlue,
          badgeText: 'Live Fleet',
          onTap: () => context.go('/live-tracking'),
        ),

        // 6. Drivers Active Card
        _buildKpiCard(
          title: 'Drivers Active',
          value: '$activeDrivers / $totalDrivers',
          subtitle: '$activeDrivers On Duty • ${totalDrivers - activeDrivers} Standby',
          icon: LucideIcons.user,
          color: AppTheme.primaryBlue,
          badgeText: 'Driver Roster',
          onTap: () => context.go('/drivers'),
        ),
      ],
    );
  }

  String _getPeriodDisplayTitle(String period) {
    switch (period) {
      case 'today':
        return 'Today';
      case 'week':
        return 'This Week';
      case 'month':
        return 'This Month';
      case 'last_month':
        return 'Last Month';
      case 'custom':
        return 'Custom Period';
      default:
        return 'Selected Period';
    }
  }

  Widget _buildKpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required String badgeText,
    required VoidCallback onTap,
  }) {
    return Card(
      clipBehavior: Clip.antiAlias,
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(5),
                          decoration: BoxDecoration(
                            color: color.withOpacity(0.1),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Icon(icon, color: color, size: 15),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            title,
                            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                            overflow: TextOverflow.ellipsis,
                            maxLines: 1,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: color.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      badgeText,
                      style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: color),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color),
                ),
              ),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      subtitle,
                      style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Icon(LucideIcons.chevronRight, size: 12, color: AppTheme.textSecondary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showSavingsWalletDetails(BuildContext context, DataEngine engine) {
    final stats = engine.fleetStats;
    final verifiedRupees = stats?.verifiedSavingsRupees ?? engine.savings.toDouble();
    final fuelSavedL = stats?.fuelSavedLiters ?? engine.savingsLiters.toDouble();
    final co2 = stats?.co2AvoidedKg ?? (fuelSavedL * 2.68);
    final carbon = stats?.carbonReducedKg ?? (co2 * (12.0 / 44.0));
    final idleLossR = stats?.idleLossRupees ?? engine.idleRupees;
    final theftLossR = stats?.theftLossRupees ?? 0.0;
    final totalLossR = stats?.totalLossRupees ?? engine.loss;
    final totalLossL = stats?.totalLossLiters ?? engine.lossLiters.toDouble();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(LucideIcons.wallet, color: AppTheme.success, size: 22),
            SizedBox(width: 8),
            Text('Savings Wallet Breakdown', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
          ],
        ),
        content: SizedBox(
          width: (MediaQuery.of(context).size.width * 0.9).clamp(260.0, 480.0),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.success.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.success.withOpacity(0.2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('1. Verified Savings (Realized)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.success)),
                      const SizedBox(height: 4),
                      Text('• Money Saved: ${_inr(verifiedRupees)}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      Text('• Fuel Saved: ${fuelSavedL.toStringAsFixed(1)} Litres', style: const TextStyle(fontSize: 12)),
                      Text('• CO₂ Avoided: ${co2.toStringAsFixed(2)} kg CO₂', style: const TextStyle(fontSize: 12)),
                      Text('• Carbon Reduced: ${carbon.toStringAsFixed(2)} kg C', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.success)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('2. Prevented Loss (Mitigated Risk)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.primaryBlue)),
                      const SizedBox(height: 4),
                      Text('• Theft Loss Mitigated: ${_inr(theftLossR)}', style: const TextStyle(fontSize: 12)),
                      Text('• Idle Reduction Recovered: ${_inr(idleLossR * 0.5)}', style: const TextStyle(fontSize: 12)),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.warning.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: AppTheme.warning.withOpacity(0.2)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('3. Identified Fuel Waste (Opportunity)', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.warning)),
                      const SizedBox(height: 4),
                      Text('• Total Fuel Loss Detected: ${_inr(totalLossR)} / ${totalLossL.toStringAsFixed(1)} L', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                      const SizedBox(height: 4),
                      const Text(
                        'Note: Identified waste is potential room for improvement through driver feedback and route efficiency. It is kept separate and NOT claimed as actual savings.',
                        style: TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontStyle: FontStyle.italic),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.go('/savings-wallet');
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryBlue, foregroundColor: Colors.white),
            child: const Text('View Savings Wallet'),
          ),
        ],
      ),
    );
  }

  void _showFuelLossDetails(BuildContext context, DataEngine engine) {
    final stats = engine.fleetStats;
    final idleLossR = stats?.idleLossRupees ?? engine.idleRupees;
    final activeRate = stats?.fuelPricePerLiter ?? engine.liveDieselPrice;
    final idleLossL = stats?.idleLossLiters ?? (activeRate > 0 ? idleLossR / activeRate : 0.0);

    final speedingLossR = stats?.speedingLossRupees ?? 0.0;
    final speedingLossL = stats?.speedingLossLiters ?? 0.0;

    final theftLossR = stats?.theftLossRupees ?? 0.0;
    final theftLossL = stats?.theftLossLiters ?? 0.0;

    final totalLossR = stats?.totalLossRupees ?? engine.loss;
    final totalLossL = stats?.totalLossLiters ?? engine.lossLiters.toDouble();

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: const Row(
          children: [
            Icon(LucideIcons.trendingDown, color: AppTheme.danger, size: 22),
            SizedBox(width: 8),
            Expanded(
              child: Text('Vehicle Fuel Loss Breakdown', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            ),
          ],
        ),
        content: SizedBox(
          width: (MediaQuery.of(context).size.width * 0.9).clamp(260.0, 520.0),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppTheme.danger.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Total Measured Fuel Loss', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.danger)),
                      Text('${_inr(totalLossR)} (${totalLossL.toStringAsFixed(1)} L)', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: AppTheme.danger)),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                const Text('Loss Causes Summary:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                _lossCauseRow('Excess Idling Loss', idleLossL, idleLossR, LucideIcons.clock, AppTheme.warning),
                _lossCauseRow('Overspeeding & Inefficiency', speedingLossL, speedingLossR, LucideIcons.gauge, AppTheme.warning),
                _lossCauseRow('Fuel Theft & Abnormal Drop', theftLossL, theftLossR, LucideIcons.alertTriangle, AppTheme.danger),
                const SizedBox(height: 14),
                const Text('Vehicle Breakdown:', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                const SizedBox(height: 8),
                ...engine.vehicles.take(5).map((v) {
                  final vTrips = engine.trips.where((t) => t.vehicle == v.plate);
                  final vLossR = vTrips.fold(0.0, (s, t) => s + t.moneyWasted);
                  final vLossL = vTrips.fold(0.0, (s, t) => s + t.fuelWasted);
                  return Container(
                    margin: const EdgeInsets.only(bottom: 6),
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.grey.shade50,
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: Colors.grey.shade200),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            const Icon(LucideIcons.truck, size: 14, color: AppTheme.primaryBlue),
                            const SizedBox(width: 8),
                            Text(v.plate, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12)),
                          ],
                        ),
                        Text(
                          '${_inr(vLossR)} (${vLossL.toStringAsFixed(1)} L)',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.textPrimary),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Close'),
          ),
          ElevatedButton(
            onPressed: () {
              Navigator.pop(ctx);
              context.go('/fuel-loss');
            },
            style: ElevatedButton.styleFrom(backgroundColor: AppTheme.primaryBlue, foregroundColor: Colors.white),
            child: const Text('View Fuel Loss Page'),
          ),
        ],
      ),
    );
  }

  Widget _lossCauseRow(String title, double liters, double rupees, IconData icon, Color color) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8.0),
      child: Row(
        children: [
          Icon(icon, size: 16, color: color),
          const SizedBox(width: 8),
          Expanded(child: Text(title, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500))),
          Text('${liters.toStringAsFixed(1)} L  •  ${_inr(rupees)}', style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold)),
        ],
      ),
    );
  }
}

String _formatAlertRelativeTime(String t) {
  if (t.isEmpty || t.toLowerCase() == 'now') return 'Just now';
  try {
    final dt = DateTime.parse(t).toLocal();
    final now = DateTime.now();
    final diff = now.difference(dt);

    if (diff.isNegative || diff.inSeconds < 45) return 'Just now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m ago';
    if (diff.inHours < 24) return '${diff.inHours}h ago';
    if (diff.inDays == 1) return 'Yesterday';
    if (diff.inDays < 7) return '${diff.inDays}d ago';
    return DateFormat('MMM d, h:mm a').format(dt);
  } catch (e) {
    return t.replaceAll('T', ' ').split('.').first;
  }
}

class _ActiveAlertsPanel extends StatelessWidget {
  const _ActiveAlertsPanel();

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<DataEngine>();
    final connectedPlates = engine.vehicles
        .where((v) => v.isActive && v.status != 'offline')
        .map((v) => v.plate.trim().toLowerCase())
        .toSet();
    final alerts = engine.alerts
        .where((a) => connectedPlates.contains(a.truck.trim().toLowerCase()))
        .toList();

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => context.go('/alerts'),
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.danger.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(LucideIcons.alertTriangle, color: AppTheme.danger, size: 16),
                  ),
                  const SizedBox(width: 8),
                  const Flexible(
                    child: Text(
                      'Active Alerts',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (alerts.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.danger.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '${alerts.length} active',
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.danger),
                      ),
                    ),
                  ],
                  const Spacer(),
                  const Text('View All', style: TextStyle(fontSize: 12, color: AppTheme.primaryBlue, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 2),
                  const Icon(LucideIcons.chevronRight, size: 14, color: AppTheme.primaryBlue),
                ],
              ),
            ),
            const SizedBox(height: 12),
            if (alerts.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 32),
                alignment: Alignment.center,
                child: Column(
                  children: [
                    Icon(LucideIcons.checkCircle2, size: 36, color: AppTheme.success.withOpacity(0.7)),
                    const SizedBox(height: 8),
                    const Text('All systems running smoothly', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                    const SizedBox(height: 4),
                    const Text('No active alerts detected for this period.', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                  ],
                ),
              )
            else
              ...alerts.take(4).map((a) {
                final isDanger = a.sev == 'danger';
                final alertColor = isDanger ? AppTheme.danger : AppTheme.warning;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 8.0),
                  child: InkWell(
                    onTap: () => context.go('/alerts'),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: alertColor.withOpacity(0.04),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: alertColor.withOpacity(0.2)),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(7),
                            decoration: BoxDecoration(
                              color: alertColor.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              isDanger ? LucideIcons.alertOctagon : LucideIcons.alertTriangle,
                              color: alertColor,
                              size: 16,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppTheme.primaryBlue.withOpacity(0.08),
                                        borderRadius: BorderRadius.circular(4),
                                      ),
                                      child: Text(
                                        a.truck.isNotEmpty ? a.truck : 'Fleet',
                                        style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11, color: AppTheme.primaryBlue),
                                      ),
                                    ),
                                    if (a.driver.isNotEmpty && a.driver != 'local') ...[
                                      const SizedBox(width: 6),
                                      Flexible(
                                        child: Text(
                                          '(${a.driver})',
                                          style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  a.msg,
                                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: AppTheme.textPrimary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                            decoration: BoxDecoration(
                              color: Colors.white,
                              borderRadius: BorderRadius.circular(6),
                              border: Border.all(color: Colors.grey.shade200),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(LucideIcons.clock, size: 10, color: Colors.grey.shade600),
                                const SizedBox(width: 4),
                                Text(
                                  _formatAlertRelativeTime(a.time),
                                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: Colors.grey.shade700),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
          ],
        ),
      ),
    );
  }
}

class _DriverLeaderboard extends StatefulWidget {
  const _DriverLeaderboard();

  @override
  State<_DriverLeaderboard> createState() => _DriverLeaderboardState();
}

class _DriverLeaderboardState extends State<_DriverLeaderboard> {
  bool _showBottomDrivers = false;

  @override
  Widget build(BuildContext context) {
    final drivers = context.watch<DataEngine>().drivers.where((d) => d.vehicle.isNotEmpty || d.status == 'on_duty').toList();
    final sortedDrivers = List<Driver>.from(drivers)..sort((a, b) => b.score.compareTo(a.score));

    final topDrivers = sortedDrivers.take(4).toList();
    final bottomDrivers = sortedDrivers.reversed.take(4).toList();

    final activeList = _showBottomDrivers ? bottomDrivers : topDrivers;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: (_showBottomDrivers ? AppTheme.warning : const Color(0xFFF59E0B)).withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(
                    _showBottomDrivers ? LucideIcons.alertCircle : LucideIcons.award,
                    color: _showBottomDrivers ? AppTheme.warning : const Color(0xFFF59E0B),
                    size: 16,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _showBottomDrivers ? 'Drivers Needing Coaching' : 'Top Performing Drivers',
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                InkWell(
                  onTap: () {
                    setState(() {
                      _showBottomDrivers = !_showBottomDrivers;
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryBlue.withOpacity(0.08),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.2)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          _showBottomDrivers ? LucideIcons.trendingUp : LucideIcons.trendingDown,
                          size: 12,
                          color: AppTheme.primaryBlue,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _showBottomDrivers ? 'Show Top' : 'Show Bottom',
                          style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (activeList.isEmpty)
              Container(
                padding: const EdgeInsets.symmetric(vertical: 32),
                alignment: Alignment.center,
                child: const Text('No driver performance data recorded yet', style: TextStyle(fontSize: 12, color: AppTheme.textSecondary)),
              )
            else
              ...activeList.map((d) {
                final rank = sortedDrivers.indexOf(d) + 1;
                
                Color rankColor;
                IconData rankIcon = LucideIcons.medal;
                if (!_showBottomDrivers) {
                  if (rank == 1) {
                    rankColor = const Color(0xFFEAB308); // Gold
                  } else if (rank == 2) {
                    rankColor = const Color(0xFF94A3B8); // Silver
                  } else if (rank == 3) {
                    rankColor = const Color(0xFFCD7F32); // Bronze
                  } else {
                    rankColor = AppTheme.primaryBlue;
                  }
                } else {
                  rankColor = AppTheme.warning;
                }

                final hasScore = d.score > 0 || d.trips > 0;
                final Color scoreColor = !hasScore
                    ? Colors.grey
                    : (d.score >= 80 ? AppTheme.success : (d.score >= 60 ? AppTheme.warning : AppTheme.danger));
                final String scoreLabel = !hasScore
                    ? 'New'
                    : '${d.score}';

                return Padding(
                  padding: const EdgeInsets.only(bottom: 8.0),
                  child: Material(
                    color: Colors.transparent,
                    child: InkWell(
                      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => DriverProfileScreen(driver: d))),
                      borderRadius: BorderRadius.circular(10),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: AppTheme.background,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Colors.grey.shade200),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 26,
                              height: 26,
                              decoration: BoxDecoration(
                                color: rankColor.withOpacity(0.12),
                                shape: BoxShape.circle,
                              ),
                              alignment: Alignment.center,
                              child: Text(
                                '#$rank',
                                style: TextStyle(fontWeight: FontWeight.bold, color: rankColor, fontSize: 11),
                              ),
                            ),
                            const SizedBox(width: 10),
                            CircleAvatar(
                              radius: 14,
                              backgroundColor: AppTheme.primaryBlue.withOpacity(0.1),
                              child: Text(
                                d.name.isNotEmpty ? d.name[0].toUpperCase() : 'D',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                              ),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(
                                          d.name,
                                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppTheme.textPrimary),
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                      if (d.vehicle.isNotEmpty) ...[
                                        const SizedBox(width: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                          decoration: BoxDecoration(
                                            color: Colors.grey.shade100,
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: Colors.grey.shade300),
                                          ),
                                          child: Text(
                                            d.vehicle,
                                            style: const TextStyle(fontSize: 9, fontWeight: FontWeight.w600, color: AppTheme.textSecondary),
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${d.mil > 0 ? '${d.mil.toStringAsFixed(1)} km/l' : 'Standard Eff.'} • ${d.trips} ${d.trips == 1 ? 'trip' : 'trips'}',
                                    style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                                  ),
                                ],
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: scoreColor.withOpacity(0.1),
                                borderRadius: BorderRadius.circular(6),
                                border: Border.all(color: scoreColor.withOpacity(0.3)),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    scoreLabel,
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                      color: scoreColor,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    !hasScore ? 'Unrated' : (d.score >= 80 ? 'Score' : 'Needs Focus'),
                                    style: TextStyle(fontSize: 8, color: scoreColor, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }).toList(),
            const SizedBox(height: 6),
            InkWell(
              onTap: () => context.go('/drivers'),
              borderRadius: BorderRadius.circular(6),
              child: const Padding(
                padding: EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text('View All Drivers & Details', style: TextStyle(fontSize: 12, color: AppTheme.primaryBlue, fontWeight: FontWeight.bold)),
                    SizedBox(width: 4),
                    Icon(LucideIcons.arrowRight, size: 14, color: AppTheme.primaryBlue),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CompliancePanel extends StatelessWidget {
  const _CompliancePanel();

  @override
  Widget build(BuildContext context) {
    final vehicles = context.watch<DataEngine>().vehicles.where((v) => v.isActive).toList();

    int expired = 0;
    int expiringSoon = 0;
    int valid = 0;

    final now = DateTime.now();
    final next30Days = now.add(const Duration(days: 30));

    final List<Map<String, String>> attentionItems = [];

    for (var v in vehicles) {
      void checkDoc(String dateStr, String docType) {
        if (dateStr.isEmpty) return;
        try {
          final date = DateTime.parse(dateStr);
          if (date.isBefore(now)) {
            expired++;
            if (attentionItems.length < 3) {
              attentionItems.add({
                'plate': v.plate,
                'doc': docType,
                'status': 'Overdue',
                'color': 'danger',
              });
            }
          } else if (date.isBefore(next30Days)) {
            expiringSoon++;
            final days = date.difference(now).inDays;
            if (attentionItems.length < 3) {
              attentionItems.add({
                'plate': v.plate,
                'doc': docType,
                'status': days <= 0 ? 'Due soon' : 'Due in ${days}d',
                'color': 'warning',
              });
            }
          } else {
            valid++;
          }
        } catch (_) {}
      }

      checkDoc(v.insurance, 'Insurance');
      checkDoc(v.permit, 'Permit');
      checkDoc(v.puc, 'PUC Certificate');
      checkDoc(v.nextService, 'Service Check');
    }

    final totalDocs = expired + expiringSoon + valid;
    final double compliantRate = totalDocs > 0 ? (valid / totalDocs) : 1.0;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InkWell(
              onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const ComplianceDetailsScreen(initialTab: 'Valid'))),
              borderRadius: BorderRadius.circular(8),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: AppTheme.primaryBlue.withOpacity(0.1),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(LucideIcons.fileText, color: AppTheme.primaryBlue, size: 16),
                  ),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'Compliance Overview',
                      style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const Text('Manage', style: TextStyle(fontSize: 12, color: AppTheme.primaryBlue, fontWeight: FontWeight.bold)),
                  const SizedBox(width: 2),
                  const Icon(LucideIcons.chevronRight, size: 14, color: AppTheme.primaryBlue),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                _buildCompMetric(context, 'Expired', expired.toString(), AppTheme.danger),
                const SizedBox(width: 8),
                _buildCompMetric(context, 'Expiring Soon', expiringSoon.toString(), AppTheme.warning),
                const SizedBox(width: 8),
                _buildCompMetric(context, 'Valid', valid.toString(), AppTheme.success),
              ],
            ),
            const SizedBox(height: 14),
            // Compliance Health Rate Bar
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.background,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      const Text('Fleet Compliance Health', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textPrimary)),
                      Text(
                        '${(compliantRate * 100).toStringAsFixed(0)}% Compliant',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: compliantRate >= 0.8 ? AppTheme.success : (compliantRate >= 0.5 ? AppTheme.warning : AppTheme.danger),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: compliantRate,
                      minHeight: 6,
                      backgroundColor: Colors.grey.shade200,
                      valueColor: AlwaysStoppedAnimation<Color>(
                        compliantRate >= 0.8 ? AppTheme.success : (compliantRate >= 0.5 ? AppTheme.warning : AppTheme.danger),
                      ),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '$valid of $totalDocs tracked vehicle documents are active and up to date.',
                    style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            const Text('Action Needed / Upcoming Renewals:', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppTheme.textSecondary)),
            const SizedBox(height: 6),
            if (attentionItems.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8.0),
                child: Row(
                  children: [
                    const Icon(LucideIcons.checkCircle, size: 14, color: AppTheme.success),
                    const SizedBox(width: 6),
                    const Text('All vehicle documents are current and compliant.', style: TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                  ],
                ),
              )
            else
              ...attentionItems.map((item) {
                final isOverdue = item['color'] == 'danger';
                final itemColor = isOverdue ? AppTheme.danger : AppTheme.warning;

                return Container(
                  margin: const EdgeInsets.only(bottom: 6),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: itemColor.withOpacity(0.06),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: itemColor.withOpacity(0.2)),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(isOverdue ? LucideIcons.alertCircle : LucideIcons.clock, size: 12, color: itemColor),
                          const SizedBox(width: 6),
                          Text(item['plate']!, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 11)),
                          const SizedBox(width: 4),
                          Text('• ${item['doc']}', style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary)),
                        ],
                      ),
                      Text(
                        item['status']!,
                        style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: itemColor),
                      ),
                    ],
                  ),
                );
              }).toList(),
          ],
        ),
      ),
    );
  }

  Widget _buildCompMetric(BuildContext context, String label, String val, Color color) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => ComplianceDetailsScreen(initialTab: label))),
          borderRadius: BorderRadius.circular(8),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 8),
            decoration: BoxDecoration(
              color: color.withOpacity(0.08),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: color.withOpacity(0.2)),
            ),
            child: Column(
              children: [
                Text(val, style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: color)),
                const SizedBox(height: 2),
                Text(
                  label,
                  style: TextStyle(fontSize: 10, fontWeight: FontWeight.w600, color: color.withOpacity(0.9)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LiveFleetCard extends StatelessWidget {
  const _LiveFleetCard();

  String _formatLocation(Vehicle v) {
    if (v.loc.isNotEmpty && v.loc.toLowerCase() != 'depot') {
      return v.loc;
    }
    // Check known city coordinates
    if (v.lat != 0.0 && v.lng != 0.0) {
      if ((v.lat - 13.286).abs() < 0.1 && (v.lng - 77.594).abs() < 0.1) {
        return 'Gitam Campus, BLR';
      }
      if ((v.lat - 13.08).abs() < 0.5 && (v.lng - 80.27).abs() < 0.5) {
        return 'Chennai Port';
      }
      if ((v.lat - 19.08).abs() < 0.5 && (v.lng - 72.88).abs() < 0.5) {
        return 'Mumbai Central';
      }
      if ((v.lat - 12.98).abs() < 0.5 && (v.lng - 77.60).abs() < 0.5) {
        return 'Bengaluru Hub';
      }
      return '${v.lat.toStringAsFixed(3)}°, ${v.lng.toStringAsFixed(3)}°';
    }
    return v.loc.isNotEmpty ? v.loc : 'Hub Depot';
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<DataEngine>();
    final vehicles = engine.vehicles.where((v) => v.isActive).toList();
    final speedLimit = engine.effectiveSpeedThreshold;
    final runningCount = vehicles.where((v) => v.status == 'running').length;

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16.0, vertical: 14.0),
            child: Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 8,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryBlue.withOpacity(0.1),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(LucideIcons.truck, color: AppTheme.primaryBlue, size: 16),
                    ),
                    const SizedBox(width: 8),
                    const Text('Live Vehicle Status', style: TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryBlue.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        '$runningCount/${vehicles.length} Active',
                        style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue),
                      ),
                    ),
                  ],
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: const BoxDecoration(
                        color: AppTheme.success,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    const Text('Live Telemetry', style: TextStyle(color: AppTheme.success, fontSize: 11, fontWeight: FontWeight.bold)),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: DataTable(
              showCheckboxColumn: false,
              horizontalMargin: 16,
              columnSpacing: 20,
              headingRowHeight: 40,
              dataRowMinHeight: 52,
              dataRowMaxHeight: 56,
              headingTextStyle: const TextStyle(color: AppTheme.textSecondary, fontSize: 11, fontWeight: FontWeight.bold),
              dataTextStyle: const TextStyle(color: AppTheme.textPrimary, fontSize: 12),
              columns: const [
                DataColumn(label: Text('Vehicle & Driver')),
                DataColumn(label: Text('Current Location')),
                DataColumn(label: Text('Status')),
                DataColumn(label: Text('Speed')),
                DataColumn(label: Text('Vibration (MPU6050)')),
                DataColumn(label: Text('Action')),
              ],
              rows: vehicles.map((v) {
                final isRunning = v.status == 'running';
                final isIdle = v.status == 'idle';
                final Color statusColor = isRunning ? AppTheme.success : (isIdle ? AppTheme.warning : const Color(0xFF94A3B8));
                final String statusText = isRunning ? 'RUNNING' : (isIdle ? 'IDLE' : 'OFFLINE');

                return DataRow(
                  onSelectChanged: (_) {
                    final eng = Provider.of<DataEngine>(context, listen: false);
                    eng.highlightVehicle(v.plate);
                    context.go('/live-tracking');
                  },
                  cells: [
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: statusColor.withOpacity(0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Icon(LucideIcons.truck, size: 14, color: statusColor),
                          ),
                          const SizedBox(width: 8),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Text(
                                v.plate,
                                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: AppTheme.textPrimary),
                              ),
                              Text(
                                v.driver.isNotEmpty && v.driver != 'Unassigned' ? v.driver : 'Unassigned',
                                style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(LucideIcons.mapPin, size: 12, color: AppTheme.primaryBlue),
                          const SizedBox(width: 4),
                          Text(_formatLocation(v), style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w500)),
                        ],
                      ),
                    ),
                    DataCell(
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: statusColor.withOpacity(0.1),
                          borderRadius: BorderRadius.circular(6),
                          border: Border.all(color: statusColor.withOpacity(0.25)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(color: statusColor, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 5),
                            Text(
                              statusText,
                              style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: statusColor),
                            ),
                          ],
                        ),
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(LucideIcons.gauge, size: 12, color: v.speed > speedLimit ? AppTheme.danger : AppTheme.textSecondary),
                          const SizedBox(width: 4),
                          Text(
                            '${v.speed.toStringAsFixed(1)} km/h',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: v.speed > speedLimit ? AppTheme.danger : AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DataCell(
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.vibration, size: 13, color: v.vibration > 1.5 ? AppTheme.danger : const Color(0xFFD97706)),
                          const SizedBox(width: 4),
                          Text(
                            '${v.vibration.toStringAsFixed(3)} m/s²',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: v.vibration > 1.5 ? AppTheme.danger : AppTheme.textPrimary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    DataCell(
                      InkWell(
                        onTap: () {
                          final eng = Provider.of<DataEngine>(context, listen: false);
                          eng.highlightVehicle(v.plate);
                          context.go('/live-tracking');
                        },
                        borderRadius: BorderRadius.circular(6),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                          decoration: BoxDecoration(
                            color: AppTheme.primaryBlue.withOpacity(0.08),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: AppTheme.primaryBlue.withOpacity(0.2)),
                          ),
                          child: const Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('Track', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppTheme.primaryBlue)),
                              SizedBox(width: 2),
                              Icon(LucideIcons.chevronRight, size: 12, color: AppTheme.primaryBlue),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              }).toList(),
            ),
          ),
        ],
      ),
    );
  }
}
