import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/unsaved_changes_controller.dart';

enum _BillingViewMode {
  list,
  singleInvoice,
  settle,
  cancelInvoice,
  discountDecision,
}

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
  int _activeTab = 0; // 0: Faturas, 1: Descontos
  bool _loading = true;
  String? _error;
  String? _statusFilter;
  final _searchCtrl = TextEditingController();
  String? _emittingInvoiceId;
  List<Map<String, dynamic>> _invoices = const [];
  List<Map<String, dynamic>> _discounts = const [];
  List<Map<String, dynamic>> _pendingDiscountRequests = const [];

  _BillingViewMode _mode = _BillingViewMode.list;
  bool _saving = false;
  String? _formError;
  String _initialSnapshot = '';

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

  // Cancelamento de Fatura
  Map<String, dynamic>? _cancelingInvoice;
  final _cancelFormKey = GlobalKey<FormState>();
  final _cancelReasonCtrl = TextEditingController();

  // Decisão de Desconto (Financeiro)
  Map<String, dynamic>? _decidingDiscountRequest;
  final _discountFormKey = GlobalKey<FormState>();
  bool _discountApproved = true;
  String _discountType = 'PERCENTAGE';
  final _discountValueCtrl = TextEditingController();
  final _discountNotesCtrl = TextEditingController();

  static const _filters = [
    (code: null, label: 'Todas'),
    (code: 'PENDING', label: 'Abertas'),
    (code: 'OVERDUE', label: 'Vencidas'),
    (code: 'PAID', label: 'Pagas'),
    (code: 'CANCELED', label: 'Canceladas'),
  ];

  List<TextEditingController> get _controllers => [
        _dueCtrl,
        _amountCtrl,
        _noteCtrl,
        _cancelReasonCtrl,
        _discountValueCtrl,
        _discountNotesCtrl,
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
    _searchCtrl.dispose();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _snapshot() {
    return switch (_mode) {
      _BillingViewMode.list => '',
      _BillingViewMode.singleInvoice => [
          _selectedContractId ?? '',
          _dueCtrl.text.trim(),
          _amountCtrl.text.trim(),
        ].join('|'),
      _BillingViewMode.settle => [_paymentMethod, _noteCtrl.text.trim()].join('|'),
      _BillingViewMode.cancelInvoice => _cancelReasonCtrl.text.trim(),
      _BillingViewMode.discountDecision => [
          _discountApproved.toString(),
          _discountType,
          _discountValueCtrl.text.trim(),
          _discountNotesCtrl.text.trim(),
        ].join('|'),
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
    _cancelingInvoice = null;
    _decidingDiscountRequest = null;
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

  Future<void> _switchTab(int nextTab) async {
    if (nextTab == _activeTab && _mode == _BillingViewMode.list) return;
    final allowed = await widget.guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    _closeToListDirect();
    setState(() => _activeTab = nextTab);
  }

  Future<bool> _saveActiveForm() {
    return switch (_mode) {
      _BillingViewMode.singleInvoice => _saveSingleInvoice(),
      _BillingViewMode.settle => _saveSettle(),
      _BillingViewMode.cancelInvoice => _saveCancelInvoice(),
      _BillingViewMode.discountDecision => _saveDiscountDecision(),
      _BillingViewMode.list => Future.value(true),
    };
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = widget.session.api;
      final invoicesFuture = api.get(
        '/api/billing/invoices',
        query: {'status': _statusFilter},
      );
      final discountsFuture = api.get('/api/billing/discounts').catchError((_) => <dynamic>[]);
      final pendingDiscountFuture = widget.session.canManageBilling
          ? api
              .get(
                '/api/support/requests',
                query: {
                  'requestType': 'DISCOUNT',
                  'stageStatus': 'PENDING_FINANCIAL',
                },
              )
              .catchError((_) => <dynamic>[])
          : Future.value(<dynamic>[]);

      final results = await Future.wait([
        invoicesFuture,
        discountsFuture,
        pendingDiscountFuture,
      ]);
      if (!mounted) return;
      setState(() {
        _invoices = (results[0] as List).cast<Map<String, dynamic>>();
        _discounts = (results[1] as List).cast<Map<String, dynamic>>();
        _pendingDiscountRequests = (results[2] as List).cast<Map<String, dynamic>>();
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

  void _openCancelInvoice(Map<String, dynamic> inv) {
    _cancelingInvoice = inv;
    _cancelReasonCtrl.clear();
    _formError = null;
    _mode = _BillingViewMode.cancelInvoice;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveCancelInvoice() async {
    if (!(_cancelFormKey.currentState?.validate() ?? false) ||
        _cancelingInvoice == null) {
      return false;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/billing/invoices/${_cancelingInvoice!['id']}/cancel',
        body: {'reason': _cancelReasonCtrl.text.trim()},
      );
      _closeToListDirect();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Fatura cancelada.')),
        );
      }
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

  Future<void> _emitCharge(Map<String, dynamic> inv) async {
    final id = inv['id'].toString();
    setState(() => _emittingInvoiceId = id);
    try {
      await widget.session.api.post(
        '/api/billing/invoices/$id/emit-charge',
        body: {},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Cobrança PIX emitida.')),
      );
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    } finally {
      if (mounted) {
        setState(() => _emittingInvoiceId = null);
      }
    }
  }

  void _openPixQrDialog(Map<String, dynamic> inv) {
    final rawImg = inv['pixQrCodeImage']?.toString() ?? '';
    final pixPayload = inv['pixPayload']?.toString() ?? '';
    final cleanBase64 = rawImg
        .replaceFirst(RegExp(r'^data:image/[^;]+;base64,'), '')
        .trim();
    Uint8List? imageBytes;
    if (cleanBase64.isNotEmpty) {
      try {
        imageBytes = base64Decode(cleanBase64);
      } catch (_) {
        imageBytes = null;
      }
    }

    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('QR Code PIX — ${inv['customerName'] ?? ''}'),
        content: SizedBox(
          width: 340,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (imageBytes != null)
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: ErpTheme.borderColor(ctx)),
                    ),
                    child: Image.memory(
                      imageBytes,
                      width: 220,
                      height: 220,
                      fit: BoxFit.contain,
                    ),
                  )
                else
                  ErpTheme.errorBanner('Imagem QR Code inválida.'),
                if (pixPayload.isNotEmpty) ...[
                  const SizedBox(height: 14),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Text(
                      'PIX Copia e Cola',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: ErpTheme.mutedText(ctx),
                      ),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(color: ErpTheme.borderColor(ctx)),
                    ),
                    child: SelectableText(
                      pixPayload,
                      style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          if (pixPayload.isNotEmpty)
            FilledButton.tonalIcon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: pixPayload));
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Código PIX copiado.')),
                );
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copiar PIX'),
            ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Fechar'),
          ),
        ],
      ),
    );
  }

  void _openDiscountDecision(Map<String, dynamic> req) {
    _decidingDiscountRequest = req;
    _discountApproved = true;
    _discountType = 'PERCENTAGE';
    _discountValueCtrl.clear();
    _discountNotesCtrl.clear();
    _formError = null;
    _mode = _BillingViewMode.discountDecision;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveDiscountDecision() async {
    if (!(_discountFormKey.currentState?.validate() ?? false) ||
        _decidingDiscountRequest == null) {
      return false;
    }
    num? value;
    if (_discountApproved) {
      value = num.tryParse(_discountValueCtrl.text.trim().replaceAll(',', '.'));
      if (value == null || value <= 0) {
        setState(() => _formError = 'Informe um desconto válido maior que zero.');
        return false;
      }
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/support/requests/${_decidingDiscountRequest!['id']}/financial-decision',
        body: {
          'approved': _discountApproved,
          if (_discountApproved) 'discountType': _discountType,
          if (_discountApproved) 'discountValue': value,
          if (_discountNotesCtrl.text.trim().isNotEmpty)
            'notes': _discountNotesCtrl.text.trim(),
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

  Future<void> _runLifecycleCycle() async {
    try {
      final res = await widget.session.api.post('/api/billing/run-lifecycle')
          as Map<String, dynamic>;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${res['overdueEventsPublished']} atraso(s), '
            '${res['cutoffEventsPublished']} corte(s), '
            '${res['nextInvoiceEventsPublished']} renovação(ões).',
          ),
        ),
      );
      await _load();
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

  String _discountStatusLabel(String status) {
    return switch (status) {
      'PENDING_APPLICATION' => 'Pendente',
      'APPLIED' => 'Aplicado',
      'CANCELED' => 'Cancelado',
      _ => status,
    };
  }

  Color _discountStatusColor(String status) {
    return switch (status) {
      'PENDING_APPLICATION' => const Color(0xFFD97706),
      'APPLIED' => const Color(0xFF059669),
      _ => const Color(0xFF64748B),
    };
  }

  @override
  Widget build(BuildContext context) {
    return switch (_mode) {
      _BillingViewMode.singleInvoice => _buildSingleInvoiceForm(),
      _BillingViewMode.settle => _buildSettleForm(),
      _BillingViewMode.cancelInvoice => _buildCancelInvoiceForm(),
      _BillingViewMode.discountDecision => _buildDiscountDecisionForm(),
      _BillingViewMode.list => _buildListView(),
    };
  }

  Widget _buildListView() {
    final pendingCount = _pendingDiscountRequests.length;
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
                    OutlinedButton.icon(
                      onPressed: _runLifecycleCycle,
                      icon: const Icon(Icons.sync, size: 18),
                      label: const Text('Executar Rotina'),
                    ),
                    FilledButton.icon(
                      onPressed: _openSingleInvoice,
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Nova Fatura'),
                    ),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 16),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                label: Text('Faturas (${_invoices.length})'),
                selected: _activeTab == 0,
                onSelected: (_) => _switchTab(0),
              ),
              ChoiceChip(
                label: Text(
                  pendingCount > 0 ? 'Descontos ($pendingCount pendente(s))' : 'Descontos',
                ),
                selected: _activeTab == 1,
                onSelected: (_) => _switchTab(1),
              ),
            ],
          ),
          if (_activeTab == 0) ...[
            const SizedBox(height: 12),
            TextField(
              controller: _searchCtrl,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Buscar por cliente, plano ou cobrança...',
                prefixIcon: const Icon(Icons.search, size: 18),
                suffixIcon: _searchCtrl.text.isNotEmpty
                    ? IconButton(
                        icon: const Icon(Icons.clear, size: 18),
                        onPressed: () {
                          _searchCtrl.clear();
                          setState(() {});
                        },
                      )
                    : null,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 8,
              runSpacing: 8,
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
          ],
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text('Erro: $_error'))
                    : _activeTab == 0
                        ? _buildInvoicesList()
                        : _buildDiscountsTab(),
          ),
        ],
      ),
    );
  }

  Widget _buildInvoicesList() {
    final query = _searchCtrl.text.trim().toLowerCase();
    final invoices = query.isEmpty
        ? _invoices
        : _invoices.where((inv) {
            final customer = inv['customerName']?.toString().toLowerCase() ?? '';
            final plan = inv['planName']?.toString().toLowerCase() ?? '';
            final chargeId = inv['externalChargeId']?.toString().toLowerCase() ?? '';
            final dueDate = inv['dueDate']?.toString().toLowerCase() ?? '';
            return customer.contains(query) ||
                plan.contains(query) ||
                chargeId.contains(query) ||
                dueDate.contains(query);
          }).toList();

    if (invoices.isEmpty) {
      return const Center(child: Text('Nenhuma fatura encontrada.'));
    }
    return ListView.separated(
      itemCount: invoices.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final inv = invoices[index];
        final status = inv['status']?.toString() ?? 'PENDING';
        final periodStart = inv['periodStart']?.toString();
        final periodEnd = inv['periodEnd']?.toString();
        final discountAmount = num.tryParse(inv['discountAmount']?.toString() ?? '0') ?? 0;
        final discountSummary = inv['discountSummary']?.toString();
        final externalGateway = inv['externalGateway']?.toString() ?? '';
        final hasExternalGateway =
            externalGateway.isNotEmpty && externalGateway != 'MANUAL';
        final externalChargeId = inv['externalChargeId']?.toString() ?? '';
        final pixPayload = inv['pixPayload']?.toString() ?? '';
        final pixQrCodeImage = inv['pixQrCodeImage']?.toString() ?? '';
        final paymentUrl = inv['paymentUrl']?.toString() ?? '';
        final isOpen = status == 'PENDING' || status == 'OVERDUE';
        final canEmitCharge = isOpen &&
            widget.session.canManageBilling &&
            externalChargeId.isEmpty;
        final canManageOpen = isOpen && widget.session.canManageBilling;

        final subtitleParts = <String>[
          'Vencimento: ${inv['dueDate']}',
          if (periodStart != null && periodEnd != null) 'Período: $periodStart a $periodEnd',
          if (discountAmount > 0)
            'Desconto: R\$ ${inv['discountAmount']}${discountSummary != null ? ' ($discountSummary)' : ''}',
          if (externalChargeId.isNotEmpty) 'Cobrança: $externalChargeId',
          if (inv['manualSettlementNote'] != null) inv['manualSettlementNote'].toString(),
        ];

        final actions = <Widget>[
          if (pixPayload.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: pixPayload));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Código PIX copiado.')),
                );
              },
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('Copiar PIX'),
            ),
          if (pixQrCodeImage.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () => _openPixQrDialog(inv),
              icon: const Icon(Icons.qr_code_2, size: 16),
              label: const Text('QR Code PIX'),
            ),
          if (paymentUrl.isNotEmpty)
            OutlinedButton.icon(
              onPressed: () async {
                final uri = Uri.tryParse(paymentUrl);
                if (uri == null) return;
                try {
                  await launchUrl(uri, mode: LaunchMode.externalApplication);
                } catch (e) {
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                  );
                }
              },
              icon: const Icon(Icons.receipt_long_outlined, size: 16),
              label: const Text('Boleto'),
            ),
          if (canEmitCharge)
            OutlinedButton.icon(
              onPressed: _emittingInvoiceId == inv['id'].toString()
                  ? null
                  : () => _emitCharge(inv),
              icon: const Icon(Icons.bolt_outlined, size: 16),
              label: const Text('Emitir PIX'),
            ),
          if (canManageOpen) ...[
            TextButton(
              onPressed: () => _openSettle(inv),
              child: const Text('Dar Baixa'),
            ),
            TextButton(
              onPressed: () => _openCancelInvoice(inv),
              child: Text(
                'Cancelar',
                style: TextStyle(
                  color: ErpTheme.accentForBrightness(
                    context,
                    const Color(0xFFDC2626),
                  ),
                ),
              ),
            ),
          ],
        ];

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ErpTheme.statusChip(
                            _statusLabel(status),
                            _invoiceColor(status),
                          ),
                          if (hasExternalGateway)
                            ErpTheme.statusChip(
                              externalGateway,
                              const Color(0xFF1D4ED8),
                            ),
                          Text(
                            '${inv['customerName']} • ${inv['planName']}',
                            style: const TextStyle(fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'R\$ ${inv['amount']}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(subtitleParts.join(' • ')),
                if (actions.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: actions,
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDiscountsTab() {
    if (_pendingDiscountRequests.isEmpty && _discounts.isEmpty) {
      return const Center(child: Text('Nenhum desconto pendente ou concedido.'));
    }
    return ListView(
      children: [
        if (_pendingDiscountRequests.isNotEmpty) ...[
          const Text(
            'Aguardando decisão financeira',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          for (final req in _pendingDiscountRequests)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                title: Text(
                  '${req['customerName']} • ${req['planName']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 4),
                    Text(req['requesterNotes']?.toString() ?? ''),
                    if (req['technicalOpinion'] != null)
                      Text('Parecer técnico: ${req['technicalOpinion']}'),
                    if (req['networkEventTitle'] != null)
                      Text('Evento: ${req['networkEventTitle']}'),
                  ],
                ),
                trailing: widget.session.canManageBilling
                    ? FilledButton.tonal(
                        onPressed: () => _openDiscountDecision(req),
                        child: const Text('Analisar'),
                      )
                    : null,
              ),
            ),
          const SizedBox(height: 16),
        ],
        const Text(
          'Histórico de descontos',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        if (_discounts.isEmpty)
          Text(
            'Nenhum desconto concedido até o momento.',
            style: TextStyle(color: ErpTheme.mutedText(context)),
          )
        else
          for (final d in _discounts)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                leading: ErpTheme.statusChip(
                  _discountStatusLabel(d['status']?.toString() ?? ''),
                  _discountStatusColor(d['status']?.toString() ?? ''),
                ),
                title: Text(
                  '${d['customerName']} • ${d['planName']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(d['reason']?.toString() ?? ''),
                trailing: Text(
                  d['discountType'] == 'PERCENTAGE'
                      ? '${d['discountValue']}%'
                      : 'R\$ ${d['discountValue']}',
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
              ),
            ),
      ],
    );
  }

  Widget _buildDiscountDecisionForm() {
    final req = _decidingDiscountRequest!;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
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
                      'Analisar Desconto — ${req['customerName'] ?? ''}',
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
                    key: _discountFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          ErpTheme.errorBanner(_formError!),
                          const SizedBox(height: 12),
                        ],
                        Text(req['requesterNotes']?.toString() ?? ''),
                        if (req['technicalOpinion'] != null) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Parecer técnico: ${req['technicalOpinion']}',
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                        ],
                        if (req['networkEventTitle'] != null) ...[
                          const SizedBox(height: 4),
                          Text('Evento: ${req['networkEventTitle']}'),
                        ],
                        const SizedBox(height: 12),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            _discountApproved ? 'Aprovar desconto' : 'Rejeitar desconto',
                          ),
                          value: _discountApproved,
                          onChanged: (v) {
                            setState(() => _discountApproved = v);
                            _syncGuard();
                          },
                        ),
                        if (_discountApproved) ...[
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            key: ValueKey('bill_disc_type_$_discountType'),
                            initialValue: _discountType,
                            decoration: const InputDecoration(labelText: 'Tipo de desconto'),
                            items: const [
                              DropdownMenuItem(value: 'PERCENTAGE', child: Text('Percentual (%)')),
                              DropdownMenuItem(value: 'FIXED_AMOUNT', child: Text('Valor fixo (R\$)')),
                            ],
                            onChanged: (v) {
                              setState(() => _discountType = v ?? 'PERCENTAGE');
                              _syncGuard();
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _discountValueCtrl,
                            decoration: InputDecoration(
                              labelText: _discountType == 'PERCENTAGE'
                                  ? 'Percentual (%)'
                                  : 'Valor (R\$)',
                            ),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _discountNotesCtrl,
                          decoration: const InputDecoration(labelText: 'Observações'),
                          maxLines: 3,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveDiscountDecision(),
                              child: Text(_discountApproved ? 'Aprovar' : 'Rejeitar'),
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
                        ErpTheme.errorBanner(_formError!),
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
                          ErpTheme.errorBanner(_formError!),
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

  Widget _buildCancelInvoiceForm() {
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
                      'Cancelar Fatura — ${_cancelingInvoice?['customerName'] ?? ''}',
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
                    key: _cancelFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          ErpTheme.errorBanner(_formError!),
                          const SizedBox(height: 12),
                        ],
                        Text(
                          '${_cancelingInvoice?['planName'] ?? ''} • R\$ ${_cancelingInvoice?['amount'] ?? ''} • Vencimento: ${_cancelingInvoice?['dueDate'] ?? ''}',
                          style: TextStyle(color: ErpTheme.mutedText(context)),
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _cancelReasonCtrl,
                          decoration: const InputDecoration(
                            labelText: 'Motivo do cancelamento',
                          ),
                          maxLines: 3,
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveCancelInvoice(),
                              child: const Text('Confirmar'),
                            ),
                            const SizedBox(width: 12),
                            TextButton(
                              onPressed: _requestCloseForm,
                              child: const Text('Voltar'),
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
