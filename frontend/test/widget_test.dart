import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:erpisp_web/core/api_client.dart';
import 'package:erpisp_web/core/branding_store.dart';
import 'package:erpisp_web/core/session_store.dart';
import 'package:erpisp_web/core/theme_store.dart';
import 'package:erpisp_web/core/unsaved_changes_controller.dart';
import 'package:erpisp_web/features/billing/billing_screen.dart';
import 'package:erpisp_web/features/contracts/contracts_screen.dart';
import 'package:erpisp_web/features/plans/plans_screen.dart';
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
