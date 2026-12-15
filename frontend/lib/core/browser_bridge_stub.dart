final Map<String, String> _memoryStorage = <String, String>{};

void setBrowserTitle(String title) {}

void setBeforeUnloadPrompt(bool enabled) {}

String? readLocalStorage(String key) => _memoryStorage[key];

void writeLocalStorage(String key, String value) {
  _memoryStorage[key] = value;
}

void removeLocalStorage(String key) {
  _memoryStorage.remove(key);
}

void syncDocumentColorScheme(String themeModeName) {}
