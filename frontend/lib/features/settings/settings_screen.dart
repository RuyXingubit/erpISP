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

  int _activeTab = 0; // 0: Provedor, 1: Usuários, 2: Auditoria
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
    _loadUsersAndLogs();
  }

  @override
  void dispose() {
    widget.guard.clear();
    _providerNameCtrl.dispose();
    _userNameCtrl.dispose();
    _userEmailCtrl.dispose();
    _userPassCtrl.dispose();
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
    try {
      final results = await Future.wait([
        widget.session.api.get('/api/users'),
        widget.session.api.get('/api/audit-logs'),
      ]);
      if (!mounted) return;
      setState(() {
        _users = (results[0] as List).cast<Map<String, dynamic>>();
        _logs = (results[1] as List).cast<Map<String, dynamic>>();
        _loadingAdminData = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingAdminData = false);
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
              if (_activeTab > 0 && !_creatingUser)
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
                label: const Text('Auditoria'),
                selected: _activeTab == 2,
                onSelected: (_) => _switchTab(2),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: switch (_activeTab) {
              0 => _buildProviderTab(),
              1 => _creatingUser ? _buildCreateUserForm() : _buildUsersList(),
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
