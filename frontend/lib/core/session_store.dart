import 'package:flutter/foundation.dart';
import 'api_client.dart';

class UserProfile {
  final String id;
  final String email;
  final String fullName;
  final String role;

  const UserProfile({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
  });

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    return UserProfile(
      id: json['id'].toString(),
      email: json['email']?.toString() ?? '',
      fullName: json['fullName']?.toString() ?? '',
      role: json['role']?.toString() ?? 'SUPORTE',
    );
  }
}

class SessionStore extends ChangeNotifier {
  final ApiClient api;
  UserProfile? _user;
  bool _loading = false;
  bool _checkingSetup = false;
  bool _setupRequired = false;

  SessionStore(this.api, {bool initialSetupRequired = false})
      : _setupRequired = initialSetupRequired {
    api.onUnauthorized = logout;
  }

  UserProfile? get user => _user;
  bool get isAuthenticated => _user != null;
  bool get isLoading => _loading;
  bool get isCheckingSetup => _checkingSetup;
  bool get setupRequired => _setupRequired;

  bool get isAdmin => _user?.role == 'ADMIN';
  bool get canManageBilling => _user?.role == 'ADMIN' || _user?.role == 'FINANCEIRO';
  bool get canManageNetwork => _user?.role == 'ADMIN' || _user?.role == 'SUPORTE';

  Future<void> checkSetupStatus() async {
    _checkingSetup = true;
    notifyListeners();
    try {
      final data = await api.get('/api/auth/setup-status') as Map<String, dynamic>;
      _setupRequired = data['setupRequired'] == true;
    } catch (_) {
      // Caso a API ainda esteja iniciando, mantém tela de login/rechecagem acessível
    } finally {
      _checkingSetup = false;
      notifyListeners();
    }
  }

  Future<void> completeInitialSetup({
    required String setupToken,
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
          'fullName': fullName.trim(),
          'email': email.trim(),
          'password': password,
        },
      ) as Map<String, dynamic>;
      _applyLoginResponse(data);
      _setupRequired = false;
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
    } finally {
      _loading = false;
      notifyListeners();
    }
  }

  void _applyLoginResponse(Map<String, dynamic> data) {
    final token = data['accessToken']?.toString();
    if (token == null || token.isEmpty) {
      throw const ApiException(500, 'Token de acesso ausente na resposta.');
    }
    api.setAccessToken(token);
    _user = UserProfile.fromJson(data['user'] as Map<String, dynamic>);
  }

  void logout() {
    api.setAccessToken(null);
    _user = null;
    notifyListeners();
  }
}
