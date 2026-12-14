import 'package:flutter/material.dart';
import 'browser_bridge.dart';

enum _UnsavedDecision { cancel, discard, save }

class UnsavedChangesController extends ChangeNotifier {
  bool _isDirty = false;
  Future<bool> Function()? _onSave;
  VoidCallback? _onDiscard;

  bool get isDirty => _isDirty;

  void update({
    required bool isDirty,
    required Future<bool> Function() onSave,
    VoidCallback? onDiscard,
  }) {
    final changed = _isDirty != isDirty;
    _isDirty = isDirty;
    _onSave = onSave;
    _onDiscard = onDiscard;
    setBeforeUnloadPrompt(_isDirty);
    if (changed) {
      notifyListeners();
    }
  }

  void clear() {
    final changed = _isDirty;
    _isDirty = false;
    _onSave = null;
    _onDiscard = null;
    setBeforeUnloadPrompt(false);
    if (changed) {
      notifyListeners();
    }
  }

  Future<bool> confirmNavigation(BuildContext context) async {
    if (!_isDirty) {
      return true;
    }

    final decision = await showDialog<_UnsavedDecision>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Alterações não salvas'),
        content: const Text('Deseja salvar as alterações antes de sair?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, _UnsavedDecision.cancel),
            child: const Text('Continuar editando'),
          ),
          OutlinedButton(
            onPressed: () => Navigator.pop(ctx, _UnsavedDecision.discard),
            child: const Text('Sair sem salvar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, _UnsavedDecision.save),
            child: const Text('Salvar e sair'),
          ),
        ],
      ),
    );

    if (decision == null || decision == _UnsavedDecision.cancel) {
      return false;
    }

    if (decision == _UnsavedDecision.discard) {
      final discardCb = _onDiscard;
      clear();
      discardCb?.call();
      return true;
    }

    // Salvar e sair: só prossegue se validação e API retornarem true
    final saveCb = _onSave;
    if (saveCb == null) {
      clear();
      return true;
    }
    final ok = await saveCb();
    if (ok) {
      clear();
      return true;
    }
    return false;
  }
}
