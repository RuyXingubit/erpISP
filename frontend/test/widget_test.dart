import 'package:flutter_test/flutter_test.dart';
import 'package:erpisp_web/core/api_client.dart';
import 'package:erpisp_web/core/session_store.dart';
import 'package:erpisp_web/main.dart';

void main() {
  testWidgets('Exibe tela de configuração inicial quando setupRequired = true', (WidgetTester tester) async {
    final session = SessionStore(ApiClient(), initialSetupRequired: true);
    await tester.pumpWidget(ErpIspApp(session: session));

    expect(find.text('Configuração Inicial'), findsOneWidget);
    expect(find.text('Concluir'), findsOneWidget);
  });

  testWidgets('Exibe tela de login quando sistema já está inicializado', (WidgetTester tester) async {
    final session = SessionStore(ApiClient(), initialSetupRequired: false);
    await tester.pumpWidget(ErpIspApp(session: session));

    expect(find.text('erpISP'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
  });
}
