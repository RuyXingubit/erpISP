import 'dart:js_interop';
import 'package:web/web.dart' as web;

bool _promptEnabled = false;
bool _listenerAttached = false;

void setBrowserTitle(String title) {
  final clean = title.trim();
  if (clean.isNotEmpty) {
    web.document.title = clean;
  }
}

void setBeforeUnloadPrompt(bool enabled) {
  _promptEnabled = enabled;
  if (!_listenerAttached) {
    _listenerAttached = true;
    web.window.addEventListener(
      'beforeunload',
      ((web.BeforeUnloadEvent event) {
        if (_promptEnabled) {
          event.preventDefault();
          event.returnValue = '';
        }
      }).toJS,
    );
  }
}

String? readLocalStorage(String key) {
  try {
    return web.window.localStorage.getItem(key);
  } catch (_) {
    return null;
  }
}

void writeLocalStorage(String key, String value) {
  try {
    web.window.localStorage.setItem(key, value);
  } catch (_) {}
}

void removeLocalStorage(String key) {
  try {
    web.window.localStorage.removeItem(key);
  } catch (_) {}
}

void syncDocumentColorScheme(String themeModeName) {
  try {
    final scheme = switch (themeModeName) {
      'light' => 'light',
      'dark' => 'dark',
      _ => 'light dark',
    };
    web.document.documentElement?.setAttribute('data-theme', themeModeName);
    (web.document.documentElement as web.HTMLElement?)?.style.setProperty('color-scheme', scheme);
  } catch (_) {}
}
