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
