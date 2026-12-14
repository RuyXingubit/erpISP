import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:erpisp_web/core/api_client.dart';
import 'package:erpisp_web/core/branding_store.dart';
import 'package:erpisp_web/core/session_store.dart';
import 'package:erpisp_web/core/theme_store.dart';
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
}
