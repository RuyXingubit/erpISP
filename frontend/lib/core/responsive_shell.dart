import 'package:flutter/material.dart';
import '../features/billing/billing_screen.dart';
import '../features/contracts/contracts_screen.dart';
import '../features/customers/customers_screen.dart';
import '../features/dashboard/dashboard_screen.dart';
import '../features/network/network_screen.dart';
import '../features/plans/plans_screen.dart';
import '../features/settings/settings_screen.dart';
import '../features/support/support_screen.dart';
import 'branding_store.dart';
import 'session_store.dart';
import 'theme.dart';
import 'theme_store.dart';
import 'unsaved_changes_controller.dart';

class ResponsiveShell extends StatefulWidget {
  final SessionStore session;

  const ResponsiveShell({super.key, required this.session});

  @override
  State<ResponsiveShell> createState() => _ResponsiveShellState();
}

class _NavItem {
  final String label;
  final IconData icon;
  final Widget Function(Key key) builder;

  const _NavItem({
    required this.label,
    required this.icon,
    required this.builder,
  });
}

class _ResponsiveShellState extends State<ResponsiveShell> {
  final UnsavedChangesController _guard = UnsavedChangesController();
  int _selectedIndex = 0;
  int _navigationEpoch = 0;

  @override
  void dispose() {
    _guard.clear();
    _guard.dispose();
    super.dispose();
  }

  Future<void> _navigateTo(int targetIndex, {bool closeDrawer = false}) async {
    if (closeDrawer && Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
    }
    final allowed = await _guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    setState(() {
      _selectedIndex = targetIndex;
      _navigationEpoch++;
    });
  }

  Future<void> _handleLogout() async {
    final allowed = await _guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    widget.session.logout();
  }

  List<_NavItem> _buildNavItems() {
    final items = <_NavItem>[
      _NavItem(
        label: 'Início',
        icon: Icons.grid_view_outlined,
        builder: (key) => DashboardScreen(
          key: key,
          session: widget.session,
          onNavigate: (i) => _navigateTo(i),
        ),
      ),
      _NavItem(
        label: 'Clientes',
        icon: Icons.people_outline,
        builder: (key) => CustomersScreen(
          key: key,
          session: widget.session,
          guard: _guard,
        ),
      ),
      _NavItem(
        label: 'Planos',
        icon: Icons.speed_outlined,
        builder: (key) => PlansScreen(
          key: key,
          session: widget.session,
          guard: _guard,
        ),
      ),
      _NavItem(
        label: 'Contratos',
        icon: Icons.description_outlined,
        builder: (key) => ContractsScreen(
          key: key,
          session: widget.session,
          guard: _guard,
        ),
      ),
      _NavItem(
        label: 'Financeiro',
        icon: Icons.payments_outlined,
        builder: (key) => BillingScreen(
          key: key,
          session: widget.session,
          guard: _guard,
        ),
      ),
      _NavItem(
        label: 'Rede',
        icon: Icons.router_outlined,
        builder: (key) => NetworkScreen(
          key: key,
          session: widget.session,
          guard: _guard,
        ),
      ),
      _NavItem(
        label: 'Atendimentos',
        icon: Icons.support_agent_outlined,
        builder: (key) => SupportScreen(
          key: key,
          session: widget.session,
          guard: _guard,
        ),
      ),
    ];

    if (widget.session.isAdmin) {
      items.add(
        _NavItem(
          label: 'Configurações',
          icon: Icons.settings_outlined,
          builder: (key) => SettingsScreen(
            key: key,
            session: widget.session,
            guard: _guard,
          ),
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
    final pageKey = ValueKey('page_${safeIndex}_$_navigationEpoch');

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 900;

        if (isWide) {
          return Scaffold(
            body: Row(
              children: [
                Container(
                  width: 224,
                  decoration: BoxDecoration(
                    color: ErpTheme.sidebarBackground(context),
                    border: Border(
                      right: BorderSide(color: ErpTheme.borderColor(context)),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Material(
                        color: Colors.transparent,
                        child: Tooltip(
                          message: 'Ir para o Início',
                          child: InkWell(
                            onTap: () => _navigateTo(0),
                            child: Container(
                              width: double.infinity,
                              constraints: const BoxConstraints(minHeight: 68),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                                vertical: 14,
                              ),
                              alignment: Alignment.center,
                              child: ProviderBrandWidget(
                                branding: widget.session.branding,
                                maxLogoHeight: 36,
                                maxLogoWidth: 192,
                                fontSize: 20,
                              ),
                            ),
                          ),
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
                                    Theme.of(context).colorScheme.primary.withValues(
                                          alpha: ErpTheme.isDark(context) ? 0.18 : 0.10,
                                        ),
                                leading: Icon(item.icon, size: 20),
                                title: Text(
                                  item.label,
                                  style: TextStyle(
                                    fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                                  ),
                                ),
                                onTap: () => _navigateTo(idx),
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
                            Row(
                              children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: _handleLogout,
                                    icon: const Icon(Icons.logout, size: 16),
                                    label: const Text('Sair'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                ThemeModeButton(
                                  themeStore: widget.session.theme,
                                  outlined: true,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: items[safeIndex].builder(pageKey)),
              ],
            ),
          );
        }

        return Scaffold(
          appBar: AppBar(
            centerTitle: true,
            bottom: PreferredSize(
              preferredSize: const Size.fromHeight(1),
              child: Divider(height: 1, color: ErpTheme.borderColor(context)),
            ),
            title: InkWell(
              onTap: () => _navigateTo(0),
              borderRadius: BorderRadius.circular(8),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
                child: ProviderBrandWidget(
                  branding: widget.session.branding,
                  maxLogoHeight: 28,
                  maxLogoWidth: 180,
                  fontSize: 18,
                ),
              ),
            ),
            actions: [
              ThemeModeButton(themeStore: widget.session.theme),
              IconButton(
                tooltip: 'Sair',
                onPressed: _handleLogout,
                icon: const Icon(Icons.logout),
              ),
            ],
          ),
          drawer: Drawer(
            child: SafeArea(
              child: ListView(
                children: [
                  DrawerHeader(
                    margin: EdgeInsets.zero,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        InkWell(
                          onTap: () => _navigateTo(0, closeDrawer: true),
                          borderRadius: BorderRadius.circular(8),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 8),
                            child: Center(
                              child: ProviderBrandWidget(
                                branding: widget.session.branding,
                                maxLogoHeight: 36,
                                maxLogoWidth: 220,
                                fontSize: 20,
                              ),
                            ),
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              user?.fullName ?? '',
                              style: const TextStyle(fontWeight: FontWeight.bold),
                            ),
                            Text(
                              user?.email ?? '',
                              style: TextStyle(
                                fontSize: 12,
                                color: ErpTheme.mutedText(context),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  for (var i = 0; i < items.length; i++)
                    ListTile(
                      leading: Icon(items[i].icon),
                      title: Text(items[i].label),
                      selected: i == safeIndex,
                      onTap: () => _navigateTo(i, closeDrawer: true),
                    ),
                ],
              ),
            ),
          ),
          body: items[safeIndex].builder(pageKey),
        );
      },
    );
  }
}
