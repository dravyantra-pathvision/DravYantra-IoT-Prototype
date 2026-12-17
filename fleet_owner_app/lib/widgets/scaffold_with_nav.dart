import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons/lucide_icons.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:provider/provider.dart';
import '../core/theme.dart';
import '../models/engine.dart';
import '../core/session_manager.dart';
import 'animated_widgets.dart';

class ScaffoldWithNav extends StatefulWidget {
  final Widget child;

  const ScaffoldWithNav({super.key, required this.child});

  @override
  State<ScaffoldWithNav> createState() => _ScaffoldWithNavState();
}

class _ScaffoldWithNavState extends State<ScaffoldWithNav> {
  bool _isCollapsed = false;

  @override
  Widget build(BuildContext context) {
    final String location = GoRouterState.of(context).uri.toString();

    return LayoutBuilder(
      builder: (context, constraints) {
        final bool isSmallScreen = constraints.maxWidth < 900;

        return Scaffold(
          backgroundColor: AppTheme.background,
          appBar: isSmallScreen
              ? AppBar(
                  title: const Text('DravYantra', style: TextStyle(fontWeight: FontWeight.bold)),
                  leading: Builder(
                    builder: (context) => AnimatedTapButton(
                      onTap: () => Scaffold.of(context).openDrawer(),
                      child: const Padding(
                        padding: EdgeInsets.all(12),
                        child: Icon(LucideIcons.menu),
                      ),
                    ),
                  ),
                  actions: [
                    _buildOnlineStatusPill(),
                    _buildNotificationBell(context),
                    const SizedBox(width: 8),
                  ],
                )
              : null, // On desktop, the sidebar has the brand header and top controls are cleanly integrated
          drawer: isSmallScreen ? const _AppDrawer() : null,
          body: Row(
            children: [
              if (!isSmallScreen)
                _EnterpriseSidebar(
                  isCollapsed: _isCollapsed,
                  onToggleCollapse: () {
                    setState(() {
                      _isCollapsed = !_isCollapsed;
                    });
                  },
                  currentLocation: location,
                ),
              Expanded(
                child: Column(
                  children: [
                    // Desktop Top Bar
                    if (!isSmallScreen)
                      _DesktopTopBar(
                        isSidebarCollapsed: _isCollapsed,
                        onToggleSidebar: () {
                          setState(() {
                            _isCollapsed = !_isCollapsed;
                          });
                        },
                      ),
                    // Offline Banner if disconnected
                    Consumer<DataEngine>(
                      builder: (context, engine, _) {
                        if (engine.isConnected) return const SizedBox.shrink();
                        return Container(
                          width: double.infinity,
                          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                          decoration: BoxDecoration(
                            color: Colors.amber.shade900,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withOpacity(0.1),
                                blurRadius: 4,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: const Row(
                            children: [
                              Icon(LucideIcons.alertTriangle, color: Colors.white, size: 16),
                              SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  '⚠️ Operating in Local/Offline Mode: Real-time telemetry is streaming locally.',
                                  style: TextStyle(
                                    color: Colors.white,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                    Expanded(child: widget.child),
                  ],
                ),
              ),
            ],
          ),
          bottomNavigationBar: isSmallScreen
              ? _AnimatedBottomNav(
                  currentLocation: location,
                  onTap: (path) => context.go(path),
                )
              : null,
        );
      },
    );
  }

  Widget _buildOnlineStatusPill() {
    return Consumer<DataEngine>(
      builder: (context, engine, child) {
        return Padding(
          padding: const EdgeInsets.only(right: 8.0),
          child: Tooltip(
            message: engine.isConnected ? 'Connected to Server' : 'Local / Offline Mode',
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: engine.isConnected ? Colors.green.withOpacity(0.1) : Colors.orange.withOpacity(0.1),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: engine.isConnected ? Colors.green : Colors.orange, width: 1.2),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _PulsingDot(color: engine.isConnected ? Colors.green : Colors.orange, active: true),
                  const SizedBox(width: 4),
                  Text(
                    engine.isConnected ? 'ONLINE' : 'LOCAL',
                    style: TextStyle(
                      color: engine.isConnected ? Colors.green : Colors.orange,
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildNotificationBell(BuildContext context) {
    return Consumer<DataEngine>(
      builder: (context, engine, child) {
        final hasAlerts = engine.hasNewAlerts && engine.alerts.any((a) => a.status == AlertStatus.pending);
        return Stack(
          alignment: Alignment.center,
          children: [
            IconButton(
              icon: const Icon(LucideIcons.bell, size: 20),
              tooltip: 'Alerts',
              onPressed: () {
                engine.markAlertsAsRead();
                context.go('/alerts');
              },
            ),
            if (hasAlerts)
              const Positioned(
                top: 10,
                right: 10,
                child: _PulsingDot(color: AppTheme.danger, active: true),
              ),
          ],
        );
      },
    );
  }
}

/// ── Desktop Top Bar ──────────────────────────────────────────────────────────
class _DesktopTopBar extends StatelessWidget {
  final bool isSidebarCollapsed;
  final VoidCallback onToggleSidebar;

  const _DesktopTopBar({
    required this.isSidebarCollapsed,
    required this.onToggleSidebar,
  });

  String _getPageTitle(String location) {
    if (location.startsWith('/dashboard')) return 'Dashboard Overview';
    if (location.startsWith('/live-tracking')) return 'Live Fleet Tracking';
    if (location.startsWith('/vehicles')) return 'Vehicle Inventory & Telemetry';
    if (location.startsWith('/drivers')) return 'Driver Roster & Scorecards';
    if (location.startsWith('/trips')) return 'Trip Management & Routes';
    if (location.startsWith('/fuel-prices')) return 'Live Fuel Prices & State Comparison';
    if (location.startsWith('/fuel')) return 'Fuel Insights & Theft Audits';
    if (location.startsWith('/alerts')) return 'Real-time System Alerts';
    if (location.startsWith('/analytics')) return 'Performance Analytics';
    if (location.startsWith('/savings-wallet')) return 'Savings Wallet';
    if (location.startsWith('/reports')) return 'Fleet Reports & Audits';
    if (location.startsWith('/support')) return 'Helpdesk & Support Tickets';
    if (location.startsWith('/settings')) return 'Organization Settings';
    return 'DravYantra Fleet Management';
  }

  @override
  Widget build(BuildContext context) {
    final String location = GoRouterState.of(context).uri.toString();
    final pageTitle = _getPageTitle(location);

    final user = FirebaseAuth.instance.currentUser;
    final userEmail = user?.email ?? 'Fleet Administrator';
    final initial = userEmail.isNotEmpty ? userEmail[0].toUpperCase() : 'A';

    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 20),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: Row(
        children: [
          IconButton(
            icon: Icon(
              isSidebarCollapsed ? LucideIcons.panelLeftOpen : LucideIcons.panelLeftClose,
              size: 20,
              color: AppTheme.textSecondary,
            ),
            tooltip: isSidebarCollapsed ? 'Expand Sidebar' : 'Collapse Sidebar',
            onPressed: onToggleSidebar,
          ),
          const SizedBox(width: 8),
          Text(
            pageTitle,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.bold,
              color: AppTheme.textPrimary,
              letterSpacing: -0.3,
            ),
          ),
          const Spacer(),
          // Online Status
          Consumer<DataEngine>(
            builder: (context, engine, child) {
              return Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: engine.isConnected ? const Color(0xFFECFDF5) : const Color(0xFFFFFBEB),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(
                    color: engine.isConnected ? const Color(0xFFA7F3D0) : const Color(0xFFFDE68A),
                    width: 1,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _PulsingDot(
                      color: engine.isConnected ? AppTheme.success : Colors.orange,
                      active: true,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      engine.isConnected ? 'SYSTEM ONLINE' : 'LOCAL SIMULATOR',
                      style: TextStyle(
                        color: engine.isConnected ? const Color(0xFF047857) : const Color(0xFFB45309),
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
          const SizedBox(width: 12),
          // Bell Notification
          Consumer<DataEngine>(
            builder: (context, engine, child) {
              final pendingCount = engine.alerts.where((a) => a.status == AlertStatus.pending).length;
              return Stack(
                alignment: Alignment.center,
                children: [
                  IconButton(
                    icon: const Icon(LucideIcons.bell, size: 20, color: AppTheme.textSecondary),
                    tooltip: 'System Alerts ($pendingCount pending)',
                    onPressed: () {
                      engine.markAlertsAsRead();
                      context.go('/alerts');
                    },
                  ),
                  if (pendingCount > 0)
                    Positioned(
                      top: 8,
                      right: 8,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: const BoxDecoration(
                          color: AppTheme.danger,
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '$pendingCount',
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
          const SizedBox(width: 12),
          // User quick profile pill
          InkWell(
            onTap: () => context.go('/settings'),
            borderRadius: BorderRadius.circular(20),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.grey.shade50,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.grey.shade200),
              ),
              child: Row(
                children: [
                  CircleAvatar(
                    radius: 13,
                    backgroundColor: AppTheme.primaryBlue,
                    child: Text(
                      initial,
                      style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                    ),
                  ),
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 140),
                    child: Text(
                      userEmail,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textPrimary,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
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

/// ── Enterprise Desktop Sidebar ───────────────────────────────────────────────
class _EnterpriseSidebar extends StatelessWidget {
  final bool isCollapsed;
  final VoidCallback onToggleCollapse;
  final String currentLocation;

  const _EnterpriseSidebar({
    required this.isCollapsed,
    required this.onToggleCollapse,
    required this.currentLocation,
  });

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<DataEngine>();
    final pendingAlertCount = engine.alerts.where((a) => a.status == AlertStatus.pending).length;

    final user = FirebaseAuth.instance.currentUser;
    final userEmail = user?.email ?? 'Fleet Administrator';
    final initial = userEmail.isNotEmpty ? userEmail[0].toUpperCase() : 'A';

    final navSections = [
      _NavSection(
        title: 'OVERVIEW',
        items: [
          _NavItemData(
            icon: LucideIcons.layoutDashboard,
            title: 'Dashboard',
            path: '/dashboard',
          ),
          _NavItemData(
            icon: LucideIcons.mapPin,
            title: 'Live Tracking',
            path: '/live-tracking',
            badge: 'LIVE',
            badgeColor: AppTheme.success,
          ),
          _NavItemData(
            icon: LucideIcons.alertTriangle,
            title: 'Alerts',
            path: '/alerts',
            badge: pendingAlertCount > 0 ? '$pendingAlertCount' : null,
            badgeColor: AppTheme.danger,
          ),
        ],
      ),
      _NavSection(
        title: 'OPERATIONS',
        items: [
          _NavItemData(
            icon: LucideIcons.truck,
            title: 'Vehicles',
            path: '/vehicles',
          ),
          _NavItemData(
            icon: LucideIcons.users,
            title: 'Drivers',
            path: '/drivers',
          ),
          _NavItemData(
            icon: LucideIcons.milestone,
            title: 'Trips',
            path: '/trips',
          ),
        ],
      ),
      _NavSection(
        title: 'INTELLIGENCE',
        items: [
          _NavItemData(
            icon: LucideIcons.fuel,
            title: 'Fuel Analytics',
            path: '/fuel',
          ),
          _NavItemData(
            icon: LucideIcons.indianRupee,
            title: 'Fuel Prices',
            path: '/fuel-prices',
          ),
          _NavItemData(
            icon: LucideIcons.barChart2,
            title: 'Performance',
            path: '/analytics',
          ),
          _NavItemData(
            icon: LucideIcons.wallet,
            title: 'Savings Wallet',
            path: '/savings-wallet',
          ),
          _NavItemData(
            icon: LucideIcons.fileText,
            title: 'Reports',
            path: '/reports',
          ),
        ],
      ),
      _NavSection(
        title: 'ORGANIZATION',
        items: [
          _NavItemData(
            icon: LucideIcons.lifeBuoy,
            title: 'Support',
            path: '/support',
          ),
          _NavItemData(
            icon: LucideIcons.settings,
            title: 'Settings',
            path: '/settings',
          ),
        ],
      ),
    ];

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeInOutCubic,
      width: isCollapsed ? 76 : 240,
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(right: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
      ),
      child: Column(
        children: [
          // ── Brand Header ──────────────────────────────────────────────
          _SidebarBrandHeader(
            isCollapsed: isCollapsed,
            onToggleCollapse: onToggleCollapse,
          ),
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),

          // ── Scrollable Navigation Items ──────────────────────────────
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 12),
              children: navSections.map((section) {
                return _buildSection(context, section);
              }).toList(),
            ),
          ),

          // ── Footer: Profile & Logout Card ─────────────────────────────
          const Divider(height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
          _SidebarUserFooter(
            isCollapsed: isCollapsed,
            userEmail: userEmail,
            initial: initial,
          ),
        ],
      ),
    );
  }

  Widget _buildSection(BuildContext context, _NavSection section) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (!isCollapsed)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 6),
            child: Text(
              section.title,
              style: const TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.bold,
                color: Color(0xFF94A3B8),
                letterSpacing: 0.8,
              ),
            ),
          )
        else
          const SizedBox(height: 8),
        ...section.items.map((item) {
          final isSelected = currentLocation.startsWith(item.path);

          if (isCollapsed) {
            return Tooltip(
              message: item.title,
              preferBelow: false,
              child: _SidebarCollapsedTile(
                icon: item.icon,
                isSelected: isSelected,
                badge: item.badge,
                badgeColor: item.badgeColor,
                onTap: () {
                  HapticFeedback.selectionClick();
                  context.go(item.path);
                },
              ),
            );
          }

          return _SidebarExpandedTile(
            icon: item.icon,
            title: item.title,
            isSelected: isSelected,
            badge: item.badge,
            badgeColor: item.badgeColor,
            onTap: () {
              HapticFeedback.selectionClick();
              context.go(item.path);
            },
          );
        }),
      ],
    );
  }
}

/// ── Brand Header on Sidebar ──────────────────────────────────────────────────
class _SidebarBrandHeader extends StatelessWidget {
  final bool isCollapsed;
  final VoidCallback onToggleCollapse;

  const _SidebarBrandHeader({
    required this.isCollapsed,
    required this.onToggleCollapse,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 60,
      padding: EdgeInsets.symmetric(horizontal: isCollapsed ? 12 : 16),
      child: Row(
        mainAxisAlignment: isCollapsed ? MainAxisAlignment.center : MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFF2563EB), Color(0xFF1D4ED8)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(9),
                  boxShadow: [
                    BoxShadow(
                      color: AppTheme.primaryBlue.withOpacity(0.25),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: const Icon(LucideIcons.truck, color: Colors.white, size: 18),
              ),
              if (!isCollapsed) ...[
                const SizedBox(width: 10),
                const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'DravYantra',
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppTheme.primaryBlue,
                        letterSpacing: -0.5,
                      ),
                    ),
                    Text(
                      'Fleet OS Platform',
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: AppTheme.textSecondary,
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

/// ── Expanded Sidebar Tile ────────────────────────────────────────────────────
class _SidebarExpandedTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final bool isSelected;
  final String? badge;
  final Color? badgeColor;
  final VoidCallback onTap;

  const _SidebarExpandedTile({
    required this.icon,
    required this.title,
    required this.isSelected,
    this.badge,
    this.badgeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          hoverColor: const Color(0xFFF1F5F9),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: isSelected ? AppTheme.primaryBlue.withOpacity(0.09) : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
              border: isSelected
                  ? Border.all(color: AppTheme.primaryBlue.withOpacity(0.25), width: 1)
                  : Border.all(color: Colors.transparent),
            ),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: isSelected ? AppTheme.primaryBlue : const Color(0xFF64748B),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    title,
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                      color: isSelected ? AppTheme.primaryBlue : const Color(0xFF334155),
                    ),
                  ),
                ),
                if (badge != null)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: (badgeColor ?? AppTheme.primaryBlue).withOpacity(0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      badge!,
                      style: TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: badgeColor ?? AppTheme.primaryBlue,
                        letterSpacing: 0.3,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// ── Collapsed Sidebar Tile ───────────────────────────────────────────────────
class _SidebarCollapsedTile extends StatelessWidget {
  final IconData icon;
  final bool isSelected;
  final String? badge;
  final Color? badgeColor;
  final VoidCallback onTap;

  const _SidebarCollapsedTile({
    required this.icon,
    required this.isSelected,
    this.badge,
    this.badgeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(10),
          hoverColor: const Color(0xFFF1F5F9),
          child: Stack(
            clipBehavior: Clip.none,
            alignment: Alignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: isSelected ? AppTheme.primaryBlue.withOpacity(0.1) : Colors.transparent,
                  borderRadius: BorderRadius.circular(10),
                  border: isSelected
                      ? Border.all(color: AppTheme.primaryBlue.withOpacity(0.3), width: 1.5)
                      : null,
                ),
                child: Icon(
                  icon,
                  size: 20,
                  color: isSelected ? AppTheme.primaryBlue : const Color(0xFF64748B),
                ),
              ),
              if (badge != null)
                Positioned(
                  top: 2,
                  right: 2,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: badgeColor ?? AppTheme.primaryBlue,
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// ── Sidebar Footer (User Info & Logout) ──────────────────────────────────────
class _SidebarUserFooter extends StatelessWidget {
  final bool isCollapsed;
  final String userEmail;
  final String initial;

  const _SidebarUserFooter({
    required this.isCollapsed,
    required this.userEmail,
    required this.initial,
  });

  Future<void> _handleLogout(BuildContext context) async {
    final confirm = await showLogoutConfirmDialog(context);
    if (confirm && context.mounted) {
      await SessionManager.clearSession();
      await FirebaseAuth.instance.signOut();
      await GoogleSignIn().signOut();
      Provider.of<DataEngine>(context, listen: false).clearData();
      if (context.mounted) context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    if (isCollapsed) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 12),
        child: Column(
          children: [
            Tooltip(
              message: userEmail,
              child: CircleAvatar(
                radius: 16,
                backgroundColor: AppTheme.primaryBlue,
                child: Text(
                  initial,
                  style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.bold),
                ),
              ),
            ),
            const SizedBox(height: 8),
            IconButton(
              icon: const Icon(LucideIcons.logOut, size: 18, color: AppTheme.danger),
              tooltip: 'Logout',
              onPressed: () => _handleLogout(context),
            ),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(12),
      color: Colors.grey.shade50,
      child: Row(
        children: [
          CircleAvatar(
            radius: 17,
            backgroundColor: AppTheme.primaryBlue,
            child: Text(
              initial,
              style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.bold),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  userEmail,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                    color: AppTheme.textPrimary,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 2),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryBlue.withOpacity(0.08),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'Fleet Owner',
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.bold,
                      color: AppTheme.primaryBlue,
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            icon: const Icon(LucideIcons.logOut, size: 18, color: AppTheme.danger),
            tooltip: 'Logout',
            onPressed: () => _handleLogout(context),
          ),
        ],
      ),
    );
  }
}

/// ── Pulsing dot indicator ─────────────────────────────────────────────────
class _PulsingDot extends StatefulWidget {
  final Color color;
  final bool active;

  const _PulsingDot({required this.color, required this.active});

  @override
  State<_PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<_PulsingDot> with SingleTickerProviderStateMixin {
  late AnimationController _ctrl;
  late Animation<double> _anim;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 1000));
    _anim = Tween<double>(begin: 0.5, end: 1.0).animate(_ctrl);
    if (widget.active) _ctrl.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_PulsingDot oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !_ctrl.isAnimating) {
      _ctrl.repeat(reverse: true);
    } else if (!widget.active) {
      _ctrl.stop();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _anim,
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
      ),
    );
  }
}

/// ── App Drawer for Mobile & Small Tablets ─────────────────────────────────
class _AppDrawer extends StatelessWidget {
  const _AppDrawer();

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    final userEmail = user?.email ?? 'Fleet Administrator';
    final initial = userEmail.isNotEmpty ? userEmail[0].toUpperCase() : 'A';

    final navItems = [
      (icon: LucideIcons.layoutDashboard, title: 'Dashboard', path: '/dashboard'),
      (icon: LucideIcons.mapPin, title: 'Live Tracking', path: '/live-tracking'),
      (icon: LucideIcons.alertTriangle, title: 'Alerts', path: '/alerts'),
      (icon: LucideIcons.truck, title: 'Vehicles', path: '/vehicles'),
      (icon: LucideIcons.users, title: 'Drivers', path: '/drivers'),
      (icon: LucideIcons.milestone, title: 'Trips', path: '/trips'),
      (icon: LucideIcons.fuel, title: 'Fuel Analytics', path: '/fuel'),
      (icon: LucideIcons.indianRupee, title: 'Fuel Prices (States)', path: '/fuel-prices'),
      (icon: LucideIcons.barChart2, title: 'Performance Analytics', path: '/analytics'),
      (icon: LucideIcons.wallet, title: 'Savings Wallet', path: '/savings-wallet'),
      (icon: LucideIcons.fileText, title: 'Reports', path: '/reports'),
      (icon: LucideIcons.lifeBuoy, title: 'Support Desk', path: '/support'),
      (icon: LucideIcons.settings, title: 'Settings', path: '/settings'),
    ];

    return Drawer(
      width: 280,
      backgroundColor: Colors.white,
      child: Column(
        children: [
          // Drawer Header
          Container(
            width: double.infinity,
            padding: const EdgeInsets.fromLTRB(20, 50, 20, 20),
            decoration: const BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [Color(0xFF1E3A8A), Color(0xFF2563EB)],
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: Colors.white.withOpacity(0.2),
                  child: Text(
                    initial,
                    style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 12),
                const Text(
                  'DravYantra',
                  style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
                ),
                Text(
                  userEmail,
                  style: const TextStyle(color: Colors.white70, fontSize: 12),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          // Drawer List
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: [
                ...navItems.map((item) {
                  final isSelected = GoRouterState.of(context).uri.toString().startsWith(item.path);
                  return ListTile(
                    leading: Icon(
                      item.icon,
                      size: 20,
                      color: isSelected ? AppTheme.primaryBlue : const Color(0xFF64748B),
                    ),
                    title: Text(
                      item.title,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected ? AppTheme.primaryBlue : const Color(0xFF1E293B),
                      ),
                    ),
                    selected: isSelected,
                    selectedTileColor: AppTheme.primaryBlue.withOpacity(0.08),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 0),
                    dense: true,
                    onTap: () {
                      Navigator.pop(context);
                      context.go(item.path);
                    },
                  );
                }),
                const Divider(),
                ListTile(
                  leading: const Icon(LucideIcons.logOut, size: 20, color: AppTheme.danger),
                  title: const Text('Logout', style: TextStyle(color: AppTheme.danger, fontWeight: FontWeight.bold, fontSize: 13)),
                  dense: true,
                  onTap: () async {
                    Navigator.pop(context);
                    final confirm = await showLogoutConfirmDialog(context);
                    if (confirm && context.mounted) {
                      await SessionManager.clearSession();
                      await FirebaseAuth.instance.signOut();
                      await GoogleSignIn().signOut();
                      Provider.of<DataEngine>(context, listen: false).clearData();
                      if (context.mounted) context.go('/login');
                    }
                  },
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// ── Animated Bottom Nav for Mobile ───────────────────────────────────────────
class _AnimatedBottomNav extends StatelessWidget {
  final String currentLocation;
  final ValueChanged<String> onTap;

  const _AnimatedBottomNav({
    required this.currentLocation,
    required this.onTap,
  });

  static const _items = [
    (icon: LucideIcons.layoutDashboard, label: 'Dashboard', path: '/dashboard'),
    (icon: LucideIcons.mapPin, label: 'Tracking', path: '/live-tracking'),
    (icon: LucideIcons.truck, label: 'Vehicles', path: '/vehicles'),
    (icon: LucideIcons.users, label: 'Drivers', path: '/drivers'),
    (icon: LucideIcons.settings, label: 'Settings', path: '/settings'),
  ];

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 64,
      decoration: BoxDecoration(
        color: Colors.white,
        border: const Border(top: BorderSide(color: Color(0xFFE2E8F0), width: 1)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.04),
            blurRadius: 10,
            offset: const Offset(0, -2),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: _items.map((item) {
            final isSelected = currentLocation.startsWith(item.path);
            return Expanded(
              child: InkWell(
                onTap: () => onTap(item.path),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(
                      item.icon,
                      size: 20,
                      color: isSelected ? AppTheme.primaryBlue : const Color(0xFF94A3B8),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      item.label,
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                        color: isSelected ? AppTheme.primaryBlue : const Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }
}

/// ── Data classes for Sidebar configuration ──────────────────────────────────
class _NavItemData {
  final IconData icon;
  final String title;
  final String path;
  final String? badge;
  final Color? badgeColor;

  const _NavItemData({
    required this.icon,
    required this.title,
    required this.path,
    this.badge,
    this.badgeColor,
  });
}

class _NavSection {
  final String title;
  final List<_NavItemData> items;

  const _NavSection({
    required this.title,
    required this.items,
  });
}
