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

  static const _filters = [
    (code: null, label: 'Todas'),
    (code: 'PENDING', label: 'Abertas'),
    (code: 'OVERDUE', label: 'Vencidas'),
    (code: 'PAID', label: 'Pagas'),
    (code: 'CANCELED', label: 'Canceladas'),
  ];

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

  String _statusLabel(String status) {
    return switch (status) {
      'PAID' => 'Paga',
      'OVERDUE' => 'Vencida',
      'PENDING' => 'Aberta',
      'CANCELED' => 'Cancelada',
      _ => status,
    };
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

    final summary = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Gerar Mensalidades'),
        content: TextField(
          controller: monthCtrl,
          decoration: const InputDecoration(labelText: 'Competência (AAAA-MM)'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              try {
                final res = await widget.session.api.post(
                  '/api/billing/generate-monthly',
                  body: {'referenceMonth': monthCtrl.text.trim()},
                ) as Map<String, dynamic>;
                if (ctx.mounted) Navigator.pop(ctx, res);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text('Gerar'),
          ),
        ],
      ),
    );
    if (summary != null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${summary['generatedCount']} fatura(s) gerada(s), ${summary['skippedCount']} ignorada(s).',
            ),
          ),
        );
      }
      _load();
    }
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
        const SnackBar(content: Text('Nenhum contrato disponível.')),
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
          title: const Text('Nova Fatura'),
          content: SizedBox(
            width: 440,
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
                  decoration: const InputDecoration(labelText: 'Vencimento (AAAA-MM-DD)'),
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
              child: const Text('Salvar'),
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
          title: Text('Baixar Fatura — ${inv['customerName']}'),
          content: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(labelText: 'Forma de Pagamento'),
                  items: const [
                    DropdownMenuItem(value: 'PIX', child: Text('Pix')),
                    DropdownMenuItem(value: 'BOLETO', child: Text('Boleto')),
                    DropdownMenuItem(value: 'MANUAL', child: Text('Manual')),
                  ],
                  onChanged: (v) => setModalState(() => method = v ?? 'PIX'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteCtrl,
                  decoration: const InputDecoration(labelText: 'Observação / Comprovante'),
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
              child: const Text('Confirmar'),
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
            '${res['newlyMarkedOverdue']} fatura(s) vencida(s), ${res['contractsBlocked']} contrato(s) bloqueado(s).',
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
              const Text(
                'Financeiro',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              if (widget.session.canManageBilling)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton(
                      onPressed: _runOverdueCheck,
                      child: const Text('Verificar Atrasos'),
                    ),
                    OutlinedButton(
                      onPressed: _showSingleInvoiceDialog,
                      child: const Text('Nova Fatura'),
                    ),
                    FilledButton.icon(
                      onPressed: _showMonthlyBatchDialog,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Gerar Mensalidades'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            children: [
              for (final f in _filters)
                ChoiceChip(
                  label: Text(f.label),
                  selected: _statusFilter == f.code,
                  onSelected: (_) {
                    setState(() => _statusFilter = f.code);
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
                        ? const Center(child: Text('Nenhuma fatura encontrada.'))
                        : ListView.separated(
                            itemCount: _invoices.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final inv = _invoices[index];
                              final status = inv['status']?.toString() ?? 'PENDING';
                              return Card(
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 6,
                                  ),
                                  title: Row(
                                    children: [
                                      ErpTheme.statusChip(
                                        _statusLabel(status),
                                        _invoiceColor(status),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: Text(
                                          '${inv['customerName']} • ${inv['planName']}',
                                          style: const TextStyle(fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      Text(
                                        'R\$ ${inv['amount']}',
                                        style: const TextStyle(fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      'Vencimento: ${inv['dueDate']}'
                                      '${inv['manualSettlementNote'] != null ? ' • ${inv['manualSettlementNote']}' : ''}',
                                    ),
                                  ),
                                  trailing: (widget.session.canManageBilling &&
                                          (status == 'PENDING' || status == 'OVERDUE'))
                                      ? TextButton(
                                          onPressed: () => _showSettleDialog(inv),
                                          child: const Text('Dar Baixa'),
                                        )
                                      : null,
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
