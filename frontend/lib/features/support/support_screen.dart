import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/unsaved_changes_controller.dart';

enum _SupportViewMode {
  list,
  newTicket,
  closeTicket,
  techReview,
  financialDecision,
  retentionDecision,
}

class _DraftTicketRequest {
  String requestType = 'DISCOUNT';
  String targetDepartment = 'TECNICO';
  String? assignedUserId;
  final TextEditingController requestedBillingDayCtrl = TextEditingController();
  final TextEditingController notesCtrl = TextEditingController();

  void dispose() {
    requestedBillingDayCtrl.dispose();
    notesCtrl.dispose();
  }

  String snapshot() => [
        requestType,
        targetDepartment,
        assignedUserId ?? '',
        requestedBillingDayCtrl.text.trim(),
        notesCtrl.text.trim(),
      ].join(':');
}

class SupportScreen extends StatefulWidget {
  final SessionStore session;
  final UnsavedChangesController guard;

  const SupportScreen({
    super.key,
    required this.session,
    required this.guard,
  });

  @override
  State<SupportScreen> createState() => _SupportScreenState();
}

class _SupportScreenState extends State<SupportScreen> {
  static const List<({String code, String label})> _departments = [
    (code: 'ATENDIMENTO', label: 'Atendimento'),
    (code: 'TECNICO', label: 'Técnico'),
    (code: 'FINANCEIRO', label: 'Financeiro'),
    (code: 'RETENCAO', label: 'Retenção'),
  ];

  static const List<({String code, String label})> _requestTypes = [
    (code: 'DISCOUNT', label: 'Solicitar Desconto'),
    (code: 'TECH_VISIT', label: 'Solicitar Visita Técnica'),
    (code: 'TECH_OPINION', label: 'Solicitar Parecer Técnico'),
    (code: 'FINANCIAL_REVIEW', label: 'Solicitar Análise Financeira'),
    (code: 'CANCELLATION', label: 'Solicitar Cancelamento'),
  ];

  int _activeTab = 0; // 0: Solicitações, 1: Atendimentos
  bool _loading = true;
  String? _error;

  bool _pendingOnly = true;
  String? _deptFilter;
  bool _onlyMine = false;
  String? _ticketStatusFilter;
  final _searchCtrl = TextEditingController();

  List<Map<String, dynamic>> _requests = const [];
  List<Map<String, dynamic>> _tickets = const [];
  List<Map<String, dynamic>> _contracts = const [];
  List<Map<String, dynamic>> _assignableUsers = const [];
  List<Map<String, dynamic>> _networkEvents = const [];

  _SupportViewMode _mode = _SupportViewMode.list;
  bool _saving = false;
  String? _formError;
  String _initialSnapshot = '';

  // Novo Atendimento / Encerrar Atendimento
  final _ticketFormKey = GlobalKey<FormState>();
  String? _selectedContractId;
  final _subjectCtrl = TextEditingController();
  final _customerReportCtrl = TextEditingController();
  final _resolutionNotesCtrl = TextEditingController();
  bool _closeImmediately = false;
  Map<String, dynamic>? _closingTicket;
  final List<_DraftTicketRequest> _draftRequests = [];

  // Parecer Técnico
  Map<String, dynamic>? _targetRequest;
  final _techFormKey = GlobalKey<FormState>();
  String? _selectedNetworkEventId;
  final _techOpinionCtrl = TextEditingController();

  // Decisão Financeira
  final _finFormKey = GlobalKey<FormState>();
  bool _finApproved = true;
  String _finDiscountType = 'PERCENTAGE';
  final _finDiscountValueCtrl = TextEditingController();
  final _finNewBillingDayCtrl = TextEditingController();
  final _finNotesCtrl = TextEditingController();

  // Retenção
  final _retFormKey = GlobalKey<FormState>();
  bool _retRetained = true;
  bool _retGrantDiscount = false;
  String _retDiscountType = 'PERCENTAGE';
  final _retDiscountValueCtrl = TextEditingController();
  final _retNotesCtrl = TextEditingController();

  List<TextEditingController> get _fixedControllers => [
        _subjectCtrl,
        _customerReportCtrl,
        _resolutionNotesCtrl,
        _techOpinionCtrl,
        _finDiscountValueCtrl,
        _finNewBillingDayCtrl,
        _finNotesCtrl,
        _retDiscountValueCtrl,
        _retNotesCtrl,
      ];

  @override
  void initState() {
    super.initState();
    for (final c in _fixedControllers) {
      c.addListener(_syncGuard);
    }
    _load();
  }

  @override
  void dispose() {
    widget.guard.clear();
    _searchCtrl.dispose();
    _clearDraftRequests();
    for (final c in _fixedControllers) {
      c.dispose();
    }
    super.dispose();
  }

  void _clearDraftRequests() {
    for (final item in _draftRequests) {
      item.dispose();
    }
    _draftRequests.clear();
  }

  String _snapshot() {
    return switch (_mode) {
      _SupportViewMode.list => '',
      _SupportViewMode.newTicket => [
          _selectedContractId ?? '',
          _subjectCtrl.text.trim(),
          _customerReportCtrl.text.trim(),
          _closeImmediately.toString(),
          _resolutionNotesCtrl.text.trim(),
          _draftRequests.map((d) => d.snapshot()).join(';'),
        ].join('|'),
      _SupportViewMode.closeTicket => [
          _resolutionNotesCtrl.text.trim(),
          _draftRequests.map((d) => d.snapshot()).join(';'),
        ].join('|'),
      _SupportViewMode.techReview => [
          _selectedNetworkEventId ?? '',
          _techOpinionCtrl.text.trim(),
        ].join('|'),
      _SupportViewMode.financialDecision => [
          _finApproved.toString(),
          _finDiscountType,
          _finDiscountValueCtrl.text.trim(),
          _finNewBillingDayCtrl.text.trim(),
          _finNotesCtrl.text.trim(),
        ].join('|'),
      _SupportViewMode.retentionDecision => [
          _retRetained.toString(),
          _retGrantDiscount.toString(),
          _retDiscountType,
          _retDiscountValueCtrl.text.trim(),
          _retNotesCtrl.text.trim(),
        ].join('|'),
    };
  }

  void _syncGuard() {
    if (!mounted || _mode == _SupportViewMode.list) return;
    widget.guard.update(
      isDirty: _snapshot() != _initialSnapshot,
      onSave: _saveActiveForm,
      onDiscard: _closeToListDirect,
    );
  }

  void _closeToListDirect() {
    _clearDraftRequests();
    _mode = _SupportViewMode.list;
    _targetRequest = null;
    _closingTicket = null;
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
    if (nextTab == _activeTab && _mode == _SupportViewMode.list) return;
    final allowed = await widget.guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    _closeToListDirect();
    setState(() => _activeTab = nextTab);
  }

  Future<bool> _saveActiveForm() {
    return switch (_mode) {
      _SupportViewMode.newTicket => _saveNewTicket(),
      _SupportViewMode.closeTicket => _saveCloseTicket(),
      _SupportViewMode.techReview => _saveTechReview(),
      _SupportViewMode.financialDecision => _saveFinancialDecision(),
      _SupportViewMode.retentionDecision => _saveRetentionDecision(),
      _SupportViewMode.list => Future.value(true),
    };
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final api = widget.session.api;
      final reqFuture = api.get(
        '/api/support/requests',
        query: {
          'pendingOnly': _pendingOnly.toString(),
          if (_deptFilter != null) 'department': _deptFilter,
        },
      );
      final ticketsFuture = api.get(
        '/api/support/tickets',
        query: {
          if (_ticketStatusFilter != null) 'status': _ticketStatusFilter,
        },
      );
      final usersFuture = api.get('/api/users/assignable').catchError((_) => <dynamic>[]);

      final results = await Future.wait([reqFuture, ticketsFuture, usersFuture]);
      if (!mounted) return;
      setState(() {
        _requests = (results[0] as List).cast<Map<String, dynamic>>();
        _tickets = (results[1] as List).cast<Map<String, dynamic>>();
        _assignableUsers = (results[2] as List).cast<Map<String, dynamic>>();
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

  String _defaultDeptForType(String type) {
    return switch (type) {
      'DISCOUNT' || 'TECH_VISIT' || 'TECH_OPINION' => 'TECNICO',
      'FINANCIAL_REVIEW' => 'FINANCEIRO',
      'CANCELLATION' => 'RETENCAO',
      _ => 'ATENDIMENTO',
    };
  }

  void _addDraftRequest() {
    final item = _DraftTicketRequest();
    item.requestedBillingDayCtrl.addListener(_syncGuard);
    item.notesCtrl.addListener(_syncGuard);
    setState(() => _draftRequests.add(item));
    _syncGuard();
  }

  void _removeDraftRequest(int index) {
    setState(() {
      final item = _draftRequests.removeAt(index);
      item.dispose();
    });
    _syncGuard();
  }

  Future<void> _openNewTicket() async {
    try {
      final contractsRes = await widget.session.api.get('/api/contracts') as List;
      final activeOrPending = contractsRes
          .cast<Map<String, dynamic>>()
          .where((c) => c['status'] != 'CANCELED')
          .toList();
      if (!mounted) return;
      if (activeOrPending.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Cadastre um contrato ativo ou pendente primeiro.')),
        );
        return;
      }
      _clearDraftRequests();
      _contracts = activeOrPending;
      _selectedContractId = activeOrPending.first['id'].toString();
      _subjectCtrl.clear();
      _customerReportCtrl.clear();
      _resolutionNotesCtrl.clear();
      _closeImmediately = false;
      _formError = null;
      _mode = _SupportViewMode.newTicket;
      _initialSnapshot = _snapshot();
      widget.guard.clear();
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    }
  }

  List<Map<String, dynamic>>? _buildRequestsPayload() {
    final list = <Map<String, dynamic>>[];
    for (final d in _draftRequests) {
      if (d.notesCtrl.text.trim().isEmpty) {
        setState(() => _formError = 'Informe os detalhes de cada solicitação adicionada.');
        return null;
      }
      int? requestedDay;
      if (d.requestType == 'FINANCIAL_REVIEW' &&
          d.requestedBillingDayCtrl.text.trim().isNotEmpty) {
        requestedDay = int.tryParse(d.requestedBillingDayCtrl.text.trim());
        if (requestedDay == null || requestedDay < 1 || requestedDay > 28) {
          setState(() => _formError = 'Novo vencimento solicitado deve estar entre 1 e 28.');
          return null;
        }
      }
      list.add({
        'requestType': d.requestType,
        'targetDepartment': d.requestType == 'DISCOUNT' ? 'TECNICO' : d.targetDepartment,
        if (d.assignedUserId != null) 'assignedUserId': d.assignedUserId,
        if (requestedDay != null) 'requestedBillingDay': requestedDay,
        'requesterNotes': d.notesCtrl.text.trim(),
      });
    }
    return list;
  }

  Future<bool> _saveNewTicket() async {
    if (!(_ticketFormKey.currentState?.validate() ?? false) || _selectedContractId == null) {
      return false;
    }
    final requestsPayload = _buildRequestsPayload();
    if (requestsPayload == null) return false;

    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/support/tickets',
        body: {
          'contractId': _selectedContractId,
          'subject': _subjectCtrl.text.trim(),
          'customerReport': _customerReportCtrl.text.trim(),
          if (_resolutionNotesCtrl.text.trim().isNotEmpty)
            'resolutionNotes': _resolutionNotesCtrl.text.trim(),
          'closeImmediately': _closeImmediately,
          'requests': requestsPayload,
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

  void _openCloseTicket(Map<String, dynamic> ticket) {
    _clearDraftRequests();
    _closingTicket = ticket;
    _resolutionNotesCtrl.clear();
    _formError = null;
    _mode = _SupportViewMode.closeTicket;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveCloseTicket() async {
    if (_closingTicket == null) return false;
    final requestsPayload = _buildRequestsPayload();
    if (requestsPayload == null) return false;

    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/support/tickets/${_closingTicket!['id']}/close',
        body: {
          if (_resolutionNotesCtrl.text.trim().isNotEmpty)
            'resolutionNotes': _resolutionNotesCtrl.text.trim(),
          'requests': requestsPayload,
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

  Future<void> _claimRequest(Map<String, dynamic> req) async {
    try {
      await widget.session.api.post('/api/support/requests/${req['id']}/claim', body: {});
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    }
  }

  Future<void> _openReassignDialog(Map<String, dynamic> req) async {
    String dept = req['targetDepartment']?.toString() ?? 'TECNICO';
    String? assignedId = req['assignedUserId']?.toString();
    bool saving = false;
    String? dialogError;

    final updated = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('Redirecionar Solicitação'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (dialogError != null) ...[
                  ErpTheme.errorBanner(dialogError!),
                  const SizedBox(height: 12),
                ],
                DropdownButtonFormField<String>(
                  key: ValueKey('reassign_dept_$dept'),
                  initialValue: dept,
                  decoration: const InputDecoration(labelText: 'Setor de destino'),
                  items: _departments
                      .map((d) => DropdownMenuItem(value: d.code, child: Text(d.label)))
                      .toList(),
                  onChanged: saving
                      ? null
                      : (v) {
                          setDialogState(() => dept = v ?? dept);
                        },
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  key: ValueKey('reassign_user_$assignedId'),
                  initialValue: assignedId,
                  decoration: const InputDecoration(labelText: 'Operador (opcional)'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Fila do setor'),
                    ),
                    ..._assignableUsers.map(
                      (u) => DropdownMenuItem<String?>(
                        value: u['id'].toString(),
                        child: Text(u['fullName']?.toString() ?? u['email'].toString()),
                      ),
                    ),
                  ],
                  onChanged: saving
                      ? null
                      : (v) {
                          setDialogState(() => assignedId = v);
                        },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      setDialogState(() => saving = true);
                      try {
                        await widget.session.api.post(
                          '/api/support/requests/${req['id']}/reassign',
                          body: {
                            'targetDepartment': dept,
                            'assignedUserId': assignedId,
                          },
                        );
                        if (ctx.mounted) Navigator.of(ctx).pop(true);
                      } catch (e) {
                        setDialogState(() {
                          saving = false;
                          dialogError = e.toString();
                        });
                      }
                    },
              child: const Text('Salvar'),
            ),
          ],
        ),
      ),
    );
    if (updated == true) {
      await _load();
    }
  }

  Future<void> _openTechReview(Map<String, dynamic> req) async {
    try {
      final eventsRes = await widget.session.api.get('/api/network/events') as List;
      if (!mounted) return;
      _networkEvents = eventsRes.cast<Map<String, dynamic>>();
    } catch (_) {
      _networkEvents = const [];
    }
    if (!mounted) return;
    _targetRequest = req;
    _selectedNetworkEventId = req['networkEventId']?.toString();
    _techOpinionCtrl.text = req['technicalOpinion']?.toString() ?? '';
    _formError = null;
    _mode = _SupportViewMode.techReview;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveTechReview() async {
    if (!(_techFormKey.currentState?.validate() ?? false) || _targetRequest == null) {
      return false;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/support/requests/${_targetRequest!['id']}/technical-review',
        body: {
          if (_selectedNetworkEventId != null) 'networkEventId': _selectedNetworkEventId,
          'technicalOpinion': _techOpinionCtrl.text.trim(),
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

  void _openFinancialDecision(Map<String, dynamic> req) {
    _targetRequest = req;
    _finApproved = true;
    _finDiscountType = 'PERCENTAGE';
    _finDiscountValueCtrl.clear();
    _finNewBillingDayCtrl.text = req['requestedBillingDay']?.toString() ?? '';
    _finNotesCtrl.clear();
    _formError = null;
    _mode = _SupportViewMode.financialDecision;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveFinancialDecision() async {
    if (!(_finFormKey.currentState?.validate() ?? false) || _targetRequest == null) {
      return false;
    }
    final isDiscount = _targetRequest!['requestType'] == 'DISCOUNT';
    num? discountVal;
    if (isDiscount && _finApproved) {
      discountVal = num.tryParse(_finDiscountValueCtrl.text.trim().replaceAll(',', '.'));
      if (discountVal == null || discountVal <= 0) {
        setState(() => _formError = 'Informe um valor ou percentual de desconto maior que zero.');
        return false;
      }
    }
    int? newDay;
    if (!isDiscount && _finApproved && _finNewBillingDayCtrl.text.trim().isNotEmpty) {
      newDay = int.tryParse(_finNewBillingDayCtrl.text.trim());
      if (newDay == null || newDay < 1 || newDay > 28) {
        setState(() => _formError = 'Dia de vencimento deve estar entre 1 e 28.');
        return false;
      }
    }

    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/support/requests/${_targetRequest!['id']}/financial-decision',
        body: {
          'approved': _finApproved,
          if (isDiscount && _finApproved) 'discountType': _finDiscountType,
          if (isDiscount && _finApproved) 'discountValue': discountVal,
          if (newDay != null) 'newBillingDay': newDay,
          if (_finNotesCtrl.text.trim().isNotEmpty) 'notes': _finNotesCtrl.text.trim(),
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

  void _openRetentionDecision(Map<String, dynamic> req) {
    _targetRequest = req;
    _retRetained = true;
    _retGrantDiscount = false;
    _retDiscountType = 'PERCENTAGE';
    _retDiscountValueCtrl.clear();
    _retNotesCtrl.clear();
    _formError = null;
    _mode = _SupportViewMode.retentionDecision;
    _initialSnapshot = _snapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveRetentionDecision() async {
    if (!(_retFormKey.currentState?.validate() ?? false) || _targetRequest == null) {
      return false;
    }
    num? discountVal;
    if (_retRetained && _retGrantDiscount) {
      discountVal = num.tryParse(_retDiscountValueCtrl.text.trim().replaceAll(',', '.'));
      if (discountVal == null || discountVal <= 0) {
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
        '/api/support/requests/${_targetRequest!['id']}/retention-decision',
        body: {
          'retained': _retRetained,
          if (_retRetained && _retGrantDiscount) 'discountType': _retDiscountType,
          if (_retRetained && _retGrantDiscount) 'discountValue': discountVal,
          'notes': _retNotesCtrl.text.trim(),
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

  String _requestTypeLabel(String type) {
    return switch (type) {
      'DISCOUNT' => 'Desconto',
      'TECH_VISIT' => 'Visita Técnica',
      'TECH_OPINION' => 'Parecer Técnico',
      'FINANCIAL_REVIEW' => 'Análise Financeira',
      'CANCELLATION' => 'Cancelamento',
      _ => type,
    };
  }

  String _stageLabel(String stage) {
    return switch (stage) {
      'PENDING_TECH' => 'Aguardando Técnico',
      'PENDING_FINANCIAL' => 'Aguardando Financeiro',
      'PENDING_RETENTION' => 'Aguardando Retenção',
      'PENDING_EXECUTION' => 'Em Execução',
      'APPROVED' => 'Aprovada',
      'REJECTED' => 'Rejeitada',
      'RETAINED' => 'Revertida',
      'CANCELED_CONFIRMED' => 'Cancelado',
      'COMPLETED' => 'Concluída',
      _ => stage,
    };
  }

  Color _stageColor(String stage) {
    return switch (stage) {
      'PENDING_TECH' => const Color(0xFFD97706),
      'PENDING_FINANCIAL' => const Color(0xFF7C3AED),
      'PENDING_RETENTION' || 'CANCELED_CONFIRMED' => const Color(0xFFDC2626),
      'PENDING_EXECUTION' => const Color(0xFF2563EB),
      'APPROVED' || 'RETAINED' || 'COMPLETED' => const Color(0xFF059669),
      _ => const Color(0xFF64748B),
    };
  }

  @override
  Widget build(BuildContext context) {
    return switch (_mode) {
      _SupportViewMode.newTicket => _buildNewTicketForm(),
      _SupportViewMode.closeTicket => _buildCloseTicketForm(),
      _SupportViewMode.techReview => _buildTechReviewForm(),
      _SupportViewMode.financialDecision => _buildFinancialDecisionForm(),
      _SupportViewMode.retentionDecision => _buildRetentionDecisionForm(),
      _SupportViewMode.list => _buildListView(),
    };
  }

  Widget _buildListView() {
    final currentUserId = widget.session.user?.id;
    final query = _searchCtrl.text.trim().toLowerCase();
    final visibleRequests = _requests.where((r) {
      if (_onlyMine && r['assignedUserId']?.toString() != currentUserId) {
        return false;
      }
      if (query.isEmpty) return true;
      final customer = r['customerName']?.toString().toLowerCase() ?? '';
      final plan = r['planName']?.toString().toLowerCase() ?? '';
      final notes = r['requesterNotes']?.toString().toLowerCase() ?? '';
      return customer.contains(query) || plan.contains(query) || notes.contains(query);
    }).toList();

    final visibleTickets = query.isEmpty
        ? _tickets
        : _tickets.where((t) {
            final customer = t['customerName']?.toString().toLowerCase() ?? '';
            final subject = t['subject']?.toString().toLowerCase() ?? '';
            final report = t['customerReport']?.toString().toLowerCase() ?? '';
            return customer.contains(query) ||
                subject.contains(query) ||
                report.contains(query);
          }).toList();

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
                'Atendimentos',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  OutlinedButton.icon(
                    onPressed: _load,
                    icon: const Icon(Icons.refresh, size: 18),
                    label: const Text('Atualizar'),
                  ),
                  FilledButton.icon(
                    onPressed: _openNewTicket,
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Novo Atendimento'),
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
                label: Text('Solicitações (${_requests.length})'),
                selected: _activeTab == 0,
                onSelected: (_) => _switchTab(0),
              ),
              ChoiceChip(
                label: Text('Atendimentos (${_tickets.length})'),
                selected: _activeTab == 1,
                onSelected: (_) => _switchTab(1),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Buscar por cliente, assunto ou plano...',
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
          if (_activeTab == 0)
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilterChip(
                  label: const Text('Somente pendentes'),
                  selected: _pendingOnly,
                  onSelected: (v) {
                    setState(() => _pendingOnly = v);
                    _load();
                  },
                ),
                FilterChip(
                  label: const Text('Minhas'),
                  selected: _onlyMine,
                  onSelected: (v) => setState(() => _onlyMine = v),
                ),
                ChoiceChip(
                  label: const Text('Todos setores'),
                  selected: _deptFilter == null,
                  onSelected: (_) {
                    setState(() => _deptFilter = null);
                    _load();
                  },
                ),
                for (final d in _departments)
                  ChoiceChip(
                    label: Text(d.label),
                    selected: _deptFilter == d.code,
                    onSelected: (_) {
                      setState(() => _deptFilter = d.code);
                      _load();
                    },
                  ),
              ],
            )
          else
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                ChoiceChip(
                  label: const Text('Todos'),
                  selected: _ticketStatusFilter == null,
                  onSelected: (_) {
                    setState(() => _ticketStatusFilter = null);
                    _load();
                  },
                ),
                ChoiceChip(
                  label: const Text('Abertos'),
                  selected: _ticketStatusFilter == 'OPEN',
                  onSelected: (_) {
                    setState(() => _ticketStatusFilter = 'OPEN');
                    _load();
                  },
                ),
                ChoiceChip(
                  label: const Text('Encerrados'),
                  selected: _ticketStatusFilter == 'CLOSED',
                  onSelected: (_) {
                    setState(() => _ticketStatusFilter = 'CLOSED');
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
                    : _activeTab == 0
                        ? _buildRequestsList(visibleRequests)
                        : _buildTicketsList(visibleTickets),
          ),
        ],
      ),
    );
  }

  Widget _buildRequestsList(List<Map<String, dynamic>> requests) {
    if (requests.isEmpty) {
      return const Center(child: Text('Nenhuma solicitação encontrada.'));
    }
    final currentUserId = widget.session.user?.id;
    return ListView.separated(
      itemCount: requests.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final r = requests[idx];
        final type = r['requestType']?.toString() ?? '';
        final stage = r['stageStatus']?.toString() ?? '';
        final dept = r['targetDepartment']?.toString() ?? '';
        final isPending = stage.startsWith('PENDING_');
        final assignedName = r['assignedUserName']?.toString();
        final lat = r['latitude'];
        final lng = r['longitude'];
        final canTech = isPending &&
            (stage == 'PENDING_TECH' || stage == 'PENDING_EXECUTION') &&
            (type == 'DISCOUNT' || type == 'TECH_OPINION' || type == 'TECH_VISIT') &&
            widget.session.canManageNetwork;
        final canFin = isPending &&
            (stage == 'PENDING_FINANCIAL' ||
                (stage == 'PENDING_EXECUTION' && type == 'FINANCIAL_REVIEW')) &&
            widget.session.canManageBilling;
        final canRet = isPending &&
            (stage == 'PENDING_RETENTION' ||
                (stage == 'PENDING_EXECUTION' && type == 'CANCELLATION')) &&
            widget.session.canManageRetention;

        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    ErpTheme.statusChip(_stageLabel(stage), _stageColor(stage)),
                    ErpTheme.statusChip(
                      _requestTypeLabel(type),
                      const Color(0xFF1D4ED8),
                    ),
                    Text(
                      '${r['customerName']} • ${r['planName']}',
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  'Setor: ${SessionStore.departmentLabel(dept)}'
                  '${assignedName != null ? ' • Responsável: $assignedName' : ' • Fila do setor'}',
                  style: TextStyle(color: ErpTheme.mutedText(context), fontSize: 13),
                ),
                if (r['installationAddressSummary'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${r['installationAddressSummary']}'
                    '${lat != null && lng != null ? ' ($lat, $lng)' : ''}',
                    style: TextStyle(color: ErpTheme.mutedText(context), fontSize: 12),
                  ),
                ],
                const SizedBox(height: 6),
                Text(r['requesterNotes']?.toString() ?? ''),
                if (r['requestedBillingDay'] != null) ...[
                  const SizedBox(height: 4),
                  Text('Vencimento solicitado: dia ${r['requestedBillingDay']}'),
                ],
                if (r['networkEventTitle'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Evento vinculado: ${r['networkEventTitle']}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                if (r['technicalOpinion'] != null) ...[
                  const SizedBox(height: 4),
                  Text('Parecer técnico: ${r['technicalOpinion']}'),
                ],
                if (r['discountValue'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    r['discountType'] == 'PERCENTAGE'
                        ? 'Desconto: ${r['discountValue']}%'
                        : 'Desconto: R\$ ${r['discountValue']}',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                if (r['financialDecisionNotes'] != null) ...[
                  const SizedBox(height: 4),
                  Text('Obs. decisão: ${r['financialDecisionNotes']}'),
                ],
                if (isPending) ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (r['assignedUserId']?.toString() != currentUserId)
                        OutlinedButton(
                          onPressed: () => _claimRequest(r),
                          child: const Text('Assumir'),
                        ),
                      OutlinedButton(
                        onPressed: () => _openReassignDialog(r),
                        child: const Text('Redirecionar'),
                      ),
                      if (canTech)
                        FilledButton.tonal(
                          onPressed: () => _openTechReview(r),
                          child: const Text('Parecer Técnico'),
                        ),
                      if (canFin)
                        FilledButton.tonal(
                          onPressed: () => _openFinancialDecision(r),
                          child: const Text('Decisão Financeira'),
                        ),
                      if (canRet)
                        FilledButton.tonal(
                          onPressed: () => _openRetentionDecision(r),
                          child: const Text('Retenção'),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildTicketsList(List<Map<String, dynamic>> tickets) {
    if (tickets.isEmpty) {
      return const Center(child: Text('Nenhum atendimento registrado.'));
    }
    return ListView.separated(
      itemCount: tickets.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final t = tickets[idx];
        final isOpen = t['status']?.toString() == 'OPEN';
        final requests = (t['requests'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    ErpTheme.statusChip(
                      isOpen ? 'Aberto' : 'Encerrado',
                      isOpen ? const Color(0xFFD97706) : const Color(0xFF059669),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        '${t['subject']} — ${t['customerName']}',
                        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                      ),
                    ),
                    if (isOpen)
                      FilledButton.tonal(
                        onPressed: () => _openCloseTicket(t),
                        child: const Text('Encerrar'),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  '${t['planName']} • ${t['installationAddressSummary'] ?? ''}',
                  style: TextStyle(color: ErpTheme.mutedText(context), fontSize: 12),
                ),
                const SizedBox(height: 6),
                Text(t['customerReport']?.toString() ?? ''),
                if (t['resolutionNotes'] != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    'Encerramento: ${t['resolutionNotes']}',
                    style: TextStyle(color: ErpTheme.mutedText(context), fontSize: 13),
                  ),
                ],
                if (requests.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final r in requests)
                        ErpTheme.statusChip(
                          '${_requestTypeLabel(r['requestType']?.toString() ?? '')}: ${_stageLabel(r['stageStatus']?.toString() ?? '')}',
                          _stageColor(r['stageStatus']?.toString() ?? ''),
                        ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildDraftRequestsSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Solicitações',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _addDraftRequest,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Adicionar Solicitação'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        for (var i = 0; i < _draftRequests.length; i++) _buildDraftRequestCard(i),
      ],
    );
  }

  Widget _buildDraftRequestCard(int index) {
    final item = _draftRequests[index];
    final isDiscount = item.requestType == 'DISCOUNT';
    final isFinReview = item.requestType == 'FINANCIAL_REVIEW';

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    key: ValueKey('req_type_${index}_${item.requestType}'),
                    initialValue: item.requestType,
                    decoration: const InputDecoration(labelText: 'Tipo de solicitação'),
                    items: _requestTypes
                        .map((rt) => DropdownMenuItem(value: rt.code, child: Text(rt.label)))
                        .toList(),
                    onChanged: (v) {
                      setState(() {
                        item.requestType = v ?? 'DISCOUNT';
                        item.targetDepartment = _defaultDeptForType(item.requestType);
                      });
                      _syncGuard();
                    },
                  ),
                ),
                IconButton(
                  onPressed: () => _removeDraftRequest(index),
                  icon: const Icon(Icons.delete_outline),
                  tooltip: 'Remover solicitação',
                ),
              ],
            ),
            if (isDiscount) ...[
              const SizedBox(height: 6),
              Text(
                'Fluxo: Parecer Técnico -> Financeiro',
                style: TextStyle(color: ErpTheme.mutedText(context), fontSize: 12),
              ),
            ],
            const SizedBox(height: 10),
            LayoutBuilder(
              builder: (context, constraints) {
                final compact = constraints.maxWidth < 460;
                final deptField = DropdownButtonFormField<String>(
                  key: ValueKey('req_dept_${index}_${item.targetDepartment}'),
                  initialValue: isDiscount ? 'TECNICO' : item.targetDepartment,
                  decoration: const InputDecoration(labelText: 'Setor de destino'),
                  items: _departments
                      .map((d) => DropdownMenuItem(value: d.code, child: Text(d.label)))
                      .toList(),
                  onChanged: isDiscount
                      ? null
                      : (v) {
                          setState(() => item.targetDepartment = v ?? item.targetDepartment);
                          _syncGuard();
                        },
                );
                final userField = DropdownButtonFormField<String?>(
                  key: ValueKey('req_user_${index}_${item.assignedUserId}'),
                  initialValue: item.assignedUserId,
                  decoration: const InputDecoration(labelText: 'Operador (opcional)'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Fila do setor'),
                    ),
                    ..._assignableUsers.map(
                      (u) => DropdownMenuItem<String?>(
                        value: u['id'].toString(),
                        child: Text(u['fullName']?.toString() ?? u['email'].toString()),
                      ),
                    ),
                  ],
                  onChanged: (v) {
                    setState(() => item.assignedUserId = v);
                    _syncGuard();
                  },
                );
                if (compact) {
                  return Column(
                    children: [deptField, const SizedBox(height: 10), userField],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: deptField),
                    const SizedBox(width: 10),
                    Expanded(child: userField),
                  ],
                );
              },
            ),
            if (isFinReview) ...[
              const SizedBox(height: 10),
              TextFormField(
                controller: item.requestedBillingDayCtrl,
                decoration: const InputDecoration(
                  labelText: 'Novo dia de vencimento (1-28, opcional)',
                ),
                keyboardType: TextInputType.number,
              ),
            ],
            const SizedBox(height: 10),
            TextFormField(
              controller: item.notesCtrl,
              decoration: const InputDecoration(labelText: 'Motivo / Detalhes da solicitação'),
              maxLines: 2,
              validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildNewTicketForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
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
                    'Novo Atendimento',
                    style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _ticketFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          ErpTheme.errorBanner(_formError!),
                          const SizedBox(height: 12),
                        ],
                        DropdownButtonFormField<String>(
                          key: ValueKey('ticket_contract_$_selectedContractId'),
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
                            setState(() => _selectedContractId = v);
                            _syncGuard();
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _subjectCtrl,
                          decoration: const InputDecoration(labelText: 'Assunto'),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _customerReportCtrl,
                          decoration: const InputDecoration(labelText: 'Relato do cliente'),
                          maxLines: 3,
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text('Encerrar atendimento ao salvar'),
                          value: _closeImmediately,
                          onChanged: (v) {
                            setState(() => _closeImmediately = v);
                            _syncGuard();
                          },
                        ),
                        if (_closeImmediately) ...[
                          TextFormField(
                            controller: _resolutionNotesCtrl,
                            decoration:
                                const InputDecoration(labelText: 'Notas de encerramento'),
                            maxLines: 2,
                          ),
                          const SizedBox(height: 12),
                        ],
                        const SizedBox(height: 8),
                        _buildDraftRequestsSection(),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveNewTicket(),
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
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCloseTicketForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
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
                      'Encerrar Atendimento — ${_closingTicket?['subject'] ?? ''}',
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
                    key: _ticketFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          ErpTheme.errorBanner(_formError!),
                          const SizedBox(height: 12),
                        ],
                        TextFormField(
                          controller: _resolutionNotesCtrl,
                          decoration: const InputDecoration(labelText: 'Notas de encerramento'),
                          maxLines: 3,
                        ),
                        const SizedBox(height: 16),
                        _buildDraftRequestsSection(),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveCloseTicket(),
                              child: const Text('Encerrar Atendimento'),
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

  Widget _buildTechReviewForm() {
    final req = _targetRequest!;
    final lat = req['latitude'];
    final lng = req['longitude'];
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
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
                      'Parecer Técnico — ${req['customerName'] ?? ''}',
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
                    key: _techFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          ErpTheme.errorBanner(_formError!),
                          const SizedBox(height: 12),
                        ],
                        Text(req['requesterNotes']?.toString() ?? ''),
                        if (req['installationAddressSummary'] != null) ...[
                          const SizedBox(height: 6),
                          Text(
                            '${req['installationAddressSummary']}'
                            '${lat != null && lng != null ? ' • Coordenadas: $lat, $lng' : ''}',
                            style: TextStyle(color: ErpTheme.mutedText(context), fontSize: 13),
                          ),
                        ],
                        const SizedBox(height: 14),
                        DropdownButtonFormField<String?>(
                          key: ValueKey('tech_event_$_selectedNetworkEventId'),
                          initialValue: _selectedNetworkEventId,
                          decoration: const InputDecoration(
                            labelText: 'Evento de rede relacionado (opcional)',
                          ),
                          items: [
                            const DropdownMenuItem<String?>(
                              value: null,
                              child: Text('Nenhum evento vinculado'),
                            ),
                            ..._networkEvents.map(
                              (ev) => DropdownMenuItem<String?>(
                                value: ev['id'].toString(),
                                child: Text('${ev['title']} (${ev['status']})'),
                              ),
                            ),
                          ],
                          onChanged: (v) {
                            setState(() => _selectedNetworkEventId = v);
                            _syncGuard();
                          },
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _techOpinionCtrl,
                          decoration: const InputDecoration(labelText: 'Parecer técnico'),
                          maxLines: 4,
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveTechReview(),
                              child: const Text('Enviar Parecer'),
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

  Widget _buildFinancialDecisionForm() {
    final req = _targetRequest!;
    final isDiscount = req['requestType'] == 'DISCOUNT';
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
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
                      'Decisão Financeira — ${req['customerName'] ?? ''}',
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
                    key: _finFormKey,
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
                        const SizedBox(height: 12),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(_finApproved ? 'Aprovar solicitação' : 'Rejeitar solicitação'),
                          value: _finApproved,
                          onChanged: (v) {
                            setState(() => _finApproved = v);
                            _syncGuard();
                          },
                        ),
                        if (_finApproved && isDiscount) ...[
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            key: ValueKey('fin_disc_type_$_finDiscountType'),
                            initialValue: _finDiscountType,
                            decoration: const InputDecoration(labelText: 'Tipo de desconto'),
                            items: const [
                              DropdownMenuItem(value: 'PERCENTAGE', child: Text('Percentual (%)')),
                              DropdownMenuItem(value: 'FIXED_AMOUNT', child: Text('Valor fixo (R\$)')),
                            ],
                            onChanged: (v) {
                              setState(() => _finDiscountType = v ?? 'PERCENTAGE');
                              _syncGuard();
                            },
                          ),
                          const SizedBox(height: 12),
                          TextFormField(
                            controller: _finDiscountValueCtrl,
                            decoration: InputDecoration(
                              labelText: _finDiscountType == 'PERCENTAGE'
                                  ? 'Percentual (%)'
                                  : 'Valor (R\$)',
                            ),
                            keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          ),
                        ],
                        if (_finApproved && !isDiscount) ...[
                          const SizedBox(height: 8),
                          TextFormField(
                            controller: _finNewBillingDayCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Novo dia de vencimento (1-28, opcional)',
                            ),
                            keyboardType: TextInputType.number,
                          ),
                        ],
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _finNotesCtrl,
                          decoration: const InputDecoration(labelText: 'Observações'),
                          maxLines: 3,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveFinancialDecision(),
                              child: Text(_finApproved ? 'Aprovar' : 'Rejeitar'),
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

  Widget _buildRetentionDecisionForm() {
    final req = _targetRequest!;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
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
                      'Retenção — ${req['customerName'] ?? ''}',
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
                    key: _retFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          ErpTheme.errorBanner(_formError!),
                          const SizedBox(height: 12),
                        ],
                        Text(req['requesterNotes']?.toString() ?? ''),
                        const SizedBox(height: 12),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: Text(
                            _retRetained
                                ? 'Cliente revertido (manter contrato ativo)'
                                : 'Confirmar cancelamento do contrato',
                          ),
                          value: _retRetained,
                          onChanged: (v) {
                            setState(() => _retRetained = v);
                            _syncGuard();
                          },
                        ),
                        if (_retRetained) ...[
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Conceder desconto de retenção'),
                            value: _retGrantDiscount,
                            onChanged: (v) {
                              setState(() => _retGrantDiscount = v);
                              _syncGuard();
                            },
                          ),
                          if (_retGrantDiscount) ...[
                            DropdownButtonFormField<String>(
                              key: ValueKey('ret_disc_type_$_retDiscountType'),
                              initialValue: _retDiscountType,
                              decoration: const InputDecoration(labelText: 'Tipo de desconto'),
                              items: const [
                                DropdownMenuItem(value: 'PERCENTAGE', child: Text('Percentual (%)')),
                                DropdownMenuItem(value: 'FIXED_AMOUNT', child: Text('Valor fixo (R\$)')),
                              ],
                              onChanged: (v) {
                                setState(() => _retDiscountType = v ?? 'PERCENTAGE');
                                _syncGuard();
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _retDiscountValueCtrl,
                              decoration: InputDecoration(
                                labelText: _retDiscountType == 'PERCENTAGE'
                                    ? 'Percentual (%)'
                                    : 'Valor (R\$)',
                              ),
                              keyboardType: const TextInputType.numberWithOptions(decimal: true),
                            ),
                            const SizedBox(height: 12),
                          ],
                        ],
                        TextFormField(
                          controller: _retNotesCtrl,
                          decoration: const InputDecoration(labelText: 'Motivo / Observações'),
                          maxLines: 3,
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveRetentionDecision(),
                              child: Text(
                                _retRetained ? 'Registrar Reversão' : 'Confirmar Cancelamento',
                              ),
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
