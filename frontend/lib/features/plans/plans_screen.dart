import 'package:flutter/material.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/unsaved_changes_controller.dart';

class PlansScreen extends StatefulWidget {
  final SessionStore session;
  final UnsavedChangesController guard;

  const PlansScreen({
    super.key,
    required this.session,
    required this.guard,
  });

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  bool _loading = true;
  String? _error;
  List<Map<String, dynamic>> _plans = const [];

  bool _formOpen = false;
  Map<String, dynamic>? _editingPlan;
  final _formKey = GlobalKey<FormState>();
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _downMbpsCtrl = TextEditingController();
  final _upMbpsCtrl = TextEditingController();
  final _priceCtrl = TextEditingController();
  bool _symmetric = false;
  bool _active = true;

  String _initialSnapshot = '';
  bool _saving = false;
  String? _formError;

  List<TextEditingController> get _controllers => [
        _codeCtrl,
        _nameCtrl,
        _downMbpsCtrl,
        _upMbpsCtrl,
        _priceCtrl,
      ];

  @override
  void initState() {
    super.initState();
    for (final c in _controllers) {
      c.addListener(_syncGuard);
    }
    _load();
  }

  @override
  void dispose() {
    widget.guard.clear();
    for (final c in _controllers) {
      c.dispose();
    }
    super.dispose();
  }

  String _snapshot() {
    final effectiveUp =
        _symmetric ? _downMbpsCtrl.text.trim() : _upMbpsCtrl.text.trim();
    return [
      _active.toString(),
      _codeCtrl.text.trim(),
      _nameCtrl.text.trim(),
      _downMbpsCtrl.text.trim(),
      effectiveUp,
      _priceCtrl.text.trim(),
    ].join('|');
  }

  void _syncGuard() {
    if (!mounted || !_formOpen) return;
    widget.guard.update(
      isDirty: _snapshot() != _initialSnapshot,
      onSave: _saveForm,
      onDiscard: _closeFormDirect,
    );
  }

  void _openForm({Map<String, dynamic>? existing}) {
    final downText = existing != null
        ? ((existing['downloadKbps'] as num) / 1024).round().toString()
        : '';
    final upText = existing != null
        ? ((existing['uploadKbps'] as num) / 1024).round().toString()
        : '';

    _editingPlan = existing;
    _codeCtrl.text = existing?['code']?.toString() ?? '';
    _nameCtrl.text = existing?['name']?.toString() ?? '';
    _downMbpsCtrl.text = downText;
    _upMbpsCtrl.text = upText;
    _symmetric = existing != null && downText.isNotEmpty && downText == upText;
    _priceCtrl.text = existing?['monthlyPrice']?.toString() ?? '';
    _active = existing?['active'] != false;
    _formError = null;
    _initialSnapshot = _snapshot();
    setState(() => _formOpen = true);
    widget.guard.clear();
  }

  void _toggleSymmetric(bool value) {
    setState(() {
      _symmetric = value;
      if (value &&
          _downMbpsCtrl.text.trim().isEmpty &&
          _upMbpsCtrl.text.trim().isNotEmpty) {
        _downMbpsCtrl.text = _upMbpsCtrl.text.trim();
      }
      _upMbpsCtrl.text = _downMbpsCtrl.text.trim();
    });
    _syncGuard();
  }

  void _showCodeHelp() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Código do plano'),
        content: const Text(
          'Identificador único usado na rede para vincular o perfil do plano '
          '(ex.: FIBRA_300, FIBRA_1000).\n\n'
          'Não é o ID do banco (gerado automaticamente). Espaços são convertidos '
          'para maiúsculas com "_". Após criar, só o nome comercial pode ser alterado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }

  void _closeFormDirect() {
    _formOpen = false;
    _editingPlan = null;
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
      final downMbps = int.tryParse(_downMbpsCtrl.text.trim()) ?? 1;
      final upMbps = _symmetric
          ? downMbps
          : (int.tryParse(_upMbpsCtrl.text.trim()) ?? 1);
      final downKbps = (downMbps * 1024).clamp(128, 100000000);
      final upKbps = (upMbps * 1024).clamp(128, 100000000);
      final price = double.tryParse(_priceCtrl.text.trim().replaceAll(',', '.')) ?? 0.0;

      if (_editingPlan != null) {
        await widget.session.api.put(
          '/api/plans/${_editingPlan!['id']}',
          body: {
            'name': _nameCtrl.text.trim(),
            'downloadKbps': downKbps,
            'uploadKbps': upKbps,
            'monthlyPrice': price,
            'active': _active,
          },
        );
      } else {
        await widget.session.api.post(
          '/api/plans',
          body: {
            'code': _codeCtrl.text.trim(),
            'name': _nameCtrl.text.trim(),
            'downloadKbps': downKbps,
            'uploadKbps': upKbps,
            'monthlyPrice': price,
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
      final res = await widget.session.api.get('/api/plans') as List;
      if (!mounted) return;
      setState(() {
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
                  onPressed: () => _openForm(),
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
                              final price = (num.tryParse(p['monthlyPrice'].toString()) ?? 0)
                                  .toStringAsFixed(2);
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
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                          color: ErpTheme.accentForBrightness(
                                            context,
                                            const Color(0xFF059669),
                                          ),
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
                                          onPressed: () => _openForm(existing: p),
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

  Widget _buildInlineForm() {
    final isEdit = _editingPlan != null;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 520),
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
                    isEdit ? 'Editar Plano' : 'Novo Plano',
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (_formError != null) ...[
                          ErpTheme.errorBanner(_formError!),
                          const SizedBox(height: 12),
                        ],
                        Row(
                          children: [
                            Expanded(
                              child: TextFormField(
                                controller: _codeCtrl,
                                readOnly: isEdit,
                                style: isEdit
                                    ? TextStyle(color: ErpTheme.mutedText(context))
                                    : null,
                                decoration: InputDecoration(
                                  labelText: 'Código',
                                  hintText: isEdit ? null : 'Ex.: FIBRA_1000',
                                  fillColor: isEdit
                                      ? Theme.of(context)
                                          .disabledColor
                                          .withValues(alpha: 0.08)
                                      : null,
                                  suffixIcon: IconButton(
                                    icon: const Icon(Icons.help_outline, size: 18),
                                    tooltip: 'O que é o código?',
                                    onPressed: _showCodeHelp,
                                  ),
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: TextFormField(
                                controller: _priceCtrl,
                                decoration:
                                    const InputDecoration(labelText: 'Valor Mensal (R\$)'),
                                keyboardType:
                                    const TextInputType.numberWithOptions(decimal: true),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _nameCtrl,
                          decoration: const InputDecoration(labelText: 'Nome'),
                          validator: (v) =>
                              (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                        ),
                        const SizedBox(height: 8),
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          title: const Text('Simétrico'),
                          value: _symmetric,
                          onChanged: _toggleSymmetric,
                        ),
                        const SizedBox(height: 8),
                        if (_symmetric)
                          TextFormField(
                            controller: _downMbpsCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Velocidade (Mbps)',
                              hintText: 'Ex.: 1000',
                            ),
                            keyboardType: TextInputType.number,
                            validator: (v) =>
                                (int.tryParse(v?.trim() ?? '') ?? 0) <= 0 ? 'Inválido' : null,
                          )
                        else
                          Row(
                            children: [
                              Expanded(
                                child: TextFormField(
                                  controller: _downMbpsCtrl,
                                  decoration:
                                      const InputDecoration(labelText: 'Download (Mbps)'),
                                  keyboardType: TextInputType.number,
                                  validator: (v) =>
                                      (int.tryParse(v?.trim() ?? '') ?? 0) <= 0
                                          ? 'Inválido'
                                          : null,
                                ),
                              ),
                              const SizedBox(width: 12),
                              Expanded(
                                child: TextFormField(
                                  controller: _upMbpsCtrl,
                                  decoration:
                                      const InputDecoration(labelText: 'Upload (Mbps)'),
                                  keyboardType: TextInputType.number,
                                  validator: (v) =>
                                      (int.tryParse(v?.trim() ?? '') ?? 0) <= 0
                                          ? 'Inválido'
                                          : null,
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
                        const SizedBox(height: 20),
                        Row(
                          children: [
                            FilledButton(
                              onPressed: _saving ? null : () => _saveForm(),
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
              ),
            ],
          ),
        ),
      ),
    );
  }
}
