import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';

class NetworkScreen extends StatefulWidget {
  final SessionStore session;

  const NetworkScreen({super.key, required this.session});

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkScreenState extends State<NetworkScreen> {
  bool _loading = true;
  List<Map<String, dynamic>> _sessions = const [];
  List<Map<String, dynamic>> _nasList = const [];
  List<Map<String, dynamic>> _profiles = const [];
  List<Map<String, dynamic>> _postAuth = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final api = widget.session.api;
      final sessionsRes = await api.get('/api/network/sessions') as List;
      final postAuthRes = await api.get('/api/network/post-auth') as List;
      List<Map<String, dynamic>> nasRes = const [];
      List<Map<String, dynamic>> profilesRes = const [];

      if (widget.session.canManageNetwork) {
        final rawNas = await api.get('/api/network/nas') as List;
        nasRes = rawNas.cast<Map<String, dynamic>>();
      }
      if (widget.session.isAdmin) {
        final rawPlans = await api.get('/api/plans') as List;
        profilesRes = rawPlans.cast<Map<String, dynamic>>();
      }
      if (!mounted) return;
      setState(() {
        _sessions = sessionsRes.cast<Map<String, dynamic>>();
        _postAuth = postAuthRes.cast<Map<String, dynamic>>();
        _nasList = nasRes;
        _profiles = profilesRes;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _disconnectUser(String username) async {
    try {
      await widget.session.api.post(
        '/api/network/sessions/disconnect',
        body: {'username': username},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Comando de desconexão enviado para $username.')),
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
        title: const Text('Novo Concentrador'),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nome'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ipCtrl,
                  decoration: const InputDecoration(labelText: 'IP'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: secretCtrl,
                  decoration: const InputDecoration(labelText: 'Secret'),
                  obscureText: true,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: portCtrl,
                        decoration: const InputDecoration(labelText: 'Porta CoA'),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: typeCtrl,
                        decoration: const InputDecoration(labelText: 'Tipo'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descCtrl,
                  decoration: const InputDecoration(labelText: 'Observação'),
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
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _showProfileAttributesDialog(Map<String, dynamic> profile) async {
    final attrs = <Map<String, String>>[];
    if (profile['radiusAttributes'] is List) {
      for (final raw in (profile['radiusAttributes'] as List)) {
        final m = raw as Map<String, dynamic>;
        attrs.add({
          'attribute': m['attribute']?.toString() ?? '',
          'op': m['op']?.toString() ?? ':=',
          'value': m['value']?.toString() ?? '',
        });
      }
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Atributos — ${profile['code']}'),
          content: SizedBox(
            width: 540,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextButton.icon(
                    onPressed: () => setModalState(
                      () => attrs.add({'attribute': '', 'op': ':=', 'value': ''}),
                    ),
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Adicionar atributo'),
                  ),
                  const SizedBox(height: 8),
                  ...attrs.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              key: ValueKey('attr_$idx'),
                              initialValue: item['attribute'],
                              decoration: const InputDecoration(labelText: 'Atributo'),
                              onChanged: (v) => item['attribute'] = v,
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 72,
                            child: DropdownButtonFormField<String>(
                              initialValue: item['op'] ?? ':=',
                              decoration: const InputDecoration(labelText: 'Op'),
                              items: const [
                                DropdownMenuItem(value: ':=', child: Text(':=')),
                                DropdownMenuItem(value: '=', child: Text('=')),
                                DropdownMenuItem(value: '+=', child: Text('+=')),
                              ],
                              onChanged: (v) => setModalState(() => item['op'] = v ?? ':='),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              key: ValueKey('val_$idx'),
                              initialValue: item['value'],
                              decoration: const InputDecoration(labelText: 'Valor'),
                              onChanged: (v) => item['value'] = v,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () => setModalState(() => attrs.removeAt(idx)),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                try {
                  await widget.session.api.put(
                    '/api/plans/${profile['id']}/radius-attributes',
                    body: {'radiusAttributes': attrs},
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
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    if (saved == true) _load();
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
    final tabs = <Tab>[
      Tab(text: 'Conectados (${_sessions.length})'),
      Tab(text: 'Concentradores (${_nasList.length})'),
      if (widget.session.isAdmin) const Tab(text: 'Perfis'),
      const Tab(text: 'Autenticações'),
    ];

    return DefaultTabController(
      length: tabs.length,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'Rede',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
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
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Novo Concentrador'),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 16),
            TabBar(
              isScrollable: true,
              tabs: tabs,
            ),
            const SizedBox(height: 16),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : TabBarView(
                      children: [
                        _sessions.isEmpty
                            ? const Center(child: Text('Nenhum cliente conectado no momento.'))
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
                                        '${s['username']} • ${s['framedIpAddress'] ?? '-'}',
                                        style: const TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                      subtitle: Text(
                                        'MAC: ${s['callingStationId'] ?? '-'} • NAS: ${s['nasIpAddress']} • ↓ ${_formatBytes(s['outputOctets'])} / ↑ ${_formatBytes(s['inputOctets'])}',
                                      ),
                                      trailing: widget.session.canManageNetwork
                                          ? OutlinedButton(
                                              onPressed: () =>
                                                  _disconnectUser(s['username'].toString()),
                                              child: const Text('Desconectar'),
                                            )
                                          : null,
                                    ),
                                  );
                                },
                              ),
                        _nasList.isEmpty
                            ? const Center(child: Text('Nenhum concentrador cadastrado.'))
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
                                        'Porta CoA: ${n['coaPort']} • ${n['nasType']}',
                                      ),
                                      trailing: ErpTheme.statusChip(
                                        n['active'] == true ? 'Ativo' : 'Inativo',
                                        n['active'] == true
                                            ? const Color(0xFF059669)
                                            : const Color(0xFF64748B),
                                      ),
                                    ),
                                  );
                                },
                              ),
                        if (widget.session.isAdmin)
                          ListView.separated(
                            itemCount: _profiles.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (_, idx) {
                              final p = _profiles[idx];
                              final attrs = (p['radiusAttributes'] as List?)
                                      ?.cast<Map<String, dynamic>>() ??
                                  [];
                              final summary = attrs.isEmpty
                                  ? 'Sem atributos customizados'
                                  : attrs
                                      .map((a) => '${a['attribute']} ${a['op']} ${a['value']}')
                                      .join(', ');
                              return Card(
                                child: ListTile(
                                  title: Text(
                                    '${p['code']} — ${p['name']}',
                                    style: const TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  subtitle: Text(
                                    summary,
                                    style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                                  ),
                                  trailing: TextButton(
                                    onPressed: () => _showProfileAttributesDialog(p),
                                    child: const Text('Atributos'),
                                  ),
                                ),
                              );
                            },
                          ),
                        _postAuth.isEmpty
                            ? const Center(child: Text('Nenhum registro de autenticação.'))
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
                                        '${p['callingStationId'] ?? '-'} • ${p['authDate']}',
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
      ),
    );
  }
}
