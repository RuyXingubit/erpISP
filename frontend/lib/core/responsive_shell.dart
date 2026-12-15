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

  Future<void> _openChangePasswordDialog() async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _ChangePasswordDialog(session: widget.session),
    );
    if (changed == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Senha alterada.')),
      );
    }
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
                Material(
                  color: ErpTheme.sidebarBackground(context),
                  child: Container(
                    width: 224,
                    decoration: BoxDecoration(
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
                                    style: OutlinedButton.styleFrom(
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                    ),
                                    icon: const Icon(Icons.logout, size: 16),
                                    label: const Text('Sair'),
                                  ),
                                ),
                                const SizedBox(width: 6),
                                IconButton.outlined(
                                  tooltip: 'Alterar senha',
                                  onPressed: _openChangePasswordDialog,
                                  iconSize: 18,
                                  style: IconButton.styleFrom(
                                    side: BorderSide(
                                      color: Theme.of(context).colorScheme.outline,
                                    ),
                                    fixedSize: const Size(38, 36),
                                    minimumSize: const Size(38, 36),
                                    padding: EdgeInsets.zero,
                                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  icon: const Icon(Icons.lock_outline),
                                ),
                                const SizedBox(width: 6),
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
              IconButton(
                tooltip: 'Alterar senha',
                onPressed: _openChangePasswordDialog,
                icon: const Icon(Icons.lock_outline),
              ),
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

class _ChangePasswordDialog extends StatefulWidget {
  final SessionStore session;

  const _ChangePasswordDialog({required this.session});

  @override
  State<_ChangePasswordDialog> createState() => _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends State<_ChangePasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _currentCtrl = TextEditingController();
  final _newCtrl = TextEditingController();
  final _confirmCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _currentCtrl.dispose();
    _newCtrl.dispose();
    _confirmCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.session.changePassword(_currentCtrl.text, _newCtrl.text);
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Alterar Senha'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null) ...[
                  ErpTheme.errorBanner(_error!),
                  const SizedBox(height: 12),
                ],
                TextFormField(
                  controller: _currentCtrl,
                  decoration: const InputDecoration(labelText: 'Senha atual'),
                  obscureText: true,
                  validator: (v) =>
                      (v == null || v.isEmpty) ? 'Informe a senha atual' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _newCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nova senha (mín. 8 caracteres)',
                  ),
                  obscureText: true,
                  validator: (v) =>
                      (v == null || v.length < 8) ? 'Mínimo de 8 caracteres' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _confirmCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Confirmar nova senha',
                  ),
                  obscureText: true,
                  onFieldSubmitted: (_) => _saving ? null : _submit(),
                  validator: (v) {
                    if (v == null || v.isEmpty) {
                      return 'Confirme a nova senha';
                    }
                    if (v != _newCtrl.text) {
                      return 'As senhas não coincidem';
                    }
                    return null;
                  },
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Salvar'),
        ),
      ],
    );
  }
}
