import 'package:flutter/material.dart';
import '../features/admin/admin_screen.dart';
import '../features/billing/billing_screen.dart';
import '../features/contracts/contracts_screen.dart';
import '../features/customers/customers_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/network/network_screen.dart';
import '../features/plans/plans_screen.dart';
import 'session_store.dart';
import 'theme.dart';

class ResponsiveShell extends StatefulWidget {
  final SessionStore session;

  const ResponsiveShell({super.key, required this.session});

  @override
  State<ResponsiveShell> createState() => _ResponsiveShellState();
}

class _NavItem {
  final String label;
  final IconData icon;
  final Widget Function() builder;

  const _NavItem({
    required this.label,
    required this.icon,
    required this.builder,
  });
}

class _ResponsiveShellState extends State<ResponsiveShell> {
  int _selectedIndex = 0;

  List<_NavItem> _buildNavItems() {
    final items = <_NavItem>[
      _NavItem(
        label: 'Visão Geral',
        icon: Icons.space_dashboard_outlined,
        builder: () => DashboardScreen(
          session: widget.session,
          onNavigate: (i) => setState(() => _selectedIndex = i),
        ),
      ),
      _NavItem(
        label: 'Clientes & GPS',
        icon: Icons.people_alt_outlined,
        builder: () => CustomersScreen(session: widget.session),
      ),
      _NavItem(
        label: 'Planos & RADIUS',
        icon: Icons.speed_outlined,
        builder: () => PlansScreen(session: widget.session),
      ),
      _NavItem(
        label: 'Contratos',
        icon: Icons.assignment_outlined,
        builder: () => ContractsScreen(session: widget.session),
      ),
      _NavItem(
        label: 'Financeiro',
        icon: Icons.payments_outlined,
        builder: () => BillingScreen(session: widget.session),
      ),
      _NavItem(
        label: 'Rede & Sessões',
        icon: Icons.router_outlined,
        builder: () => NetworkScreen(session: widget.session),
      ),
    ];

    if (widget.session.isAdmin) {
      items.add(
        _NavItem(
          label: 'Segurança',
          icon: Icons.admin_panel_settings_outlined,
          builder: () => AdminScreen(session: widget.session),
        ),
      );
    }
    return items;
  }

  @override
  Widget build(BuildContext context) {
    final items = _buildNavItems();
    final safeIndex = _selectedIndex >= items.length ? 0 : _selectedIndex;
    final user = widget.session.user;

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;

        if (isWide) {
          return Scaffold(
            body: Row(
              children: [
                Container(
                  width: 240,
                  decoration: const BoxDecoration(
                    color: Colors.white,
                    border: Border(right: BorderSide(color: Color(0xFFE2E8F0))),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Padding(
                        padding: const EdgeInsets.all(20),
                        child: Row(
                          children: [
                            Icon(
                              Icons.router_outlined,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                            const SizedBox(width: 10),
                            const Text(
                              'erpISP',
                              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                      const Divider(height: 1),
                      Expanded(
                        child: ListView.builder(
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
                          itemCount: items.length,
                          itemBuilder: (_, idx) {
                            final item = items[idx];
                            final selected = idx == safeIndex;
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 4),
                              child: ListTile(
                                dense: true,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                selected: selected,
                                selectedTileColor:
                                    Theme.of(context).colorScheme.primary.withValues(alpha: 0.1),
                                leading: Icon(item.icon, size: 20),
                                title: Text(
                                  item.label,
                                  style: TextStyle(
                                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                                  ),
                                ),
                                onTap: () => setState(() => _selectedIndex = idx),
                              ),
                            );
                          },
                        ),
                      ),
                      const Divider(height: 1),
                      Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    user?.fullName ?? '',
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                      fontSize: 13,
                                    ),
                                  ),
                                ),
                                ErpTheme.statusChip(
                                  user?.role ?? '',
                                  const Color(0xFF1D4ED8),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            SizedBox(
                              width: double.infinity,
                              child: OutlinedButton.icon(
                                onPressed: widget.session.logout,
                                icon: const Icon(Icons.logout, size: 16),
                                label: const Text('Sair'),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: items[safeIndex].builder()),
              ],
            ),
          );
        }

        // Layout compacto para Mobile / Telas menores
        return Scaffold(
          appBar: AppBar(
            title: Text('erpISP — ${items[safeIndex].label}'),
            actions: [
              IconButton(
                tooltip: 'Sair',
                onPressed: widget.session.logout,
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
          drawer: Drawer(
            child: SafeArea(
              child: ListView(
                children: [
                  UserAccountsDrawerHeader(
                    accountName: Text(user?.fullName ?? ''),
                    accountEmail: Text('${user?.email ?? ''} (${user?.role ?? ''})'),
                  ),
                  for (var i = 0; i < items.length; i++)
                    ListTile(
                      leading: Icon(items[i].icon),
                      title: Text(items[i].label),
                      selected: i == safeIndex,
                      onTap: () {
                        setState(() => _selectedIndex = i);
                        Navigator.pop(context);
                      },
                    ),
                ],
              ),
            ),
          ),
          body: items[safeIndex].builder(),
        );
      },
    );
  }
}
