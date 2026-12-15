import 'package:flutter/foundation.dart';
import 'api_client.dart';
import 'branding_store.dart';
import 'browser_bridge.dart';
import 'theme_store.dart';

class UserProfile {
  final String id;
  final String email;
  final String fullName;
  final String role;
  final List<String> departments;

  const UserProfile({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    this.departments = const [],
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final role = json['role']?.toString() ?? 'SUPORTE';
    final rawDepts = json['departments'];
    final List<String> parsedDepts;
    if (rawDepts is List) {
      parsedDepts = rawDepts.map((e) => e.toString()).toList();
    } else {
      parsedDepts = switch (role) {
        'ADMIN' => const ['ATENDIMENTO', 'TECNICO', 'FINANCEIRO', 'RETENCAO'],
        'FINANCEIRO' => const ['FINANCEIRO'],
        _ => const ['ATENDIMENTO', 'TECNICO'],
      };
    }
    return UserProfile(
      id: json['id'].toString(),
      email: json['email']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? '',
      role: role,
      departments: parsedDepts,
    );
  }
}

class SessionStore extends ChangeNotifier {
  static const String tokenStorageKey = 'erp_access_token';

  final ApiClient api;
  final BrandingStore branding;
  final ThemeStore theme;
  UserProfile? _user;
  bool _loading = false;
  bool _checkingSetup = false;
  bool _setupRequired = false;

  SessionStore(
    this.api, {
    BrandingStore? brandingStore,
    ThemeStore? themeStore,
    bool initialSetupRequired = false,
  })  : branding = brandingStore ?? BrandingStore(api),
        theme = themeStore ?? ThemeStore(),
        _setupRequired = initialSetupRequired {
    api.onUnauthorized = logout;
  }

  UserProfile? get user => _user;
  bool get isAuthenticated => _user != null;
  bool get isLoading => _loading;
  bool get isCheckingSetup => _checkingSetup;
  bool get setupRequired => _setupRequired;

  static String departmentLabel(String code) {
    return switch (code) {
      'ATENDIMENTO' => 'Atendimento',
      'TECNICO' => 'Técnico',
      'FINANCEIRO' => 'Financeiro',
      'RETENCAO' => 'Retenção',
      _ => code,
    };
  }

  bool get isAdmin => _user?.role == 'ADMIN';
  bool hasDepartment(String dept) =>
      isAdmin || (_user?.departments.contains(dept) ?? false);
  bool get canManageBilling =>
      isAdmin || _user?.role == 'FINANCEIRO' || hasDepartment('FINANCEIRO');
  bool get canManageNetwork =>
      isAdmin || _user?.role == 'SUPORTE' || hasDepartment('TECNICO');
  bool get canManageRetention => isAdmin || hasDepartment('RETENCAO');

  String get departmentsLabel {
    final list = _user?.departments ?? const [];
    if (list.isEmpty) return _user?.role ?? '';
    return list.map(departmentLabel).join(', ');
  }

  Future<void> initialize() async {
    _checkingSetup = true;
    notifyListeners();
    try {
      await Future.wait([
        _fetchSetupStatus(),
        branding.load(),
      ]);
      if (!_setupRequired && _user == null) {
        final savedToken = readLocalStorage(tokenStorageKey);
        if (savedToken != null && savedToken.isNotEmpty) {
          api.setAccessToken(savedToken);
          try {
            final me = await api.get('/api/auth/me');
            if (me is Map<String, dynamic>) {
              _user = UserProfile.fromJson(me);
            } else {
              api.setAccessToken(null);
              removeLocalStorage(tokenStorageKey);
            }
          } catch (_) {
            api.setAccessToken(null);
            removeLocalStorage(tokenStorageKey);
          }
        }
      }
    } finally {
      _checkingSetup = false;
      notifyListeners();
    }
  }

  Future<void> _fetchSetupStatus() async {
    try {
      final data = await api.get('/api/auth/setup-status') as Map<String, dynamic>;
      _setupRequired = data['setupRequired'] == true;
    } catch (_) {}
  }

  Future<void> completeInitialSetup({
    required String setupToken,
    required String providerName,
    required bool logoOnlyHeader,
    String? lightLogoBase64,
    String? darkLogoBase64,
    required String fullName,
    required String email,
    required String password,
  }) async {
    _loading = true;
    notifyListeners();
    try {
      final data = await api.post(
        '/api/auth/setup',
        body: {
          'setupToken': setupToken.trim(),
          'providerName': providerName.trim(),
          'logoOnlyHeader': logoOnlyHeader,
          'lightLogoBase64': lightLogoBase64,
          'darkLogoBase64': darkLogoBase64,
          'fullName': fullName.trim(),
          'email': email.trim(),
          'password': password,
        },
      ) as Map<String, dynamic>;
      _applyLoginResponse(data);
      _setupRequired = false;
      await branding.load();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> login(String email, String password) async {
    _loading = true;
    notifyListeners();
    try {
      final data = await api.post(
        '/api/auth/login',
        body: {'email': email.trim(), 'password': password},
      ) as Map<String, dynamic>;
      _applyLoginResponse(data);
      _setupRequired = false;
      await branding.load();
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> changePassword(String currentPassword, String newPassword) async {
    await api.post(
      '/api/auth/change-password',
      body: {
        'currentPassword': currentPassword,
        'newPassword': newPassword,
      },
    );
  }

  void _applyLoginResponse(Map<String, dynamic> data) {
    final token = data['accessToken']?.toString();
    if (token == null || token.isEmpty) {
      throw const ApiException(500, 'Token de acesso ausente na resposta.');
    }
    api.setAccessToken(token);
    writeLocalStorage(tokenStorageKey, token);
    _user = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
  }

  void clearPersistedSession() {
    removeLocalStorage(tokenStorageKey);
  }

  void logout() {
    clearPersistedSession();
    api.setAccessToken(null);
    _user = null;
    notifyListeners();
  }
}
