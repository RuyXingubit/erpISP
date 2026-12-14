import 'package:flutter/material.dart';
import 'browser_bridge.dart';

class ThemeStore extends ChangeNotifier {
  static const String _storageKey = 'erpisp_theme_mode';

  ThemeMode _mode;

  ThemeStore({ThemeMode? initialMode})
      : _mode = initialMode ?? _parseMode(readLocalStorage(_storageKey)) {
    syncDocumentColorScheme(_mode.name);
  }

  ThemeMode get mode => _mode;

  void setMode(ThemeMode next) {
    if (_mode == next) return;
    _mode = next;
    writeLocalStorage(_storageKey, next.name);
    syncDocumentColorScheme(next.name);
    notifyListeners();
  }

  static ThemeMode _parseMode(String? raw) {
    return switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  }

  static IconData iconFor(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => Icons.light_mode_outlined,
      ThemeMode.dark => Icons.dark_mode_outlined,
      ThemeMode.system => Icons.brightness_auto_outlined,
    };
  }

  static String labelFor(ThemeMode mode) {
    return switch (mode) {
      ThemeMode.light => 'Claro',
      ThemeMode.dark => 'Escuro',
      ThemeMode.system => 'Sistema',
    };
  }
}

class ThemeModeButton extends StatelessWidget {
  final ThemeStore themeStore;
  final bool outlined;

  const ThemeModeButton({
    super.key,
    required this.themeStore,
    this.outlined = false,
  });

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: themeStore,
      builder: (context, _) {
        final current = themeStore.mode;
        final tooltip = 'Tema: ${ThemeStore.labelFor(current)}';
        final icon = Icon(ThemeStore.iconFor(current), size: 18);

        return PopupMenuButton<ThemeMode>(
          tooltip: tooltip,
          initialValue: current,
          onSelected: themeStore.setMode,
          position: PopupMenuPosition.under,
          itemBuilder: (context) => [
            _buildMenuItem(context, ThemeMode.system, current),
            _buildMenuItem(context, ThemeMode.light, current),
            _buildMenuItem(context, ThemeMode.dark, current),
          ],
          child: outlined
              ? Container(
                  height: 36,
                  width: 38,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(
                      color: Theme.of(context).colorScheme.outline,
                    ),
                  ),
                  child: icon,
                )
              : Padding(
                  padding: const EdgeInsets.all(8),
                  child: icon,
                ),
        );
      },
    );
  }

  PopupMenuItem<ThemeMode> _buildMenuItem(
    BuildContext context,
    ThemeMode option,
    ThemeMode current,
  ) {
    final selected = option == current;
    final primary = Theme.of(context).colorScheme.primary;
    return PopupMenuItem<ThemeMode>(
      value: option,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            ThemeStore.iconFor(option),
            size: 18,
            color: selected ? primary : null,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              ThemeStore.labelFor(option),
              style: TextStyle(
                fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                color: selected ? primary : null,
              ),
            ),
          ),
          if (selected) Icon(Icons.check, size: 16, color: primary),
        ],
      ),
    );
  }
}
