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
          title: const Text('Novo Operador do ERP (RBAC)'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Nome Completo'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: emailCtrl,
                  decoration: const InputDecoration(labelText: 'E-mail'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  decoration: const InputDecoration(labelText: 'Senha (mínimo 8 caracteres)'),
                  obscureText: true,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: role,
                  decoration: const InputDecoration(labelText: 'Papel de Permissão'),
                  items: const [
                    DropdownMenuItem(value: 'SUPORTE', child: Text('SUPORTE (Atendimento & Rede)')),
                    DropdownMenuItem(value: 'FINANCEIRO', child: Text('FINANCEIRO (Cobrança & Contratos)')),
                    DropdownMenuItem(value: 'ADMIN', child: Text('ADMIN (Acesso Completo)')),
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
              child: const Text('Criar Operador'),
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
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Segurança, Operadores & Trilha de Auditoria',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Controle de acesso por papel (RBAC) e histórico imutável de ações críticas.',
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
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _showCreateUserDialog,
                icon: const Icon(Icons.person_add_outlined, size: 18),
                label: const Text('Novo Operador'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            tabs: [
              Tab(text: 'Operadores (${_users.length})'),
              Tab(text: 'Audit Logs (${_logs.length})'),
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
                              leading: const Icon(Icons.badge_outlined),
                              title: Text(
                                '${u['fullName']} (${u['email']})',
                                style: const TextStyle(fontWeight: FontWeight.bold),
                              ),
                              subtitle: Text('Papel: ${u['role']}'),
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
                                '${l['entityType']} (${l['entityId']}) — por ${l['actorEmail']} [${l['ipAddress']}]',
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
