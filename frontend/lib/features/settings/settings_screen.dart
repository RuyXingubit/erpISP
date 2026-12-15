import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../core/branding_store.dart';
import '../../core/logo_picker_helper.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/unsaved_changes_controller.dart';

class SettingsScreen extends StatefulWidget {
  final SessionStore session;
  final UnsavedChangesController guard;

  const SettingsScreen({
    super.key,
    required this.session,
    required this.guard,
  });

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  static const List<({String code, String label})> _allDepartments = [
    (code: 'ATENDIMENTO', label: 'Atendimento'),
    (code: 'TECNICO', label: 'Técnico'),
    (code: 'FINANCEIRO', label: 'Financeiro'),
    (code: 'RETENCAO', label: 'Retenção'),
  ];

  int _activeTab = 0; // 0: Provedor, 1: Usuários, 2: Cobrança, 3: Auditoria
  bool _loadingAdminData = false;
  List<Map<String, dynamic>> _users = const [];
  List<Map<String, dynamic>> _logs = const [];

  // Formulário da aba Provedor
  final _providerFormKey = GlobalKey<FormState>();
  late final TextEditingController _providerNameCtrl;
  late bool _logoOnlyHeader;
  PickedLogoFile? _stagedLightLogo;
  bool _removeLightLogo = false;
  PickedLogoFile? _stagedDarkLogo;
  bool _removeDarkLogo = false;
  bool _savingProvider = false;
  String? _providerError;

  // Formulário inline de Novo Usuário (aba Usuários)
  bool _creatingUser = false;
  final _userFormKey = GlobalKey<FormState>();
  final _userNameCtrl = TextEditingController();
  final _userEmailCtrl = TextEditingController();
  final _userPassCtrl = TextEditingController();
  String _userRole = 'SUPORTE';
  Set<String> _userDepartments = {'ATENDIMENTO', 'TECNICO'};
  bool _savingUser = false;
  String? _userError;

  // Formulário da aba Cobrança (Xingubit Pay)
  final _gwFormKey = GlobalKey<FormState>();
  final _gwValidityCtrl = TextEditingController(text: '30');
  final _gwFineCtrl = TextEditingController(text: '0');
  final _gwInterestCtrl = TextEditingController(text: '0');
  final _gwClientIdCtrl = TextEditingController();
  final _gwClientSecretCtrl = TextEditingController();
  bool _gwEnabled = false;
  bool _gwDefault = false;
  String _gwChargeModality = 'COBV';
  bool _gwHasClientId = false;
  bool _gwHasClientSecret = false;
  String? _gwMaskedClientId;

  bool _savedGwEnabled = false;
  bool _savedGwDefault = false;
  String _savedGwChargeModality = 'COBV';
  int _savedGwValidityDays = 30;
  double _savedGwFinePercent = 0.0;
  double _savedGwDailyInterest = 0.0;
  String _savedGwValidityStr = '30';
  String _savedGwFineStr = '0';
  String _savedGwInterestStr = '0';

  int _gwFormEpoch = 0;
  bool _savingGw = false;
  bool _testingGw = false;
  String? _gwError;

  Set<String> _defaultDepartmentsForRole(String role) {
    return switch (role) {
      'ADMIN' => {'ATENDIMENTO', 'TECNICO', 'FINANCEIRO', 'RETENCAO'},
      'FINANCEIRO' => {'FINANCEIRO'},
      _ => {'ATENDIMENTO', 'TECNICO'},
    };
  }

  @override
  void initState() {
    super.initState();
    final b = widget.session.branding;
    _providerNameCtrl = TextEditingController(text: b.providerName);
    _logoOnlyHeader = b.logoOnlyHeader;
    _providerNameCtrl.addListener(_syncGuard);
    _userNameCtrl.addListener(_syncGuard);
    _userEmailCtrl.addListener(_syncGuard);
    _userPassCtrl.addListener(_syncGuard);
    _gwValidityCtrl.addListener(_syncGuard);
    _gwFineCtrl.addListener(_syncGuard);
    _gwInterestCtrl.addListener(_syncGuard);
    _gwClientIdCtrl.addListener(_syncGuard);
    _gwClientSecretCtrl.addListener(_syncGuard);
    _loadUsersAndLogs();
  }

  @override
  void dispose() {
    widget.guard.clear();
    _providerNameCtrl.dispose();
    _userNameCtrl.dispose();
    _userEmailCtrl.dispose();
    _userPassCtrl.dispose();
    _gwValidityCtrl.dispose();
    _gwFineCtrl.dispose();
    _gwInterestCtrl.dispose();
    _gwClientIdCtrl.dispose();
    _gwClientSecretCtrl.dispose();
    super.dispose();
  }

  bool get _isProviderDirty {
    final b = widget.session.branding;
    return _providerNameCtrl.text.trim() != b.providerName.trim() ||
        _logoOnlyHeader != b.logoOnlyHeader ||
        _stagedLightLogo != null ||
        _removeLightLogo ||
        _stagedDarkLogo != null ||
        _removeDarkLogo;
  }

  bool get _isUserFormDirty {
    if (!_creatingUser) return false;
    return _userNameCtrl.text.trim().isNotEmpty ||
        _userEmailCtrl.text.trim().isNotEmpty ||
        _userPassCtrl.text.isNotEmpty ||
        _userRole != 'SUPORTE' ||
        !setEquals(_userDepartments, {'ATENDIMENTO', 'TECNICO'});
  }

  bool get _isGatewayDirty {
    return _gwEnabled != _savedGwEnabled ||
        _gwDefault != _savedGwDefault ||
        _gwChargeModality != _savedGwChargeModality ||
        _gwValidityCtrl.text.trim() != _savedGwValidityStr ||
        _gwFineCtrl.text.trim() != _savedGwFineStr ||
        _gwInterestCtrl.text.trim() != _savedGwInterestStr ||
        _gwClientIdCtrl.text.trim().isNotEmpty ||
        _gwClientSecretCtrl.text.trim().isNotEmpty;
  }

  static String _formatDecimal(num value) {
    final d = value.toDouble();
    if (d == d.truncateToDouble()) {
      return d.toInt().toString();
    }
    return d.toString();
  }

  static int _parseInt(dynamic raw, int fallback) {
    if (raw is int) return raw;
    if (raw is num) return raw.toInt();
    return int.tryParse(raw?.toString() ?? '') ?? fallback;
  }

  static double _parseDouble(dynamic raw, double fallback) {
    if (raw is num) return raw.toDouble();
    return double.tryParse((raw?.toString() ?? '').replaceAll(',', '.')) ??
        fallback;
  }

  void _syncGuard() {
    if (!mounted) return;
    if (_activeTab == 0) {
      final dirty = _isProviderDirty;
      widget.guard.update(
        isDirty: dirty,
        onSave: _saveProviderSettings,
        onDiscard: _resetProviderFormToSaved,
      );
      setState(() {});
    } else if (_activeTab == 1 && _creatingUser) {
      widget.guard.update(
        isDirty: _isUserFormDirty,
        onSave: _saveNewUser,
        onDiscard: _closeUserFormWithoutGuard,
      );
      setState(() {});
    } else if (_activeTab == 2) {
      widget.guard.update(
        isDirty: _isGatewayDirty,
        onSave: _saveGatewaySettings,
        onDiscard: _resetGatewayFormToSaved,
      );
      setState(() {});
    } else {
      widget.guard.clear();
    }
  }

  void _resetProviderFormToSaved() {
    final b = widget.session.branding;
    _providerNameCtrl.text = b.providerName;
    _logoOnlyHeader = b.logoOnlyHeader;
    _stagedLightLogo = null;
    _removeLightLogo = false;
    _stagedDarkLogo = null;
    _removeDarkLogo = false;
    _providerError = null;
    if (mounted) setState(() {});
  }

  Future<bool> _saveProviderSettings() async {
    if (!(_providerFormKey.currentState?.validate() ?? false)) {
      return false;
    }
    setState(() {
      _savingProvider = true;
      _providerError = null;
    });
    try {
      await widget.session.branding.updateSettings(
        providerName: _providerNameCtrl.text,
        logoOnlyHeader: _logoOnlyHeader,
        lightLogoBase64: _stagedLightLogo?.base64,
        removeLightLogo: _removeLightLogo,
        darkLogoBase64: _stagedDarkLogo?.base64,
        removeDarkLogo: _removeDarkLogo,
      );
      _stagedLightLogo = null;
      _removeLightLogo = false;
      _stagedDarkLogo = null;
      _removeDarkLogo = false;
      widget.guard.clear();
      if (mounted) {
        setState(() => _savingProvider = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Configurações do provedor salvas.')),
        );
      }
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _savingProvider = false;
          _providerError = e.toString();
        });
      }
      return false;
    }
  }

  Future<void> _loadUsersAndLogs() async {
    setState(() => _loadingAdminData = true);
    await Future.wait([
      _fetchUsersAndLogs(),
      _loadGateways(),
    ]);
    if (mounted) {
      setState(() => _loadingAdminData = false);
    }
  }

  Future<void> _fetchUsersAndLogs() async {
    try {
      final results = await Future.wait([
        widget.session.api.get('/api/users'),
        widget.session.api.get('/api/audit-logs'),
      ]);
      if (!mounted) return;
      setState(() {
        if (results[0] is List) {
          _users = (results[0] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
        if (results[1] is List) {
          _logs = (results[1] as List)
              .whereType<Map>()
              .map((e) => Map<String, dynamic>.from(e))
              .toList();
        }
      });
    } catch (_) {}
  }

  Future<void> _loadGateways() async {
    try {
      final raw = await widget.session.api.get('/api/billing/gateways');
      if (!mounted) return;
      Map<String, dynamic>? xingubit;
      if (raw is List) {
        for (final item in raw) {
          if (item is Map && item['gatewayCode']?.toString() == 'XINGUBIT') {
            xingubit = Map<String, dynamic>.from(item);
            break;
          }
        }
      }
      _applyXingubitConfig(xingubit);
    } catch (_) {
      // Mantém valores padrão caso o endpoint retorne erro ou esteja ausente em mocks
    }
  }

  void _applyXingubitConfig(Map<String, dynamic>? cfg) {
    final enabled = cfg?['enabled'] == true;
    final defaultGw = cfg?['defaultGateway'] == true;
    final rawModality = cfg?['chargeModality']?.toString();
    final modality = rawModality == 'COB' ? 'COB' : 'COBV';
    final validityDays = _parseInt(cfg?['validityAfterDueDays'], 30).clamp(1, 365);
    final finePercent = _parseDouble(cfg?['finePercent'], 0.0);
    final dailyInterest = _parseDouble(cfg?['dailyInterestAmount'], 0.0);
    final validityStr = validityDays.toString();
    final fineStr = _formatDecimal(finePercent);
    final interestStr = _formatDecimal(dailyInterest);

    final hasClientId = cfg?['hasClientId'] == true;
    final hasClientSecret = cfg?['hasClientSecret'] == true;
    final rawMasked = cfg?['maskedClientId']?.toString().trim();
    final maskedClientId =
        (rawMasked != null && rawMasked.isNotEmpty) ? rawMasked : null;

    final wasDirty = _isGatewayDirty;
    _savedGwEnabled = enabled;
    _savedGwDefault = defaultGw;
    _savedGwChargeModality = modality;
    _savedGwValidityDays = validityDays;
    _savedGwFinePercent = finePercent;
    _savedGwDailyInterest = dailyInterest;
    _savedGwValidityStr = validityStr;
    _savedGwFineStr = fineStr;
    _savedGwInterestStr = interestStr;
    _gwHasClientId = hasClientId;
    _gwHasClientSecret = hasClientSecret;
    _gwMaskedClientId = maskedClientId;

    if (!wasDirty) {
      _gwEnabled = enabled;
      _gwDefault = defaultGw;
      _gwChargeModality = modality;
      _gwValidityCtrl.text = validityStr;
      _gwFineCtrl.text = fineStr;
      _gwInterestCtrl.text = interestStr;
      _gwFormEpoch++;
    }
    if (mounted) setState(() {});
  }

  void _resetGatewayFormToSaved() {
    _gwEnabled = _savedGwEnabled;
    _gwDefault = _savedGwDefault;
    _gwChargeModality = _savedGwChargeModality;
    _gwFormEpoch++;
    _gwError = null;
    _gwValidityCtrl.text = _savedGwValidityStr;
    _gwFineCtrl.text = _savedGwFineStr;
    _gwInterestCtrl.text = _savedGwInterestStr;
    _gwClientIdCtrl.clear();
    _gwClientSecretCtrl.clear();
    if (mounted) setState(() {});
  }

  Future<bool> _saveGatewaySettings() async {
    if (!(_gwFormKey.currentState?.validate() ?? false)) {
      return false;
    }
    final clientId = _gwClientIdCtrl.text.trim();
    final clientSecret = _gwClientSecretCtrl.text.trim();
    final validityDays = _gwChargeModality == 'COBV'
        ? (int.tryParse(_gwValidityCtrl.text.trim()) ?? _savedGwValidityDays)
        : _savedGwValidityDays;
    final finePercent = _gwChargeModality == 'COBV'
        ? (double.tryParse(_gwFineCtrl.text.trim().replaceAll(',', '.')) ??
            _savedGwFinePercent)
        : _savedGwFinePercent;
    final dailyInterest = _gwChargeModality == 'COBV'
        ? (double.tryParse(_gwInterestCtrl.text.trim().replaceAll(',', '.')) ??
            _savedGwDailyInterest)
        : _savedGwDailyInterest;

    setState(() {
      _savingGw = true;
      _gwError = null;
    });
    try {
      final res = await widget.session.api.put(
        '/api/billing/gateways/XINGUBIT',
        body: {
          'enabled': _gwEnabled,
          'defaultGateway': _gwDefault,
          'chargeModality': _gwChargeModality,
          'validityAfterDueDays': validityDays,
          'finePercent': finePercent,
          'dailyInterestAmount': dailyInterest,
          if (clientId.isNotEmpty) 'clientId': clientId,
          if (clientSecret.isNotEmpty) 'clientSecret': clientSecret,
        },
      );
      if (!mounted) return true;
      final savedMap = res is Map ? Map<String, dynamic>.from(res) : null;
      final nextEnabled = savedMap?['enabled'] is bool
          ? savedMap!['enabled'] as bool
          : _gwEnabled;
      final nextDefault = savedMap?['defaultGateway'] is bool
          ? savedMap!['defaultGateway'] as bool
          : _gwDefault;
      final rawModality =
          savedMap?['chargeModality']?.toString() ?? _gwChargeModality;
      final nextModality = rawModality == 'COB' ? 'COB' : 'COBV';
      final nextValidity =
          _parseInt(savedMap?['validityAfterDueDays'], validityDays)
              .clamp(1, 365);
      final nextFine = _parseDouble(savedMap?['finePercent'], finePercent);
      final nextInterest =
          _parseDouble(savedMap?['dailyInterestAmount'], dailyInterest);
      final nextHasId = savedMap?['hasClientId'] is bool
          ? savedMap!['hasClientId'] as bool
          : (_gwHasClientId || clientId.isNotEmpty);
      final nextHasSecret = savedMap?['hasClientSecret'] is bool
          ? savedMap!['hasClientSecret'] as bool
          : (_gwHasClientSecret || clientSecret.isNotEmpty);
      final rawMasked = savedMap?['maskedClientId']?.toString().trim();
      final nextMasked = (rawMasked != null && rawMasked.isNotEmpty)
          ? rawMasked
          : _gwMaskedClientId;

      final nextValidityStr = nextValidity.toString();
      final nextFineStr = _formatDecimal(nextFine);
      final nextInterestStr = _formatDecimal(nextInterest);

      _savedGwEnabled = nextEnabled;
      _savedGwDefault = nextDefault;
      _savedGwChargeModality = nextModality;
      _savedGwValidityDays = nextValidity;
      _savedGwFinePercent = nextFine;
      _savedGwDailyInterest = nextInterest;
      _savedGwValidityStr = nextValidityStr;
      _savedGwFineStr = nextFineStr;
      _savedGwInterestStr = nextInterestStr;

      _gwEnabled = nextEnabled;
      _gwDefault = nextDefault;
      _gwChargeModality = nextModality;
      _gwHasClientId = nextHasId;
      _gwHasClientSecret = nextHasSecret;
      _gwMaskedClientId = nextMasked;
      _gwFormEpoch++;

      _gwValidityCtrl.text = nextValidityStr;
      _gwFineCtrl.text = nextFineStr;
      _gwInterestCtrl.text = nextInterestStr;
      _gwClientIdCtrl.clear();
      _gwClientSecretCtrl.clear();
      widget.guard.clear();
      setState(() => _savingGw = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Configuração de cobrança salva.')),
      );
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _savingGw = false;
          _gwError = e.toString();
        });
      }
      return false;
    }
  }

  Future<void> _testGatewayConnection() async {
    setState(() {
      _testingGw = true;
      _gwError = null;
    });
    try {
      final res = await widget.session.api.post(
        '/api/billing/gateways/XINGUBIT/test-connection',
      );
      if (!mounted) return;
      final map = res is Map ? Map<String, dynamic>.from(res) : null;
      final ok = map?['ok'] != false;
      final msg = map?['message']?.toString();
      final text = (msg != null && msg.isNotEmpty)
          ? msg
          : (ok ? 'Conexão validada.' : 'Falha na conexão.');
      setState(() => _testingGw = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(text)),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() => _testingGw = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString())),
      );
    }
  }

  Future<void> _switchTab(int nextTab) async {
    if (nextTab == _activeTab) return;
    final allowed = await widget.guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    setState(() {
      _activeTab = nextTab;
      if (_activeTab != 1) {
        _creatingUser = false;
      }
    });
    _syncGuard();
  }

  void _openUserForm() {
    _userNameCtrl.clear();
    _userEmailCtrl.clear();
    _userPassCtrl.clear();
    _userRole = 'SUPORTE';
    _userDepartments = _defaultDepartmentsForRole('SUPORTE');
    _userError = null;
    setState(() => _creatingUser = true);
    _syncGuard();
  }

  void _closeUserFormWithoutGuard() {
    _creatingUser = false;
    _userError = null;
    widget.guard.clear();
    if (mounted) setState(() {});
  }

  Future<void> _cancelUserForm() async {
    final allowed = await widget.guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    _closeUserFormWithoutGuard();
  }

  Future<bool> _saveNewUser() async {
    if (!(_userFormKey.currentState?.validate() ?? false)) {
      return false;
    }
    if (_userRole != 'ADMIN' && _userDepartments.isEmpty) {
      setState(() => _userError = 'Selecione ao menos um setor.');
      return false;
    }
    setState(() {
      _savingUser = true;
      _userError = null;
    });
    try {
      await widget.session.api.post(
        '/api/users',
        body: {
          'fullName': _userNameCtrl.text.trim(),
          'email': _userEmailCtrl.text.trim(),
          'password': _userPassCtrl.text,
          'role': _userRole,
          'departments': _userDepartments.toList(),
        },
      );
      _closeUserFormWithoutGuard();
      _savingUser = false;
      await _loadUsersAndLogs();
      return true;
    } catch (e) {
      if (mounted) {
        setState(() {
          _savingUser = false;
          _userError = e.toString();
        });
      }
      return false;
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
                'Configurações',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              if ((_activeTab == 1 || _activeTab == 3) && !_creatingUser)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (_activeTab == 1)
                      FilledButton.icon(
                        onPressed: _openUserForm,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Novo Usuário'),
                      ),
                    OutlinedButton.icon(
                      onPressed: _loadUsersAndLogs,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Atualizar'),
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
                label: const Text('Provedor'),
                selected: _activeTab == 0,
                onSelected: (_) => _switchTab(0),
              ),
              ChoiceChip(
                label: Text('Usuários (${_users.length})'),
                selected: _activeTab == 1,
                onSelected: (_) => _switchTab(1),
              ),
              ChoiceChip(
                label: const Text('Cobrança'),
                selected: _activeTab == 2,
                onSelected: (_) => _switchTab(2),
              ),
              ChoiceChip(
                label: const Text('Auditoria'),
                selected: _activeTab == 3,
                onSelected: (_) => _switchTab(3),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: switch (_activeTab) {
              0 => _buildProviderTab(),
              1 => _creatingUser ? _buildCreateUserForm() : _buildUsersList(),
              2 => _buildBillingGatewayTab(),
              _ => _buildAuditList(),
            },
          ),
        ],
      ),
    );
  }

  Widget _buildProviderTab() {
    final b = widget.session.branding;
    final hasEffectiveLight =
        _stagedLightLogo != null || (b.hasLightLogo && !_removeLightLogo);
    final hasEffectiveDark =
        _stagedDarkLogo != null || (b.hasDarkLogo && !_removeDarkLogo);

    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _providerFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_providerError != null) ...[
                      ErpTheme.errorBanner(_providerError!),
                      const SizedBox(height: 16),
                    ],
                    TextFormField(
                      controller: _providerNameCtrl,
                      decoration: const InputDecoration(labelText: 'Nome do Provedor'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Informe o nome do provedor' : null,
                    ),
                    const SizedBox(height: 20),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final lightBox = _LogoUploadBox(
                          title: 'Logotipo — Tema Claro',
                          darkBackground: false,
                          preview: ProviderBrandWidget(
                            branding: b,
                            forceDarkTheme: false,
                            overrideName: _providerNameCtrl.text,
                            overrideLogoOnly: _logoOnlyHeader,
                            overrideLightBytes: _stagedLightLogo?.bytes,
                            hideSavedLight: _removeLightLogo,
                            overrideDarkBytes: _stagedDarkLogo?.bytes,
                            hideSavedDark: _removeDarkLogo,
                          ),
                          hasLogo: hasEffectiveLight,
                          onPick: () async {
                            final picked = await pickLogoImage(context);
                            if (picked != null) {
                              _stagedLightLogo = picked;
                              _removeLightLogo = false;
                              _syncGuard();
                            }
                          },
                          onRemove: hasEffectiveLight
                              ? () {
                                  _stagedLightLogo = null;
                                  _removeLightLogo = true;
                                  _syncGuard();
                                }
                              : null,
                        );
                        final darkBox = _LogoUploadBox(
                          title: 'Logotipo — Tema Escuro',
                          darkBackground: true,
                          preview: ProviderBrandWidget(
                            branding: b,
                            forceDarkTheme: true,
                            overrideName: _providerNameCtrl.text,
                            overrideLogoOnly: _logoOnlyHeader,
                            overrideLightBytes: _stagedLightLogo?.bytes,
                            hideSavedLight: _removeLightLogo,
                            overrideDarkBytes: _stagedDarkLogo?.bytes,
                            hideSavedDark: _removeDarkLogo,
                          ),
                          hasLogo: hasEffectiveDark,
                          onPick: () async {
                            final picked = await pickLogoImage(context);
                            if (picked != null) {
                              _stagedDarkLogo = picked;
                              _removeDarkLogo = false;
                              _syncGuard();
                            }
                          },
                          onRemove: hasEffectiveDark
                              ? () {
                                  _stagedDarkLogo = null;
                                  _removeDarkLogo = true;
                                  _syncGuard();
                                }
                              : null,
                        );

                        if (constraints.maxWidth >= 560) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(child: lightBox),
                              const SizedBox(width: 16),
                              Expanded(child: darkBox),
                            ],
                          );
                        }
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            lightBox,
                            const SizedBox(height: 16),
                            darkBox,
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 12),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Exibir somente o logotipo no cabeçalho'),
                      value: _logoOnlyHeader,
                      onChanged: (v) {
                        _logoOnlyHeader = v;
                        _syncGuard();
                      },
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: (!_isProviderDirty || _savingProvider)
                              ? null
                              : () async {
                                  await _saveProviderSettings();
                                },
                          child: _savingProvider
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Salvar'),
                        ),
                        if (_isProviderDirty)
                          TextButton(
                            onPressed: () {
                              _resetProviderFormToSaved();
                              widget.guard.clear();
                            },
                            child: const Text('Descartar alterações'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCreateUserForm() {
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _userFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: _cancelUserForm,
                          icon: const Icon(Icons.arrow_back),
                          tooltip: 'Voltar',
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'Novo Usuário',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_userError != null) ...[
                      ErpTheme.errorBanner(_userError!),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _userNameCtrl,
                      decoration: const InputDecoration(labelText: 'Nome'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _userEmailCtrl,
                      decoration: const InputDecoration(labelText: 'E-mail'),
                      validator: (v) =>
                          (v == null || !v.contains('@')) ? 'E-mail inválido' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _userPassCtrl,
                      decoration: const InputDecoration(labelText: 'Senha (mín. 8 caracteres)'),
                      obscureText: true,
                      validator: (v) =>
                          (v == null || v.length < 8) ? 'Mínimo de 8 caracteres' : null,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      initialValue: _userRole,
                      decoration: const InputDecoration(labelText: 'Perfil'),
                      items: const [
                        DropdownMenuItem(value: 'SUPORTE', child: Text('Suporte')),
                        DropdownMenuItem(value: 'FINANCEIRO', child: Text('Financeiro')),
                        DropdownMenuItem(value: 'ADMIN', child: Text('Administrador')),
                      ],
                      onChanged: (v) {
                        setState(() {
                          _userRole = v ?? 'SUPORTE';
                          _userDepartments = _defaultDepartmentsForRole(_userRole);
                        });
                        _syncGuard();
                      },
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Setores de Atuação',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final dept in _allDepartments)
                          FilterChip(
                            label: Text(dept.label),
                            selected:
                                _userRole == 'ADMIN' || _userDepartments.contains(dept.code),
                            onSelected: _userRole == 'ADMIN'
                                ? null
                                : (selected) {
                                    setState(() {
                                      if (selected) {
                                        _userDepartments = {..._userDepartments, dept.code};
                                      } else {
                                        _userDepartments = {..._userDepartments}
                                          ..remove(dept.code);
                                      }
                                    });
                                    _syncGuard();
                                  },
                          ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        FilledButton(
                          onPressed: _savingUser ? null : () => _saveNewUser(),
                          child: const Text('Salvar'),
                        ),
                        const SizedBox(width: 12),
                        TextButton(
                          onPressed: _cancelUserForm,
                          child: const Text('Cancelar'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _openEditDepartmentsDialog(Map<String, dynamic> user) async {
    final current = ((user['departments'] as List?) ?? const [])
        .map((e) => e.toString())
        .toSet();
    final selected = <String>{...current};
    String? dialogError;
    bool saving = false;

    final updated = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (dialogCtx, setDialogState) => AlertDialog(
          title: Text('Setores — ${user['fullName']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (dialogError != null) ...[
                ErpTheme.errorBanner(dialogError!),
                const SizedBox(height: 10),
              ],
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final dept in _allDepartments)
                    FilterChip(
                      label: Text(dept.label),
                      selected: selected.contains(dept.code),
                      onSelected: saving
                          ? null
                          : (isOn) {
                              setDialogState(() {
                                dialogError = null;
                                if (isOn) {
                                  selected.add(dept.code);
                                } else {
                                  selected.remove(dept.code);
                                }
                              });
                            },
                    ),
                ],
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.of(dialogCtx).pop(false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (selected.isEmpty) {
                        setDialogState(() => dialogError = 'Selecione ao menos um setor.');
                        return;
                      }
                      setDialogState(() => saving = true);
                      try {
                        await widget.session.api.patch(
                          '/api/users/${user['id']}/departments',
                          body: {'departments': selected.toList()},
                        );
                        if (dialogCtx.mounted) {
                          Navigator.of(dialogCtx).pop(true);
                        }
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
      await _loadUsersAndLogs();
    }
  }

  Future<void> _openResetPasswordDialog(Map<String, dynamic> user) async {
    final updated = await showDialog<bool>(
      context: context,
      builder: (_) => _ResetPasswordDialog(
        session: widget.session,
        user: user,
      ),
    );
    if (updated == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Senha atualizada.')),
      );
      await _loadUsersAndLogs();
    }
  }

  Widget _buildUsersList() {
    if (_loadingAdminData) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView.separated(
      itemCount: _users.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final u = _users[idx];
        final active = u['active'] == true;
        final isAdminUser = u['role']?.toString() == 'ADMIN';
        final depts = ((u['departments'] as List?) ?? const [])
            .map((e) => SessionStore.departmentLabel(e.toString()))
            .toList();
        return Card(
          child: ListTile(
            title: Text(
              '${u['fullName']} (${u['email']})',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            subtitle: Text(
              '${u['role'] ?? ''}${depts.isNotEmpty ? ' • ${depts.join(', ')}' : ''}',
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!isAdminUser)
                  TextButton(
                    onPressed: () => _openEditDepartmentsDialog(u),
                    child: const Text('Setores'),
                  ),
                TextButton(
                  onPressed: () => _openResetPasswordDialog(u),
                  child: const Text('Senha'),
                ),
                Switch(
                  value: active,
                  onChanged: u['id'].toString() == widget.session.user?.id
                      ? null
                      : (val) async {
                          await widget.session.api.patch(
                            '/api/users/${u['id']}/status',
                            body: {'active': val},
                          );
                          _loadUsersAndLogs();
                        },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildBillingGatewayTab() {
    final clientIdHelper = _gwHasClientId
        ? (_gwMaskedClientId != null
            ? 'Configurado ($_gwMaskedClientId) — preencha apenas para substituir'
            : 'Configurado — preencha apenas para substituir')
        : null;

    final validityField = TextFormField(
      controller: _gwValidityCtrl,
      decoration: const InputDecoration(
        labelText: 'Validade após vencimento (dias)',
      ),
      keyboardType: TextInputType.number,
      validator: (v) {
        if (_gwChargeModality != 'COBV') return null;
        final parsed = int.tryParse((v ?? '').trim());
        if (parsed == null || parsed < 1 || parsed > 365) {
          return 'Entre 1 e 365 dias';
        }
        return null;
      },
    );

    final fineField = TextFormField(
      controller: _gwFineCtrl,
      decoration: const InputDecoration(labelText: 'Multa (%)'),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      validator: (v) {
        if (_gwChargeModality != 'COBV') return null;
        final parsed = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
        if (parsed == null || parsed < 0 || parsed > 20) {
          return 'Entre 0 e 20%';
        }
        return null;
      },
    );

    final interestField = TextFormField(
      controller: _gwInterestCtrl,
      decoration: const InputDecoration(labelText: 'Juros ao dia (R\$)'),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      validator: (v) {
        if (_gwChargeModality != 'COBV') return null;
        final parsed = double.tryParse((v ?? '').trim().replaceAll(',', '.'));
        if (parsed == null || parsed < 0) {
          return 'Valor inválido';
        }
        return null;
      },
    );

    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _gwFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'Gateway Xingubit Pay',
                      style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 12),
                    if (_gwError != null) ...[
                      ErpTheme.errorBanner(_gwError!),
                      const SizedBox(height: 16),
                    ],
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Ativar Xingubit Pay'),
                      value: _gwEnabled,
                      onChanged: (v) {
                        _gwEnabled = v;
                        _syncGuard();
                      },
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Emitir PIX automaticamente nas faturas'),
                      value: _gwDefault,
                      onChanged: (v) {
                        _gwDefault = v;
                        _syncGuard();
                      },
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      key: ValueKey('gw_mod_$_gwFormEpoch'),
                      initialValue: _gwChargeModality,
                      decoration: const InputDecoration(
                        labelText: 'Modalidade PIX',
                      ),
                      items: const [
                        DropdownMenuItem(
                          value: 'COBV',
                          child: Text('Pix com Vencimento (CobV)'),
                        ),
                        DropdownMenuItem(
                          value: 'COB',
                          child: Text('Pix Imediato (24h)'),
                        ),
                      ],
                      onChanged: (v) {
                        _gwChargeModality = v ?? 'COBV';
                        _syncGuard();
                      },
                    ),
                    if (_gwChargeModality == 'COBV') ...[
                      const SizedBox(height: 14),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          if (constraints.maxWidth >= 560) {
                            return Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Expanded(child: validityField),
                                const SizedBox(width: 12),
                                Expanded(child: fineField),
                                const SizedBox(width: 12),
                                Expanded(child: interestField),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              validityField,
                              const SizedBox(height: 12),
                              fineField,
                              const SizedBox(height: 12),
                              interestField,
                            ],
                          );
                        },
                      ),
                    ],
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _gwClientIdCtrl,
                      decoration: InputDecoration(
                        labelText: 'Client ID',
                        helperText: clientIdHelper,
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _gwClientSecretCtrl,
                      decoration: InputDecoration(
                        labelText: 'Client Secret',
                        helperText: _gwHasClientSecret
                            ? 'Configurado — preencha apenas para substituir'
                            : null,
                      ),
                      obscureText: true,
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(
                          color: ErpTheme.borderColor(context),
                        ),
                      ),
                      child: SelectableText(
                        'Webhook: POST /api/billing/webhooks/xingubit',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: ErpTheme.mutedText(context),
                        ),
                      ),
                    ),
                    const SizedBox(height: 20),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        FilledButton(
                          onPressed: (_savingGw || _testingGw)
                              ? null
                              : () => _saveGatewaySettings(),
                          child: _savingGw
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Salvar'),
                        ),
                        OutlinedButton(
                          onPressed: (_savingGw || _testingGw)
                              ? null
                              : _testGatewayConnection,
                          child: _testingGw
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Text('Testar Conexão'),
                        ),
                        if (_isGatewayDirty)
                          TextButton(
                            onPressed: () {
                              _resetGatewayFormToSaved();
                              widget.guard.clear();
                            },
                            child: const Text('Descartar alterações'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildAuditList() {
    if (_loadingAdminData) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView.separated(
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
    );
  }
}

class _ResetPasswordDialog extends StatefulWidget {
  final SessionStore session;
  final Map<String, dynamic> user;

  const _ResetPasswordDialog({
    required this.session,
    required this.user,
  });

  @override
  State<_ResetPasswordDialog> createState() => _ResetPasswordDialogState();
}

class _ResetPasswordDialogState extends State<_ResetPasswordDialog> {
  final _formKey = GlobalKey<FormState>();
  final _passCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _passCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.session.api.post(
        '/api/users/${widget.user['id']}/reset-password',
        body: {'newPassword': _passCtrl.text},
      );
      if (mounted) {
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final label = widget.user['fullName']?.toString() ??
        widget.user['email']?.toString() ??
        '';
    return AlertDialog(
      title: Text('Redefinir Senha — $label'),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 400),
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                ErpTheme.errorBanner(_error!),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _passCtrl,
                decoration: const InputDecoration(
                  labelText: 'Nova senha (mín. 8 caracteres)',
                ),
                obscureText: true,
                onFieldSubmitted: (_) => _saving ? null : _submit(),
                validator: (v) =>
                    (v == null || v.length < 8) ? 'Mínimo de 8 caracteres' : null,
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('Salvar'),
        ),
      ],
    );
  }
}

class _LogoUploadBox extends StatelessWidget {
  final String title;
  final bool darkBackground;
  final Widget preview;
  final bool hasLogo;
  final VoidCallback onPick;
  final VoidCallback? onRemove;

  const _LogoUploadBox({
    required this.title,
    required this.darkBackground,
    required this.preview,
    required this.hasLogo,
    required this.onPick,
    this.onRemove,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(title, style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        const SizedBox(height: 8),
        Container(
          height: 76,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: darkBackground ? const Color(0xFF0F172A) : Colors.white,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: darkBackground ? const Color(0xFF334155) : const Color(0xFFCBD5E1),
            ),
          ),
          child: preview,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            OutlinedButton.icon(
              onPressed: onPick,
              icon: const Icon(Icons.upload_outlined, size: 16),
              label: Text(hasLogo ? 'Trocar imagem' : 'Enviar imagem'),
            ),
            if (onRemove != null)
              TextButton(
                onPressed: onRemove,
                child: Text(
                  'Remover',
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
    );
  }
}
