import 'dart:convert';
import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons/lucide_icons.dart';
import 'package:provider/provider.dart';
import '../core/config.dart';
import '../core/theme.dart';
import '../models/engine.dart';

class FuelPricesScreen extends StatefulWidget {
  const FuelPricesScreen({super.key});

  @override
  State<FuelPricesScreen> createState() => _FuelPricesScreenState();
}

class _FuelPricesScreenState extends State<FuelPricesScreen> {
  bool _loading = true;
  String? _error;
  bool _showDiesel = true; // true = Diesel, false = Petrol
  String _search = '';
  String _sortBy = 'lowest'; // lowest | highest | alpha

  Map<String, dynamic> _current = {'diesel': 99.56, 'petrol': 111.68, 'source': 'OpenFuel'};
  Map<String, dynamic> _nationalAvg = {'diesel': 99.56, 'petrol': 111.68};
  List<Map<String, dynamic>> _states = [];
  int _totalCities = 0;
  String? _updated;

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _loadStates();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadStates({bool force = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final uri = Uri.parse('${AppConfig.apiBaseUrl}/api/fuel-price/states${force ? '?refresh=1' : ''}');
      final resp = await http.get(uri).timeout(const Duration(seconds: 15));
      if (resp.statusCode != 200) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      final data = jsonDecode(resp.body) as Map<String, dynamic>;
      final list = ((data['states'] as List?) ?? [])
          .map((e) => Map<String, dynamic>.from(e as Map))
          .toList();

      if (!mounted) return;
      setState(() {
        _current = Map<String, dynamic>.from((data['current'] as Map?) ?? _current);
        _nationalAvg = Map<String, dynamic>.from((data['nationalAverage'] as Map?) ?? _nationalAvg);
        _states = list;
        _totalCities = (data['totalCities'] as num?)?.toInt() ?? 0;
        _updated = data['updated'] as String?;
        _loading = false;
      });
      if (force) {
        context.read<DataEngine>().refreshFuelPrice(force: false);
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = 'Unable to load live state fuel prices ($e)';
        _loading = false;
      });
    }
  }

  double _avgFor(Map<String, dynamic> st) =>
      ((_showDiesel ? st['dieselAvg'] : st['petrolAvg']) as num?)?.toDouble() ?? 0.0;

  double _minFor(Map<String, dynamic> st) =>
      ((_showDiesel ? st['dieselMin'] : st['petrolMin']) as num?)?.toDouble() ?? 0.0;

  double _maxFor(Map<String, dynamic> st) =>
      ((_showDiesel ? st['dieselMax'] : st['petrolMax']) as num?)?.toDouble() ?? 0.0;

  double _diffFor(Map<String, dynamic> st) =>
      ((_showDiesel ? st['diffFromBengaluruDiesel'] : st['diffFromBengaluruPetrol']) as num?)?.toDouble() ?? 0.0;

  double get _bengaluruRate =>
      ((_showDiesel ? _current['diesel'] : _current['petrol']) as num?)?.toDouble() ?? 0.0;

  double get _nationalRate =>
      ((_showDiesel ? _nationalAvg['diesel'] : _nationalAvg['petrol']) as num?)?.toDouble() ?? 0.0;

  List<Map<String, dynamic>> get _filteredStates {
    final q = _search.trim().toLowerCase();
    final filtered = _states.where((st) {
      if (q.isEmpty) return true;
      final stateName = (st['state'] ?? '').toString().toLowerCase();
      if (stateName.contains(q)) return true;
      final cities = (st['cities'] as List?) ?? [];
      return cities.any((c) => ((c as Map)['city'] ?? '').toString().toLowerCase().contains(q));
    }).toList();

    filtered.sort((a, b) {
      if (_sortBy == 'highest') return _avgFor(b).compareTo(_avgFor(a));
      if (_sortBy == 'alpha') return (a['state'] ?? '').toString().compareTo((b['state'] ?? '').toString());
      return _avgFor(a).compareTo(_avgFor(b));
    });
    return filtered;
  }

  String _shortState(String name) {
    const map = {
      'Andaman And Nicobar Islands': 'Andaman',
      'Andhra Pradesh': 'Andhra P.',
      'Arunachal Pradesh': 'Arunachal',
      'Dadra And Nagar Haveli': 'Dadra NH',
      'Daman And Diu': 'Daman',
      'Himachal Pradesh': 'Himachal',
      'Jammu And Kashmir': 'J&K',
      'Madhya Pradesh': 'MP',
      'Maharashtra': 'Maharashtra',
      'Uttar Pradesh': 'UP',
      'West Bengal': 'W. Bengal',
      'Tamil Nadu': 'Tamil Nadu',
      'Karnataka': 'Karnataka',
    };
    if (map.containsKey(name)) return map[name]!;
    return name.length > 10 ? '${name.substring(0, 9)}.' : name;
  }

  String _formatUpdated(String? iso) {
    if (iso == null || iso.isEmpty) return 'Live Cache';
    return iso.replaceFirst('T', ' ').split('.').first;
  }

  void _showCitiesSheet(BuildContext context, Map<String, dynamic> st) {
    final cities = ((st['cities'] as List?) ?? [])
        .map((e) => Map<String, dynamic>.from(e as Map))
        .toList();
    cities.sort((a, b) {
      final av = ((_showDiesel ? a['diesel'] : a['petrol']) as num?)?.toDouble() ?? 0;
      final bv = ((_showDiesel ? b['diesel'] : b['petrol']) as num?)?.toDouble() ?? 0;
      return av.compareTo(bv);
    });

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (ctx) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) {
            return Padding(
              padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Center(
                    child: Container(
                      width: 40,
                      height: 4,
                      decoration: BoxDecoration(
                        color: Colors.grey.shade300,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      const Icon(LucideIcons.mapPin, color: AppTheme.primaryBlue, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '${st['state']} (${cities.length} cities)',
                          style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close),
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  Text(
                    'Avg Diesel: ₹${(st['dieselAvg'] as num?)?.toStringAsFixed(2) ?? "--"}/L  •  Avg Petrol: ₹${(st['petrolAvg'] as num?)?.toStringAsFixed(2) ?? "--"}/L',
                    style: const TextStyle(fontSize: 12, color: AppTheme.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  Expanded(
                    child: ListView.separated(
                      controller: scrollCtrl,
                      itemCount: cities.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, idx) {
                        final c = cities[idx];
                        final d = (c['diesel'] as num?)?.toDouble();
                        final p = (c['petrol'] as num?)?.toDouble();
                        final selectedPrice = _showDiesel ? d : p;
                        final delta = selectedPrice != null ? selectedPrice - _bengaluruRate : 0.0;
                        return ListTile(
                          dense: true,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                          title: Text(
                            (c['city'] ?? '').toString(),
                            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                          ),
                          subtitle: Text(
                            'Diesel: ₹${d?.toStringAsFixed(2) ?? "--"}  •  Petrol: ₹${p?.toStringAsFixed(2) ?? "--"}',
                            style: const TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                          ),
                          trailing: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: (delta <= 0 ? AppTheme.success : AppTheme.danger).withOpacity(0.1),
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              '${delta >= 0 ? "+" : ""}₹${delta.toStringAsFixed(2)} vs BLR',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: delta <= 0 ? AppTheme.success : AppTheme.danger,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final sortedByPrice = [..._states]..sort((a, b) => _avgFor(a).compareTo(_avgFor(b)));
    final lowestState = sortedByPrice.isNotEmpty ? sortedByPrice.first : null;
    final highestState = sortedByPrice.isNotEmpty ? sortedByPrice.last : null;
    final filtered = _filteredStates;

    final globalMin = sortedByPrice.isNotEmpty ? _avgFor(sortedByPrice.first) : 80.0;
    final globalMax = sortedByPrice.isNotEmpty ? _avgFor(sortedByPrice.last) : 115.0;

    return RefreshIndicator(
      onRefresh: _loadStates,
      child: SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // ── HEADER BANNER ──────────────────────────────────────────────
            LayoutBuilder(
              builder: (context, c) {
                final isMobile = c.maxWidth < 640;
                return Container(
                  width: double.infinity,
                  padding: EdgeInsets.all(isMobile ? 16 : 20),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                      colors: [Color(0xFF0F172A), Color(0xFF1E3A8A)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                padding: const EdgeInsets.all(10),
                                decoration: BoxDecoration(
                                  color: Colors.white.withOpacity(0.12),
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(LucideIcons.fuel, color: Colors.amberAccent, size: 22),
                              ),
                              const SizedBox(width: 12),
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  const Text(
                                    'India Fuel Price Monitor',
                                    style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                                  ),
                                  Text(
                                    '${_states.length} States & UTs • $_totalCities Cities • Source: ${_current['source'] ?? 'OpenFuel'}',
                                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                                  ),
                                ],
                              ),
                            ],
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              SegmentedButton<bool>(
                                segments: const [
                                  ButtonSegment<bool>(value: true, label: Text('Diesel')),
                                  ButtonSegment<bool>(value: false, label: Text('Petrol')),
                                ],
                                selected: {_showDiesel},
                                style: ButtonStyle(
                                  backgroundColor: WidgetStateProperty.resolveWith((s) =>
                                      s.contains(WidgetState.selected) ? Colors.amberAccent : Colors.white.withOpacity(0.14)),
                                  foregroundColor: WidgetStateProperty.resolveWith((s) =>
                                      s.contains(WidgetState.selected) ? const Color(0xFF0F172A) : Colors.white),
                                  side: WidgetStatePropertyAll(BorderSide(color: Colors.white.withOpacity(0.25))),
                                ),
                                onSelectionChanged: (s) => setState(() => _showDiesel = s.first),
                              ),
                              IconButton.filled(
                                onPressed: _loading ? null : () => _loadStates(force: true),
                                style: IconButton.styleFrom(backgroundColor: Colors.white.withOpacity(0.16)),
                                icon: const Icon(LucideIcons.refreshCw, color: Colors.white, size: 18),
                                tooltip: 'Sync Live OpenFuel Prices',
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        'Last OpenFuel Sync: ${_formatUpdated(_updated)}  •  Active Fleet Calculations Use Bengaluru ${_showDiesel ? "Diesel" : "Petrol"}: ₹${_bengaluruRate.toStringAsFixed(2)}/L',
                        style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                      ),
                    ],
                  ),
                );
              },
            ),

            const SizedBox(height: 16),

            if (_loading)
              const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 48),
                  child: CircularProgressIndicator(),
                ),
              )
            else if (_error != null)
              Card(
                color: const Color(0xFFFEF2F2),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Row(
                    children: [
                      const Icon(LucideIcons.alertCircle, color: AppTheme.danger),
                      const SizedBox(width: 12),
                      Expanded(child: Text(_error!, style: const TextStyle(color: AppTheme.danger))),
                      ElevatedButton(onPressed: _loadStates, child: const Text('Retry')),
                    ],
                  ),
                ),
              )
            else ...[
              // ── SUMMARY KPI CARDS ────────────────────────────────────────
              LayoutBuilder(
                builder: (context, constraints) {
                  final w = constraints.maxWidth;
                  final cols = w > 1050 ? 4 : (w > 600 ? 2 : 1);
                  final aspect = cols == 1 ? 2.8 : (cols == 2 ? 2.1 : 1.75);
                  return GridView.count(
                    crossAxisCount: cols,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: aspect,
                    children: [
                      _SummaryCard(
                        title: 'Bengaluru (Active Fleet)',
                        value: '₹${_bengaluruRate.toStringAsFixed(2)} / L',
                        subtitle: 'Diesel ₹${(_current['diesel'] as num?)?.toStringAsFixed(2) ?? "--"} • Petrol ₹${(_current['petrol'] as num?)?.toStringAsFixed(2) ?? "--"}',
                        color: AppTheme.primaryBlue,
                        icon: LucideIcons.navigation,
                      ),
                      _SummaryCard(
                        title: 'India National Avg',
                        value: '₹${_nationalRate.toStringAsFixed(2)} / L',
                        subtitle: '${_bengaluruRate >= _nationalRate ? "+" : ""}₹${(_bengaluruRate - _nationalRate).toStringAsFixed(2)}/L vs Bengaluru',
                        color: Colors.deepPurple,
                        icon: LucideIcons.globe,
                      ),
                      _SummaryCard(
                        title: 'Lowest ${_showDiesel ? "Diesel" : "Petrol"} State',
                        value: lowestState != null ? '₹${_avgFor(lowestState).toStringAsFixed(2)} / L' : '--',
                        subtitle: lowestState != null
                            ? '${lowestState['state']} (Save ₹${((_bengaluruRate - _avgFor(lowestState)) * 100).toStringAsFixed(0)} / 100L)'
                            : '--',
                        color: AppTheme.success,
                        icon: LucideIcons.trendingDown,
                      ),
                      _SummaryCard(
                        title: 'Highest ${_showDiesel ? "Diesel" : "Petrol"} State',
                        value: highestState != null ? '₹${_avgFor(highestState).toStringAsFixed(2)} / L' : '--',
                        subtitle: highestState != null
                            ? '${highestState['state']} (+₹${((_avgFor(highestState) - _bengaluruRate) * 100).toStringAsFixed(0)} / 100L)'
                            : '--',
                        color: AppTheme.danger,
                        icon: LucideIcons.trendingUp,
                      ),
                    ],
                  );
                },
              ),

              const SizedBox(height: 16),

              // ── VISUAL STATE BAR COMPARISON CHART ────────────────────────
              _buildStateChartCard(sortedByPrice, globalMin, globalMax),

              const SizedBox(height: 16),

              // ── SEARCH + SORT CONTROLS ───────────────────────────────────
              Card(
                elevation: 1,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: LayoutBuilder(
                    builder: (context, c) {
                      final isSmall = c.maxWidth < 680;
                      final searchField = TextField(
                        controller: _searchCtrl,
                        onChanged: (v) => setState(() => _search = v),
                        decoration: InputDecoration(
                          isDense: true,
                          hintText: 'Search state or city (e.g., Karnataka, Mumbai, Pune)...',
                          prefixIcon: const Icon(LucideIcons.search, size: 17),
                          suffixIcon: _search.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 17),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() => _search = '');
                                  },
                                )
                              : null,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
                        ),
                      );
                      final sortChips = Wrap(
                        spacing: 8,
                        children: [
                          ChoiceChip(
                            label: const Text('Lowest First', style: TextStyle(fontSize: 11.5)),
                            selected: _sortBy == 'lowest',
                            onSelected: (_) => setState(() => _sortBy = 'lowest'),
                          ),
                          ChoiceChip(
                            label: const Text('Highest First', style: TextStyle(fontSize: 11.5)),
                            selected: _sortBy == 'highest',
                            onSelected: (_) => setState(() => _sortBy = 'highest'),
                          ),
                          ChoiceChip(
                            label: const Text('A–Z', style: TextStyle(fontSize: 11.5)),
                            selected: _sortBy == 'alpha',
                            onSelected: (_) => setState(() => _sortBy = 'alpha'),
                          ),
                        ],
                      );

                      if (isSmall) {
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            searchField,
                            const SizedBox(height: 10),
                            sortChips,
                          ],
                        );
                      }
                      return Row(
                        children: [
                          Expanded(child: searchField),
                          const SizedBox(width: 14),
                          sortChips,
                        ],
                      );
                    },
                  ),
                ),
              ),

              const SizedBox(height: 16),

              // ── ALL STATES COMPARISON LIST ───────────────────────────────
              Card(
                elevation: 2,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(LucideIcons.barChart3, size: 18, color: AppTheme.primaryBlue),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'All States ${_showDiesel ? "Diesel" : "Petrol"} Comparison (${filtered.length})',
                              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                            ),
                          ),
                          const Text(
                            'Tap a state for cities',
                            style: TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      if (filtered.isEmpty)
                        const Padding(
                          padding: EdgeInsets.symmetric(vertical: 28),
                          child: Center(child: Text('No states or cities match your search.')),
                        )
                      else
                        ListView.separated(
                          shrinkWrap: true,
                          physics: const NeverScrollableScrollPhysics(),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 10),
                          itemBuilder: (context, index) {
                            final st = filtered[index];
                            final stateName = (st['state'] ?? '').toString();
                            final avg = _avgFor(st);
                            final minV = _minFor(st);
                            final maxV = _maxFor(st);
                            final diff = _diffFor(st);
                            final cityCount = (st['cityCount'] as num?)?.toInt() ?? 0;
                            final isKarnataka = stateName.toLowerCase() == 'karnataka';
                            final tank100Diff = diff * 100.0;
                            final ratio = globalMax > globalMin
                                ? ((avg - globalMin) / (globalMax - globalMin)).clamp(0.08, 1.0)
                                : 0.5;
                            final barColor = isKarnataka
                                ? AppTheme.primaryBlue
                                : (diff <= 0 ? AppTheme.success : AppTheme.danger);

                            return InkWell(
                              onTap: () => _showCitiesSheet(context, st),
                              borderRadius: BorderRadius.circular(12),
                              child: Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: isKarnataka
                                      ? AppTheme.primaryBlue.withOpacity(0.06)
                                      : const Color(0xFFF8FAFC),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: isKarnataka
                                        ? AppTheme.primaryBlue.withOpacity(0.4)
                                        : Colors.grey.shade200,
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      children: [
                                        Container(
                                          width: 28,
                                          height: 28,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: barColor.withOpacity(0.12),
                                            borderRadius: BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            '#${index + 1}',
                                            style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: barColor),
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Wrap(
                                                spacing: 6,
                                                crossAxisAlignment: WrapCrossAlignment.center,
                                                children: [
                                                  Text(
                                                    stateName,
                                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5, color: AppTheme.textPrimary),
                                                  ),
                                                  if (isKarnataka)
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                                      decoration: BoxDecoration(
                                                        color: AppTheme.primaryBlue,
                                                        borderRadius: BorderRadius.circular(4),
                                                      ),
                                                      child: const Text(
                                                        'ACTIVE FLEET STATE',
                                                        style: TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                                                      ),
                                                    ),
                                                ],
                                              ),
                                              Text(
                                                '$cityCount cities • Range: ₹${minV.toStringAsFixed(2)} – ₹${maxV.toStringAsFixed(2)}',
                                                style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
                                              ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              '₹${avg.toStringAsFixed(2)}/L',
                                              style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: barColor),
                                            ),
                                            Text(
                                              '${diff >= 0 ? "+" : ""}₹${diff.toStringAsFixed(2)} (${tank100Diff >= 0 ? "+" : ""}₹${tank100Diff.toStringAsFixed(0)} / 100L)',
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontWeight: FontWeight.w600,
                                                color: diff <= 0 ? AppTheme.success : AppTheme.danger,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                    const SizedBox(height: 8),
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(4),
                                      child: LinearProgressIndicator(
                                        value: ratio,
                                        minHeight: 7,
                                        backgroundColor: Colors.grey.shade200,
                                        valueColor: AlwaysStoppedAnimation<Color>(barColor),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildStateChartCard(List<Map<String, dynamic>> sortedByPrice, double globalMin, double globalMax) {
    if (sortedByPrice.isEmpty) return const SizedBox.shrink();

    // Show all states in a horizontally scrollable bar chart so desktop & mobile can inspect all 37 cleanly
    final chartStates = sortedByPrice;
    final chartMinY = (globalMin - 5).floorToDouble().clamp(0.0, 200.0);
    final chartMaxY = (globalMax + 3).ceilToDouble();

    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 12,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'State-wise ${_showDiesel ? "Diesel" : "Petrol"} Price Visualization (₹/L)',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                    ),
                    const Text(
                      'Sorted lowest to highest across all states • Scroll horizontally to compare every state',
                      style: TextStyle(fontSize: 11.5, color: AppTheme.textSecondary),
                    ),
                  ],
                ),
                Wrap(
                  spacing: 10,
                  children: const [
                    _LegendDot(color: AppTheme.success, label: 'Cheaper than BLR'),
                    _LegendDot(color: AppTheme.primaryBlue, label: 'Karnataka'),
                    _LegendDot(color: AppTheme.danger, label: 'Costlier than BLR'),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 16),
            SizedBox(
              height: 270,
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: (chartStates.length * 46.0).clamp(620.0, 2400.0),
                  child: BarChart(
                    BarChartData(
                      minY: chartMinY,
                      maxY: chartMaxY,
                      alignment: BarChartAlignment.spaceAround,
                      gridData: FlGridData(
                        show: true,
                        drawVerticalLine: false,
                        horizontalInterval: 5,
                        getDrawingHorizontalLine: (_) => FlLine(color: Colors.grey.shade200, strokeWidth: 1),
                      ),
                      borderData: FlBorderData(show: false),
                      extraLinesData: ExtraLinesData(
                        horizontalLines: [
                          HorizontalLine(
                            y: _bengaluruRate,
                            color: AppTheme.primaryBlue.withOpacity(0.75),
                            strokeWidth: 1.5,
                            dashArray: [6, 4],
                            label: HorizontalLineLabel(
                              show: true,
                              alignment: Alignment.topLeft,
                              style: const TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primaryBlue,
                                backgroundColor: Colors.white,
                              ),
                              labelResolver: (_) => 'Bengaluru ₹${_bengaluruRate.toStringAsFixed(2)}',
                            ),
                          ),
                        ],
                      ),
                      barTouchData: BarTouchData(
                        touchTooltipData: BarTouchTooltipData(
                          getTooltipItem: (group, groupIndex, rod, rodIndex) {
                            final st = chartStates[group.x.toInt()];
                            final diff = _diffFor(st);
                            return BarTooltipItem(
                              '${st['state']}\n₹${rod.toY.toStringAsFixed(2)}/L (${diff >= 0 ? "+" : ""}${diff.toStringAsFixed(2)})',
                              const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                            );
                          },
                        ),
                      ),
                      titlesData: FlTitlesData(
                        topTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        rightTitles: const AxisTitles(sideTitles: SideTitles(showTitles: false)),
                        leftTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 40,
                            interval: 5,
                            getTitlesWidget: (val, _) => Text(
                              '₹${val.toInt()}',
                              style: const TextStyle(fontSize: 10, color: AppTheme.textSecondary),
                            ),
                          ),
                        ),
                        bottomTitles: AxisTitles(
                          sideTitles: SideTitles(
                            showTitles: true,
                            reservedSize: 44,
                            getTitlesWidget: (val, _) {
                              final idx = val.toInt();
                              if (idx < 0 || idx >= chartStates.length) return const SizedBox.shrink();
                              return Padding(
                                padding: const EdgeInsets.only(top: 6),
                                child: Transform.rotate(
                                  angle: -0.55,
                                  child: Text(
                                    _shortState((chartStates[idx]['state'] ?? '').toString()),
                                    style: const TextStyle(fontSize: 9.5, color: AppTheme.textSecondary, fontWeight: FontWeight.w600),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                      barGroups: [
                        for (int i = 0; i < chartStates.length; i++)
                          BarChartGroupData(
                            x: i,
                            barRods: [
                              BarChartRodData(
                                toY: _avgFor(chartStates[i]),
                                width: 18,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(5)),
                                color: (chartStates[i]['state'] ?? '').toString().toLowerCase() == 'karnataka'
                                    ? AppTheme.primaryBlue
                                    : (_diffFor(chartStates[i]) <= 0 ? AppTheme.success : AppTheme.danger),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SummaryCard extends StatelessWidget {
  final String title;
  final String value;
  final String subtitle;
  final Color color;
  final IconData icon;

  const _SummaryCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.color,
    required this.icon,
  });

  @override
  Widget build(BuildContext context) {
    return Card(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 15, color: color),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppTheme.textPrimary),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: color),
              ),
            ),
            Text(
              subtitle,
              style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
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
        Container(width: 10, height: 10, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(fontSize: 11, color: AppTheme.textSecondary, fontWeight: FontWeight.w500)),
      ],
    );
  }
}
