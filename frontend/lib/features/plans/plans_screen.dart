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
        // Exibe apenas planos comerciais (o perfil técnico de bloqueio fica em Rede)
        _plans = res
            .cast<Map<String, dynamic>>()
            .where((p) => p['blockProfile'] != true)
            .toList();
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
    final codeCtrl = TextEditingController(text: existing?['code']?.toString() ?? '');
    final nameCtrl = TextEditingController(text: existing?['name']?.toString() ?? '');
    final downMbpsCtrl = TextEditingController(
      text: existing != null
          ? ((existing['downloadKbps'] as num) / 1024).round().toString()
          : '',
    );
    final upMbpsCtrl = TextEditingController(
      text: existing != null
          ? ((existing['uploadKbps'] as num) / 1024).round().toString()
          : '',
    );
    final priceCtrl = TextEditingController(
      text: existing?['monthlyPrice']?.toString() ?? '',
    );
    bool active = existing?['active'] != false;
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          title: Text(isEdit ? 'Editar Plano' : 'Novo Plano'),
          content: SizedBox(
            width: 440,
            child: Form(
              key: formKey,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: codeCtrl,
                          enabled: !isEdit,
                          decoration: const InputDecoration(labelText: 'Código'),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: priceCtrl,
                          decoration: const InputDecoration(labelText: 'Valor Mensal (R\$)'),
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: 'Nome'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: downMbpsCtrl,
                          decoration: const InputDecoration(labelText: 'Download (Mbps)'),
                          keyboardType: TextInputType.number,
                          validator: (v) =>
                              (int.tryParse(v?.trim() ?? '') ?? 0) <= 0 ? 'Inválido' : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: upMbpsCtrl,
                          decoration: const InputDecoration(labelText: 'Upload (Mbps)'),
                          keyboardType: TextInputType.number,
                          validator: (v) =>
                              (int.tryParse(v?.trim() ?? '') ?? 0) <= 0 ? 'Inválido' : null,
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
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(
              onPressed: () async {
                if (!formKey.currentState!.validate()) return;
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
                        'active': active,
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
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Planos',
                  style: TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
                ),
              ),
              if (widget.session.isAdmin)
                FilledButton.icon(
                  onPressed: () => _showPlanDialog(),
                  icon: const Icon(Icons.add, size: 18),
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
                    : _plans.isEmpty
                        ? const Center(child: Text('Nenhum plano cadastrado.'))
                        : ListView.separated(
                            itemCount: _plans.length,
                            separatorBuilder: (_, _) => const SizedBox(height: 8),
                            itemBuilder: (context, index) {
                              final p = _plans[index];
                              final downMbps = ((p['downloadKbps'] as num) / 1024).round();
                              final upMbps = ((p['uploadKbps'] as num) / 1024).round();
                              final price =
                                  (num.tryParse(p['monthlyPrice'].toString()) ?? 0).toStringAsFixed(2);
                              final active = p['active'] != false;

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
                                          p['name']?.toString() ?? '',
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
                                        'R\$ ${price.replaceAll('.', ',')}/mês',
                                        style: const TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: Color(0xFF059669),
                                        ),
                                      ),
                                    ],
                                  ),
                                  subtitle: Padding(
                                    padding: const EdgeInsets.only(top: 4),
                                    child: Text(
                                      '${p['code']} • $downMbps Mbps download / $upMbps Mbps upload',
                                    ),
                                  ),
                                  trailing: widget.session.isAdmin
                                      ? IconButton(
                                          tooltip: 'Editar',
                                          icon: const Icon(Icons.edit_outlined, size: 20),
                                          onPressed: () => _showPlanDialog(existing: p),
                                        )
                                      : null,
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
