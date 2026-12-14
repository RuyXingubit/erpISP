import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';

class AdminScreen extends StatefulWidget {
  final SessionStore session;

  const AdminScreen({super.key, required this.session});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabCtrl;
  bool _loading = true;
  List<Map<String, dynamic>> _users = const [];
  List<Map<String, dynamic>> _logs = const [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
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
      final results = await Future.wait([
        widget.session.api.get('/api/users'),
        widget.session.api.get('/api/audit-logs'),
      ]);
      if (!mounted) return;
      setState(() {
        _users = (results[0] as List).cast<Map<String, dynamic>>();
        _logs = (results[1] as List).cast<Map<String, dynamic>>();
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _showCreateUserDialog() async {
    final nameCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final passCtrl = TextEditingController();
    String role = 'SUPORTE';

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Novo Usuário'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nome'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: 'E-mail'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  decoration: const InputDecoration(labelText: 'Senha'),
                  obscureText: true,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Perfil'),
                  items: const [
                    DropdownMenuItem(value: 'SUPORTE', child: Text('Suporte')),
                    DropdownMenuItem(value: 'FINANCEIRO', child: Text('Financeiro')),
                    DropdownMenuItem(value: 'ADMIN', child: Text('Administrador')),
                  ],
                  onChanged: (v) => setModalState(() => role = v ?? 'SUPORTE'),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                try {
                  await widget.session.api.post(
                    '/api/users',
                    body: {
                      'fullName': nameCtrl.text.trim(),
                      'email': emailCtrl.text.trim(),
                      'password': passCtrl.text,
                      'role': role,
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
      ),
    );
    if (ok == true) _load();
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
                child: Text(
                  'Usuários',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _load,
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Atualizar'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _showCreateUserDialog,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Novo Usuário'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            tabs: [
              Tab(text: 'Usuários (${_users.length})'),
              const Tab(text: 'Auditoria'),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(
                    controller: _tabCtrl,
                    children: [
                      ListView.separated(
                        itemCount: _users.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final u = _users[idx];
                          final active = u['active'] == true;
                          return Card(
                            child: ListTile(
                              title: Text(
                                '${u['fullName']} (${u['email']})',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text(u['role']?.toString() ?? ''),
                              trailing: Switch(
                                value: active,
                                onChanged: u['id'].toString() == widget.session.user?.id
                                    ? null
                                    : (val) async {
                                        await widget.session.api.patch(
                                          '/api/users/${u['id']}/status',
                                          body: {'active': val},
                                        );
                                        _load();
                                      },
                              ),
                            ),
                          );
                        },
                      ),
                      ListView.separated(
                        itemCount: _logs.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final l = _logs[idx];
                          return Card(
                            child: ListTile(
                              dense: true,
                              leading: ErpTheme.statusChip(
                                l['action']?.toString() ?? '',
                                const Color(0xFF1D4ED8),
                              ),
                              title: Text(
                                '${l['entityType']} (${l['entityId']}) • ${l['actorEmail']}',
                                style: const TextStyle(fontWeight: FontWeight.w600),
                              ),
                              subtitle: Text(
                                '${l['createdAt']} • ${l['detailsJson'] ?? ''}',
                                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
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
