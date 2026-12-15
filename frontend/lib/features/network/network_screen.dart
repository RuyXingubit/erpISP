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
  int _activeTab = 0;
  bool _loading = true;
  List<Map<String, dynamic>> _sessions = const [];
  List<Map<String, dynamic>> _nasList = const [];
  List<Map<String, dynamic>> _profiles = const [];
  List<Map<String, dynamic>> _postAuth = const [];
  List<Map<String, dynamic>> _events = const [];

  // Formulário inline: Concentrador (Novo / Editar)
  bool _nasFormOpen = false;
  Map<String, dynamic>? _editingNas;
  bool _nasActive = true;
  final _nasFormKey = GlobalKey<FormState>();
  final _nasNameCtrl = TextEditingController();
  final _nasIpCtrl = TextEditingController();
  final _nasSecretCtrl = TextEditingController();
  final _nasPortCtrl = TextEditingController(text: '3799');
  final _nasTypeCtrl = TextEditingController(text: 'other');
  final _nasDescCtrl = TextEditingController();
  String _nasInitialSnapshot = '';

  final _searchCtrl = TextEditingController();

  // Formulário inline: Novo Evento de Rede
  bool _creatingEvent = false;
  final _eventFormKey = GlobalKey<FormState>();
  final _eventTitleCtrl = TextEditingController();
  final _eventTargetCtrl = TextEditingController();
  final _eventDescCtrl = TextEditingController();
  String _eventInitialSnapshot = '';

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

  List<TextEditingController> get _eventControllers => [
        _eventTitleCtrl,
        _eventTargetCtrl,
        _eventDescCtrl,
      ];

  @override
  void initState() {
    super.initState();
    for (final c in [..._nasControllers, ..._eventControllers]) {
      c.addListener(_syncGuard);
    }
    _load();
  }

  @override
  void dispose() {
    widget.guard.clear();
    _searchCtrl.dispose();
    for (final c in [..._nasControllers, ..._eventControllers]) {
      c.dispose();
    }
    super.dispose();
  }

  String _nasSnapshot() => [
        _nasActive.toString(),
        ..._nasControllers.map((c) => c.text.trim()),
      ].join('|');

  String _eventSnapshot() => _eventControllers.map((c) => c.text.trim()).join('|');

  String _attrsSnapshot() =>
      _editingAttrs.map((a) => '${a['attribute']}:${a['op']}:${a['value']}').join('|');

  void _syncGuard() {
    if (!mounted) return;
    if (_nasFormOpen) {
      widget.guard.update(
        isDirty: _nasSnapshot() != _nasInitialSnapshot,
        onSave: _saveNas,
        onDiscard: _closeSubFormsDirect,
      );
    } else if (_creatingEvent) {
      widget.guard.update(
        isDirty: _eventSnapshot() != _eventInitialSnapshot,
        onSave: _saveEvent,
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
    _nasFormOpen = false;
    _editingNas = null;
    _nasActive = true;
    _creatingEvent = false;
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
    if (nextTab == _activeTab &&
        !_nasFormOpen &&
        !_creatingEvent &&
        _editingProfile == null) {
      return;
    }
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
      final eventsRes = await api.get('/api/network/events') as List;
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
        _events = eventsRes.cast<Map<String, dynamic>>();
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

  Future<void> _checkFirstConnections() async {
    try {
      final res = await widget.session.api
          .post('/api/network/check-first-connections') as Map<String, dynamic>;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            '${res['checkedContracts']} verificado(s), ${res['activatedDetected']} ativação(ões) detectada(s).',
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

  void _openCreateNas() {
    _editingNas = null;
    _nasActive = true;
    _nasNameCtrl.clear();
    _nasIpCtrl.clear();
    _nasSecretCtrl.clear();
    _nasPortCtrl.text = '3799';
    _nasTypeCtrl.text = 'other';
    _nasDescCtrl.clear();
    _formError = null;
    _editingProfile = null;
    _creatingEvent = false;
    _nasFormOpen = true;
    _activeTab = 1;
    _nasInitialSnapshot = _nasSnapshot();
    widget.guard.clear();
    setState(() {});
  }

  void _openEditNas(Map<String, dynamic> nas) {
    _editingNas = nas;
    _nasActive = nas['active'] != false;
    _nasNameCtrl.text = nas['name']?.toString() ?? '';
    _nasIpCtrl.text = nas['ipAddress']?.toString() ?? '';
    _nasSecretCtrl.clear();
    _nasPortCtrl.text = (nas['coaPort'] ?? 3799).toString();
    _nasTypeCtrl.text = nas['nasType']?.toString() ?? 'other';
    _nasDescCtrl.text = nas['description']?.toString() ?? '';
    _formError = null;
    _editingProfile = null;
    _creatingEvent = false;
    _nasFormOpen = true;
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
      final secret = _nasSecretCtrl.text.trim();
      final nasType = _nasTypeCtrl.text.trim();
      if (_editingNas != null) {
        await widget.session.api.put(
          '/api/network/nas/${_editingNas!['id']}',
          body: {
            'name': _nasNameCtrl.text.trim(),
            if (secret.isNotEmpty) 'secret': secret,
            'coaPort': int.tryParse(_nasPortCtrl.text.trim()) ?? 3799,
            'nasType': nasType.isEmpty ? 'other' : nasType,
            'description': _nasDescCtrl.text.trim(),
            'active': _nasActive,
          },
        );
      } else {
        await widget.session.api.post(
          '/api/network/nas',
          body: {
            'name': _nasNameCtrl.text.trim(),
            'ipAddress': _nasIpCtrl.text.trim(),
            'secret': secret,
            'coaPort': int.tryParse(_nasPortCtrl.text.trim()) ?? 3799,
            'nasType': nasType.isEmpty ? 'other' : nasType,
            'description': _nasDescCtrl.text.trim(),
          },
        );
      }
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

  void _openCreateEvent() {
    _eventTitleCtrl.clear();
    _eventTargetCtrl.clear();
    _eventDescCtrl.clear();
    _formError = null;
    _editingProfile = null;
    _nasFormOpen = false;
    _editingNas = null;
    _creatingEvent = true;
    _activeTab = widget.session.isAdmin ? 4 : 3;
    _eventInitialSnapshot = _eventSnapshot();
    widget.guard.clear();
    setState(() {});
  }

  Future<bool> _saveEvent() async {
    if (!(_eventFormKey.currentState?.validate() ?? false)) return false;
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final target = _eventTargetCtrl.text.trim();
      final desc = _eventDescCtrl.text.trim();
      await widget.session.api.post(
        '/api/network/events',
        body: {
          'title': _eventTitleCtrl.text.trim(),
          if (target.isNotEmpty) 'affectedTarget': target,
          if (desc.isNotEmpty) 'description': desc,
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

  Future<void> _resolveEvent(String eventId) async {
    try {
      await widget.session.api.post('/api/network/events/$eventId/resolve', body: {});
      await _load();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
      );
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
    _nasFormOpen = false;
    _editingNas = null;
    _creatingEvent = false;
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

  Widget _buildNetworkSearchField() {
    return TextField(
      controller: _searchCtrl,
      onChanged: (_) => setState(() {}),
      decoration: InputDecoration(
        hintText: 'Filtrar por login, IP ou MAC...',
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final isAdmin = widget.session.isAdmin;
    final tabs = <({String code, String label})>[
      (code: 'sessions', label: 'Conectados (${_sessions.length})'),
      (code: 'nas', label: 'Concentradores (${_nasList.length})'),
      if (isAdmin) (code: 'profiles', label: 'Perfis'),
      (code: 'postAuth', label: 'Autenticações'),
      (code: 'events', label: 'Eventos (${_events.length})'),
    ];
    final safeTab = _activeTab >= tabs.length ? 0 : _activeTab;
    final activeCode = tabs[safeTab].code;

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
              if (!_nasFormOpen && !_creatingEvent && _editingProfile == null)
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _load,
                      icon: const Icon(Icons.refresh, size: 18),
                      label: const Text('Atualizar'),
                    ),
                    if (widget.session.canManageNetwork) ...[
                      OutlinedButton.icon(
                        onPressed: _checkFirstConnections,
                        icon: const Icon(Icons.sync, size: 18),
                        label: const Text('Verificar 1ª Conexão'),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: _openCreateEvent,
                        icon: const Icon(Icons.event_note_outlined, size: 18),
                        label: const Text('Novo Evento'),
                      ),
                    ],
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
              for (var i = 0; i < tabs.length; i++)
                ChoiceChip(
                  label: Text(tabs[i].label),
                  selected: safeTab == i,
                  onSelected: (_) => _switchTab(i),
                ),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _nasFormOpen
                    ? _buildNasForm()
                    : _creatingEvent
                        ? _buildCreateEventForm()
                        : _editingProfile != null
                            ? _buildEditProfileForm()
                            : _buildTabContent(activeCode),
          ),
        ],
      ),
    );
  }

  Widget _buildTabContent(String tabCode) {
    final query = _searchCtrl.text.trim().toLowerCase();

    if (tabCode == 'sessions') {
      final filtered = query.isEmpty
          ? _sessions
          : _sessions.where((s) {
              final user = s['username']?.toString().toLowerCase() ?? '';
              final ip = s['framedIpAddress']?.toString().toLowerCase() ?? '';
              final mac = s['callingStationId']?.toString().toLowerCase() ?? '';
              final nas = s['nasIpAddress']?.toString().toLowerCase() ?? '';
              return user.contains(query) ||
                  ip.contains(query) ||
                  mac.contains(query) ||
                  nas.contains(query);
            }).toList();

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildNetworkSearchField(),
          const SizedBox(height: 12),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Text(
                      _sessions.isEmpty
                          ? 'Nenhum cliente conectado no momento.'
                          : 'Nenhuma sessão encontrada.',
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final s = filtered[idx];
                      return Card(
                        child: ListTile(
                          leading: Icon(
                            Icons.wifi_tethering,
                            color: ErpTheme.accentForBrightness(
                              context,
                              const Color(0xFF059669),
                            ),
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
                                  onPressed: () =>
                                      _disconnectUser(s['username'].toString()),
                                  child: const Text('Desconectar'),
                                )
                              : null,
                        ),
                      );
                    },
                  ),
          ),
        ],
      );
    }

    if (tabCode == 'nas') {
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
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ErpTheme.statusChip(
                    n['active'] == true ? 'Ativo' : 'Inativo',
                    n['active'] == true
                        ? const Color(0xFF059669)
                        : const Color(0xFF64748B),
                  ),
                  if (widget.session.isAdmin) ...[
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'Editar',
                      icon: const Icon(Icons.edit_outlined, size: 20),
                      onPressed: () => _openEditNas(n),
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
    }

    if (tabCode == 'profiles') {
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

    if (tabCode == 'events') {
      if (_events.isEmpty) {
        return const Center(child: Text('Nenhum evento registrado.'));
      }
      return ListView.separated(
        itemCount: _events.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (_, idx) {
          final ev = _events[idx];
          final isOpen = ev['status']?.toString() == 'OPEN';
          return Card(
            child: ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              title: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ErpTheme.statusChip(
                    isOpen ? 'Aberto' : 'Encerrado',
                    isOpen ? const Color(0xFFDC2626) : const Color(0xFF059669),
                  ),
                  Text(
                    ev['title']?.toString() ?? '',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              subtitle: Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (ev['affectedTarget'] != null &&
                        ev['affectedTarget'].toString().isNotEmpty)
                      Text('Alvo: ${ev['affectedTarget']}'),
                    if (ev['description'] != null &&
                        ev['description'].toString().isNotEmpty)
                      Text(ev['description'].toString()),
                    Text(
                      'Início: ${ev['startedAt']}'
                      '${ev['resolvedAt'] != null ? ' • Fim: ${ev['resolvedAt']}' : ''}',
                      style: TextStyle(color: ErpTheme.mutedText(context), fontSize: 12),
                    ),
                  ],
                ),
              ),
              trailing: (isOpen && widget.session.canManageNetwork)
                  ? OutlinedButton(
                      onPressed: () => _resolveEvent(ev['id'].toString()),
                      child: const Text('Encerrar'),
                    )
                  : null,
            ),
          );
        },
      );
    }

    final filteredPostAuth = query.isEmpty
        ? _postAuth
        : _postAuth.where((p) {
            final user = p['username']?.toString().toLowerCase() ?? '';
            final mac = p['callingStationId']?.toString().toLowerCase() ?? '';
            final reply = p['reply']?.toString().toLowerCase() ?? '';
            return user.contains(query) || mac.contains(query) || reply.contains(query);
          }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildNetworkSearchField(),
        const SizedBox(height: 12),
        Expanded(
          child: filteredPostAuth.isEmpty
              ? const Center(child: Text('Nenhum registro de autenticação.'))
              : ListView.separated(
                  itemCount: filteredPostAuth.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 8),
                  itemBuilder: (_, idx) {
                    final p = filteredPostAuth[idx];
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
                        subtitle:
                            Text('${p['callingStationId'] ?? '-'} • ${p['authDate']}'),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildCreateEventForm() {
    return SingleChildScrollView(
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Form(
                key: _eventFormKey,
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
                          'Novo Evento de Rede',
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
                      controller: _eventTitleCtrl,
                      decoration: const InputDecoration(labelText: 'Título / Ocorrência'),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _eventTargetCtrl,
                      decoration: const InputDecoration(
                        labelText: 'OLT / POP / Concentrador afetado (opcional)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _eventDescCtrl,
                      decoration: const InputDecoration(labelText: 'Descrição (opcional)'),
                      maxLines: 3,
                    ),
                    const SizedBox(height: 20),
                    Row(
                      children: [
                        FilledButton(
                          onPressed: _saving ? null : () => _saveEvent(),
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

  Widget _buildNasForm() {
    final isEdit = _editingNas != null;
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
                        Expanded(
                          child: Text(
                            isEdit ? 'Editar Concentrador' : 'Novo Concentrador',
                            style: const TextStyle(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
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
                      readOnly: isEdit,
                      decoration: InputDecoration(
                        labelText: 'IP',
                        helperText: isEdit ? 'IP não pode ser alterado após o cadastro' : null,
                      ),
                      validator: (v) =>
                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _nasSecretCtrl,
                      decoration: InputDecoration(
                        labelText: isEdit
                            ? 'Novo Secret (deixe em branco para manter)'
                            : 'Secret',
                      ),
                      obscureText: true,
                      validator: isEdit
                          ? null
                          : (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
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
                    if (isEdit) ...[
                      const SizedBox(height: 8),
                      SwitchListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Concentrador ativo'),
                        value: _nasActive,
                        onChanged: (v) {
                          setState(() => _nasActive = v);
                          _syncGuard();
                        },
                      ),
                    ],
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
