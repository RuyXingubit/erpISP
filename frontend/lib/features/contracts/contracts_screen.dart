import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';

class ContractsScreen extends StatefulWidget {
  final SessionStore session;

  const ContractsScreen({super.key, required this.session});

  @override
  State<ContractsScreen> createState() => _ContractsScreenState();
}

class _ContractsScreenState extends State<ContractsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _contracts = const [];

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
      final res = await widget.session.api.get('/api/contracts') as List;
      if (!mounted) return;
      setState(() {
        _contracts = res.cast<Map<String, dynamic>>();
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

  Color _statusColor(String status) {
    return switch (status) {
      'ACTIVE' => const Color(0xFF059669),
      'BLOCKED' => const Color(0xFFDC2626),
      'DRAFT' => const Color(0xFFD97706),
      _ => const Color(0xFF64748B),
    };
  }

  Future<void> _showCreateContractDialog() async {
    final customersRes = await widget.session.api.get('/api/customers') as List;
    final plansRes = await widget.session.api.get('/api/plans') as List;
    final customers = customersRes.cast<Map<String, dynamic>>();
    final commercialPlans = plansRes
        .cast<Map<String, dynamic>>()
        .where((p) => p['blockProfile'] != true && p['active'] == true)
        .toList();

    if (!mounted) return;
    if (customers.isEmpty || commercialPlans.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cadastre ao menos 1 cliente (com endereço) e 1 plano comercial antes de criar contrato.'),
        ),
      );
      return;
    }

    Map<String, dynamic> selectedCustomer = customers.first;
    List<Map<String, dynamic>> addresses =
        (selectedCustomer['addresses'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    String? selectedAddressId = addresses.isNotEmpty ? addresses.first['id'].toString() : null;
    String selectedPlanId = commercialPlans.first['id'].toString();
    final billingDayCtrl = TextEditingController(text: '10');
    final blockDaysCtrl = TextEditingController(text: '5');
    bool activateNow = true;

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Novo Contrato de Assinante'),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedCustomer['id'].toString(),
                  decoration: const InputDecoration(labelText: 'Cliente'),
                  items: customers
                      .map(
                        (c) => DropdownMenuItem(
                          value: c['id'].toString(),
                          child: Text('${c['name']} (${c['document']})'),
                        ),
                      )
                      .toList(),
                  onChanged: (val) {
                    final found = customers.firstWhere((c) => c['id'].toString() == val);
                    final addrs =
                        (found['addresses'] as List?)?.cast<Map<String, dynamic>>() ?? [];
                    setModalState(() {
                      selectedCustomer = found;
                      addresses = addrs;
                      selectedAddressId =
                          addrs.isNotEmpty ? addrs.first['id'].toString() : null;
                    });
                  },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('addr_${selectedCustomer['id']}'),
                  initialValue: selectedAddressId,
                  decoration: const InputDecoration(labelText: 'Endereço de Instalação'),
                  items: addresses
                      .map(
                        (a) => DropdownMenuItem(
                          value: a['id'].toString(),
                          child: Text('${a['street']}, ${a['number']} - ${a['neighborhood']}'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setModalState(() => selectedAddressId = v),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: selectedPlanId,
                  decoration: const InputDecoration(labelText: 'Plano Comercial'),
                  items: commercialPlans
                      .map(
                        (p) => DropdownMenuItem(
                          value: p['id'].toString(),
                          child: Text('${p['name']} - R\$ ${p['monthlyPrice']}'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) => setModalState(() => selectedPlanId = v!),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: billingDayCtrl,
                        decoration: const InputDecoration(labelText: 'Dia Vencimento (1-28)'),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        controller: blockDaysCtrl,
                        decoration: const InputDecoration(labelText: 'Dias p/ Bloqueio'),
                        keyboardType: TextInputType.number,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ativar contrato imediatamente'),
                  value: activateNow,
                  onChanged: (v) => setModalState(() => activateNow = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: selectedAddressId == null
                  ? null
                  : () async {
                      try {
                        await widget.session.api.post(
                          '/api/contracts',
                          body: {
                            'customerId': selectedCustomer['id'],
                            'installationAddressId': selectedAddressId,
                            'planId': selectedPlanId,
                            'billingDay': int.tryParse(billingDayCtrl.text.trim()) ?? 10,
                            'daysToBlockAfterDue': int.tryParse(blockDaysCtrl.text.trim()) ?? 5,
                            'activateImmediately': activateNow,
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
              child: const Text('Criar Contrato'),
            ),
          ],
        ),
      ),
    );
    if (created == true) _load();
  }

  Future<void> _showCredentialDialog(Map<String, dynamic> contract) async {
    final contractId = contract['id'].toString();
    Map<String, dynamic>? existing;
    try {
      final res = await widget.session.api.get('/api/network/contracts/$contractId/credential');
      if (res is Map<String, dynamic>) existing = res;
    } catch (_) {}

    if (!mounted) return;
    String authMode = existing?['authMode']?.toString() ?? 'PPPOE';
    final userCtrl = TextEditingController(text: existing?['username']?.toString() ?? '');
    final passCtrl = TextEditingController();
    final ipCtrl = TextEditingController(text: existing?['staticIpv4']?.toString() ?? '');
    bool enabled = existing?['enabled'] != false;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Credencial RADIUS — ${contract['customerName']}'),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (existing?['effectiveRadiusGroup'] != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      'Grupo RADIUS efetivo atual: ${existing!['effectiveRadiusGroup']}',
                      style: const TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1D4ED8)),
                    ),
                  ),
                DropdownButtonFormField<String>(
                  initialValue: authMode,
                  decoration: const InputDecoration(labelText: 'Modo de Autenticação na Borda'),
                  items: const [
                    DropdownMenuItem(value: 'PPPOE', child: Text('PPPoE (Usuário + Senha)')),
                    DropdownMenuItem(value: 'IPOE', child: Text('IPoE (MAC Address / Option 82)')),
                  ],
                  onChanged: (v) => setModalState(() => authMode = v ?? 'PPPOE'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: userCtrl,
                  decoration: InputDecoration(
                    labelText: authMode == 'PPPOE'
                        ? 'Login PPPoE (ex: joao.fibra)'
                        : 'Identificador IPoE (MAC AA:BB:CC:DD:EE:FF ou Circuit-ID)',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: passCtrl,
                  decoration: InputDecoration(
                    labelText: authMode == 'PPPOE'
                        ? (existing != null
                            ? 'Nova Senha PPPoE (deixe vazio p/ manter atual)'
                            : 'Senha PPPoE')
                        : 'Senha fixa DHCP/IPoE do BNG (opcional; vazio = Auth-Type Accept)',
                  ),
                  obscureText: true,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: ipCtrl,
                  decoration: const InputDecoration(
                    labelText: 'IPv4 Fixo Framed-IP-Address (opcional)',
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Credencial habilitada no FreeRADIUS'),
                  value: enabled,
                  onChanged: (v) => setModalState(() => enabled = v),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Fechar')),
            FilledButton(
              onPressed: () async {
                try {
                  await widget.session.api.put(
                    '/api/network/contracts/$contractId/credential',
                    body: {
                      'authMode': authMode,
                      'username': userCtrl.text.trim(),
                      'password': passCtrl.text,
                      'staticIpv4': ipCtrl.text.trim(),
                      'enabled': enabled,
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
              child: const Text('Salvar no FreeRADIUS'),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Credencial sincronizada com o FreeRADIUS!')),
      );
    }
  }

  Future<void> _promptAuditedAction(String contractId, String actionPath, String title) async {
    final reasonCtrl = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: TextField(
          controller: reasonCtrl,
          decoration: const InputDecoration(
            labelText: 'Motivo (obrigatório para trilha de auditoria)',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Voltar')),
          FilledButton(
            onPressed: () async {
              if (reasonCtrl.text.trim().isEmpty) return;
              try {
                await widget.session.api.post(
                  '/api/contracts/$contractId/$actionPath',
                  body: {'reason': reasonCtrl.text.trim()},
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
            child: const Text('Confirmar'),
          ),
        ],
      ),
    );
    if (confirmed == true) _load();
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
                      'Contratos & Credenciais de Acesso',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Vínculo entre cliente, endereço de instalação, plano e login PPPoE/IPoE.',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              FilledButton.icon(
                onPressed: _showCreateContractDialog,
                icon: const Icon(Icons.note_add_outlined),
                label: const Text('Novo Contrato'),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text('Erro: $_error'))
                    : _contracts.isEmpty
                        ? const Center(child: Text('Nenhum contrato cadastrado.'))
                        : ListView.separated(
                            itemCount: _contracts.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final c = _contracts[index];
                              final status = c['status']?.toString() ?? 'DRAFT';
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          ErpTheme.statusChip(status, _statusColor(status)),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              '${c['customerName']} — ${c['planName']}',
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            'R\$ ${c['monthlyPrice']} (Venc. dia ${c['billingDay']})',
                                            style: const TextStyle(fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        'Instalação: ${c['installationAddressSummary']} • Bloqueio após ${c['daysToBlockAfterDue']} dia(s) de atraso',
                                        style: const TextStyle(
                                          color: Color(0xFF64748B),
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          if (widget.session.canManageNetwork)
                                            OutlinedButton.icon(
                                              onPressed: () => _showCredentialDialog(c),
                                              icon: const Icon(Icons.key_outlined, size: 16),
                                              label: const Text('Credencial PPPoE / IPoE'),
                                            ),
                                          if (status == 'DRAFT')
                                            FilledButton.tonal(
                                              onPressed: () async {
                                                await widget.session.api
                                                    .post('/api/contracts/${c['id']}/activate');
                                                _load();
                                              },
                                              child: const Text('Ativar'),
                                            ),
                                          if (widget.session.canManageBilling && status == 'ACTIVE')
                                            TextButton.icon(
                                              onPressed: () => _promptAuditedAction(
                                                c['id'].toString(),
                                                'block',
                                                'Bloquear Contrato no RADIUS',
                                              ),
                                              icon: const Icon(
                                                Icons.block,
                                                size: 16,
                                                color: Color(0xFFDC2626),
                                              ),
                                              label: const Text('Bloquear'),
                                            ),
                                          if (widget.session.canManageBilling &&
                                              status == 'BLOCKED')
                                            FilledButton.tonalIcon(
                                              onPressed: () => _promptAuditedAction(
                                                c['id'].toString(),
                                                'unblock',
                                                'Desbloquear Contrato Manualmente',
                                              ),
                                              icon: const Icon(Icons.lock_open, size: 16),
                                              label: const Text('Desbloquear'),
                                            ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}
