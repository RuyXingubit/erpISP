import 'package:flutter/material.dart';
import '../../core/logo_picker_helper.dart';
import '../../core/session_store.dart';
import '../../core/theme.dart';
import '../../core/theme_store.dart';

class InitialSetupScreen extends StatefulWidget {
  final SessionStore session;

  const InitialSetupScreen({super.key, required this.session});

  @override
  State<InitialSetupScreen> createState() => _InitialSetupScreenState();
}

class _InitialSetupScreenState extends State<InitialSetupScreen> {
  final _formKey = GlobalKey<FormState>();
  final _tokenCtrl = TextEditingController();
  final _providerNameCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _confirmPasswordCtrl = TextEditingController();

  PickedLogoFile? _lightLogo;
  PickedLogoFile? _darkLogo;
  bool _logoOnlyHeader = false;
  bool _obscureToken = true;
  String? _error;

  @override
  void dispose() {
    _tokenCtrl.dispose();
    _providerNameCtrl.dispose();
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _confirmPasswordCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _error = null);
    try {
      await widget.session.completeInitialSetup(
        setupToken: _tokenCtrl.text,
        providerName: _providerNameCtrl.text,
        logoOnlyHeader: _logoOnlyHeader,
        lightLogoBase64: _lightLogo?.base64,
        darkLogoBase64: _darkLogo?.base64,
        fullName: _nameCtrl.text,
        email: _emailCtrl.text,
        password: _passwordCtrl.text,
      );
    } catch (e) {
      if (mounted) {
        setState(() => _error = e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Stack(
        children: [
          Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Card(
                  child: Padding(
                    padding: const EdgeInsets.all(28),
                    child: Form(
                      key: _formKey,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const Text(
                            'Configuração Inicial',
                            style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            'Informe o SETUP TOKEN do servidor, os dados do provedor e a conta do administrador.',
                            style: TextStyle(
                              fontSize: 13,
                              color: ErpTheme.mutedText(context),
                            ),
                          ),
                          const SizedBox(height: 20),
                          if (_error != null) ...[
                            ErpTheme.errorBanner(_error!),
                            const SizedBox(height: 16),
                          ],
                      TextFormField(
                        controller: _tokenCtrl,
                        obscureText: _obscureToken,
                        style: const TextStyle(fontFamily: 'monospace'),
                        decoration: InputDecoration(
                          labelText: 'Token',
                          suffixIcon: IconButton(
                            icon: Icon(
                              _obscureToken
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined,
                            ),
                            onPressed: () => setState(() => _obscureToken = !_obscureToken),
                          ),
                        ),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                      ),
                      const Divider(height: 28),
                      const Text(
                        'Provedor',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _providerNameCtrl,
                        decoration: const InputDecoration(labelText: 'Nome do Provedor'),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                      ),
                      const SizedBox(height: 12),
                      LayoutBuilder(
                        builder: (context, constraints) {
                          final lightBtn = OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await pickLogoImage(context);
                              if (picked != null) setState(() => _lightLogo = picked);
                            },
                            icon: const Icon(Icons.light_mode_outlined, size: 16),
                            label: Text(
                              _lightLogo != null ? _lightLogo!.name : 'Logo claro (opcional)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );
                          final darkBtn = OutlinedButton.icon(
                            onPressed: () async {
                              final picked = await pickLogoImage(context);
                              if (picked != null) setState(() => _darkLogo = picked);
                            },
                            icon: const Icon(Icons.dark_mode_outlined, size: 16),
                            label: Text(
                              _darkLogo != null ? _darkLogo!.name : 'Logo escuro (opcional)',
                              overflow: TextOverflow.ellipsis,
                            ),
                          );

                          if (constraints.maxWidth >= 360) {
                            return Row(
                              children: [
                                Expanded(child: lightBtn),
                                const SizedBox(width: 8),
                                Expanded(child: darkBtn),
                              ],
                            );
                          }
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              lightBtn,
                              const SizedBox(height: 8),
                              darkBtn,
                            ],
                          );
                        },
                      ),
                      if (_lightLogo != null || _darkLogo != null)
                        SwitchListTile(
                          contentPadding: EdgeInsets.zero,
                          title: const Text(
                            'Exibir somente o logotipo no cabeçalho',
                            style: TextStyle(fontSize: 13),
                          ),
                          value: _logoOnlyHeader,
                          onChanged: (v) => setState(() => _logoOnlyHeader = v),
                        ),
                      const Divider(height: 28),
                      const Text(
                        'Administrador',
                        style: TextStyle(fontWeight: FontWeight.bold),
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _nameCtrl,
                        decoration: const InputDecoration(labelText: 'Nome'),
                        validator: (v) =>
                            (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _emailCtrl,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(labelText: 'E-mail'),
                        validator: (v) =>
                            (v == null || !v.contains('@')) ? 'E-mail inválido' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _passwordCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: 'Senha (mín. 10 caracteres)'),
                        validator: (v) =>
                            (v == null || v.length < 10) ? 'Mínimo de 10 caracteres' : null,
                      ),
                      const SizedBox(height: 14),
                      TextFormField(
                        controller: _confirmPasswordCtrl,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: 'Confirmar senha'),
                        onFieldSubmitted: (_) => _submit(),
                        validator: (v) =>
                            v != _passwordCtrl.text ? 'As senhas não conferem' : null,
                      ),
                      const SizedBox(height: 22),
                      ListenableBuilder(
                        listenable: widget.session,
                        builder: (context, _) {
                          return FilledButton(
                            onPressed: widget.session.isLoading ? null : _submit,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 12),
                              child: widget.session.isLoading
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : const Text('Concluir'),
                              ),
                            );
                          },
                        ),
                      ],
                    ),
                  ),
                ),
                ),
              ),
            ),
          ),
          Positioned(
            top: 12,
            right: 12,
            child: SafeArea(
              child: ThemeModeButton(themeStore: widget.session.theme),
            ),
          ),
        ],
      ),
    );
  }
}
