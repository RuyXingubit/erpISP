import 'package:flutter_test/flutter_test.dart';
import 'package:erpisp_web/core/api_client.dart';
import 'package:erpisp_web/core/session_store.dart';
import 'package:erpisp_web/main.dart';

void main() {
  testWidgets('Renderiza tela de Primeiro Acesso quando setupRequired = true', (WidgetTester tester) async {
    final session = SessionStore(ApiClient(), initialSetupRequired: true);
    await tester.pumpWidget(ErpIspApp(session: session));

    expect(find.text('Primeiro Acesso — Setup Inicial'), findsOneWidget);
    expect(find.text('Concluir Setup e Acessar Painel'), findsOneWidget);
  });

  testWidgets('Renderiza tela de login do erpISP quando já inicializado', (WidgetTester tester) async {
    final session = SessionStore(ApiClient(), initialSetupRequired: false);
    await tester.pumpWidget(ErpIspApp(session: session));

    expect(find.text('erpISP'), findsOneWidget);
    expect(find.text('Entrar no Painel'), findsOneWidget);
  });
}
