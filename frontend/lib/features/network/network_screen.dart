import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/unsaved_changes_controller.dart';

class NetworkScreen extends StatefulWidget {
  final SessionStore session;
  final UnsavedChangesController guard;

  const NetworkScreen({
    super.key,
    required this.session,
    required this.guard,
  });

  @override
  State<NetworkScreen> createState() => _NetworkScreenState();
}

class _NetworkScreenState extends State<NetworkScreen> {
  int _activeTab = 0; // 0: Conectados, 1: Concentradores, 2: Perfis (Admin), 3: Autenticações
  bool _loading = true;
  List<Map<String, dynamic>> _sessions = const [];
  List<Map<String, dynamic>> _nasList = const [];
  List<Map<String, dynamic>> _profiles = const [];
  List<Map<String, dynamic>> _postAuth = const [];

  // Formulário inline: Novo Concentrador
  bool _creatingNas = false;
  final _nasFormKey = GlobalKey<FormState>();
  final _nasNameCtrl = TextEditingController();
  final _nasIpCtrl = TextEditingController();
  final _nasSecretCtrl = TextEditingController();
  final _nasPortCtrl = TextEditingController(text: '3799');
  final _nasTypeCtrl = TextEditingController(text: 'other');
  final _nasDescCtrl = TextEditingController();
  String _nasInitialSnapshot = '';

  // Formulário inline: Editar Atributos do Perfil
  Map<String, dynamic>? _editingProfile;
  List<Map<String, String>> _editingAttrs = [];
  String _profileInitialSnapshot = '';

  bool _saving = false;
  String? _formError;

  List<TextEditingController> get _nasControllers => [
        _nasNameCtrl,
        _nasIpCtrl,
        _nasSecretCtrl,
        _nasPortCtrl,
        _nasTypeCtrl,
        _nasDescCtrl,
      ];

  @override
  void initState() {
    super.initState();
    for (final c in _nasControllers) {
      c.addListener(_syncGuard);
    }
    _load();
  }

  @override
  void dispose() {
    widget.guard.clear();
    for (final c in _nasControllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _nasSnapshot() => _nasControllers.map((c) => c.text.trim()).join('|');

  String _attrsSnapshot() =>
      _editingAttrs.map((a) => '${a['attribute']}:${a['op']}:${a['value']}').join('|');

  void _syncGuard() {
    if (!mounted) return;
    if (_creatingNas) {
      widget.guard.update(
        isDirty: _nasSnapshot() != _nasInitialSnapshot,
        onSave: _saveNas,
        onDiscard: _closeSubFormsDirect,
      );
    } else if (_editingProfile != null) {
      widget.guard.update(
        isDirty: _attrsSnapshot() != _profileInitialSnapshot,
        onSave: _saveProfileAttributes,
        onDiscard: _closeSubFormsDirect,
      );
    } else {
      widget.guard.clear();
    }
  }

  void _closeSubFormsDirect() {
    _creatingNas = false;
    _editingProfile = null;
    _editingAttrs = [];
    _formError = null;
    _saving = false;
    widget.guard.clear();
    if (mounted) setState(() {});
  }

  Future<void> _requestCloseSubForm() async {
    final allowed = await widget.guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    _closeSubFormsDirect();
  }

  Future<void> _switchTab(int nextTab) async {
    if (nextTab == _activeTab && !_creatingNas && _editingProfile == null) return;
    final allowed = await widget.guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    _closeSubFormsDirect();
    setState(() => _activeTab = nextTab);
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final api = widget.session.api;
      final sessionsRes = await api.get('/api/network/sessions') as List;
      final postAuthRes = await api.get('/api/network/post-auth') as List;
      List<Map<String, dynamic>> nasRes = const [];
      List<Map<String, dynamic>> profilesRes = const [];

      if (widget.session.canManageNetwork) {
        final rawNas = await api.get('/api/network/nas') as List;
        nasRes = rawNas.cast<Map<String, dynamic>>();
      }
      if (widget.session.isAdmin) {
        final rawPlans = await api.get('/api/plans') as List;
        profilesRes = rawPlans.cast<Map<String, dynamic>>();
      }
      if (!mounted) return;
      setState(() {
        _sessions = sessionsRes.cast<Map<String, dynamic>>();
        _postAuth = postAuthRes.cast<Map<String, dynamic>>();
        _nasList = nasRes;
        _profiles = profilesRes;
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _disconnectUser(String username) async {
    try {
      await widget.session.api.post(
        '/api/network/sessions/disconnect',
        body: {'username': username},
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Comando de desconexão enviado para $username.')),
      );
      _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
    }
  }

  void _openCreateNas() {
    _nasNameCtrl.clear();
    _nasIpCtrl.clear();
    _nasSecretCtrl.clear();
    _nasPortCtrl.text = '3799';
    _nasTypeCtrl.text = 'other';
    _nasDescCtrl.clear();
    _formError = null;
    _editingProfile = null;
    _creatingNas = true;
    _activeTab = 1;
    _nasInitialSnapshot = _nasSnapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveNas() async {
    if (!(_nasFormKey.currentState?.validate() ?? false)) return false;
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.post(
        '/api/network/nas',
        body: {
          'name': _nasNameCtrl.text.trim(),
          'ipAddress': _nasIpCtrl.text.trim(),
          'secret': _nasSecretCtrl.text.trim(),
          'coaPort': int.tryParse(_nasPortCtrl.text.trim()) ?? 3799,
          'nasType': _nasTypeCtrl.text.trim(),
          'description': _nasDescCtrl.text.trim(),
        },
      );
      _closeSubFormsDirect();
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

  void _openProfileAttributes(Map<String, dynamic> profile) {
    final attrs = <Map<String, String>>[];
    if (profile['radiusAttributes'] is List) {
      for (final raw in (profile['radiusAttributes'] as List)) {
        final m = raw as Map<String, dynamic>;
        attrs.add({
          'attribute': m['attribute']?.toString() ?? '',
          'op': m['op']?.toString() ?? ':=',
          'value': m['value']?.toString() ?? '',
        });
      }
    }
    _creatingNas = false;
    _editingProfile = profile;
    _editingAttrs = attrs;
    _formError = null;
    _profileInitialSnapshot = _attrsSnapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveProfileAttributes() async {
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      await widget.session.api.put(
        '/api/plans/${_editingProfile!['id']}/radius-attributes',
        body: {'radiusAttributes': _editingAttrs},
      );
      _closeSubFormsDirect();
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

  String _formatBytes(dynamic octetsRaw) {
    final bytes = num.tryParse(octetsRaw?.toString() ?? '0') ?? 0;
    final mb = bytes / (1024 * 1024);
    if (mb >= 1024) {
      return '${(mb / 1024).toStringAsFixed(2)} GB';
    }
    return '${mb.toStringAsFixed(1)} MB';
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = widget.session.isAdmin;
    final tabLabels = <String>[
      'Conectados (${_sessions.length})',
      'Concentradores (${_nasList.length})',
      if (isAdmin) 'Perfis',
      'Autenticações',
    ];
    final safeTab = _activeTab >= tabLabels.length ? 0 : _activeTab;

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
                'Rede',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              if (!_creatingNas && _editingProfile == null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Atualizar'),
                    ),
                    if (isAdmin)
                      FilledButton.icon(
                        onPressed: _openCreateNas,
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Novo Concentrador'),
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
              for (var i = 0; i < tabLabels.length; i++)
                ChoiceChip(
                  label: Text(tabLabels[i]),
                  selected: safeTab == i,
                  onSelected: (_) => _switchTab(i),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _creatingNas
                    ? _buildCreateNasForm()
                    : _editingProfile != null
                        ? _buildEditProfileForm()
                        : _buildTabContent(safeTab, isAdmin),
          ),
        ],
      ),
    );
  }

  Widget _buildTabContent(int tabIndex, bool isAdmin) {
    if (tabIndex == 0) {
      if (_sessions.isEmpty) {
        return const Center(child: Text('Nenhum cliente conectado no momento.'));
      }
      return ListView.separated(
        itemCount: _sessions.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          final s = _sessions[idx];
          return Card(
            child: ListTile(
              leading: Icon(
                Icons.wifi_tethering,
                color: ErpTheme.accentForBrightness(context, const Color(0xFF059669)),
              ),
              title: Text(
                '${s['username']} • ${s['framedIpAddress'] ?? '-'}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                'MAC: ${s['callingStationId'] ?? '-'} • NAS: ${s['nasIpAddress']} • ↓ ${_formatBytes(s['outputOctets'])} / ↑ ${_formatBytes(s['inputOctets'])}',
              ),
              trailing: widget.session.canManageNetwork
                  ? OutlinedButton(
                      onPressed: () => _disconnectUser(s['username'].toString()),
                      child: const Text('Desconectar'),
                    )
                  : null,
            ),
          );
        },
      );
    }

    if (tabIndex == 1) {
      if (_nasList.isEmpty) {
        return const Center(child: Text('Nenhum concentrador cadastrado.'));
      }
      return ListView.separated(
        itemCount: _nasList.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          final n = _nasList[idx];
          return Card(
            child: ListTile(
              leading: const Icon(Icons.router_outlined),
              title: Text(
                '${n['name']} (${n['ipAddress']})',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text('Porta CoA: ${n['coaPort']} • ${n['nasType']}'),
              trailing: ErpTheme.statusChip(
                n['active'] == true ? 'Ativo' : 'Inativo',
                n['active'] == true ? const Color(0xFF059669) : const Color(0xFF64748B),
              ),
            ),
          );
        },
      );
    }

    if (isAdmin && tabIndex == 2) {
      return ListView.separated(
        itemCount: _profiles.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          final p = _profiles[idx];
          final attrs =
              (p['radiusAttributes'] as List?)?.cast<Map<String, dynamic>>() ?? [];
          final summary = attrs.isEmpty
              ? 'Sem atributos customizados'
              : attrs.map((a) => '${a['attribute']} ${a['op']} ${a['value']}').join(', ');
          return Card(
            child: ListTile(
              title: Text(
                '${p['code']} — ${p['name']}',
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              subtitle: Text(
                summary,
                style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
              ),
              trailing: TextButton(
                onPressed: () => _openProfileAttributes(p),
                child: const Text('Atributos'),
              ),
            ),
          );
        },
      );
    }

    if (_postAuth.isEmpty) {
      return const Center(child: Text('Nenhum registro de autenticação.'));
    }
    return ListView.separated(
      itemCount: _postAuth.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (_, idx) {
        final p = _postAuth[idx];
        final accept = p['reply']?.toString().contains('Accept') == true;
        return Card(
          child: ListTile(
            leading: Icon(
              accept ? Icons.check_circle : Icons.cancel,
              color: ErpTheme.accentForBrightness(
                context,
                accept ? const Color(0xFF059669) : const Color(0xFFDC2626),
              ),
            ),
            title: Text('${p['username']} — ${p['reply']}'),
            subtitle: Text('${p['callingStationId'] ?? '-'} • ${p['authDate']}'),
          ),
        );
      },
    );
  }

  Widget _buildCreateNasForm() {
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 500),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _nasFormKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        IconButton(
                          onPressed: _requestCloseSubForm,
                          icon: const Icon(Icons.arrow_back),
                          tooltip: 'Voltar',
                        ),
                        const SizedBox(width: 4),
                        const Text(
                          'Novo Concentrador',
                          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    if (_formError != null) ...[
                      ErpTheme.errorBanner(_formError!),
                      const SizedBox(height: 12),
                    ],
                    TextFormField(
                      controller: _nasNameCtrl,
                      decoration: const InputDecoration(labelText: 'Nome'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nasIpCtrl,
                      decoration: const InputDecoration(labelText: 'IP'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nasSecretCtrl,
                      decoration: const InputDecoration(labelText: 'Secret'),
                      obscureText: true,
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: _nasPortCtrl,
                            decoration: const InputDecoration(labelText: 'Porta CoA'),
                            keyboardType: TextInputType.number,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: _nasTypeCtrl,
                            decoration: const InputDecoration(labelText: 'Tipo'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nasDescCtrl,
                      decoration: const InputDecoration(labelText: 'Observação'),
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        FilledButton(
                          onPressed: _saving ? null : () => _saveNas(),
                          child: const Text('Salvar'),
                        ),
                        const SizedBox(width: 12),
                        TextButton(
                          onPressed: _requestCloseSubForm,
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

  Widget _buildEditProfileForm() {
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 620),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      IconButton(
                        onPressed: _requestCloseSubForm,
                        icon: const Icon(Icons.arrow_back),
                        tooltip: 'Voltar',
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'Atributos — ${_editingProfile!['code']}',
                          style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_formError != null) ...[
                    ErpTheme.errorBanner(_formError!),
                    const SizedBox(height: 12),
                  ],
                  TextButton.icon(
                    onPressed: () {
                      setState(() {
                        _editingAttrs.add({'attribute': '', 'op': ':=', 'value': ''});
                      });
                      _syncGuard();
                    },
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('Adicionar atributo'),
                  ),
                  const SizedBox(height: 8),
                  ..._editingAttrs.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              key: ValueKey('attr_${idx}_${_editingAttrs.length}'),
                              initialValue: item['attribute'],
                              decoration: const InputDecoration(labelText: 'Atributo'),
                              onChanged: (v) {
                                item['attribute'] = v;
                                _syncGuard();
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 76,
                            child: DropdownButtonFormField<String>(
                              initialValue: item['op'] ?? ':=',
                              decoration: const InputDecoration(labelText: 'Op'),
                              items: const [
                                DropdownMenuItem(value: ':=', child: Text(':=')),
                                DropdownMenuItem(value: '=', child: Text('=')),
                                DropdownMenuItem(value: '+=', child: Text('+=')),
                              ],
                              onChanged: (v) {
                                setState(() => item['op'] = v ?? ':=');
                                _syncGuard();
                              },
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              key: ValueKey('val_${idx}_${_editingAttrs.length}'),
                              initialValue: item['value'],
                              decoration: const InputDecoration(labelText: 'Valor'),
                              onChanged: (v) {
                                item['value'] = v;
                                _syncGuard();
                              },
                            ),
                          ),
                          IconButton(
                            icon: Icon(
                              Icons.delete_outline,
                              color: ErpTheme.accentForBrightness(
                                context,
                                const Color(0xFFDC2626),
                              ),
                            ),
                            onPressed: () {
                              setState(() => _editingAttrs.removeAt(idx));
                              _syncGuard();
                            },
                          ),
                        ],
                      ),
                    );
                  }),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      FilledButton(
                        onPressed: _saving ? null : () => _saveProfileAttributes(),
                        child: const Text('Salvar'),
                      ),
                      const SizedBox(width: 12),
                      TextButton(
                        onPressed: _requestCloseSubForm,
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
    );
  }
}
