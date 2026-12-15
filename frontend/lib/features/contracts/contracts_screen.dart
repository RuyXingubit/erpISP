import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/unsaved_changes_controller.dart';

enum _ContractViewMode { list, createContract, credential, reasonAction, changePlan }

class ContractsScreen extends StatefulWidget {
  final SessionStore session;
  final UnsavedChangesController guard;

  const ContractsScreen({
    super.key,
    required this.session,
    required this.guard,
  });

  @override
  State<ContractsScreen> createState() => _ContractsScreenState();
}

class _ContractsScreenState extends State<ContractsScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _contracts = const [];
  final _searchCtrl = TextEditingController();
  String? _statusFilter;

  _ContractViewMode _mode = _ContractViewMode.list;
  bool _saving = false;
  String? _formError;
  String _initialSnapshot = '';

  // Novo Contrato
  List<Map<String, dynamic>> _customers = const [];
  List<Map<String, dynamic>> _plans = const [];
  Map<String, dynamic>? _selectedCustomer;
  List<Map<String, dynamic>> _addresses = const [];
  String? _selectedAddressId;
  String? _selectedPlanId;
  final _billingDayCtrl = TextEditingController(text: '10');
  final _blockDaysCtrl = TextEditingController(text: '5');
  String _billingTiming = 'POSTPAID';
  String _billingCycleMode = 'CLOSED_MONTH';
  bool _activateNow = false;

  // Acesso (PPPoE / IPoE)
  Map<String, dynamic>? _targetContract;
  bool _hasExistingCredential = false;
  String _authMode = 'PPPOE';
  final _userCtrl = TextEditingController();
  final _passCtrl = TextEditingController();
  final _ipCtrl = TextEditingController();
  bool _credEnabled = true;

  // Trocar Plano
  String? _newPlanId;

  // Motivo (Bloquear / Desbloquear / Cancelar)
  String _actionPath = '';
  String _actionTitle = '';
  final _reasonFormKey = GlobalKey<FormState>();
  final _reasonCtrl = TextEditingController();

  List<TextEditingController> get _allControllers => [
        _billingDayCtrl,
        _blockDaysCtrl,
        _userCtrl,
        _passCtrl,
        _ipCtrl,
        _reasonCtrl,
      ];

  @override
  void initState() {
    super.initState();
    for (final c in _allControllers) {
      c.addListener(_syncGuard);
    }
    _load();
  }

  @override
  void dispose() {
    widget.guard.clear();
    _searchCtrl.dispose();
    for (final c in _allControllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _currentSnapshot() {
    return switch (_mode) {
      _ContractViewMode.list => '',
      _ContractViewMode.createContract => [
          _selectedCustomer?['id']?.toString() ?? '',
          _selectedAddressId ?? '',
          _selectedPlanId ?? '',
          _billingDayCtrl.text.trim(),
          _blockDaysCtrl.text.trim(),
          _billingTiming,
          _billingCycleMode,
          _activateNow.toString(),
        ].join('|'),
      _ContractViewMode.credential => [
          _authMode,
          _userCtrl.text.trim(),
          _passCtrl.text,
          _ipCtrl.text.trim(),
          _credEnabled.toString(),
        ].join('|'),
      _ContractViewMode.reasonAction => _reasonCtrl.text.trim(),
      _ContractViewMode.changePlan => _newPlanId ?? '',
    };
  }

  void _syncGuard() {
    if (!mounted || _mode == _ContractViewMode.list) return;
    final dirty = _currentSnapshot() != _initialSnapshot;
    widget.guard.update(
      isDirty: dirty,
      onSave: _saveActiveForm,
      onDiscard: _closeToListDirect,
    );
  }

  void _closeToListDirect() {
    _mode = _ContractViewMode.list;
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
      _ContractViewMode.createContract => _saveNewContract(),
      _ContractViewMode.credential => _saveCredential(),
      _ContractViewMode.reasonAction => _saveReasonAction(),
      _ContractViewMode.changePlan => _saveChangePlan(),
      _ContractViewMode.list => Future.value(true),
    };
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

  Future<void> _openCreateContract() async {
    final customersRes = await widget.session.api.get('/api/customers') as List;
    final plansRes = await widget.session.api.get('/api/plans') as List;
    final customers = customersRes.cast<Map<String, dynamic>>();
    final plans = plansRes
        .cast<Map<String, dynamic>>()
        .where((p) => p['blockProfile'] != true && p['active'] == true)
        .toList();

    if (!mounted) return;
    if (customers.isEmpty || plans.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cadastre ao menos um cliente e um plano antes de criar o contrato.'),
        ),
      );
      return;
    }

    _customers = customers;
    _plans = plans;
    _selectedCustomer = customers.first;
    _addresses =
        (_selectedCustomer!['addresses'] as List?)?.cast<Map<String, dynamic>>() ?? [];
    _selectedAddressId = _addresses.isNotEmpty ? _addresses.first['id'].toString() : null;
    _selectedPlanId = plans.first['id'].toString();
    _billingDayCtrl.text = '10';
    _blockDaysCtrl.text = '5';
    _billingTiming = 'POSTPAID';
    _billingCycleMode = 'CLOSED_MONTH';
    _activateNow = false;
    _formError = null;

    _mode = _ContractViewMode.createContract;
    _initialSnapshot = _currentSnapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveNewContract() async {
    if (_selectedCustomer == null || _selectedAddressId == null || _selectedPlanId == null) {
      setState(() => _formError = 'Selecione cliente, endereço e plano.');
      return false;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/contracts',
        body: {
          'customerId': _selectedCustomer!['id'],
          'installationAddressId': _selectedAddressId,
          'planId': _selectedPlanId,
          'billingDay': int.tryParse(_billingDayCtrl.text.trim()) ?? 10,
          'daysToBlockAfterDue': int.tryParse(_blockDaysCtrl.text.trim()) ?? 5,
          'billingTiming': _billingTiming,
          'billingCycleMode': _billingCycleMode,
          'activateImmediately': _activateNow,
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

  Future<void> _openCredentialForm(Map<String, dynamic> contract) async {
    final contractId = contract['id'].toString();
    Map<String, dynamic>? existing;
    try {
      final res = await widget.session.api.get('/api/network/contracts/$contractId/credential');
      if (res is Map<String, dynamic>) existing = res;
    } catch (_) {}

    if (!mounted) return;
    _targetContract = contract;
    _hasExistingCredential = existing != null;
    _authMode = existing?['authMode']?.toString() ?? 'PPPOE';
    _userCtrl.text = existing?['username']?.toString() ?? '';
    _passCtrl.clear();
    _ipCtrl.text = existing?['staticIpv4']?.toString() ?? '';
    _credEnabled = existing?['enabled'] != false;
    _formError = null;

    _mode = _ContractViewMode.credential;
    _initialSnapshot = _currentSnapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveCredential() async {
    if (_userCtrl.text.trim().isEmpty) {
      setState(() => _formError = 'Informe o usuário ou identificador.');
      return false;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.put(
        '/api/network/contracts/${_targetContract!['id']}/credential',
        body: {
          'authMode': _authMode,
          'username': _userCtrl.text.trim(),
          'password': _passCtrl.text,
          'staticIpv4': _ipCtrl.text.trim(),
          'enabled': _credEnabled,
        },
      );
      _closeToListDirect();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Acesso salvo.')),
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

  void _openReasonForm(Map<String, dynamic> contract, String actionPath, String title) {
    _targetContract = contract;
    _actionPath = actionPath;
    _actionTitle = '$title — ${contract['customerName']}';
    _reasonCtrl.clear();
    _formError = null;
    _mode = _ContractViewMode.reasonAction;
    _initialSnapshot = _currentSnapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveReasonAction() async {
    if (!(_reasonFormKey.currentState?.validate() ?? false)) {
      return false;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/contracts/${_targetContract!['id']}/$_actionPath',
        body: {'reason': _reasonCtrl.text.trim()},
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

  Future<void> _openChangePlan(Map<String, dynamic> contract) async {
    try {
      final plansRes = await widget.session.api.get('/api/plans') as List;
      final plans = plansRes
          .cast<Map<String, dynamic>>()
          .where((p) => p['blockProfile'] != true && p['active'] == true)
          .toList();
      if (!mounted) return;
      if (plans.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nenhum plano ativo disponível.')),
        );
        return;
      }

      final currentPlanId = contract['planId']?.toString();
      final hasCurrent = currentPlanId != null &&
          plans.any((p) => p['id'].toString() == currentPlanId);
      _targetContract = contract;
      _plans = plans;
      _newPlanId = hasCurrent ? currentPlanId : plans.first['id'].toString();
      _formError = null;
      _mode = _ContractViewMode.changePlan;
      _initialSnapshot = _currentSnapshot();
      widget.guard.clear();
      setState(() {});
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    }
  }

  Future<bool> _saveChangePlan() async {
    if (_targetContract == null || _newPlanId == null) {
      setState(() => _formError = 'Selecione o novo plano.');
      return false;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.put(
        '/api/contracts/${_targetContract!['id']}/plan',
        body: {'planId': _newPlanId},
      );
      _closeToListDirect();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Plano alterado.')),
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

  String _statusLabel(String status) {
    return switch (status) {
      'ACTIVE' => 'Ativo',
      'BLOCKED' => 'Bloqueado',
      'PENDING_ACTIVATION' => 'Aguardando Conexão',
      'DRAFT' => 'Rascunho',
      'CANCELED' => 'Cancelado',
      _ => status,
    };
  }

  Color _statusColor(String status) {
    return switch (status) {
      'ACTIVE' => const Color(0xFF059669),
      'BLOCKED' => const Color(0xFFDC2626),
      'PENDING_ACTIVATION' || 'DRAFT' => const Color(0xFFD97706),
      _ => const Color(0xFF64748B),
    };
  }

  String _timingLabel(String? timing) {
    return timing == 'PREPAID' ? 'Pré-pago' : 'Pós-pago';
  }

  String _cycleModeLabel(String? mode) {
    return mode == 'OPEN_MONTH' ? 'Mês aberto' : 'Mês fechado';
  }

  String _formatDateTime(String? raw) {
    if (raw == null || raw.isEmpty) return '';
    final dt = DateTime.tryParse(raw)?.toLocal();
    if (dt == null) return raw;
    final dd = dt.day.toString().padLeft(2, '0');
    final mm = dt.month.toString().padLeft(2, '0');
    final hh = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$dd/$mm/${dt.year} $hh:$min';
  }

  @override
  Widget build(BuildContext context) {
    return switch (_mode) {
      _ContractViewMode.createContract => _buildCreateContractForm(),
      _ContractViewMode.credential => _buildCredentialForm(),
      _ContractViewMode.reasonAction => _buildReasonForm(),
      _ContractViewMode.changePlan => _buildChangePlanForm(),
      _ContractViewMode.list => _buildListView(),
    };
  }

  Widget _buildListView() {
    final pendingCount =
        _contracts.where((c) => c['status'] == 'PENDING_ACTIVATION').length;
    final activeCount = _contracts.where((c) => c['status'] == 'ACTIVE').length;
    final blockedCount = _contracts.where((c) => c['status'] == 'BLOCKED').length;
    final canceledCount =
        _contracts.where((c) => c['status'] == 'CANCELED').length;

    final statusFilters = <({String? code, String label})>[
      (code: null, label: 'Todos (${_contracts.length})'),
      (
        code: 'PENDING_ACTIVATION',
        label: 'Aguardando Conexão ($pendingCount)',
      ),
      (code: 'ACTIVE', label: 'Ativos ($activeCount)'),
      (code: 'BLOCKED', label: 'Bloqueados ($blockedCount)'),
      (code: 'CANCELED', label: 'Cancelados ($canceledCount)'),
    ];

    final query = _searchCtrl.text.trim().toLowerCase();
    final filtered = _contracts.where((c) {
      final status = c['status']?.toString() ?? 'PENDING_ACTIVATION';
      if (_statusFilter != null && status != _statusFilter) return false;
      if (query.isEmpty) return true;
      final customer = c['customerName']?.toString().toLowerCase() ?? '';
      final plan = c['planName']?.toString().toLowerCase() ?? '';
      final addr = c['installationAddressSummary']?.toString().toLowerCase() ?? '';
      return customer.contains(query) || plan.contains(query) || addr.contains(query);
    }).toList();

    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Contratos',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ),
              FilledButton.icon(
                onPressed: _openCreateContract,
                icon: const Icon(Icons.add, size: 18),
                label: const Text('Novo Contrato'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Buscar por cliente, plano ou endereço...',
              prefixIcon: const Icon(Icons.search),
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
              for (final f in statusFilters)
                ChoiceChip(
                  label: Text(f.label),
                  selected: _statusFilter == f.code,
                  onSelected: (_) => setState(() => _statusFilter = f.code),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text('Erro: $_error'))
                    : filtered.isEmpty
                        ? Center(
                            child: Text(
                              _contracts.isEmpty
                                  ? 'Nenhum contrato cadastrado.'
                                  : 'Nenhum contrato encontrado.',
                            ),
                          )
                        : ListView.separated(
                            itemCount: filtered.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final c = filtered[index];
                              final status = c['status']?.toString() ?? 'PENDING_ACTIVATION';
                              final activatedAt = _formatDateTime(c['activatedAt']?.toString());
                              final regimeSummary =
                                  '${_timingLabel(c['billingTiming']?.toString())} • ${_cycleModeLabel(c['billingCycleMode']?.toString())}'
                                  '${activatedAt.isNotEmpty ? ' • Ativado em $activatedAt' : ''}';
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
                                                  _statusColor(status),
                                                ),
                                                Text(
                                                  '${c['customerName']} — ${c['planName']}',
                                                  style: const TextStyle(
                                                    fontSize: 15,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Text(
                                            'R\$ ${c['monthlyPrice']} • Venc. dia ${c['billingDay']}',
                                            style: const TextStyle(fontWeight: FontWeight.w600),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 6),
                                      Text(
                                        c['installationAddressSummary']?.toString() ?? '',
                                        style: TextStyle(
                                          color: ErpTheme.mutedText(context),
                                          fontSize: 13,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        regimeSummary,
                                        style: TextStyle(
                                          color: ErpTheme.mutedText(context),
                                          fontSize: 12,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 8,
                                        children: [
                                          if (widget.session.canManageNetwork &&
                                              status != 'CANCELED')
                                            OutlinedButton.icon(
                                              onPressed: () => _openCredentialForm(c),
                                              icon: const Icon(Icons.key_outlined, size: 16),
                                              label: const Text('Acesso'),
                                            ),
                                          if (widget.session.canManageBilling &&
                                              status != 'CANCELED')
                                            OutlinedButton(
                                              onPressed: () => _openChangePlan(c),
                                              child: const Text('Trocar Plano'),
                                            ),
                                          if (status == 'PENDING_ACTIVATION' || status == 'DRAFT')
                                            FilledButton.tonal(
                                              onPressed: () async {
                                                try {
                                                  await widget.session.api
                                                      .post('/api/contracts/${c['id']}/activate');
                                                  _load();
                                                } catch (e) {
                                                  if (!context.mounted) return;
                                                  ScaffoldMessenger.of(context).showSnackBar(
                                                    SnackBar(
                                                      content: Text(e.toString()),
                                                      backgroundColor: Colors.red,
                                                    ),
                                                  );
                                                }
                                              },
                                              child: const Text('Ativar'),
                                            ),
                                          if (widget.session.canManageBilling && status == 'ACTIVE')
                                            TextButton(
                                              onPressed: () =>
                                                  _openReasonForm(c, 'block', 'Bloquear Contrato'),
                                              child: const Text('Bloquear'),
                                            ),
                                          if (widget.session.canManageBilling &&
                                              status == 'BLOCKED')
                                            FilledButton.tonal(
                                              onPressed: () => _openReasonForm(
                                                c,
                                                'unblock',
                                                'Desbloquear Contrato',
                                              ),
                                              child: const Text('Desbloquear'),
                                            ),
                                          if (widget.session.canManageBilling &&
                                              status != 'CANCELED')
                                            TextButton(
                                              onPressed: () => _openReasonForm(
                                                c,
                                                'cancel',
                                                'Cancelar Contrato',
                                              ),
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

  Widget _buildCreateContractForm() {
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
                  const Text(
                    'Novo Contrato',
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
                        initialValue: _selectedCustomer?['id'].toString(),
                        decoration: const InputDecoration(labelText: 'Cliente'),
                        items: _customers
                            .map(
                              (c) => DropdownMenuItem(
                                value: c['id'].toString(),
                                child: Text('${c['name']} (${c['document']})'),
                              ),
                            )
                            .toList(),
                        onChanged: (val) {
                          final found = _customers.firstWhere((c) => c['id'].toString() == val);
                          final addrs =
                              (found['addresses'] as List?)?.cast<Map<String, dynamic>>() ?? [];
                          setState(() {
                            _selectedCustomer = found;
                            _addresses = addrs;
                            _selectedAddressId =
                                addrs.isNotEmpty ? addrs.first['id'].toString() : null;
                          });
                          _syncGuard();
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey('addr_${_selectedCustomer?['id']}'),
                        initialValue: _selectedAddressId,
                        decoration: const InputDecoration(labelText: 'Endereço'),
                        items: _addresses
                            .map(
                              (a) => DropdownMenuItem(
                                value: a['id'].toString(),
                                child:
                                    Text('${a['street']}, ${a['number']} - ${a['neighborhood']}'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          setState(() => _selectedAddressId = v);
                          _syncGuard();
                        },
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        initialValue: _selectedPlanId,
                        decoration: const InputDecoration(labelText: 'Plano'),
                        items: _plans
                            .map(
                              (p) => DropdownMenuItem(
                                value: p['id'].toString(),
                                child: Text('${p['name']} - R\$ ${p['monthlyPrice']}'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          setState(() => _selectedPlanId = v);
                          _syncGuard();
                        },
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _billingDayCtrl,
                              decoration:
                                  const InputDecoration(labelText: 'Dia de vencimento (1-28)'),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: TextField(
                              controller: _blockDaysCtrl,
                              decoration: const InputDecoration(labelText: 'Tolerância em dias'),
                              keyboardType: TextInputType.number,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final isCompact = constraints.maxWidth < 400;
                          final timingField = DropdownButtonFormField<String>(
                            initialValue: _billingTiming,
                            decoration: const InputDecoration(labelText: 'Modalidade'),
                            items: const [
                              DropdownMenuItem(value: 'POSTPAID', child: Text('Pós-pago')),
                              DropdownMenuItem(value: 'PREPAID', child: Text('Pré-pago')),
                            ],
                            onChanged: (v) {
                              setState(() => _billingTiming = v ?? 'POSTPAID');
                              _syncGuard();
                            },
                          );
                          final cycleField = DropdownButtonFormField<String>(
                            initialValue: _billingCycleMode,
                            decoration: const InputDecoration(labelText: 'Ciclo'),
                            items: const [
                              DropdownMenuItem(value: 'CLOSED_MONTH', child: Text('Mês fechado')),
                              DropdownMenuItem(value: 'OPEN_MONTH', child: Text('Mês aberto')),
                            ],
                            onChanged: (v) {
                              setState(() => _billingCycleMode = v ?? 'CLOSED_MONTH');
                              _syncGuard();
                            },
                          );
                          if (isCompact) {
                            return Column(
                              children: [
                                timingField,
                                const SizedBox(height: 12),
                                cycleField,
                              ],
                            );
                          }
                          return Row(
                            children: [
                              Expanded(child: timingField),
                              const SizedBox(width: 12),
                              Expanded(child: cycleField),
                            ],
                          );
                        },
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Ativar manualmente agora'),
                        subtitle: const Text(
                          'Desmarcado: ativa automaticamente na 1ª conexão PPPoE/IPoE',
                        ),
                        value: _activateNow,
                        onChanged: (v) {
                          setState(() => _activateNow = v);
                          _syncGuard();
                        },
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          FilledButton(
                            onPressed: _saving ? null : () => _saveNewContract(),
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

  Widget _buildCredentialForm() {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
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
                      'Acesso — ${_targetContract?['customerName'] ?? ''}',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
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
                        initialValue: _authMode,
                        decoration: const InputDecoration(labelText: 'Tipo'),
                        items: const [
                          DropdownMenuItem(value: 'PPPOE', child: Text('PPPoE')),
                          DropdownMenuItem(value: 'IPOE', child: Text('IPoE')),
                        ],
                        onChanged: (v) {
                          setState(() => _authMode = v ?? 'PPPOE');
                          _syncGuard();
                        },
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _userCtrl,
                        decoration: InputDecoration(
                          labelText: _authMode == 'PPPOE' ? 'Usuário' : 'MAC / Identificador',
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _passCtrl,
                        decoration: InputDecoration(
                          labelText: _authMode == 'PPPOE'
                              ? (_hasExistingCredential
                                  ? 'Nova senha (vazio mantém a atual)'
                                  : 'Senha')
                              : 'Senha (opcional)',
                        ),
                        obscureText: true,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _ipCtrl,
                        decoration: const InputDecoration(labelText: 'IP Fixo (opcional)'),
                      ),
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Ativo'),
                        value: _credEnabled,
                        onChanged: (v) {
                          setState(() => _credEnabled = v);
                          _syncGuard();
                        },
                      ),
                      const SizedBox(height: 16),
                      Row(
                        children: [
                          FilledButton(
                            onPressed: _saving ? null : () => _saveCredential(),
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

  Widget _buildReasonForm() {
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
                  Expanded(
                    child: Text(
                      _actionTitle,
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
                    key: _reasonFormKey,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          ErpTheme.errorBanner(_formError!),
                          const SizedBox(height: 12),
                        ],
                        TextFormField(
                          controller: _reasonCtrl,
                          decoration: const InputDecoration(labelText: 'Motivo'),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Informe o motivo' : null,
                        ),
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveReasonAction(),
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

  Widget _buildChangePlanForm() {
    final contract = _targetContract;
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
                  Expanded(
                    child: Text(
                      'Trocar Plano — ${contract?['customerName'] ?? ''}',
                      style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                    ),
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
                      Text(
                        'Plano atual: ${contract?['planName'] ?? ''} (R\$ ${contract?['monthlyPrice'] ?? ''})',
                        style: TextStyle(color: ErpTheme.mutedText(context)),
                      ),
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String>(
                        key: ValueKey('change_plan_${contract?['id']}'),
                        initialValue: _newPlanId,
                        isExpanded: true,
                        decoration: const InputDecoration(labelText: 'Novo Plano'),
                        items: _plans
                            .map(
                              (p) => DropdownMenuItem(
                                value: p['id'].toString(),
                                child: Text('${p['name']} - R\$ ${p['monthlyPrice']}'),
                              ),
                            )
                            .toList(),
                        onChanged: (v) {
                          setState(() => _newPlanId = v);
                          _syncGuard();
                        },
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          FilledButton(
                            onPressed: _saving ? null : () => _saveChangePlan(),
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
}
