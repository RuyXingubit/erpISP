import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';

class DashboardScreen extends StatefulWidget {
  final SessionStore session;
  final void Function(int tabIndex) onNavigate;

  const DashboardScreen({
    super.key,
    required this.session,
    required this.onNavigate,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  bool _loading = true;
  String? _error;
  Map<String, dynamic> _billingSummary = const {};
  int _customersCount = 0;
  int _activeContracts = 0;
  int _blockedContracts = 0;
  int _onlineSessions = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = widget.session.api;
      final results = await Future.wait([
        api.get('/api/billing/dashboard'),
        api.get('/api/customers'),
        api.get('/api/contracts'),
        api.get('/api/network/sessions'),
      ]);
      final contracts = (results[2] as List).cast<Map<String, dynamic>>();
      if (!mounted) return;
      setState(() {
        _billingSummary = results[0] as Map<String, dynamic>;
        _customersCount = (results[1] as List).length;
        _activeContracts = contracts.where((c) => c['status'] == 'ACTIVE').length;
        _blockedContracts = contracts.where((c) => c['status'] == 'BLOCKED').length;
        _onlineSessions = (results[3] as List).length;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Erro: $_error'),
            const SizedBox(height: 12),
            FilledButton(onPressed: _load, child: const Text('Tentar novamente')),
          ],
        ),
      );
    }

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Início',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Atualizar'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          LayoutBuilder(
            builder: (context, constraints) {
              final maxW = constraints.maxWidth;
              final int cols = maxW >= 860
                  ? 3
                  : maxW >= 540
                      ? 2
                      : 1;
              final cardWidth = (maxW - (16 * (cols - 1))) / cols;

              return Wrap(
                spacing: 16,
                runSpacing: 16,
                children: [
                  _MetricCard(
                    width: cardWidth,
                    title: 'Clientes',
                    value: '$_customersCount',
                    icon: Icons.people_outline,
                    color: const Color(0xFF1D4ED8),
                    onTap: () => widget.onNavigate(1),
                  ),
                  _MetricCard(
                    width: cardWidth,
                    title: 'Contratos Ativos',
                    value: '$_activeContracts',
                    subtitle: _blockedContracts > 0 ? '$_blockedContracts bloqueado(s)' : null,
                    icon: Icons.description_outlined,
                    color: const Color(0xFF059669),
                    onTap: () => widget.onNavigate(3),
                  ),
                  _MetricCard(
                    width: cardWidth,
                    title: 'Conectados',
                    value: '$_onlineSessions',
                    icon: Icons.wifi_tethering,
                    color: const Color(0xFF7C3AED),
                    onTap: () => widget.onNavigate(5),
                  ),
                  _MetricCard(
                    width: cardWidth,
                    title: 'Vencidas',
                    value: 'R\$ ${_formatMoney(_billingSummary['overdueAmount'])}',
                    subtitle: '${_billingSummary['overdueCount'] ?? 0} fatura(s)',
                    icon: Icons.warning_amber_rounded,
                    color: const Color(0xFFDC2626),
                    onTap: () => widget.onNavigate(4),
                  ),
                  _MetricCard(
                    width: cardWidth,
                    title: 'A Vencer',
                    value: 'R\$ ${_formatMoney(_billingSummary['pendingAmount'])}',
                    subtitle: '${_billingSummary['pendingCount'] ?? 0} fatura(s)',
                    icon: Icons.schedule,
                    color: const Color(0xFFD97706),
                    onTap: () => widget.onNavigate(4),
                  ),
                  _MetricCard(
                    width: cardWidth,
                    title: 'Recebido',
                    value: 'R\$ ${_formatMoney(_billingSummary['paidAmount'])}',
                    subtitle: '${_billingSummary['paidCount'] ?? 0} fatura(s)',
                    icon: Icons.payments_outlined,
                    color: const Color(0xFF0D9488),
                    onTap: () => widget.onNavigate(4),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  static String _formatMoney(dynamic raw) {
    if (raw == null) return '0,00';
    final numVal = num.tryParse(raw.toString()) ?? 0;
    return numVal.toStringAsFixed(2).replaceAll('.', ',');
  }
}

class _MetricCard extends StatelessWidget {
  final double width;
  final String title;
  final String value;
  final String? subtitle;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  const _MetricCard({
    required this.width,
    required this.title,
    required this.value,
    this.subtitle,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final accent = ErpTheme.accentForBrightness(context, color);
    final dark = ErpTheme.isDark(context);
    return SizedBox(
      width: width,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: dark ? 0.18 : 0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Icon(icon, color: accent, size: 20),
                    ),
                    const Spacer(),
                    Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: ErpTheme.mutedText(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  value,
                  style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 2),
                  Text(
                    subtitle!,
                    style: TextStyle(color: ErpTheme.mutedText(context), fontSize: 12),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
