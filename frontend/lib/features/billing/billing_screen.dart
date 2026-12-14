import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';

class BillingScreen extends StatefulWidget {
  final SessionStore session;

  const BillingScreen({super.key, required this.session});

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  bool _loading = true;
  String? _error;
  String? _statusFilter;
  List<Map<String, dynamic>> _invoices = const [];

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
      final res = await widget.session.api.get(
        '/api/billing/invoices',
        query: {'status': _statusFilter},
      ) as List;
      if (!mounted) return;
      setState(() {
        _invoices = res.cast<Map<String, dynamic>>();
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

  Color _invoiceColor(String status) {
    return switch (status) {
      'PAID' => const Color(0xFF059669),
      'OVERDUE' => const Color(0xFFDC2626),
      'PENDING' => const Color(0xFFD97706),
      _ => const Color(0xFF64748B),
    };
  }

  Future<void> _showMonthlyBatchDialog() async {
    final now = DateTime.now();
    final ym = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    final monthCtrl = TextEditingController(text: ym);

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gerar Lote Mensal de Faturas'),
        content: TextField(
          controller: monthCtrl,
          decoration: const InputDecoration(
            labelText: 'Competência (YYYY-MM)',
            helperText: 'Operação idempotente: contratos já faturados no mês são ignorados.',
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              try {
                final summary = await widget.session.api.post(
                  '/api/billing/generate-monthly',
                  body: {'referenceMonth': monthCtrl.text.trim()},
                ) as Map<String, dynamic>;
                if (ctx.mounted) {
                  Navigator.pop(ctx, true);
                }
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(
                        'Lote ${summary['referenceMonth']}: ${summary['generatedCount']} gerada(s), ${summary['skippedCount']} já existente(s).',
                      ),
                    ),
                  );
                }
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text('Gerar Mensalidades'),
          ),
        ],
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _showSingleInvoiceDialog() async {
    final contractsRes = await widget.session.api.get('/api/contracts') as List;
    final contracts = contractsRes
        .cast<Map<String, dynamic>>()
        .where((c) => c['status'] == 'ACTIVE' || c['status'] == 'BLOCKED')
        .toList();
    if (!mounted) return;
    if (contracts.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Nenhum contrato ativo/bloqueado disponível.')),
      );
      return;
    }

    String selectedContractId = contracts.first['id'].toString();
    final dueCtrl = TextEditingController(
      text: DateTime.now().add(const Duration(days: 5)).toIso8601String().substring(0, 10),
    );
    final amountCtrl = TextEditingController(
      text: contracts.first['monthlyPrice']?.toString() ?? '',
    );

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Emitir Fatura Avulsa'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: selectedContractId,
                  decoration: const InputDecoration(labelText: 'Contrato'),
                  items: contracts
                      .map(
                        (c) => DropdownMenuItem(
                          value: c['id'].toString(),
                          child: Text('${c['customerName']} (${c['planName']})'),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    final found = contracts.firstWhere((c) => c['id'].toString() == v);
                    setModalState(() {
                      selectedContractId = v!;
                      amountCtrl.text = found['monthlyPrice']?.toString() ?? '';
                    });
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: dueCtrl,
                  decoration: const InputDecoration(labelText: 'Data de Vencimento (YYYY-MM-DD)'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: amountCtrl,
                  decoration: const InputDecoration(labelText: 'Valor (R\$)'),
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
                    '/api/billing/invoices',
                    body: {
                      'contractId': selectedContractId,
                      'dueDate': dueCtrl.text.trim(),
                      'customAmount': double.tryParse(amountCtrl.text.trim().replaceAll(',', '.')),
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
              child: const Text('Emitir Fatura'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _showSettleDialog(Map<String, dynamic> inv) async {
    String method = 'PIX';
    final noteCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text('Registrar Baixa — ${inv['customerName']}'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Meio de Recebimento'),
                  items: const [
                    DropdownMenuItem(value: 'PIX', child: Text('Pix')),
                    DropdownMenuItem(value: 'BOLETO', child: Text('Boleto')),
                    DropdownMenuItem(value: 'MANUAL', child: Text('Dinheiro / Caixa Local')),
                  ],
                  onChanged: (v) => setModalState(() => method = v ?? 'PIX'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Comprovante / Observação (obrigatório p/ auditoria)',
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                if (noteCtrl.text.trim().isEmpty) return;
                try {
                  await widget.session.api.post(
                    '/api/billing/invoices/${inv['id']}/settle-manual',
                    body: {
                      'paymentMethod': method,
                      'note': noteCtrl.text.trim(),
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
              child: const Text('Confirmar Baixa e Liberar Acesso'),
            ),
          ],
        ),
      ),
    );
    if (ok == true) _load();
  }

  Future<void> _runOverdueCheck() async {
    try {
      final res = await widget.session.api.post('/api/billing/run-overdue-check')
          as Map<String, dynamic>;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Régua executada: ${res['newlyMarkedOverdue']} fatura(s) vencida(s), ${res['contractsBlocked']} contrato(s) movido(s) p/ grupo BLOQUEADO.',
          ),
        ),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Faturamento & Régua de Inadimplência',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Baixas liberam automaticamente o plano no FreeRADIUS; atrasos movem para o grupo BLOQUEADO.',
                    style: TextStyle(color: Color(0xFF64748B)),
                  ),
                ],
              ),
              if (widget.session.canManageBilling)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _runOverdueCheck,
                      icon: const Icon(Icons.gavel_outlined, size: 18),
                      label: const Text('Executar Régua de Bloqueio'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _showSingleInvoiceDialog,
                      icon: const Icon(Icons.receipt_long_outlined, size: 18),
                      label: const Text('Fatura Avulsa'),
                    ),
                    FilledButton.icon(
                      onPressed: _showMonthlyBatchDialog,
                      icon: const Icon(Icons.calendar_month_outlined, size: 18),
                      label: const Text('Gerar Lote Mensal'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              ChoiceChip(
                label: const Text('Todas'),
                selected: _statusFilter == null,
                onSelected: (_) {
                  setState(() => _statusFilter = null);
                  _load();
                },
              ),
              for (final st in ['PENDING', 'OVERDUE', 'PAID', 'CANCELED'])
                ChoiceChip(
                  label: Text(st),
                  selected: _statusFilter == st,
                  onSelected: (_) {
                    setState(() => _statusFilter = st);
                    _load();
                  },
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text('Erro: $_error'))
                    : _invoices.isEmpty
                        ? const Center(child: Text('Nenhuma fatura encontrada para este filtro.'))
                        : ListView.separated(
                            itemCount: _invoices.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final inv = _invoices[index];
                              final status = inv['status']?.toString() ?? 'PENDING';
                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Row(
                                    children: [
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                ErpTheme.statusChip(status, _invoiceColor(status)),
                                                const SizedBox(width: 10),
                                                Text(
                                                  inv['customerName']?.toString() ?? '',
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.bold,
                                                    fontSize: 15,
                                                  ),
                                                ),
                                                const SizedBox(width: 8),
                                                Text(
                                                  '(${inv['planName']})',
                                                  style: const TextStyle(color: Color(0xFF64748B)),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              'Vencimento: ${inv['dueDate']}${inv['manualSettlementNote'] != null ? ' • Obs: ${inv['manualSettlementNote']}' : ''}',
                                              style: const TextStyle(
                                                fontSize: 13,
                                                color: Color(0xFF475569),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          Text(
                                            'R\$ ${inv['amount']}',
                                            style: const TextStyle(
                                              fontSize: 16,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                          if (widget.session.canManageBilling &&
                                              (status == 'PENDING' || status == 'OVERDUE'))
                                            TextButton.icon(
                                              onPressed: () => _showSettleDialog(inv),
                                              icon: const Icon(Icons.check_circle_outline, size: 16),
                                              label: const Text('Dar Baixa'),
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
