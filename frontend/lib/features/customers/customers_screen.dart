import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/unsaved_changes_controller.dart';

class CustomersScreen extends StatefulWidget {
  final SessionStore session;
  final UnsavedChangesController guard;

  const CustomersScreen({
    super.key,
    required this.session,
    required this.guard,
  });

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _searchCtrl = TextEditingController();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _customers = const [];

  // Estado do formulário inline
  bool _formOpen = false;
  Map<String, dynamic>? _editingCustomer;
  Map<String, dynamic>? _editingAddress;
  final _formKey = GlobalKey<FormState>();

  String _personType = 'PF';
  bool _active = true;
  final _docCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _streetCtrl = TextEditingController();
  final _numCtrl = TextEditingController();
  final _neighCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _stateCtrl = TextEditingController(text: 'SP');
  final _zipCtrl = TextEditingController();
  final _refCtrl = TextEditingController();
  final _latCtrl = TextEditingController();
  final _lonCtrl = TextEditingController();

  String _initialSnapshot = '';
  bool _saving = false;
  String? _formError;

  List<TextEditingController> get _formControllers => [
        _docCtrl,
        _nameCtrl,
        _phoneCtrl,
        _emailCtrl,
        _streetCtrl,
        _numCtrl,
        _neighCtrl,
        _cityCtrl,
        _stateCtrl,
        _zipCtrl,
        _refCtrl,
        _latCtrl,
        _lonCtrl,
      ];

  @override
  void initState() {
    super.initState();
    for (final c in _formControllers) {
      c.addListener(_syncGuard);
    }
    _load();
  }

  @override
  void dispose() {
    widget.guard.clear();
    _searchCtrl.dispose();
    for (final c in _formControllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _computeSnapshot() {
    return [
      _personType,
      _active.toString(),
      ..._formControllers.map((c) => c.text.trim()),
    ].join('|');
  }

  void _syncGuard() {
    if (!mounted || !_formOpen) return;
    final dirty = _computeSnapshot() != _initialSnapshot;
    widget.guard.update(
      isDirty: dirty,
      onSave: _saveForm,
      onDiscard: _closeFormDirect,
    );
  }

  void _openForm({Map<String, dynamic>? existing}) {
    final addresses =
        (existing?['addresses'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final addr = addresses.isNotEmpty ? addresses.first : null;

    _editingCustomer = existing;
    _editingAddress = addr;
    _personType = existing?['personType']?.toString() ?? 'PF';
    _active = existing?['active'] != false;
    _docCtrl.text = existing?['document']?.toString() ?? '';
    _nameCtrl.text = existing?['name']?.toString() ?? '';
    _phoneCtrl.text = existing?['phone']?.toString() ?? '';
    _emailCtrl.text = existing?['email']?.toString() ?? '';

    _streetCtrl.text = addr?['street']?.toString() ?? '';
    _numCtrl.text = addr?['number']?.toString() ?? '';
    _neighCtrl.text = addr?['neighborhood']?.toString() ?? '';
    _cityCtrl.text = addr?['city']?.toString() ?? '';
    _stateCtrl.text = addr?['state']?.toString() ?? 'SP';
    _zipCtrl.text = addr?['zipCode']?.toString() ?? '';
    _refCtrl.text = addr?['reference']?.toString() ?? '';
    _latCtrl.text = addr?['latitude']?.toString() ?? '';
    _lonCtrl.text = addr?['longitude']?.toString() ?? '';

    _formError = null;
    _initialSnapshot = _computeSnapshot();
    setState(() => _formOpen = true);
    widget.guard.clear();
  }

  void _closeFormDirect() {
    _formOpen = false;
    _editingCustomer = null;
    _editingAddress = null;
    _formError = null;
    widget.guard.clear();
    if (mounted) setState(() {});
  }

  Future<void> _requestCloseForm() async {
    final allowed = await widget.guard.confirmNavigation(context);
    if (!allowed || !mounted) return;
    _closeFormDirect();
  }

  Future<bool> _saveForm() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      return false;
    }
    setState(() {
      _saving = true;
      _formError = null;
    });
    try {
      final lat = _latCtrl.text.trim().isEmpty
          ? null
          : double.parse(_latCtrl.text.trim().replaceAll(',', '.'));
      final lon = _lonCtrl.text.trim().isEmpty
          ? null
          : double.parse(_lonCtrl.text.trim().replaceAll(',', '.'));
      final addrPayload = {
        'label': _editingAddress?['label']?.toString() ?? 'Instalação',
        'street': _streetCtrl.text.trim(),
        'number': _numCtrl.text.trim(),
        'neighborhood': _neighCtrl.text.trim(),
        'city': _cityCtrl.text.trim(),
        'state': _stateCtrl.text.trim().toUpperCase(),
        'zipCode': _zipCtrl.text.trim(),
        'reference': _refCtrl.text.trim(),
        'latitude': lat,
        'longitude': lon,
      };

      if (_editingCustomer != null) {
        final cid = _editingCustomer!['id'].toString();
        await widget.session.api.put(
          '/api/customers/$cid',
          body: {
            'name': _nameCtrl.text.trim(),
            'phone': _phoneCtrl.text.trim(),
            'email': _emailCtrl.text.trim(),
            'active': _active,
          },
        );
        if (_editingAddress != null) {
          await widget.session.api.put(
            '/api/customers/$cid/addresses/${_editingAddress!['id']}',
            body: addrPayload,
          );
        } else {
          await widget.session.api.post(
            '/api/customers/$cid/addresses',
            body: addrPayload,
          );
        }
      } else {
        await widget.session.api.post(
          '/api/customers',
          body: {
            'personType': _personType,
            'document': _docCtrl.text.trim(),
            'name': _nameCtrl.text.trim(),
            'phone': _phoneCtrl.text.trim(),
            'email': _emailCtrl.text.trim(),
            'initialAddress': addrPayload,
          },
        );
      }
      _saving = false;
      _closeFormDirect();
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

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.session.api.get(
        '/api/customers',
        query: {'q': _searchCtrl.text},
      ) as List;
      if (!mounted) return;
      setState(() {
        _customers = res.cast<Map<String, dynamic>>();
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

  Future<void> _openMap(dynamic lat, dynamic lon) async {
    final uri = Uri.parse('https://www.google.com/maps/search/?api=1&query=$lat,$lon');
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    if (_formOpen) {
      return _buildInlineForm();
    }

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
                'Clientes',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 260),
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Buscar por nome ou CPF/CNPJ',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        suffixIcon: _searchCtrl.text.isNotEmpty
                            ? IconButton(
                                icon: const Icon(Icons.clear, size: 18),
                                onPressed: () {
                                  _searchCtrl.clear();
                                  _load();
                                },
                              )
                            : null,
                      ),
                      onSubmitted: (_) => _load(),
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: () => _openForm(),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Novo Cliente'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text('Erro: $_error'))
                    : _customers.isEmpty
                        ? const Center(child: Text('Nenhum cliente cadastrado.'))
                        : ListView.separated(
                            itemCount: _customers.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final c = _customers[index];
                              final addresses =
                                  (c['addresses'] as List?)?.cast<Map<String, dynamic>>() ?? [];
                              final addr = addresses.isNotEmpty ? addresses.first : null;
                              final hasCoords = addr != null &&
                                  addr['latitude'] != null &&
                                  addr['longitude'] != null;
                              final active = c['active'] != false;

                              return Card(
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 16,
                                    vertical: 6,
                                  ),
                                  title: Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          c['name']?.toString() ?? '',
                                          style: const TextStyle(fontWeight: FontWeight.bold),
                                        ),
                                      ),
                                      if (!active)
                                        Padding(
                                          padding: const EdgeInsets.only(right: 8),
                                          child: ErpTheme.statusChip(
                                            'Inativo',
                                            const Color(0xFF64748B),
                                          ),
                                        ),
                                      Text(
                                        c['document']?.toString() ?? '',
                                        style: const TextStyle(
                                          fontSize: 13,
                                          color: Color(0xFF475569),
                                          fontFamily: 'monospace',
                                        ),
                                      ),
                                    ],
                                  ),
                                  subtitle: addr != null
                                      ? Padding(
                                          padding: const EdgeInsets.only(top: 4),
                                          child: Text(
                                            '${addr['street']}, ${addr['number']} - ${addr['neighborhood']}, ${addr['city']}/${addr['state']}'
                                            '${(c['phone'] != null && c['phone'].toString().isNotEmpty) ? ' • ${c['phone']}' : ''}',
                                          ),
                                        )
                                      : null,
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (hasCoords)
                                        IconButton(
                                          tooltip: 'Abrir no Mapa',
                                          icon: const Icon(Icons.place_outlined, size: 20),
                                          onPressed: () =>
                                              _openMap(addr['latitude'], addr['longitude']),
                                        ),
                                      IconButton(
                                        tooltip: 'Editar',
                                        icon: const Icon(Icons.edit_outlined, size: 20),
                                        onPressed: () => _openForm(existing: c),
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

  Widget _buildInlineForm() {
    final isEdit = _editingCustomer != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    onPressed: _requestCloseForm,
                    icon: const Icon(Icons.arrow_back),
                    tooltip: 'Voltar',
                  ),
                  const SizedBox(width: 4),
                  Text(
                    isEdit ? 'Editar Cliente' : 'Novo Cliente',
                    style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: LayoutBuilder(
                      builder: (context, constraints) {
                        final compact = constraints.maxWidth < 460;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_formError != null) ...[
                              Container(
                                padding: const EdgeInsets.all(12),
                                decoration: BoxDecoration(
                                  color: const Color(0xFFFEF2F2),
                                  borderRadius: BorderRadius.circular(8),
                                  border: Border.all(color: const Color(0xFFFECACA)),
                                ),
                                child: Text(
                                  _formError!,
                                  style: const TextStyle(color: Color(0xFFB91C1C), fontSize: 13),
                                ),
                              ),
                              const SizedBox(height: 16),
                            ],
                            Row(
                              children: [
                                SizedBox(
                                  width: 110,
                                  child: DropdownButtonFormField<String>(
                                    initialValue: _personType,
                                    decoration: const InputDecoration(labelText: 'Tipo'),
                                    items: const [
                                      DropdownMenuItem(value: 'PF', child: Text('PF')),
                                      DropdownMenuItem(value: 'PJ', child: Text('PJ')),
                                    ],
                                    onChanged: isEdit
                                        ? null
                                        : (v) {
                                            setState(() => _personType = v ?? 'PF');
                                            _syncGuard();
                                          },
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _docCtrl,
                                    enabled: !isEdit,
                                    decoration: InputDecoration(
                                      labelText: _personType == 'PF' ? 'CPF' : 'CNPJ',
                                    ),
                                    validator: (v) =>
                                        (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _nameCtrl,
                              decoration: const InputDecoration(labelText: 'Nome / Razão Social'),
                              validator: (v) =>
                                  (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                            ),
                            const SizedBox(height: 12),
                            if (compact) ...[
                              TextFormField(
                                controller: _phoneCtrl,
                                decoration: const InputDecoration(labelText: 'Telefone'),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _emailCtrl,
                                decoration: const InputDecoration(labelText: 'E-mail'),
                              ),
                            ] else
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _phoneCtrl,
                                      decoration: const InputDecoration(labelText: 'Telefone'),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _emailCtrl,
                                      decoration: const InputDecoration(labelText: 'E-mail'),
                                    ),
                                  ),
                                ],
                              ),
                            if (isEdit) ...[
                              const SizedBox(height: 8),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('Ativo'),
                                value: _active,
                                onChanged: (v) {
                                  setState(() => _active = v);
                                  _syncGuard();
                                },
                              ),
                            ],
                            const Divider(height: 28),
                            const Text(
                              'Endereço',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  flex: 3,
                                  child: TextFormField(
                                    controller: _streetCtrl,
                                    decoration: const InputDecoration(labelText: 'Logradouro'),
                                    validator: (v) =>
                                        (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _numCtrl,
                                    decoration: const InputDecoration(labelText: 'Número'),
                                    validator: (v) =>
                                        (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            if (compact) ...[
                              TextFormField(
                                controller: _neighCtrl,
                                decoration: const InputDecoration(labelText: 'Bairro'),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                              ),
                              const SizedBox(height: 12),
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _cityCtrl,
                                      decoration: const InputDecoration(labelText: 'Cidade'),
                                      validator: (v) =>
                                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  SizedBox(
                                    width: 80,
                                    child: TextFormField(
                                      controller: _stateCtrl,
                                      decoration: const InputDecoration(labelText: 'UF'),
                                      validator: (v) =>
                                          (v == null || v.trim().length != 2) ? 'UF' : null,
                                    ),
                                  ),
                                ],
                              ),
                            ] else
                              Row(
                                children: [
                                  Expanded(
                                    child: TextFormField(
                                      controller: _neighCtrl,
                                      decoration: const InputDecoration(labelText: 'Bairro'),
                                      validator: (v) =>
                                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _cityCtrl,
                                      decoration: const InputDecoration(labelText: 'Cidade'),
                                      validator: (v) =>
                                          (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  SizedBox(
                                    width: 80,
                                    child: TextFormField(
                                      controller: _stateCtrl,
                                      decoration: const InputDecoration(labelText: 'UF'),
                                      validator: (v) =>
                                          (v == null || v.trim().length != 2) ? 'UF' : null,
                                    ),
                                  ),
                                ],
                              ),
                            const SizedBox(height: 12),
                            if (compact) ...[
                              TextFormField(
                                controller: _zipCtrl,
                                decoration: const InputDecoration(labelText: 'CEP'),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _refCtrl,
                                decoration:
                                    const InputDecoration(labelText: 'Complemento / Referência'),
                              ),
                            ] else
                              Row(
                                children: [
                                  SizedBox(
                                    width: 150,
                                    child: TextFormField(
                                      controller: _zipCtrl,
                                      decoration: const InputDecoration(labelText: 'CEP'),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: TextFormField(
                                      controller: _refCtrl,
                                      decoration: const InputDecoration(
                                        labelText: 'Complemento / Referência',
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextFormField(
                                    controller: _latCtrl,
                                    decoration:
                                        const InputDecoration(labelText: 'Latitude (opcional)'),
                                    keyboardType: const TextInputType.numberWithOptions(
                                      signed: true,
                                      decimal: true,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: TextFormField(
                                    controller: _lonCtrl,
                                    decoration:
                                        const InputDecoration(labelText: 'Longitude (opcional)'),
                                    keyboardType: const TextInputType.numberWithOptions(
                                      signed: true,
                                      decimal: true,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 22),
                            Row(
                              children: [
                                FilledButton(
                                  onPressed: _saving ? null : () => _saveForm(),
                                  child: _saving
                                      ? const SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : const Text('Salvar'),
                                ),
                                const SizedBox(width: 12),
                                TextButton(
                                  onPressed: _requestCloseForm,
                                  child: const Text('Cancelar'),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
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
