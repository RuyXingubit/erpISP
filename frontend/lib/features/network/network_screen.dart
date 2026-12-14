import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';

class NetworkScreen extends StatefulWidget {
  final SessionStore session;

  const NetworkScreen({super.key, required this.session});

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkScreenState extends State<NetworkScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = true;
  List<Map<String, dynamic>> _sessions = const [];
  List<Map<String, dynamic>> _nasList = const [];
  List<Map<String, dynamic>> _postAuth = const [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final api = widget.session.api;
      final sessionsRes = await api.get('/api/network/sessions') as List;
      final postAuthRes = await api.get('/api/network/post-auth') as List;
      List<Map<String, dynamic>> nasRes = const [];
      if (widget.session.canManageNetwork) {
        final rawNas = await api.get('/api/network/nas') as List;
        nasRes = rawNas.cast<Map<String, dynamic>>();
      }
      if (!mounted) return;
      setState(() {
        _sessions = sessionsRes.cast<Map<String, dynamic>>();
        _postAuth = postAuthRes.cast<Map<String, dynamic>>();
        _nasList = nasRes;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _disconnectUser(String username) async {
    try {
      final res = await widget.session.api.post(
        '/api/network/sessions/disconnect',
        body: {'username': username},
      ) as Map<String, dynamic>;
      if (!mounted) return;
      final details = (res['details'] as List?)?.join(' | ') ?? '';
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Disconnect enviado p/ $username: $details')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _showCreateNasDialog() async {
    final nameCtrl = TextEditingController();
    final ipCtrl = TextEditingController();
    final secretCtrl = TextEditingController();
    final portCtrl = TextEditingController(text: '3799');
    final typeCtrl = TextEditingController(text: 'other');
    final descCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Cadastrar Concentrador BNG / NAS'),
        content: SizedBox(
          width: 460,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nome Curto (ex: BNG-Centro-01)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ipCtrl,
                  decoration: const InputDecoration(labelText: 'IP de Gerência (VPN / VLAN)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: secretCtrl,
                  decoration: const InputDecoration(labelText: 'RADIUS Shared Secret'),
                  obscureText: true,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: portCtrl,
                        decoration: const InputDecoration(labelText: 'Porta CoA/Disconnect UDP'),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: typeCtrl,
                        decoration: const InputDecoration(labelText: 'Tipo (other, mikrotik...)'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Descrição'),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              try {
                await widget.session.api.post(
                  '/api/network/nas',
                  body: {
                    'name': nameCtrl.text.trim(),
                    'ipAddress': ipCtrl.text.trim(),
                    'secret': secretCtrl.text.trim(),
                    'coaPort': int.tryParse(portCtrl.text.trim()) ?? 3799,
                    'nasType': typeCtrl.text.trim(),
                    'description': descCtrl.text.trim(),
                  },
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text('Salvar NAS'),
          ),
        ],
      ),
    );
    if (ok == true) _load();
  }

  String _formatBytes(dynamic octetsRaw) {
    final bytes = num.tryParse(octetsRaw?.toString() ?? '0') ?? 0;
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(2)} GB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Rede FreeRADIUS (PPPoE / IPoE & Concentradores)',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Monitoramento de sessões ativas (radacct), concentradores dinâmicos e envio de Disconnect UDP.',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Atualizar'),
              ),
              if (widget.session.isAdmin) ...[
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: _showCreateNasDialog,
                  icon: const Icon(Icons.dns_outlined, size: 18),
                  label: const Text('Novo NAS'),
                ),
              ],
            ],
          ),
          const SizedBox(height: 16),
          TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            tabs: [
              Tab(text: 'Sessões Online (${_sessions.length})'),
              Tab(text: 'Concentradores NAS (${_nasList.length})'),
              Tab(text: 'Log radpostauth (${_postAuth.length})'),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabCtrl,
                    children: [
                      _sessions.isEmpty
                          ? const Center(child: Text('Nenhuma sessão aberta no radacct no momento.'))
                          : ListView.separated(
                              itemCount: _sessions.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final s = _sessions[idx];
                                return Card(
                                  child: ListTile(
                                    leading: const Icon(
                                      Icons.wifi_tethering,
                                      color: Color(0xFF059669),
                                    ),
                                    title: Text(
                                      '${s['username']} • IP: ${s['framedIpAddress'] ?? 'N/D'}',
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                    subtitle: Text(
                                      'MAC/Caller: ${s['callingStationId'] ?? '-'} • NAS: ${s['nasIpAddress']} • ↓ ${_formatBytes(s['outputOctets'])} / ↑ ${_formatBytes(s['inputOctets'])}',
                                    ),
                                    trailing: widget.session.canManageNetwork
                                        ? OutlinedButton.icon(
                                            onPressed: () =>
                                                _disconnectUser(s['username'].toString()),
                                            icon: const Icon(Icons.power_off_outlined, size: 16),
                                            label: const Text('Derrubar'),
                                          )
                                        : null,
                                  ),
                                );
                              },
                            ),
                      _nasList.isEmpty
                          ? const Center(
                              child: Text('Nenhum concentrador NAS cadastrado ainda.'),
                            )
                          : ListView.separated(
                              itemCount: _nasList.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final n = _nasList[idx];
                                return Card(
                                  child: ListTile(
                                    leading: const Icon(Icons.router_outlined),
                                    title: Text(
                                      '${n['name']} (${n['ipAddress']})',
                                      style: const TextStyle(fontWeight: FontWeight.bold),
                                    ),
                                    subtitle: Text(
                                      'CoA UDP: ${n['coaPort']} • Tipo: ${n['nasType']} • ${n['description'] ?? ''}',
                                    ),
                                    trailing: ErpTheme.statusChip(
                                      n['active'] == true ? 'ATIVO' : 'INATIVO',
                                      n['active'] == true
                                          ? const Color(0xFF059669)
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                );
                              },
                            ),
                      _postAuth.isEmpty
                          ? const Center(
                              child: Text('Nenhuma tentativa de autenticação registrada em radpostauth.'),
                            )
                          : ListView.separated(
                              itemCount: _postAuth.length,
                              separatorBuilder: (_, _) => const SizedBox(height: 8),
                              itemBuilder: (_, idx) {
                                final p = _postAuth[idx];
                                final accept =
                                    p['reply']?.toString().contains('Accept') == true;
                                return Card(
                                  child: ListTile(
                                    leading: Icon(
                                      accept ? Icons.check_circle : Icons.cancel,
                                      color: accept
                                          ? const Color(0xFF059669)
                                          : const Color(0xFFDC2626),
                                    ),
                                    title: Text('${p['username']} — ${p['reply']}'),
                                    subtitle: Text(
                                      'MAC/Caller: ${p['callingStationId'] ?? '-'} • ${p['authDate']}',
                                    ),
                                  ),
                                );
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
