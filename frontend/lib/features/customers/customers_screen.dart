import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';

class CustomersScreen extends StatefulWidget {
  final SessionStore session;

  const CustomersScreen({super.key, required this.session});

  @override
  State<CustomersScreen> createState() => _CustomersScreenState();
}

class _CustomersScreenState extends State<CustomersScreen> {
  final _searchCtrl = TextEditingController();
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _customers = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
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

  Future<void> _showCustomerDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final addresses =
        (existing?['addresses'] as List?)?.cast<Map<String, dynamic>>() ?? const [];
    final existingAddr = addresses.isNotEmpty ? addresses.first : null;

    String personType = existing?['personType']?.toString() ?? 'PF';
    bool active = existing?['active'] != false;
    final docCtrl = TextEditingController(text: existing?['document']?.toString() ?? '');
    final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');
    final phoneCtrl = TextEditingController(text: existing?['phone']?.toString() ?? '');
    final emailCtrl = TextEditingController(text: existing?['email']?.toString() ?? '');

    final streetCtrl = TextEditingController(text: existingAddr?['street']?.toString() ?? '');
    final numCtrl = TextEditingController(text: existingAddr?['number']?.toString() ?? '');
    final neighCtrl = TextEditingController(text: existingAddr?['neighborhood']?.toString() ?? '');
    final cityCtrl = TextEditingController(text: existingAddr?['city']?.toString() ?? '');
    final stateCtrl = TextEditingController(text: existingAddr?['state']?.toString() ?? 'SP');
    final zipCtrl = TextEditingController(text: existingAddr?['zipCode']?.toString() ?? '');
    final refCtrl = TextEditingController(text: existingAddr?['reference']?.toString() ?? '');
    final latCtrl = TextEditingController(text: existingAddr?['latitude']?.toString() ?? '');
    final lonCtrl = TextEditingController(text: existingAddr?['longitude']?.toString() ?? '');
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(isEdit ? 'Editar Cliente' : 'Novo Cliente'),
          content: SizedBox(
            width: 540,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 100,
                          child: DropdownButtonFormField<String>(
                            initialValue: personType,
                            decoration: const InputDecoration(labelText: 'Tipo'),
                            items: const [
                              DropdownMenuItem(value: 'PF', child: Text('PF')),
                              DropdownMenuItem(value: 'PJ', child: Text('PJ')),
                            ],
                            onChanged: isEdit
                                ? null
                                : (v) => setModalState(() => personType = v ?? 'PF'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: docCtrl,
                            enabled: !isEdit,
                            decoration: InputDecoration(
                              labelText: personType == 'PF' ? 'CPF' : 'CNPJ',
                            ),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Nome / Razão Social'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: phoneCtrl,
                            decoration: const InputDecoration(labelText: 'Telefone'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: emailCtrl,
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
                        value: active,
                        onChanged: (v) => setModalState(() => active = v),
                      ),
                    ],
                    const Divider(height: 24),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Endereço',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: TextFormField(
                            controller: streetCtrl,
                            decoration: const InputDecoration(labelText: 'Logradouro'),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: numCtrl,
                            decoration: const InputDecoration(labelText: 'Número'),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: neighCtrl,
                            decoration: const InputDecoration(labelText: 'Bairro'),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: cityCtrl,
                            decoration: const InputDecoration(labelText: 'Cidade'),
                            validator: (v) =>
                                (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 72,
                          child: TextFormField(
                            controller: stateCtrl,
                            decoration: const InputDecoration(labelText: 'UF'),
                            validator: (v) =>
                                (v == null || v.trim().length != 2) ? 'UF' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        SizedBox(
                          width: 140,
                          child: TextFormField(
                            controller: zipCtrl,
                            decoration: const InputDecoration(labelText: 'CEP'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: refCtrl,
                            decoration: const InputDecoration(labelText: 'Complemento / Referência'),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: latCtrl,
                            decoration: const InputDecoration(labelText: 'Latitude (opcional)'),
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                              decimal: true,
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: lonCtrl,
                            decoration: const InputDecoration(labelText: 'Longitude (opcional)'),
                            keyboardType: const TextInputType.numberWithOptions(
                              signed: true,
                              decimal: true,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
                try {
                  final lat = latCtrl.text.trim().isEmpty
                      ? null
                      : double.parse(latCtrl.text.trim().replaceAll(',', '.'));
                  final lon = lonCtrl.text.trim().isEmpty
                      ? null
                      : double.parse(lonCtrl.text.trim().replaceAll(',', '.'));
                  final addrPayload = {
                    'label': existingAddr?['label']?.toString() ?? 'Instalação',
                    'street': streetCtrl.text.trim(),
                    'number': numCtrl.text.trim(),
                    'neighborhood': neighCtrl.text.trim(),
                    'city': cityCtrl.text.trim(),
                    'state': stateCtrl.text.trim().toUpperCase(),
                    'zipCode': zipCtrl.text.trim(),
                    'reference': refCtrl.text.trim(),
                    'latitude': lat,
                    'longitude': lon,
                  };

                  if (isEdit) {
                    final cid = existing['id'].toString();
                    await widget.session.api.put(
                      '/api/customers/$cid',
                      body: {
                        'name': nameCtrl.text.trim(),
                        'phone': phoneCtrl.text.trim(),
                        'email': emailCtrl.text.trim(),
                        'active': active,
                      },
                    );
                    if (existingAddr != null) {
                      await widget.session.api.put(
                        '/api/customers/$cid/addresses/${existingAddr['id']}',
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
                        'personType': personType,
                        'document': docCtrl.text.trim(),
                        'name': nameCtrl.text.trim(),
                        'phone': phoneCtrl.text.trim(),
                        'email': emailCtrl.text.trim(),
                        'initialAddress': addrPayload,
                      },
                    );
                  }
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

    if (saved == true) _load();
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
                'Clientes',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 260,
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
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: () => _showCustomerDialog(),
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
                                        onPressed: () => _showCustomerDialog(existing: c),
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
}
