import 'package:flutter_test/flutter_test.dart';
import 'package:erpisp_web/core/api_client.dart';
import 'package:erpisp_web/core/branding_store.dart';
import 'package:erpisp_web/core/session_store.dart';
import 'package:erpisp_web/main.dart';

void main() {
  testWidgets('Exibe Configuração Inicial com campos de marca e logos claro/escuro', (WidgetTester tester) async {
    final api = ApiClient();
    final session = SessionStore(api, initialSetupRequired: true);
    await tester.pumpWidget(ErpIspApp(session: session));

    expect(find.text('Configuração Inicial'), findsOneWidget);
    expect(find.text('Nome do Provedor'), findsOneWidget);
    expect(find.text('Logo claro (opcional)'), findsOneWidget);
    expect(find.text('Logo escuro (opcional)'), findsOneWidget);
    expect(find.text('erpISP'), findsNothing);
  });

  testWidgets('Exibe marca do provedor na tela de login sem exibir erpISP', (WidgetTester tester) async {
    final api = ApiClient();
    final branding = BrandingStore(api, initialName: 'Fibra Norte');
    final session = SessionStore(
      api,
      brandingStore: branding,
      initialSetupRequired: false,
    );
    await tester.pumpWidget(ErpIspApp(session: session));

    expect(find.text('Fibra Norte'), findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
    expect(find.text('erpISP'), findsNothing);
  });
}
