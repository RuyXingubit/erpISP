import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:erpisp_web/core/api_client.dart';
import 'package:erpisp_web/core/branding_store.dart';
import 'package:erpisp_web/core/browser_bridge.dart';
import 'package:erpisp_web/core/responsive_shell.dart';
import 'package:erpisp_web/core/session_store.dart';
import 'package:erpisp_web/core/theme_store.dart';
import 'package:erpisp_web/core/unsaved_changes_controller.dart';
import 'package:erpisp_web/features/billing/billing_screen.dart';
import 'package:erpisp_web/features/contracts/contracts_screen.dart';
import 'package:erpisp_web/features/network/network_screen.dart';
import 'package:erpisp_web/features/plans/plans_screen.dart';
import 'package:erpisp_web/features/settings/settings_screen.dart';
import 'package:erpisp_web/features/support/support_screen.dart';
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

  testWidgets('ContractsScreen permite escolher modalidade e ciclo com ativação pendente por padrão', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final api = _FakeWorkflowApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContractsScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Novo Contrato'));
    await tester.pumpAndSettle();

    expect(find.text('Ativar manualmente agora'), findsOneWidget);
    expect(find.text('Pós-pago'), findsOneWidget);
    expect(find.text('Mês fechado'), findsOneWidget);

    await tester.tap(find.text('Pós-pago'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pré-pago').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Mês fechado'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mês aberto').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(api.lastCreatedContractBody, isNotNull);
    expect(api.lastCreatedContractBody!['billingTiming'], 'PREPAID');
    expect(api.lastCreatedContractBody!['billingCycleMode'], 'OPEN_MONTH');
    expect(api.lastCreatedContractBody!['activateImmediately'], false);
    expect(find.text('Aguardando Conexão'), findsOneWidget);
    expect(find.textContaining('Pré-pago • Mês aberto'), findsOneWidget);
  });

  testWidgets('BillingScreen remove geração manual em lote e exibe rotina automática e aba Descontos', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final api = _FakeWorkflowApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BillingScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gerar Mensalidades'), findsNothing);
    expect(find.text('Executar Rotina'), findsOneWidget);
    expect(find.textContaining('Período: 2026-12-14 a 2026-12-31'), findsOneWidget);
    expect(find.textContaining('Desconto: R\$ 15.00'), findsOneWidget);

    await tester.tap(find.text('Descontos (1 pendente(s))'));
    await tester.pumpAndSettle();

    expect(find.text('Aguardando decisão financeira'), findsOneWidget);
    expect(find.text('Analisar'), findsOneWidget);
    expect(find.text('Queda confirmada na OLT'), findsOneWidget);
  });

  testWidgets('SupportScreen abre atendimento e encaminha solicitação de desconto ao fluxo técnico', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final api = _FakeWorkflowApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SupportScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Novo Atendimento'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Assunto'), 'Instabilidade fibra');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Relato do cliente'),
      'Sem conexão durante o fim de semana',
    );
    await tester.tap(find.text('Adicionar Solicitação'));
    await tester.pumpAndSettle();

    expect(find.text('Fluxo: Parecer Técnico -> Financeiro'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Motivo / Detalhes da solicitação'),
      'Cliente solicita abatimento dos dias sem link',
    );

    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(api.lastCreatedTicketBody, isNotNull);
    expect(api.lastCreatedTicketBody!['requests'], hasLength(1));
    expect(api.lastCreatedTicketBody!['requests'][0]['requestType'], 'DISCOUNT');
    expect(find.text('Cliente solicita abatimento dos dias sem link'), findsOneWidget);
    expect(find.text('Parecer Técnico'), findsOneWidget);
  });

  testWidgets('SessionStore persiste JWT no login, restaura usuário via /api/auth/me no F5 e limpa token no logout', (WidgetTester tester) async {
    removeLocalStorage(SessionStore.tokenStorageKey);
    addTearDown(() => removeLocalStorage(SessionStore.tokenStorageKey));

    final api1 = _FakeExtendedApiClient();
    final session1 = SessionStore(api1);
    await session1.login('admin@provedor.test', 'SenhaForte123');

    expect(readLocalStorage(SessionStore.tokenStorageKey), 'jwt-token-admin');
    expect(session1.isAuthenticated, isTrue);

    // Simula F5 com nova instância de ApiClient e SessionStore
    final api2 = _FakeExtendedApiClient();
    final session2 = SessionStore(api2);
    await session2.initialize();

    expect(api2.meCalls, 1);
    expect(api2.currentToken, 'jwt-token-admin');
    expect(session2.isAuthenticated, isTrue);
    expect(session2.user?.email, 'admin@provedor.test');
    expect(session2.user?.fullName, 'Admin');

    // Logout limpa armazenamento local e impede restauração subsequente
    session2.logout();
    expect(session2.isAuthenticated, isFalse);
    expect(api2.currentToken, isNull);
    expect(readLocalStorage(SessionStore.tokenStorageKey), isNull);

    final api3 = _FakeExtendedApiClient();
    final session3 = SessionStore(api3);
    await session3.initialize();
    expect(api3.meCalls, 0);
    expect(session3.isAuthenticated, isFalse);

    // Token expirado/rejeitado em /api/auth/me é removido automaticamente
    writeLocalStorage(SessionStore.tokenStorageKey, 'expired-jwt');
    final api4 = _FakeExtendedApiClient(rejectMe: true);
    final session4 = SessionStore(api4);
    await session4.initialize();
    expect(api4.meCalls, 1);
    expect(session4.isAuthenticated, isFalse);
    expect(readLocalStorage(SessionStore.tokenStorageKey), isNull);
  });

  testWidgets('ResponsiveShell permite alterar própria senha via POST /api/auth/change-password', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      removeLocalStorage(SessionStore.tokenStorageKey);
    });

    final api = _FakeExtendedApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');

    await tester.pumpWidget(MaterialApp(home: ResponsiveShell(session: session)));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('Alterar senha'));
    await tester.pumpAndSettle();

    expect(find.text('Alterar Senha'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Senha atual'), 'SenhaForte123');
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nova senha (mín. 8 caracteres)'),
      'NovaSenha@2026',
    );
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Confirmar nova senha'),
      'NovaSenha@2026',
    );
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(api.lastChangePasswordBody, {
      'currentPassword': 'SenhaForte123',
      'newPassword': 'NovaSenha@2026',
    });
    expect(find.text('Senha alterada.'), findsOneWidget);
  });

  testWidgets('ContractsScreen filtra por busca/status e permite Trocar Plano via PUT /api/contracts/{id}/plan', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      removeLocalStorage(SessionStore.tokenStorageKey);
    });

    final api = _FakeExtendedApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ContractsScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('João Silva — Fibra 500M'), findsOneWidget);
    expect(find.text('Ana Costa — Fibra 500M'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'Ana');
    await tester.pumpAndSettle();
    expect(find.text('Ana Costa — Fibra 500M'), findsOneWidget);
    expect(find.text('João Silva — Fibra 500M'), findsNothing);

    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Bloqueados (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Ana Costa — Fibra 500M'), findsOneWidget);
    expect(find.text('João Silva — Fibra 500M'), findsNothing);

    await tester.tap(find.text('Todos (2)'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Trocar Plano').first);
    await tester.pumpAndSettle();

    expect(find.text('Trocar Plano — João Silva'), findsOneWidget);
    await tester.tap(find.byType(DropdownButtonFormField<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.textContaining('Fibra 1 Giga').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(api.lastPlanChangePath, '/api/contracts/ct-1/plan');
    expect(api.lastPlanChangeBody, {'planId': 'plan-2'});
    expect(find.text('João Silva — Fibra 1 Giga'), findsOneWidget);
    expect(find.text('Plano alterado.'), findsOneWidget);
  });

  testWidgets('BillingScreen exibe ações PIX Xingubit, QR Code PIX, Emitir PIX e cancela fatura', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    String? copiedClipboardText;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (MethodCall call) async {
      if (call.method == 'Clipboard.setData') {
        final args = call.arguments as Map?;
        copiedClipboardText = args?['text']?.toString();
      }
      return null;
    });
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      removeLocalStorage(SessionStore.tokenStorageKey);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    final api = _FakeExtendedApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BillingScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('XINGUBIT'), findsOneWidget);
    expect(find.text('Copiar PIX'), findsOneWidget);
    expect(find.text('QR Code PIX'), findsOneWidget);
    expect(find.text('Emitir PIX'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'xg_tx_100');
    await tester.pumpAndSettle();
    expect(find.text('Maria Souza • Fibra 500M'), findsOneWidget);
    expect(find.text('Pedro Lima • Fibra 300M'), findsNothing);

    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Copiar PIX'));
    await tester.pumpAndSettle();
    expect(copiedClipboardText, '000201PIXMARIA');
    expect(find.text('Código PIX copiado.'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.tap(find.text('QR Code PIX'));
    await tester.pumpAndSettle();
    expect(find.text('QR Code PIX — Maria Souza'), findsOneWidget);
    expect(find.byType(Image), findsOneWidget);
    expect(find.text('000201PIXMARIA'), findsOneWidget);

    await tester.tap(find.text('Fechar'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Emitir PIX'));
    await tester.pumpAndSettle();
    expect(api.lastEmitChargePath, '/api/billing/invoices/inv-2/emit-charge');
    expect(find.text('Cobrança PIX emitida.'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cancelar').first);
    await tester.pumpAndSettle();
    expect(find.text('Cancelar Fatura — Maria Souza'), findsOneWidget);

    await tester.enterText(
      find.widgetWithText(TextFormField, 'Motivo do cancelamento'),
      'Solicitação duplicada',
    );
    await tester.tap(find.text('Confirmar'));
    await tester.pumpAndSettle();

    expect(api.lastCancelInvoicePath, '/api/billing/invoices/inv-1/cancel');
    expect(api.lastCancelInvoiceBody, {'reason': 'Solicitação duplicada'});
    expect(find.text('Fatura cancelada.'), findsOneWidget);
    expect(find.text('Cancelada'), findsOneWidget);
  });

  testWidgets('SettingsScreen configura Xingubit Pay na aba Cobrança e redefine senha de usuário', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 960);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      removeLocalStorage(SessionStore.tokenStorageKey);
    });

    final api = _FakeExtendedApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Usuários (2)'));
    await tester.pumpAndSettle();

    final finCard = find.widgetWithText(Card, 'Operador Financeiro (fin@provedor.test)');
    await tester.tap(find.descendant(of: finCard, matching: find.text('Senha')));
    await tester.pumpAndSettle();

    expect(find.text('Redefinir Senha — Operador Financeiro'), findsOneWidget);
    await tester.enterText(
      find.widgetWithText(TextFormField, 'Nova senha (mín. 8 caracteres)'),
      'SenhaReset@2026',
    );
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(api.lastResetPasswordPath, '/api/users/2/reset-password');
    expect(api.lastResetPasswordBody, {'newPassword': 'SenhaReset@2026'});
    expect(find.text('Senha atualizada.'), findsOneWidget);
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Cobrança'));
    await tester.pumpAndSettle();

    expect(find.text('Gateway Xingubit Pay'), findsOneWidget);
    expect(find.text('Webhook: POST /api/billing/webhooks/xingubit'), findsOneWidget);

    await tester.tap(find.text('Ativar Xingubit Pay'));
    await tester.tap(find.text('Emitir PIX automaticamente nas faturas'));
    await tester.pumpAndSettle();

    await tester.enterText(find.widgetWithText(TextFormField, 'Multa (%)'), '2.5');
    await tester.enterText(find.widgetWithText(TextFormField, 'Juros ao dia (R\$)'), '0.25');
    await tester.enterText(find.widgetWithText(TextFormField, 'Client ID'), 'xg_client_live_12345');
    await tester.enterText(find.widgetWithText(TextFormField, 'Client Secret'), 'xg_secret_live_999');

    await tester.ensureVisible(find.text('Salvar'));
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(api.lastSavedGatewayPath, '/api/billing/gateways/XINGUBIT');
    expect(api.lastSavedGatewayBody?['enabled'], isTrue);
    expect(api.lastSavedGatewayBody?['defaultGateway'], isTrue);
    expect(api.lastSavedGatewayBody?['chargeModality'], 'COBV');
    expect(api.lastSavedGatewayBody?['validityAfterDueDays'], 30);
    expect(api.lastSavedGatewayBody?['finePercent'], 2.5);
    expect(api.lastSavedGatewayBody?['dailyInterestAmount'], 0.25);
    expect(api.lastSavedGatewayBody?['clientId'], 'xg_client_live_12345');
    expect(api.lastSavedGatewayBody?['clientSecret'], 'xg_secret_live_999');
    expect(find.text('Configuração de cobrança salva.'), findsOneWidget);
    expect(
      find.text('Configurado (xg_clien****) — preencha apenas para substituir'),
      findsOneWidget,
    );
    ScaffoldMessenger.of(tester.element(find.byType(Scaffold))).clearSnackBars();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Testar Conexão'));
    await tester.tap(find.text('Testar Conexão'));
    await tester.pumpAndSettle();

    expect(api.testedGatewayConnection, isTrue);
    expect(
      find.text('Conexão OAuth 2.0 com Xingubit Pay validada com sucesso.'),
      findsOneWidget,
    );
  });

  testWidgets('NetworkScreen filtra sessões e edita concentrador via PUT /api/network/nas/{id}', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      removeLocalStorage(SessionStore.tokenStorageKey);
    });

    final api = _FakeExtendedApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NetworkScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('pppoe.joao • 100.64.0.10'), findsOneWidget);
    expect(find.text('pppoe.ana • 100.64.0.20'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'ana');
    await tester.pumpAndSettle();
    expect(find.text('pppoe.ana • 100.64.0.20'), findsOneWidget);
    expect(find.text('pppoe.joao • 100.64.0.10'), findsNothing);

    await tester.tap(find.text('Concentradores (1)'));
    await tester.pumpAndSettle();

    expect(find.text('BNG Centro (10.99.0.2)'), findsOneWidget);
    await tester.tap(find.byTooltip('Editar'));
    await tester.pumpAndSettle();

    expect(find.text('Editar Concentrador'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextFormField, 'Nome'), 'BNG Centro Atualizado');
    await tester.tap(find.text('Salvar'));
    await tester.pumpAndSettle();

    expect(api.lastUpdateNasPath, '/api/network/nas/nas-1');
    expect(api.lastUpdateNasBody?['name'], 'BNG Centro Atualizado');
    expect(api.lastUpdateNasBody?.containsKey('secret'), isFalse);
    expect(find.text('BNG Centro Atualizado (10.99.0.2)'), findsOneWidget);
  });

  testWidgets('SupportScreen filtra solicitações e atendimentos pela barra de busca', (WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      removeLocalStorage(SessionStore.tokenStorageKey);
    });

    final api = _FakeExtendedApiClient();
    final session = SessionStore(api);
    await session.login('admin@provedor.test', 'SenhaForte123');
    final guard = UnsavedChangesController();
    addTearDown(guard.dispose);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SupportScreen(session: session, guard: guard),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Desconto por queda na OLT'), findsOneWidget);
    expect(find.text('Mudança de vencimento'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'OLT');
    await tester.pumpAndSettle();
    expect(find.text('Desconto por queda na OLT'), findsOneWidget);
    expect(find.text('Mudança de vencimento'), findsNothing);

    await tester.tap(find.text('Atendimentos (2)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Queda de sinal'), findsOneWidget);
    expect(find.textContaining('Fatura vencida'), findsNothing);

    await tester.tap(find.byIcon(Icons.clear));
    await tester.pumpAndSettle();
    expect(find.textContaining('Queda de sinal'), findsOneWidget);
    expect(find.textContaining('Fatura vencida'), findsOneWidget);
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

class _FakeWorkflowApiClient extends ApiClient {
  final List<Map<String, dynamic>> _contracts = [];
  final List<Map<String, dynamic>> _tickets = [];
  final List<Map<String, dynamic>> _requests = [
    {
      'id': 'req-pending-1',
      'version': 0,
      'ticketId': 't-0',
      'customerId': 'cust-1',
      'contractId': 'ct-0',
      'customerName': 'Maria Souza',
      'planName': 'Fibra 500M',
      'requestType': 'DISCOUNT',
      'stageStatus': 'PENDING_FINANCIAL',
      'targetDepartment': 'FINANCEIRO',
      'requesterNotes': 'Desconto por parada na OLT',
      'technicalOpinion': 'Instabilidade confirmada',
      'networkEventTitle': 'Rompimento Centro',
    },
  ];

  Map<String, dynamic>? lastCreatedContractBody;
  Map<String, dynamic>? lastCreatedTicketBody;

  @override
  Future<dynamic> get(String path, {Map<String, String?>? query}) async {
    if (path == '/api/branding') {
      return {'providerName': 'ISP Teste'};
    }
    if (path == '/api/customers') {
      return [
        {
          'id': 'cust-1',
          'name': 'João Silva',
          'document': '12345678900',
          'addresses': [
            {
              'id': 'addr-1',
              'street': 'Rua A',
              'number': '100',
              'neighborhood': 'Centro',
            },
          ],
        },
      ];
    }
    if (path == '/api/plans') {
      return [
        {
          'id': 'plan-1',
          'code': 'FIBRA_500',
          'name': 'Fibra 500M',
          'monthlyPrice': 99.90,
          'blockProfile': false,
          'active': true,
        },
      ];
    }
    if (path == '/api/contracts') {
      if (_contracts.isEmpty) {
        return [
          {
            'id': 'ct-default',
            'customerName': 'João Silva',
            'planName': 'Fibra 500M',
            'monthlyPrice': 99.90,
            'billingDay': 10,
            'status': 'ACTIVE',
            'billingTiming': 'POSTPAID',
            'billingCycleMode': 'CLOSED_MONTH',
            'installationAddressSummary': 'Rua A, 100 - Centro',
          },
        ];
      }
      return List<Map<String, dynamic>>.from(_contracts);
    }
    if (path == '/api/billing/invoices') {
      return [
        {
          'id': 'inv-1',
          'customerName': 'Maria Souza',
          'planName': 'Fibra 500M',
          'status': 'PENDING',
          'dueDate': '2027-01-10',
          'periodStart': '2026-12-14',
          'periodEnd': '2026-12-31',
          'grossAmount': '58.01',
          'discountAmount': '15.00',
          'discountSummary': 'Desconto aprovado',
          'amount': '43.01',
        },
      ];
    }
    if (path == '/api/billing/discounts') {
      return [
        {
          'id': 'disc-1',
          'customerName': 'Maria Souza',
          'planName': 'Fibra 500M',
          'discountType': 'FIXED_AMOUNT',
          'discountValue': 15.00,
          'reason': 'Queda confirmada na OLT',
          'status': 'APPLIED',
        },
      ];
    }
    if (path == '/api/support/requests') {
      if (query?['stageStatus'] == 'PENDING_FINANCIAL') {
        return _requests.where((r) => r['stageStatus'] == 'PENDING_FINANCIAL').toList();
      }
      return List<Map<String, dynamic>>.from(_requests);
    }
    if (path == '/api/support/tickets') {
      return List<Map<String, dynamic>>.from(_tickets);
    }
    if (path == '/api/users/assignable') {
      return [
        {
          'id': '2',
          'fullName': 'Técnico João',
          'email': 'tec@provedor.test',
          'role': 'SUPORTE',
          'departments': ['TECNICO'],
        },
      ];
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
          'departments': ['ATENDIMENTO', 'TECNICO', 'FINANCEIRO', 'RETENCAO'],
        },
      };
    }
    if (path == '/api/contracts') {
      final map = Map<String, dynamic>.from(body! as Map);
      lastCreatedContractBody = map;
      final created = {
        'id': 'ct-new',
        'customerName': 'João Silva',
        'planName': 'Fibra 500M',
        'monthlyPrice': 99.90,
        'billingDay': map['billingDay'],
        'status': map['activateImmediately'] == true ? 'ACTIVE' : 'PENDING_ACTIVATION',
        'billingTiming': map['billingTiming'],
        'billingCycleMode': map['billingCycleMode'],
        'installationAddressSummary': 'Rua A, 100 - Centro',
      };
      _contracts.add(created);
      return created;
    }
    if (path == '/api/support/tickets') {
      final map = Map<String, dynamic>.from(body! as Map);
      lastCreatedTicketBody = map;
      final reqs = (map['requests'] as List? ?? const []);
      for (final raw in reqs) {
        final r = Map<String, dynamic>.from(raw as Map);
        _requests.insert(0, {
          'id': 'req-${_requests.length + 1}',
          'version': 0,
          'customerName': 'João Silva',
          'planName': 'Fibra 500M',
          'requestType': r['requestType'],
          'stageStatus': r['requestType'] == 'DISCOUNT' ? 'PENDING_TECH' : 'PENDING_EXECUTION',
          'targetDepartment': r['targetDepartment'] ?? 'TECNICO',
          'requesterNotes': r['requesterNotes'],
        });
      }
      final created = {
        'id': 't-${_tickets.length + 1}',
        'customerName': 'João Silva',
        'planName': 'Fibra 500M',
        'subject': map['subject'],
        'customerReport': map['customerReport'],
        'status': map['closeImmediately'] == true ? 'CLOSED' : 'OPEN',
        'requests': const [],
      };
      _tickets.insert(0, created);
      return created;
    }
    return {};
  }
}

class _FakeExtendedApiClient extends ApiClient {
  final bool rejectMe;
  String? currentToken;
  int meCalls = 0;

  Map<String, dynamic>? lastChangePasswordBody;
  String? lastPlanChangePath;
  Map<String, dynamic>? lastPlanChangeBody;
  String? lastEmitChargePath;
  String? lastCancelInvoicePath;
  Map<String, dynamic>? lastCancelInvoiceBody;
  String? lastResetPasswordPath;
  Map<String, dynamic>? lastResetPasswordBody;
  String? lastSavedGatewayPath;
  Map<String, dynamic>? lastSavedGatewayBody;
  bool testedGatewayConnection = false;
  String? lastUpdateNasPath;
  Map<String, dynamic>? lastUpdateNasBody;

  final List<Map<String, dynamic>> _plans = [
    {
      'id': 'plan-1',
      'code': 'FIBRA_500',
      'name': 'Fibra 500M',
      'monthlyPrice': 99.90,
      'blockProfile': false,
      'active': true,
    },
    {
      'id': 'plan-2',
      'code': 'FIBRA_1G',
      'name': 'Fibra 1 Giga',
      'monthlyPrice': 149.90,
      'blockProfile': false,
      'active': true,
    },
  ];

  final List<Map<String, dynamic>> _contracts = [
    {
      'id': 'ct-1',
      'customerName': 'João Silva',
      'planId': 'plan-1',
      'planName': 'Fibra 500M',
      'monthlyPrice': 99.90,
      'billingDay': 10,
      'status': 'ACTIVE',
      'billingTiming': 'POSTPAID',
      'billingCycleMode': 'CLOSED_MONTH',
      'installationAddressSummary': 'Rua A, 100 - Centro',
    },
    {
      'id': 'ct-2',
      'customerName': 'Ana Costa',
      'planId': 'plan-1',
      'planName': 'Fibra 500M',
      'monthlyPrice': 99.90,
      'billingDay': 15,
      'status': 'BLOCKED',
      'billingTiming': 'POSTPAID',
      'billingCycleMode': 'CLOSED_MONTH',
      'installationAddressSummary': 'Av Brasil, 500 - Sul',
    },
  ];

  final List<Map<String, dynamic>> _invoices = [
    {
      'id': 'inv-1',
      'customerName': 'Maria Souza',
      'planName': 'Fibra 500M',
      'status': 'PENDING',
      'dueDate': '2027-01-10',
      'amount': '99.90',
      'externalGateway': 'XINGUBIT',
      'externalChargeId': 'xg_tx_100',
      'pixPayload': '000201PIXMARIA',
      'pixQrCodeImage':
          'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
    },
    {
      'id': 'inv-2',
      'customerName': 'Pedro Lima',
      'planName': 'Fibra 300M',
      'status': 'OVERDUE',
      'dueDate': '2026-12-01',
      'amount': '79.90',
      'externalGateway': 'MANUAL',
      'externalChargeId': null,
    },
  ];

  final List<Map<String, dynamic>> _users = [
    {
      'id': '1',
      'email': 'admin@provedor.test',
      'fullName': 'Admin',
      'role': 'ADMIN',
      'departments': ['ATENDIMENTO', 'TECNICO', 'FINANCEIRO', 'RETENCAO'],
      'active': true,
    },
    {
      'id': '2',
      'email': 'fin@provedor.test',
      'fullName': 'Operador Financeiro',
      'role': 'FINANCEIRO',
      'departments': ['FINANCEIRO'],
      'active': true,
    },
  ];

  Map<String, dynamic> _gatewayConfig = {
    'gatewayCode': 'XINGUBIT',
    'enabled': false,
    'defaultGateway': false,
    'chargeModality': 'COBV',
    'validityAfterDueDays': 30,
    'finePercent': 0.0,
    'dailyInterestAmount': 0.0,
    'hasClientId': false,
    'hasClientSecret': false,
    'maskedClientId': null,
  };

  final List<Map<String, dynamic>> _sessions = [
    {
      'username': 'pppoe.joao',
      'framedIpAddress': '100.64.0.10',
      'callingStationId': 'AA:BB:CC:00:00:01',
      'nasIpAddress': '10.99.0.2',
      'outputOctets': 1048576,
      'inputOctets': 524288,
    },
    {
      'username': 'pppoe.ana',
      'framedIpAddress': '100.64.0.20',
      'callingStationId': 'AA:BB:CC:00:00:02',
      'nasIpAddress': '10.99.0.2',
      'outputOctets': 2097152,
      'inputOctets': 1048576,
    },
  ];

  final List<Map<String, dynamic>> _nasList = [
    {
      'id': 'nas-1',
      'name': 'BNG Centro',
      'ipAddress': '10.99.0.2',
      'coaPort': 3799,
      'nasType': 'mikrotik',
      'description': 'Tunnel principal',
      'active': true,
    },
  ];

  _FakeExtendedApiClient({this.rejectMe = false});

  @override
  void setAccessToken(String? token) {
    currentToken = token;
    super.setAccessToken(token);
  }

  @override
  Future<dynamic> get(String path, {Map<String, String?>? query}) async {
    if (path == '/api/auth/setup-status') {
      return {'setupRequired': false};
    }
    if (path == '/api/branding') {
      return {'providerName': 'ISP Teste'};
    }
    if (path == '/api/auth/me') {
      meCalls++;
      if (rejectMe) {
        throw const ApiException(401, 'Token inválido');
      }
      return {
        'id': '1',
        'email': 'admin@provedor.test',
        'fullName': 'Admin',
        'role': 'ADMIN',
        'departments': ['ATENDIMENTO', 'TECNICO', 'FINANCEIRO', 'RETENCAO'],
      };
    }
    if (path == '/api/billing/dashboard') {
      return {
        'pendingCount': 1,
        'pendingAmount': 99.90,
        'overdueCount': 1,
        'overdueAmount': 79.90,
        'paidCount': 0,
        'paidAmount': 0,
      };
    }
    if (path == '/api/customers') {
      return [
        {'id': 'cust-1', 'name': 'João Silva', 'document': '12345678900'},
      ];
    }
    if (path == '/api/plans') {
      return _plans.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (path == '/api/contracts') {
      return _contracts.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (path == '/api/billing/invoices') {
      final status = query?['status'];
      final list = status == null || status.isEmpty
          ? _invoices
          : _invoices.where((i) => i['status'] == status).toList();
      return list.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (path == '/api/billing/discounts') {
      return <Map<String, dynamic>>[];
    }
    if (path == '/api/support/requests') {
      if (query?['stageStatus'] == 'PENDING_FINANCIAL') {
        return <Map<String, dynamic>>[];
      }
      return [
        {
          'id': 'req-1',
          'customerName': 'Maria Souza',
          'planName': 'Fibra 500M',
          'requestType': 'DISCOUNT',
          'stageStatus': 'PENDING_TECH',
          'targetDepartment': 'TECNICO',
          'requesterNotes': 'Desconto por queda na OLT',
        },
        {
          'id': 'req-2',
          'customerName': 'Carlos Mendes',
          'planName': 'Fibra 300M',
          'requestType': 'FINANCIAL_REVIEW',
          'stageStatus': 'PENDING_FINANCIAL',
          'targetDepartment': 'FINANCEIRO',
          'requesterNotes': 'Mudança de vencimento',
        },
      ];
    }
    if (path == '/api/support/tickets') {
      return [
        {
          'id': 't-1',
          'customerName': 'Maria Souza',
          'planName': 'Fibra 500M',
          'subject': 'Queda de sinal',
          'customerReport': 'Sem conexão após parada na OLT',
          'status': 'OPEN',
          'requests': const [],
        },
        {
          'id': 't-2',
          'customerName': 'Carlos Mendes',
          'planName': 'Fibra 300M',
          'subject': 'Fatura vencida',
          'customerReport': 'Dúvida sobre pagamento PIX',
          'status': 'OPEN',
          'requests': const [],
        },
      ];
    }
    if (path == '/api/users') {
      return _users.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (path == '/api/audit-logs') {
      return <Map<String, dynamic>>[];
    }
    if (path == '/api/billing/gateways') {
      return [Map<String, dynamic>.from(_gatewayConfig)];
    }
    if (path == '/api/network/sessions') {
      return _sessions.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (path == '/api/network/nas') {
      return _nasList.map((e) => Map<String, dynamic>.from(e)).toList();
    }
    if (path == '/api/network/post-auth' || path == '/api/network/events') {
      return <Map<String, dynamic>>[];
    }
    return [];
  }

  @override
  Future<dynamic> post(String path, {Object? body, Map<String, String?>? query}) async {
    if (path == '/api/auth/login') {
      return {
        'accessToken': 'jwt-token-admin',
        'user': {
          'id': '1',
          'email': 'admin@provedor.test',
          'fullName': 'Admin',
          'role': 'ADMIN',
          'departments': ['ATENDIMENTO', 'TECNICO', 'FINANCEIRO', 'RETENCAO'],
        },
      };
    }
    if (path == '/api/auth/change-password') {
      lastChangePasswordBody = Map<String, dynamic>.from(body! as Map);
      return null;
    }
    if (path.startsWith('/api/users/') && path.endsWith('/reset-password')) {
      lastResetPasswordPath = path;
      lastResetPasswordBody = Map<String, dynamic>.from(body! as Map);
      return null;
    }
    if (path == '/api/billing/gateways/XINGUBIT/test-connection') {
      testedGatewayConnection = true;
      return {
        'ok': true,
        'message': 'Conexão OAuth 2.0 com Xingubit Pay validada com sucesso.',
      };
    }
    if (path.startsWith('/api/billing/invoices/') && path.endsWith('/emit-charge')) {
      lastEmitChargePath = path;
      final id = path.split('/')[4];
      for (final inv in _invoices) {
        if (inv['id'] == id) {
          inv['externalGateway'] = 'XINGUBIT';
          inv['externalChargeId'] = 'xg_tx_200';
          inv['pixPayload'] = '000201PIXPEDRO';
          inv['pixQrCodeImage'] =
              'data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=';
          return Map<String, dynamic>.from(inv);
        }
      }
      return {};
    }
    if (path.startsWith('/api/billing/invoices/') && path.endsWith('/cancel')) {
      lastCancelInvoicePath = path;
      lastCancelInvoiceBody = Map<String, dynamic>.from(body! as Map);
      final id = path.split('/')[4];
      for (final inv in _invoices) {
        if (inv['id'] == id) {
          inv['status'] = 'CANCELED';
          inv['manualSettlementNote'] = lastCancelInvoiceBody!['reason'];
          return Map<String, dynamic>.from(inv);
        }
      }
      return {};
    }
    return {};
  }

  @override
  Future<dynamic> put(String path, {Object? body}) async {
    if (path.startsWith('/api/contracts/') && path.endsWith('/plan')) {
      lastPlanChangePath = path;
      lastPlanChangeBody = Map<String, dynamic>.from(body! as Map);
      final contractId = path.split('/')[3];
      final planId = lastPlanChangeBody!['planId']?.toString();
      final plan = _plans.firstWhere((p) => p['id'] == planId);
      for (final c in _contracts) {
        if (c['id'] == contractId) {
          c['planId'] = plan['id'];
          c['planName'] = plan['name'];
          c['monthlyPrice'] = plan['monthlyPrice'];
          return Map<String, dynamic>.from(c);
        }
      }
      return {};
    }
    if (path == '/api/billing/gateways/XINGUBIT') {
      lastSavedGatewayPath = path;
      final map = Map<String, dynamic>.from(body! as Map);
      lastSavedGatewayBody = map;
      final clientId = map['clientId']?.toString() ?? '';
      final clientSecret = map['clientSecret']?.toString() ?? '';
      _gatewayConfig = {
        'gatewayCode': 'XINGUBIT',
        'enabled': map['enabled'] == true,
        'defaultGateway': map['defaultGateway'] == true,
        'chargeModality': map['chargeModality'] ?? 'COBV',
        'validityAfterDueDays': map['validityAfterDueDays'] ?? 30,
        'finePercent': map['finePercent'] ?? 0.0,
        'dailyInterestAmount': map['dailyInterestAmount'] ?? 0.0,
        'hasClientId': (_gatewayConfig['hasClientId'] == true) || clientId.isNotEmpty,
        'hasClientSecret':
            (_gatewayConfig['hasClientSecret'] == true) || clientSecret.isNotEmpty,
        'maskedClientId': clientId.isNotEmpty
            ? '${clientId.substring(0, clientId.length > 8 ? 8 : clientId.length)}****'
            : _gatewayConfig['maskedClientId'],
      };
      return Map<String, dynamic>.from(_gatewayConfig);
    }
    if (path.startsWith('/api/network/nas/')) {
      lastUpdateNasPath = path;
      final map = Map<String, dynamic>.from(body! as Map);
      lastUpdateNasBody = map;
      final nasId = path.split('/').last;
      for (final n in _nasList) {
        if (n['id'] == nasId) {
          n['name'] = map['name'];
          n['coaPort'] = map['coaPort'];
          n['nasType'] = map['nasType'];
          n['description'] = map['description'];
          n['active'] = map['active'];
          return Map<String, dynamic>.from(n);
        }
      }
      return {};
    }
    return {};
  }
}
