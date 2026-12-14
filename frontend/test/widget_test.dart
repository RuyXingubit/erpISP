import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:erpisp_web/core/api_client.dart';
import 'package:erpisp_web/core/branding_store.dart';
import 'package:erpisp_web/core/session_store.dart';
import 'package:erpisp_web/core/theme_store.dart';
import 'package:erpisp_web/core/unsaved_changes_controller.dart';
import 'package:erpisp_web/features/plans/plans_screen.dart';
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

  testWidgets('Exibe marca do provedor centralizada na tela de login sem exibir erpISP', (WidgetTester tester) async {
    final api = ApiClient();
    final branding = BrandingStore(api, initialName: 'Fibra Norte');
    final session = SessionStore(
      api,
      brandingStore: branding,
      initialSetupRequired: false,
    );
    await tester.pumpWidget(ErpIspApp(session: session));

    final brandFinder = find.text('Fibra Norte');
    expect(brandFinder, findsOneWidget);
    expect(find.text('Entrar'), findsOneWidget);
    expect(find.text('erpISP'), findsNothing);

    final screenCenter = tester.getCenter(find.byType(ErpIspApp));
    final textCenter = tester.getCenter(brandFinder);
    expect((textCenter.dx - screenCenter.dx).abs(), lessThan(2.0));
  });

  testWidgets('Centraliza marca em texto na barra lateral desktop e no AppBar mobile', (WidgetTester tester) async {
    final api = ApiClient();
    final branding = BrandingStore(api, initialName: 'XB Fibra');

    // Desktop (1280x800): texto deve ficar centralizado na largura de 224px da sidebar (centro ~112px)
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Row(
            children: [
              SizedBox(
                width: 224,
                child: Container(
                  width: double.infinity,
                  constraints: const BoxConstraints(minHeight: 68),
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                  alignment: Alignment.center,
                  child: ProviderBrandWidget(
                    branding: branding,
                    maxLogoHeight: 36,
                    maxLogoWidth: 192,
                    fontSize: 20,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    final desktopBrandCenter = tester.getCenter(find.text('XB Fibra'));
    expect((desktopBrandCenter.dx - 112.0).abs(), lessThan(2.0));

    // Mobile estreito (360x780): AppBar centralizado e escala automática para nomes longos sem overflow
    branding.applyJson({'providerName': 'Provedor Telecomunicações Muito Longo Ltda'});
    tester.view.physicalSize = const Size(360, 780);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          appBar: AppBar(
            centerTitle: true,
            title: ProviderBrandWidget(
              branding: branding,
              maxLogoHeight: 28,
              maxLogoWidth: 180,
              fontSize: 18,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final mobileBrandCenter = tester.getCenter(
      find.text('Provedor Telecomunicações Muito Longo Ltda'),
    );
    expect((mobileBrandCenter.dx - 180.0).abs(), lessThan(2.0));
  });

  testWidgets('Alterna entre Sistema, Claro e Escuro com persistência local e troca de cor/logo da marca', (WidgetTester tester) async {
    final api = ApiClient();
    final branding = BrandingStore(api, initialName: 'Fibra Sul');
    final themeStore = ThemeStore(initialMode: ThemeMode.light);
    final session = SessionStore(
      api,
      brandingStore: branding,
      themeStore: themeStore,
      initialSetupRequired: false,
    );

    await tester.pumpWidget(ErpIspApp(session: session));

    // Inicia no tema Claro: fundo claro e texto da marca escuro
    MaterialApp app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.light);
    Text brandText = tester.widget<Text>(find.text('Fibra Sul'));
    expect(brandText.style?.color, const Color(0xFF0F172A));

    // Abre o seletor discreto de tema na tela de login e seleciona "Escuro"
    await tester.tap(find.byTooltip('Tema: Claro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Escuro'));
    await tester.pumpAndSettle();

    expect(themeStore.mode, ThemeMode.dark);
    app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.themeMode, ThemeMode.dark);

    // Texto da marca muda automaticamente para branco no tema escuro
    brandText = tester.widget<Text>(find.text('Fibra Sul'));
    expect(brandText.style?.color, Colors.white);

    // Nova instância do ThemeStore lê a escolha salva localmente
    final reloadedStore = ThemeStore();
    expect(reloadedStore.mode, ThemeMode.dark);
  });

  testWidgets('Exibe ajuda no campo Código e preenche download/upload iguais quando Simétrico está ativo', (WidgetTester tester) async {
    final api = _FakePlansApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: PlansScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Abre o formulário de criação
    await tester.tap(find.text('Novo Plano'));
    await tester.pumpAndSettle();

    // Toca no botão de interrogação ao lado de Código e valida o diálogo tira-dúvidas
    await tester.tap(find.byTooltip('O que é o código?'));
    await tester.pumpAndSettle();
    expect(find.text('Código do plano'), findsOneWidget);
    expect(find.textContaining('Não é o ID do banco'), findsOneWidget);

    await tester.tap(find.text('Entendi'));
    await tester.pumpAndSettle();
    expect(find.text('Código do plano'), findsNothing);

    // Inicialmente exibe Download e Upload separados
    expect(find.widgetWithText(TextFormField, 'Download (Mbps)'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Upload (Mbps)'), findsOneWidget);

    // Ativa Simétrico: passa a exibir um único campo Velocidade (Mbps)
    await tester.tap(find.text('Simétrico'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextFormField, 'Velocidade (Mbps)'), findsOneWidget);
    expect(find.widgetWithText(TextFormField, 'Upload (Mbps)'), findsNothing);

    // Preenche 1000 Mbps para plano 1 Giga simétrico e salva
    await tester.enterText(find.widgetWithText(TextFormField, 'Código'), 'FIBRA_1G');
    await tester.enterText(find.widgetWithText(TextFormField, 'Valor Mensal (R\$)'), '149.90');
    await tester.enterText(find.widgetWithText(TextFormField, 'Nome'), 'Fibra 1 Giga');
    await tester.enterText(find.widgetWithText(TextFormField, 'Velocidade (Mbps)'), '1000');

    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(api.lastCreatedBody, isNotNull);
    expect(api.lastCreatedBody!['code'], 'FIBRA_1G');
    expect(api.lastCreatedBody!['downloadKbps'], 1024000);
    expect(api.lastCreatedBody!['uploadKbps'], 1024000);
    expect(find.textContaining('1000 Mbps download / 1000 Mbps upload'), findsOneWidget);
  });
}

class _FakePlansApiClient extends ApiClient {
  final List<Map<String, dynamic>> _plans = [];
  Map<String, dynamic>? lastCreatedBody;

  @override
  Future<dynamic> get(String path, {Map<String, String?>? query}) async {
    if (path == '/api/branding') {
      return {'providerName': 'ISP Teste'};
    }
    if (path == '/api/plans') {
      return List<Map<String, dynamic>>.from(_plans);
    }
    return [];
  }

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, String?>? query}) async {
    if (path == '/api/auth/login') {
      return {
        'accessToken': 'token-admin',
        'user': {
          'id': '1',
          'email': 'admin@provedor.test',
          'fullName': 'Admin',
          'role': 'ADMIN',
        },
      };
    }
    if (path == '/api/plans') {
      final map = Map<String, dynamic>.from(body! as Map);
      lastCreatedBody = map;
      final created = {
        'id': 'plan-1',
        'code': map['code'],
        'name': map['name'],
        'downloadKbps': map['downloadKbps'],
        'uploadKbps': map['uploadKbps'],
        'monthlyPrice': map['monthlyPrice'],
        'blockProfile': false,
        'active': true,
      };
      _plans.add(created);
      return created;
    }
    return {};
  }
}
