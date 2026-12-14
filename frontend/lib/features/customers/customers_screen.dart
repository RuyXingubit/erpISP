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
    final uri = Uri.parse(
      'https://www.openstreetmap.org/?mlat=$lat&mlon=$lon#map=18/$lat/$lon',
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _showCreateDialog() async {
    String personType = 'PF';
    final docCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final emailCtrl = TextEditingController();
    final streetCtrl = TextEditingController();
    final numCtrl = TextEditingController();
    final neighCtrl = TextEditingController();
    final cityCtrl = TextEditingController();
    final stateCtrl = TextEditingController(text: 'SP');
    final zipCtrl = TextEditingController();
    final refCtrl = TextEditingController();
    final latCtrl = TextEditingController();
    final lonCtrl = TextEditingController();
    final formKey = GlobalKey<FormState>();

    final created = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: const Text('Novo Cliente + Endereço de Instalação'),
          content: SizedBox(
            width: 560,
            child: Form(
              key: formKey,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        SizedBox(
                          width: 110,
                          child: DropdownButtonFormField<String>(
                            initialValue: personType,
                            decoration: const InputDecoration(labelText: 'Tipo'),
                            items: const [
                              DropdownMenuItem(value: 'PF', child: Text('PF')),
                              DropdownMenuItem(value: 'PJ', child: Text('PJ')),
                            ],
                            onChanged: (v) => setModalState(() => personType = v ?? 'PF'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: docCtrl,
                            decoration: InputDecoration(
                              labelText: personType == 'PF' ? 'CPF (11 dígitos)' : 'CNPJ (14 dígitos)',
                            ),
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(labelText: 'Nome Completo / Razão Social'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: phoneCtrl,
                            decoration: const InputDecoration(labelText: 'WhatsApp / Telefone'),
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
                    const Divider(height: 28),
                    const Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        'Endereço e Coordenadas de Instalação',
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
                            decoration: const InputDecoration(labelText: 'Rua / Logradouro'),
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: numCtrl,
                            decoration: const InputDecoration(labelText: 'Número'),
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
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
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: cityCtrl,
                            decoration: const InputDecoration(labelText: 'Cidade'),
                            validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        SizedBox(
                          width: 80,
                          child: TextFormField(
                            controller: stateCtrl,
                            decoration: const InputDecoration(labelText: 'UF'),
                            validator: (v) => (v == null || v.trim().length != 2) ? 'UF' : null,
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
                            decoration: const InputDecoration(labelText: 'Referência / CTO'),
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
                            decoration: const InputDecoration(
                              labelText: 'Latitude (ex: -23.5505199)',
                              prefixIcon: Icon(Icons.location_on_outlined),
                            ),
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
                            decoration: const InputDecoration(
                              labelText: 'Longitude (ex: -46.6333094)',
                              prefixIcon: Icon(Icons.explore_outlined),
                            ),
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
                  await widget.session.api.post(
                    '/api/customers',
                    body: {
                      'personType': personType,
                      'document': docCtrl.text.trim(),
                      'name': nameCtrl.text.trim(),
                      'phone': phoneCtrl.text.trim(),
                      'email': emailCtrl.text.trim(),
                      'initialAddress': {
                        'label': 'Instalação',
                        'street': streetCtrl.text.trim(),
                        'number': numCtrl.text.trim(),
                        'neighborhood': neighCtrl.text.trim(),
                        'city': cityCtrl.text.trim(),
                        'state': stateCtrl.text.trim().toUpperCase(),
                        'zipCode': zipCtrl.text.trim(),
                        'reference': refCtrl.text.trim(),
                        'latitude': lat,
                        'longitude': lon,
                      },
                    },
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                    );
                  }
                }
              },
              child: const Text('Salvar Cliente'),
            ),
          ],
        ),
      ),
    );

    if (created == true) _load();
  }

  Future<void> _showCoordinatesDialog(String customerId, Map<String, dynamic> address) async {
    final latCtrl = TextEditingController(text: address['latitude']?.toString() ?? '');
    final lonCtrl = TextEditingController(text: address['longitude']?.toString() ?? '');
    final refCtrl = TextEditingController(text: address['reference']?.toString() ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Atualizar Coordenadas GPS'),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: latCtrl,
                decoration: const InputDecoration(labelText: 'Latitude (-90 a 90)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: lonCtrl,
                decoration: const InputDecoration(labelText: 'Longitude (-180 a 180)'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: refCtrl,
                decoration: const InputDecoration(labelText: 'Referência / CTO'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          FilledButton(
            onPressed: () async {
              try {
                final lat = latCtrl.text.trim().isEmpty
                    ? null
                    : double.parse(latCtrl.text.trim().replaceAll(',', '.'));
                final lon = lonCtrl.text.trim().isEmpty
                    ? null
                    : double.parse(lonCtrl.text.trim().replaceAll(',', '.'));
                await widget.session.api.patch(
                  '/api/customers/$customerId/addresses/${address['id']}/coordinates',
                  body: {
                    'latitude': lat,
                    'longitude': lon,
                    'reference': refCtrl.text.trim(),
                  },
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) {
                  ScaffoldMessenger.of(ctx).showSnackBar(
                    SnackBar(content: Text(e.toString()), backgroundColor: Colors.red),
                  );
                }
              }
            },
            child: const Text('Atualizar GPS'),
          ),
        ],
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
              const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Clientes & Localização GPS',
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    'Cadastro PF/PJ e endereços de instalação com latitude e longitude.',
                    style: TextStyle(color: Color(0xFF64748B)),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 260,
                    child: TextField(
                      controller: _searchCtrl,
                      decoration: InputDecoration(
                        hintText: 'Buscar nome ou CPF/CNPJ...',
                        prefixIcon: const Icon(Icons.search, size: 18),
                        suffixIcon: IconButton(
                          icon: const Icon(Icons.arrow_forward, size: 18),
                          onPressed: _load,
                        ),
                      ),
                      onSubmitted: (_) => _load(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton.icon(
                    onPressed: _showCreateDialog,
                    icon: const Icon(Icons.person_add_alt_1),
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
                        ? const Center(
                            child: Text('Nenhum cliente encontrado. Clique em "Novo Cliente".'),
                          )
                        : ListView.separated(
                            itemCount: _customers.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 10),
                            itemBuilder: (context, index) {
                              final c = _customers[index];
                              final addresses =
                                  (c['addresses'] as List?)?.cast<Map<String, dynamic>>() ?? [];
                              final firstAddr = addresses.isNotEmpty ? addresses.first : null;
                              final hasCoords = firstAddr != null &&
                                  firstAddr['latitude'] != null &&
                                  firstAddr['longitude'] != null;

                              return Card(
                                child: Padding(
                                  padding: const EdgeInsets.all(16),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          ErpTheme.statusChip(
                                            c['personType']?.toString() ?? 'PF',
                                            const Color(0xFF1D4ED8),
                                          ),
                                          const SizedBox(width: 10),
                                          Expanded(
                                            child: Text(
                                              c['name']?.toString() ?? '',
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ),
                                          Text(
                                            'Doc: ${c['document']}',
                                            style: const TextStyle(
                                              color: Color(0xFF475569),
                                              fontFamily: 'monospace',
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (firstAddr != null) ...[
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 12,
                                          runSpacing: 8,
                                          crossAxisAlignment: WrapCrossAlignment.center,
                                          children: [
                                            Text(
                                              '${firstAddr['street']}, ${firstAddr['number']} - ${firstAddr['neighborhood']}, ${firstAddr['city']}/${firstAddr['state']}',
                                              style: const TextStyle(color: Color(0xFF475569)),
                                            ),
                                            if (hasCoords)
                                              ActionChip(
                                                avatar: const Icon(Icons.map_outlined, size: 16),
                                                label: Text(
                                                  'GPS: ${firstAddr['latitude']}, ${firstAddr['longitude']}',
                                                  style: const TextStyle(fontSize: 12),
                                                ),
                                                onPressed: () => _openMap(
                                                  firstAddr['latitude'],
                                                  firstAddr['longitude'],
                                                ),
                                              )
                                            else
                                              const Text(
                                                'Sem coordenadas GPS',
                                                style: TextStyle(
                                                  fontSize: 12,
                                                  color: Color(0xFFD97706),
                                                ),
                                              ),
                                            TextButton.icon(
                                              onPressed: () => _showCoordinatesDialog(
                                                c['id'].toString(),
                                                firstAddr,
                                              ),
                                              icon: const Icon(Icons.my_location, size: 16),
                                              label: const Text('Editar GPS'),
                                            ),
                                          ],
                                        ),
                                      ],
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
