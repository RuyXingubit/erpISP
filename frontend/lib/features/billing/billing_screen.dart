import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/unsaved_changes_controller.dart';

enum _BillingViewMode { list, monthlyBatch, singleInvoice, settle }

class BillingScreen extends StatefulWidget {
  final SessionStore session;
  final UnsavedChangesController guard;

  const BillingScreen({
    super.key,
    required this.session,
    required this.guard,
  });

  @override
  State<BillingScreen> createState() => _BillingScreenState();
}

class _BillingScreenState extends State<BillingScreen> {
  bool _loading = true;
  String? _error;
  String? _statusFilter;
  List<Map<String, dynamic>> _invoices = const [];

  _BillingViewMode _mode = _BillingViewMode.list;
  bool _saving = false;
  String? _formError;
  String _initialSnapshot = '';

  // Lote Mensal
  final _monthFormKey = GlobalKey<FormState>();
  final _monthCtrl = TextEditingController();

  // Nova Fatura Avulsa
  List<Map<String, dynamic>> _contracts = const [];
  String? _selectedContractId;
  final _dueCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();

  // Baixa Manual
  Map<String, dynamic>? _settlingInvoice;
  String _paymentMethod = 'PIX';
  final _settleFormKey = GlobalKey<FormState>();
  final _noteCtrl = TextEditingController();

  static const _filters = [
    (code: null, label: 'Todas'),
    (code: 'PENDING', label: 'Abertas'),
    (code: 'OVERDUE', label: 'Vencidas'),
    (code: 'PAID', label: 'Pagas'),
    (code: 'CANCELED', label: 'Canceladas'),
  ];

  List<TextEditingController> get _controllers => [
        _monthCtrl,
        _dueCtrl,
        _amountCtrl,
        _noteCtrl,
      ];

  @override
  void initState() {
    super.initState();
    for (final c in _controllers) {
      c.addListener(_syncGuard);
    }
    _load();
  }

  @override
  void dispose() {
    widget.guard.clear();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _snapshot() {
    return switch (_mode) {
      _BillingViewMode.list => '',
      _BillingViewMode.monthlyBatch => _monthCtrl.text.trim(),
      _BillingViewMode.singleInvoice => [
          _selectedContractId ?? '',
          _dueCtrl.text.trim(),
          _amountCtrl.text.trim(),
        ].join('|'),
      _BillingViewMode.settle => [_paymentMethod, _noteCtrl.text.trim()].join('|'),
    };
  }

  void _syncGuard() {
    if (!mounted || _mode == _BillingViewMode.list) return;
    widget.guard.update(
      isDirty: _snapshot() != _initialSnapshot,
      onSave: _saveActiveForm,
      onDiscard: _closeToListDirect,
    );
  }

  void _closeToListDirect() {
    _mode = _BillingViewMode.list;
    _formError = null;
    _saving = false;
    widget.guard.clear();
    if (mounted) setState(() {});
  }

  Future<void> _requestCloseForm() async {
    final allowed = await widget.guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    _closeToListDirect();
  }

  Future<bool> _saveActiveForm() {
    return switch (_mode) {
      _BillingViewMode.monthlyBatch => _saveMonthlyBatch(),
      _BillingViewMode.singleInvoice => _saveSingleInvoice(),
      _BillingViewMode.settle => _saveSettle(),
      _BillingViewMode.list => Future.value(true),
    };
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

  void _openMonthlyBatch() {
    final now = DateTime.now();
    _monthCtrl.text = '${now.year}-${now.month.toString().padLeft(2, '0')}';
    _formError = null;
    _mode = _BillingViewMode.monthlyBatch;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveMonthlyBatch() async {
    if (!(_monthFormKey.currentState?.validate() ?? false)) return false;
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final res = await widget.session.api.post(
        '/api/billing/generate-monthly',
        body: {'referenceMonth': _monthCtrl.text.trim()},
      ) as Map<String, dynamic>;
      _closeToListDirect();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${res['generatedCount']} fatura(s) gerada(s), ${res['skippedCount']} ignorada(s).',
            ),
          ),
        );
      }
      await _load();
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _formError = e.toString();
        });
      }
      return false;
    }
  }

  Future<void> _openSingleInvoice() async {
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

    _contracts = contracts;
    _selectedContractId = contracts.first['id'].toString();
    _dueCtrl.text =
        DateTime.now().add(const Duration(days: 5)).toIso8601String().substring(0, 10);
    _amountCtrl.text = contracts.first['monthlyPrice']?.toString() ?? '';
    _formError = null;
    _mode = _BillingViewMode.singleInvoice;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveSingleInvoice() async {
    if (_selectedContractId == null || _dueCtrl.text.trim().isEmpty) {
      setState(() => _formError = 'Informe o contrato e o vencimento.');
      return false;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/billing/invoices',
        body: {
          'contractId': _selectedContractId,
          'dueDate': _dueCtrl.text.trim(),
          'customAmount': double.tryParse(_amountCtrl.text.trim().replaceAll(',', '.')),
        },
      );
      _closeToListDirect();
      await _load();
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _formError = e.toString();
        });
      }
      return false;
    }
  }

  void _openSettle(Map<String, dynamic> inv) {
    _settlingInvoice = inv;
    _paymentMethod = 'PIX';
    _noteCtrl.clear();
    _formError = null;
    _mode = _BillingViewMode.settle;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveSettle() async {
    if (!(_settleFormKey.currentState?.validate() ?? false)) return false;
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/billing/invoices/${_settlingInvoice!['id']}/settle-manual',
        body: {
          'paymentMethod': _paymentMethod,
          'note': _noteCtrl.text.trim(),
        },
      );
      _closeToListDirect();
      await _load();
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _formError = e.toString();
        });
      }
      return false;
    }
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

  @override
  Widget build(BuildContext context) {
    return switch (_mode) {
      _BillingViewMode.monthlyBatch => _buildMonthlyBatchForm(),
      _BillingViewMode.singleInvoice => _buildSingleInvoiceForm(),
      _BillingViewMode.settle => _buildSettleForm(),
      _BillingViewMode.list => _buildListView(),
    };
  }

  Widget _buildListView() {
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
                      onPressed: _openSingleInvoice,
                      child: const Text('Nova Fatura'),
                    ),
                    FilledButton.icon(
                      onPressed: _openMonthlyBatch,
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
                                          onPressed: () => _openSettle(inv),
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

  Widget _buildMonthlyBatchForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: _requestCloseForm,
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Voltar',
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'Gerar Mensalidades',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _monthFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          Text(_formError!, style: const TextStyle(color: Colors.red)),
                          const SizedBox(height: 12),
                        ],
                        TextFormField(
                          controller: _monthCtrl,
                          decoration: const InputDecoration(labelText: 'Competência (AAAA-MM)'),
                          validator: (v) =>
                              (v == null || v.trim().length != 7) ? 'Use AAAA-MM' : null,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveMonthlyBatch(),
                              child: const Text('Gerar'),
                            ),
                            const SizedBox(width: 12),
                            TextButton(
                              onPressed: _requestCloseForm,
                              child: const Text('Cancelar'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSingleInvoiceForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: _requestCloseForm,
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Voltar',
                  ),
                  const SizedBox(width: 4),
                  const Text(
                    'Nova Fatura',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      if (_formError != null) ...[
                        Text(_formError!, style: const TextStyle(color: Colors.red)),
                        const SizedBox(height: 12),
                      ],
                      DropdownButtonFormField<String>(
                        initialValue: _selectedContractId,
                        decoration: const InputDecoration(labelText: 'Contrato'),
                        items: _contracts
                            .map(
                              (c) => DropdownMenuItem(
                                value: c['id'].toString(),
                                child: Text('${c['customerName']} (${c['planName']})'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          final found =
                              _contracts.firstWhere((c) => c['id'].toString() == v);
                          setState(() {
                            _selectedContractId = v;
                            _amountCtrl.text = found['monthlyPrice']?.toString() ?? '';
                          });
                          _syncGuard();
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _dueCtrl,
                        decoration: const InputDecoration(labelText: 'Vencimento (AAAA-MM-DD)'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _amountCtrl,
                        decoration: const InputDecoration(labelText: 'Valor (R\$)'),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          FilledButton(
                            onPressed: _saving ? null : () => _saveSingleInvoice(),
                            child: const Text('Salvar'),
                          ),
                          const SizedBox(width: 12),
                          TextButton(
                            onPressed: _requestCloseForm,
                            child: const Text('Cancelar'),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSettleForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: _requestCloseForm,
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Voltar',
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      'Baixar Fatura — ${_settlingInvoice?['customerName'] ?? ''}',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _settleFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          Text(_formError!, style: const TextStyle(color: Colors.red)),
                          const SizedBox(height: 12),
                        ],
                        DropdownButtonFormField<String>(
                          initialValue: _paymentMethod,
                          decoration: const InputDecoration(labelText: 'Forma de Pagamento'),
                          items: const [
                            DropdownMenuItem(value: 'PIX', child: Text('Pix')),
                            DropdownMenuItem(value: 'BOLETO', child: Text('Boleto')),
                            DropdownMenuItem(value: 'MANUAL', child: Text('Manual')),
                          ],
                          onChanged: (v) {
                            setState(() => _paymentMethod = v ?? 'PIX');
                            _syncGuard();
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _noteCtrl,
                          decoration:
                              const InputDecoration(labelText: 'Observação / Comprovante'),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveSettle(),
                              child: const Text('Confirmar'),
                            ),
                            const SizedBox(width: 12),
                            TextButton(
                              onPressed: _requestCloseForm,
                              child: const Text('Cancelar'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
