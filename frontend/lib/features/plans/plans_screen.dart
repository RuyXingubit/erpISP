import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';

class PlansScreen extends StatefulWidget {
  final SessionStore session;

  const PlansScreen({super.key, required this.session});

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _plans = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await widget.session.api.get('/api/plans') as List;
      if (!mounted) return;
      setState(() {
        _plans = res.cast<Map<String, dynamic>>();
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

  Future<void> _showPlanDialog({Map<String, dynamic>? existing}) async {
    final isEdit = existing != null;
    final isBlockProfile = existing?['blockProfile'] == true;
    final codeCtrl = TextEditingController(text: existing?['code']?.toString() ?? '');
    final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');
    final downMbpsCtrl = TextEditingController(
      text: existing != null
          ? ((existing['downloadKbps'] as num) / 1024).round().toString()
          : '500',
    );
    final upMbpsCtrl = TextEditingController(
      text: existing != null
          ? ((existing['uploadKbps'] as num) / 1024).round().toString()
          : '250',
    );
    final priceCtrl = TextEditingController(
      text: existing?['monthlyPrice']?.toString() ?? '99.90',
    );

    final attrs = <Map<String, String>>[];
    if (existing != null && existing['radiusAttributes'] is List) {
      for (final raw in (existing['radiusAttributes'] as List)) {
        final m = raw as Map<String, dynamic>;
        attrs.add({
          'attribute': m['attribute']?.toString() ?? '',
          'op': m['op']?.toString() ?? ':=',
          'value': m['value']?.toString() ?? '',
        });
      }
    } else {
      attrs.add({'attribute': 'Mikrotik-Rate-Limit', 'op': ':=', 'value': '500M/250M'});
    }

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(
            isBlockProfile
                ? 'Editar Perfil RADIUS de Bloqueio'
                : (isEdit ? 'Editar Plano' : 'Novo Plano de Velocidade'),
          ),
          content: SizedBox(
            width: 600,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: codeCtrl,
                          enabled: !isEdit,
                          decoration: const InputDecoration(
                            labelText: 'Código Grupo RADIUS (ex: FIBRA_500M)',
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: priceCtrl,
                          enabled: !isBlockProfile,
                          decoration: const InputDecoration(labelText: 'Mensalidade (R\$)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Nome Comercial'),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: downMbpsCtrl,
                          decoration: const InputDecoration(labelText: 'Download (Mbps)'),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                          controller: upMbpsCtrl,
                          decoration: const InputDecoration(labelText: 'Upload (Mbps)'),
                          keyboardType: TextInputType.number,
                        ),
                      ),
                    ],
                  ),
                  const Divider(height: 28),
                  const Text(
                    'Atributos RADIUS do Grupo (radgroupreply)',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      ActionChip(
                        label: const Text('Preset MikroTik'),
                        onPressed: () {
                          final d = downMbpsCtrl.text.trim();
                          final u = upMbpsCtrl.text.trim();
                          setModalState(() {
                            attrs
                              ..clear()
                              ..add({
                                'attribute': 'Mikrotik-Rate-Limit',
                                'op': ':=',
                                'value': '${d}M/${u}M',
                              });
                          });
                        },
                      ),
                      ActionChip(
                        label: const Text('Preset Huawei BNG'),
                        onPressed: () {
                          final dBps = (int.tryParse(downMbpsCtrl.text.trim()) ?? 100) * 1048576;
                          final uBps = (int.tryParse(upMbpsCtrl.text.trim()) ?? 50) * 1048576;
                          setModalState(() {
                            attrs
                              ..clear()
                              ..add({
                                'attribute': 'Huawei-Input-Average-Rate',
                                'op': ':=',
                                'value': '$uBps',
                              })
                              ..add({
                                'attribute': 'Huawei-Output-Average-Rate',
                                'op': ':=',
                                'value': '$dBps',
                              });
                          });
                        },
                      ),
                      ActionChip(
                        label: const Text('Preset Pool Bloqueio'),
                        onPressed: () {
                          setModalState(() {
                            attrs
                              ..clear()
                              ..add({
                                'attribute': 'Framed-Pool',
                                'op': ':=',
                                'value': 'pool_bloqueio',
                              });
                          });
                        },
                      ),
                      TextButton.icon(
                        onPressed: () => setModalState(
                          () => attrs.add({'attribute': '', 'op': ':=', 'value': ''}),
                        ),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('Adicionar Atributo'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ...attrs.asMap().entries.map((entry) {
                    final idx = entry.key;
                    final item = entry.value;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              key: ValueKey('attr_${idx}_${item['attribute']}'),
                              initialValue: item['attribute'],
                              decoration: const InputDecoration(labelText: 'Attribute'),
                              onChanged: (v) => item['attribute'] = v,
                            ),
                          ),
                          const SizedBox(width: 8),
                          SizedBox(
                            width: 72,
                            child: DropdownButtonFormField<String>(
                              initialValue: item['op'] ?? ':=',
                              decoration: const InputDecoration(labelText: 'Op'),
                              items: const [
                                DropdownMenuItem(value: ':=', child: Text(':=')),
                                DropdownMenuItem(value: '=', child: Text('=')),
                                DropdownMenuItem(value: '+=', child: Text('+=')),
                              ],
                              onChanged: (v) => setModalState(() => item['op'] = v ?? ':='),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            flex: 3,
                            child: TextFormField(
                              key: ValueKey('val_${idx}_${item['value']}'),
                              initialValue: item['value'],
                              decoration: const InputDecoration(labelText: 'Value'),
                              onChanged: (v) => item['value'] = v,
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () => setModalState(() => attrs.removeAt(idx)),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                try {
                  final downKbps =
                      ((int.tryParse(downMbpsCtrl.text.trim()) ?? 1) * 1024).clamp(128, 100000000);
                  final upKbps =
                      ((int.tryParse(upMbpsCtrl.text.trim()) ?? 1) * 1024).clamp(128, 100000000);
                  final price =
                      double.tryParse(priceCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;

                  if (isEdit) {
                    await widget.session.api.put(
                      '/api/plans/${existing['id']}',
                      body: {
                        'name': nameCtrl.text.trim(),
                        'downloadKbps': downKbps,
                        'uploadKbps': upKbps,
                        'monthlyPrice': price,
                        'active': true,
                        'radiusAttributes': attrs,
                      },
                    );
                  } else {
                    await widget.session.api.post(
                      '/api/plans',
                      body: {
                        'code': codeCtrl.text.trim(),
                        'name': nameCtrl.text.trim(),
                        'downloadKbps': downKbps,
                        'uploadKbps': upKbps,
                        'monthlyPrice': price,
                        'radiusAttributes': attrs,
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
              child: const Text('Salvar e Sincronizar RADIUS'),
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
          Row(
            children: [
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Catálogo de Planos & Perfil de Bloqueio RADIUS',
                      style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                    ),
                    Text(
                      'Configure atributos livres para qualquer fabricante de concentrador (MikroTik, Huawei, Cisco, VyOS).',
                      style: TextStyle(color: Color(0xFF64748B)),
                    ),
                  ],
                ),
              ),
              if (widget.session.isAdmin)
                FilledButton.icon(
                  onPressed: () => _showPlanDialog(),
                  icon: const Icon(Icons.add),
                  label: const Text('Novo Plano'),
                ),
            ],
          ),
          const SizedBox(height: 20),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Text('Erro: $_error'))
                    : ListView.separated(
                        itemCount: _plans.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 10),
                        itemBuilder: (context, index) {
                          final p = _plans[index];
                          final isBlock = p['blockProfile'] == true;
                          final attrs =
                              (p['radiusAttributes'] as List?)?.cast<Map<String, dynamic>>() ?? [];

                          return Card(
                            color: isBlock ? const Color(0xFFFFFBEB) : Colors.white,
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            ErpTheme.statusChip(
                                              p['code']?.toString() ?? '',
                                              isBlock
                                                  ? const Color(0xFFD97706)
                                                  : const Color(0xFF1D4ED8),
                                            ),
                                            const SizedBox(width: 10),
                                            Text(
                                              p['name']?.toString() ?? '',
                                              style: const TextStyle(
                                                fontSize: 16,
                                                fontWeight: FontWeight.bold,
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 8),
                                        Wrap(
                                          spacing: 8,
                                          runSpacing: 6,
                                          children: attrs
                                              .map(
                                                (a) => Chip(
                                                  visualDensity: VisualDensity.compact,
                                                  label: Text(
                                                    '${a['attribute']} ${a['op']} ${a['value']}',
                                                    style: const TextStyle(
                                                      fontFamily: 'monospace',
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ),
                                              )
                                              .toList(),
                                        ),
                                      ],
                                    ),
                                  ),
                                  Column(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (!isBlock)
                                        Text(
                                          'R\$ ${(num.tryParse(p['monthlyPrice'].toString()) ?? 0).toStringAsFixed(2)}/mês',
                                          style: const TextStyle(
                                            fontSize: 16,
                                            fontWeight: FontWeight.bold,
                                            color: Color(0xFF059669),
                                          ),
                                        ),
                                      if (widget.session.isAdmin)
                                        TextButton.icon(
                                          onPressed: () => _showPlanDialog(existing: p),
                                          icon: const Icon(Icons.edit_outlined, size: 16),
                                          label: const Text('Configurar'),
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
}
