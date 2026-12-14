import 'package:flutter/material.dart';
import 'core/api_client.dart';
import 'core/responsive_shell.dart';
import 'core/session_store.dart';
import 'core/theme.dart';
import 'features/auth/initial_setup_screen.dart';
import 'features/auth/login_screen.dart';

void main() {
  final apiClient = ApiClient();
  final sessionStore = SessionStore(apiClient);
  sessionStore.initialize();
  runApp(ErpIspApp(session: sessionStore));
}

class ErpIspApp extends StatelessWidget {
  final SessionStore session;

  const ErpIspApp({super.key, required this.session});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([session.branding, session.theme]),
      builder: (context, _) {
        return MaterialApp(
          title: session.branding.providerName,
          debugShowCheckedModeBanner: false,
          theme: ErpTheme.light(),
          darkTheme: ErpTheme.dark(),
          themeMode: session.theme.mode,
          home: ListenableBuilder(
            listenable: session,
            builder: (context, _) {
              if (session.isCheckingSetup) {
                return const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                );
              }
              if (session.isAuthenticated) {
                return ResponsiveShell(session: session);
              }
              if (session.setupRequired) {
                return InitialSetupScreen(session: session);
              }
              return LoginScreen(session: session);
            },
          ),
        );
      },
    );
  }
}
