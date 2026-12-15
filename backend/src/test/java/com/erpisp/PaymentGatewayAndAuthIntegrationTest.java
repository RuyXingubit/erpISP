package com.erpisp;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
import com.sun.net.httpserver.HttpExchange;
import com.sun.net.httpserver.HttpServer;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.autoconfigure.web.servlet.AutoConfigureMockMvc;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.testcontainers.service.connection.ServiceConnection;
import org.springframework.http.MediaType;
import org.springframework.jdbc.core.JdbcTemplate;
import org.springframework.test.web.servlet.MockMvc;
import org.springframework.test.web.servlet.MvcResult;
import org.testcontainers.containers.PostgreSQLContainer;
import org.testcontainers.junit.jupiter.Container;
import org.testcontainers.junit.jupiter.Testcontainers;

import java.io.IOException;
import java.io.OutputStream;
import java.math.BigDecimal;
import java.net.InetSocketAddress;
import java.net.URLDecoder;
import java.nio.charset.StandardCharsets;
import java.time.Duration;
import java.time.LocalDate;
import java.util.List;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.awaitility.Awaitility.await;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = "erp.security.setup-token=gateway-auth-setup-token-2026")
@AutoConfigureMockMvc
@Testcontainers
class PaymentGatewayAndAuthIntegrationTest {

    @Container
    @ServiceConnection
    static PostgreSQLContainer<?> postgres = new PostgreSQLContainer<>("postgres:16-alpine")
            .withDatabaseName("erp_isp");

    @Autowired
    MockMvc mockMvc;

    @Autowired
    ObjectMapper objectMapper;

    @Autowired
    JdbcTemplate jdbcTemplate;

    @Test
    void xingubitGatewayOAuthCobvZeroTrustWebhooksCancelAndAdminPasswordReset() throws Exception {
        String expectedClientId = "xg_client_live_2026_abc";
        String expectedClientSecret = "xg_secret_live_2026_xyz";
        String currentAccessToken = "xg_jwt_token_v1";

        AtomicInteger tokenRequests = new AtomicInteger(0);
        AtomicInteger chargeSeq = new AtomicInteger(0);
        Map<String, String> chargeStatuses = new ConcurrentHashMap<>();
        List<JsonNode> createdChargePayloads = new CopyOnWriteArrayList<>();
        List<String> canceledTxIds = new CopyOnWriteArrayList<>();

        HttpServer mockXingubitServer = HttpServer.create(new InetSocketAddress("127.0.0.1", 0), 0);
        int mockPort = mockXingubitServer.getAddress().getPort();
        mockXingubitServer.createContext("/v1", exchange -> handleMockXingubit(
                exchange,
                expectedClientId,
                expectedClientSecret,
                currentAccessToken,
                tokenRequests,
                chargeSeq,
                chargeStatuses,
                createdChargePayloads,
                canceledTxIds
        ));
        mockXingubitServer.start();

        try {
            // 1. Setup inicial
            MvcResult setupRes = mockMvc.perform(post("/api/auth/setup")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {
                                      "setupToken": "gateway-auth-setup-token-2026",
                                      "providerName": "Fibra Gateway ISP",
                                      "fullName": "Admin Gateway",
                                      "email": "admin@gatewayisp.net",
                                      "password": "Admin@Gateway2026!"
                                    }
                                    """))
                    .andExpect(status().isCreated())
                    .andReturn();
            String adminToken = objectMapper.readTree(setupRes.getResponse().getContentAsString())
                    .get("accessToken").asText();

            // 2. Criar operador FINANCEIRO e validar restrições RBAC
            MvcResult userRes = mockMvc.perform(post("/api/users")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(objectMapper.writeValueAsString(Map.of(
                                    "email", "financeiro@gatewayisp.net",
                                    "password", "Financeiro@123",
                                    "fullName", "Analista Financeiro",
                                    "role", "FINANCEIRO",
                                    "departments", List.of("FINANCEIRO")
                            ))))
                    .andExpect(status().isCreated())
                    .andReturn();
            String financeiroUserId = objectMapper.readTree(userRes.getResponse().getContentAsString())
                    .get("id").asText();
            String financeiroToken = login("financeiro@gatewayisp.net", "Financeiro@123");

            mockMvc.perform(get("/api/billing/gateways")
                            .header("Authorization", "Bearer " + financeiroToken))
                    .andExpect(status().isForbidden());

            mockMvc.perform(post("/api/users/" + financeiroUserId + "/reset-password")
                            .header("Authorization", "Bearer " + financeiroToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {"newPassword": "NewPassword@123"}
                                    """))
                    .andExpect(status().isForbidden());

            // 3. Validar defaults em GET /api/billing/gateways + exigência de clientId/clientSecret quando enabled=true
            MvcResult initialGatewaysRes = mockMvc.perform(get("/api/billing/gateways")
                            .header("Authorization", "Bearer " + adminToken))
                    .andExpect(status().isOk())
                    .andReturn();
            JsonNode initialGateways = objectMapper.readTree(initialGatewaysRes.getResponse().getContentAsString());
            assertThat(initialGateways.size()).isEqualTo(1);
            assertThat(initialGateways.get(0).get("gatewayCode").asText()).isEqualTo("XINGUBIT");
            assertThat(initialGateways.get(0).get("enabled").asBoolean()).isFalse();
            assertThat(initialGateways.get(0).get("chargeModality").asText()).isEqualTo("COBV");
            assertThat(initialGateways.get(0).get("validityAfterDueDays").asInt()).isEqualTo(30);
            assertThat(initialGateways.get(0).get("hasClientId").asBoolean()).isFalse();
            assertThat(initialGateways.get(0).get("hasClientSecret").asBoolean()).isFalse();

            mockMvc.perform(put("/api/billing/gateways/XINGUBIT")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {
                                      "enabled": true,
                                      "defaultGateway": true,
                                      "chargeModality": "COBV",
                                      "validityAfterDueDays": 30,
                                      "finePercent": 2.00,
                                      "dailyInterestAmount": 0.50
                                    }
                                    """))
                    .andExpect(status().isUnprocessableEntity());

            // 4. Configurar XINGUBIT com baseUrlOverride apontando para servidor mock local (com / final) + test-connection
            String baseUrlOverride = "http://127.0.0.1:" + mockPort + "/";
            MvcResult putGatewayRes = mockMvc.perform(put("/api/billing/gateways/XINGUBIT")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(objectMapper.writeValueAsString(Map.of(
                                    "enabled", true,
                                    "defaultGateway", true,
                                    "chargeModality", "COBV",
                                    "validityAfterDueDays", 30,
                                    "finePercent", new BigDecimal("2.00"),
                                    "dailyInterestAmount", new BigDecimal("0.50"),
                                    "clientId", expectedClientId,
                                    "clientSecret", expectedClientSecret,
                                    "baseUrlOverride", baseUrlOverride
                            ))))
                    .andExpect(status().isOk())
                    .andReturn();
            JsonNode savedGateway = objectMapper.readTree(putGatewayRes.getResponse().getContentAsString());
            assertThat(savedGateway.get("gatewayCode").asText()).isEqualTo("XINGUBIT");
            assertThat(savedGateway.get("enabled").asBoolean()).isTrue();
            assertThat(savedGateway.get("defaultGateway").asBoolean()).isTrue();
            assertThat(savedGateway.get("chargeModality").asText()).isEqualTo("COBV");
            assertThat(savedGateway.get("validityAfterDueDays").asInt()).isEqualTo(30);
            assertThat(savedGateway.get("hasClientId").asBoolean()).isTrue();
            assertThat(savedGateway.get("hasClientSecret").asBoolean()).isTrue();
            assertThat(savedGateway.get("maskedClientId").asText()).isEqualTo("xg_clien****");
            assertThat(savedGateway.has("clientId")).isFalse();
            assertThat(savedGateway.has("clientSecret")).isFalse();

            // Reenviar PUT sem segredos deve preservar clientId/clientSecret criptografados
            MvcResult updateWithoutSecretsRes = mockMvc.perform(put("/api/billing/gateways/XINGUBIT")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(objectMapper.writeValueAsString(Map.of(
                                    "enabled", true,
                                    "defaultGateway", true,
                                    "chargeModality", "COBV",
                                    "validityAfterDueDays", 30,
                                    "finePercent", new BigDecimal("2.00"),
                                    "dailyInterestAmount", new BigDecimal("0.50"),
                                    "baseUrlOverride", baseUrlOverride
                            ))))
                    .andExpect(status().isOk())
                    .andReturn();
            JsonNode updatedGateway = objectMapper.readTree(updateWithoutSecretsRes.getResponse().getContentAsString());
            assertThat(updatedGateway.get("hasClientId").asBoolean()).isTrue();
            assertThat(updatedGateway.get("hasClientSecret").asBoolean()).isTrue();
            assertThat(updatedGateway.get("maskedClientId").asText()).isEqualTo("xg_clien****");

            // Testar conexão OAuth 2.0
            MvcResult testConnRes = mockMvc.perform(post("/api/billing/gateways/XINGUBIT/test-connection")
                            .header("Authorization", "Bearer " + adminToken))
                    .andExpect(status().isOk())
                    .andReturn();
            JsonNode testConnJson = objectMapper.readTree(testConnRes.getResponse().getContentAsString());
            assertThat(testConnJson.get("ok").asBoolean()).isTrue();
            assertThat(tokenRequests.get()).isEqualTo(1);

            // 5. Cadastrar cliente, plano e ativar contrato -> gera fatura automática COBV via Xingubit Pay
            MvcResult custRes = mockMvc.perform(post("/api/customers")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {
                                      "personType": "PF",
                                      "document": "321.654.987-00",
                                      "name": "Carlos Pagador",
                                      "phone": "(11) 97777-6666",
                                      "email": "carlos@cliente.net",
                                      "initialAddress": {
                                        "label": "Residência",
                                        "street": "Rua das Flores",
                                        "number": "250",
                                        "neighborhood": "Jardins",
                                        "city": "São Paulo",
                                        "state": "SP"
                                      }
                                    }
                                    """))
                    .andExpect(status().isCreated())
                    .andReturn();
            JsonNode custJson = objectMapper.readTree(custRes.getResponse().getContentAsString());
            String customerId = custJson.get("id").asText();
            String addressId = custJson.get("addresses").get(0).get("id").asText();

            MvcResult planRes = mockMvc.perform(post("/api/plans")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {
                                      "code": "FIBRA_300M",
                                      "name": "Fibra 300 Mega",
                                      "downloadKbps": 307200,
                                      "uploadKbps": 153600,
                                      "monthlyPrice": 99.90
                                    }
                                    """))
                    .andExpect(status().isCreated())
                    .andReturn();
            String planId = objectMapper.readTree(planRes.getResponse().getContentAsString()).get("id").asText();

            MvcResult contractRes = mockMvc.perform(post("/api/contracts")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {
                                      "customerId": "%s",
                                      "installationAddressId": "%s",
                                      "planId": "%s",
                                      "billingDay": 10,
                                      "daysToBlockAfterDue": 5,
                                      "billingTiming": "POSTPAID",
                                      "billingCycleMode": "CLOSED_MONTH",
                                      "activateImmediately": true
                                    }
                                    """.formatted(customerId, addressId, planId)))
                    .andExpect(status().isCreated())
                    .andReturn();
            String contractId = objectMapper.readTree(contractRes.getResponse().getContentAsString()).get("id").asText();

            await().atMost(Duration.ofSeconds(10)).untilAsserted(() -> {
                JsonNode invoices = listContractInvoices(financeiroToken, contractId, null);
                assertThat(invoices.size()).isEqualTo(1);
                JsonNode firstInv = invoices.get(0);
                assertThat(firstInv.get("externalGateway").asText()).isEqualTo("XINGUBIT");
                assertThat(firstInv.get("externalChargeId").asText()).startsWith("xg_tx_");
                assertThat(firstInv.get("pixPayload").asText()).contains("000201");
                assertThat(firstInv.get("pixQrCodeImage").asText()).startsWith("data:image/png;base64,");
            });

            // Validar payload COBV enviado ao /v1/charges
            assertThat(createdChargePayloads).hasSize(1);
            JsonNode firstChargeReq = createdChargePayloads.get(0);
            assertThat(firstChargeReq.path("paymentMethod").asText()).isEqualTo("PIX");
            assertThat(firstChargeReq.path("payer").path("document").asText()).isEqualTo("32165498700");
            assertThat(firstChargeReq.path("calendar").path("dueDate").asText()).isNotBlank();
            assertThat(firstChargeReq.path("calendar").path("validityAfterDue").asInt()).isEqualTo(30);
            assertThat(firstChargeReq.path("amount").path("original").decimalValue()).isGreaterThan(BigDecimal.ZERO);
            assertThat(firstChargeReq.path("amount").path("fine").path("type").asText()).isEqualTo("PERCENTUAL");
            assertThat(firstChargeReq.path("amount").path("interest").path("type").asText()).isEqualTo("VALOR_DIAS_CORRIDOS");

            JsonNode generatedInvoice = listContractInvoices(financeiroToken, contractId, null).get(0);
            String firstInvoiceId = generatedInvoice.get("id").asText();
            String firstTxId = generatedInvoice.get("externalChargeId").asText();

            // Validar filtro ?q= na listagem de faturas
            JsonNode filteredByCharge = listContractInvoices(financeiroToken, null, firstTxId);
            assertThat(filteredByCharge.size()).isEqualTo(1);
            assertThat(filteredByCharge.get(0).get("id").asText()).isEqualTo(firstInvoiceId);

            // 6. Webhook fraudado (spoof): payload diz PAID mas consulta autoritativa GET /v1/charges/{txId} retorna PENDING -> rejeitar!
            String webhookPayload = """
                    {
                      "status": "PAID",
                      "txId": "%s",
                      "e2eId": "E9040088820261215000001",
                      "amount": 99.90,
                      "valor": "99.90",
                      "paidAt": "2026-12-15T18:00:00Z",
                      "externalContractId": "%s",
                      "appId": "app-01",
                      "metadata": {
                        "externalContractId": "%s",
                        "subscriptionId": "%s"
                      }
                    }
                    """.formatted(firstTxId, firstInvoiceId, firstInvoiceId, firstInvoiceId);

            mockMvc.perform(post("/api/billing/webhooks/xingubit")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(webhookPayload))
                    .andExpect(status().isUnprocessableEntity());

            JsonNode afterSpoofWebhook = findInvoiceById(financeiroToken, contractId, firstInvoiceId);
            assertThat(afterSpoofWebhook.get("status").asText()).isEqualTo("PENDING");

            // 7. Pagamento confirmado na Xingubit Pay: GET /v1/charges/{txId} passa a retornar PAID
            chargeStatuses.put(firstTxId, "PAID");

            MvcResult webhookOkRes = mockMvc.perform(post("/api/billing/webhooks/xingubit")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(webhookPayload))
                    .andExpect(status().isOk())
                    .andReturn();
            assertThat(objectMapper.readTree(webhookOkRes.getResponse().getContentAsString())
                    .get("received").asBoolean()).isTrue();

            JsonNode afterValidWebhook = findInvoiceById(financeiroToken, contractId, firstInvoiceId);
            assertThat(afterValidWebhook.get("status").asText()).isEqualTo("PAID");
            assertThat(afterValidWebhook.get("paymentMethod").asText()).isEqualTo("PIX");

            // Reenvio duplicado (mesmo e2eId) deve ser idempotente e não duplicar evento
            mockMvc.perform(post("/api/billing/webhooks/xingubit")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(webhookPayload))
                    .andExpect(status().isOk());

            Integer webhookCount = jdbcTemplate.queryForObject(
                    "SELECT COUNT(*) FROM erp.webhook_events WHERE gateway = 'XINGUBIT' AND event_id = 'E9040088820261215000001'",
                    Integer.class
            );
            assertThat(webhookCount).isEqualTo(1);

            // Verifica que a fatura do próximo ciclo foi gerada após pagamento
            await().atMost(Duration.ofSeconds(10)).untilAsserted(() -> {
                JsonNode invoices = listContractInvoices(financeiroToken, contractId, null);
                assertThat(invoices.size()).isGreaterThanOrEqualTo(2);
            });

            // 8. Fatura avulsa MANUAL -> emitir cobrança via POST /invoices/{id}/emit-charge -> cancelar chama PATCH /v1/charges/{txId}
            MvcResult manualInvRes = mockMvc.perform(post("/api/billing/invoices")
                            .header("Authorization", "Bearer " + financeiroToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(objectMapper.writeValueAsString(Map.of(
                                    "contractId", contractId,
                                    "dueDate", LocalDate.now().plusDays(15).toString(),
                                    "customAmount", 45.00,
                                    "gatewayCode", "MANUAL"
                            ))))
                    .andExpect(status().isCreated())
                    .andReturn();
            String manualInvId = objectMapper.readTree(manualInvRes.getResponse().getContentAsString())
                    .get("id").asText();

            MvcResult emittedRes = mockMvc.perform(post("/api/billing/invoices/" + manualInvId + "/emit-charge")
                            .header("Authorization", "Bearer " + financeiroToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("{}"))
                    .andExpect(status().isOk())
                    .andReturn();
            JsonNode emittedJson = objectMapper.readTree(emittedRes.getResponse().getContentAsString());
            String emittedTxId = emittedJson.get("externalChargeId").asText();
            assertThat(emittedJson.get("externalGateway").asText()).isEqualTo("XINGUBIT");
            assertThat(emittedTxId).startsWith("xg_tx_");
            assertThat(emittedJson.get("pixPayload").asText()).contains("000201");
            assertThat(emittedJson.get("pixQrCodeImage").asText()).startsWith("data:image/png;base64,");

            mockMvc.perform(post("/api/billing/invoices/" + manualInvId + "/cancel")
                            .header("Authorization", "Bearer " + financeiroToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {"reason": "Lançamento avulso cancelado"}
                                    """))
                    .andExpect(status().isOk());

            assertThat(canceledTxIds).contains(emittedTxId);

            // 8b. Fatura com vencimento passado deve emitir COB (sem calendar/fine/interest)
            MvcResult pastDueRes = mockMvc.perform(post("/api/billing/invoices")
                            .header("Authorization", "Bearer " + financeiroToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(objectMapper.writeValueAsString(Map.of(
                                    "contractId", contractId,
                                    "dueDate", LocalDate.now().minusDays(2).toString(),
                                    "customAmount", 55.00
                            ))))
                    .andExpect(status().isCreated())
                    .andReturn();
            assertThat(objectMapper.readTree(pastDueRes.getResponse().getContentAsString())
                    .get("externalGateway").asText()).isEqualTo("XINGUBIT");
            JsonNode pastDueChargeReq = createdChargePayloads.get(createdChargePayloads.size() - 1);
            assertThat(pastDueChargeReq.has("calendar")).isFalse();
            assertThat(pastDueChargeReq.path("amount").has("fine")).isFalse();
            assertThat(pastDueChargeReq.path("amount").has("interest")).isFalse();

            // Token OAuth deve ter sido reutilizado do cache após o test-connection
            assertThat(tokenRequests.get()).isEqualTo(1);

            // 9. Reset de senha pelo ADMIN -> senha antiga falha e nova senha autentica
            mockMvc.perform(post("/api/users/" + financeiroUserId + "/reset-password")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {"newPassword": "Resetada@2026!"}
                                    """))
                    .andExpect(status().isNoContent());

            mockMvc.perform(post("/api/auth/login")
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(objectMapper.writeValueAsString(Map.of(
                                    "email", "financeiro@gatewayisp.net",
                                    "password", "Financeiro@123"
                            ))))
                    .andExpect(status().isUnauthorized());

            String newToken = login("financeiro@gatewayisp.net", "Resetada@2026!");
            assertThat(newToken).isNotBlank();

            MvcResult auditRes = mockMvc.perform(get("/api/audit-logs")
                            .header("Authorization", "Bearer " + adminToken))
                    .andExpect(status().isOk())
                    .andReturn();
            assertThat(auditRes.getResponse().getContentAsString()).contains(
                    "PAYMENT_GATEWAY_CONFIG_UPDATED",
                    "INVOICE_CHARGE_EMITTED",
                    "INVOICE_WEBHOOK_PAY",
                    "USER_PASSWORD_ADMIN_RESET"
            );
        } finally {
            mockXingubitServer.stop(0);
        }
    }

    private void handleMockXingubit(HttpExchange exchange,
                                    String expectedClientId,
                                    String expectedClientSecret,
                                    String expectedToken,
                                    AtomicInteger tokenRequests,
                                    AtomicInteger chargeSeq,
                                    Map<String, String> chargeStatuses,
                                    List<JsonNode> createdChargePayloads,
                                    List<String> canceledTxIds) throws IOException {
        byte[] requestBytes = exchange.getRequestBody().readAllBytes();
        String method = exchange.getRequestMethod();
        String path = exchange.getRequestURI().getPath();

        if ("POST".equals(method) && "/v1/oauth/token".equals(path)) {
            String form = new String(requestBytes, StandardCharsets.UTF_8);
            String clientId = extractFormParam(form, "client_id");
            String clientSecret = extractFormParam(form, "client_secret");
            if (!expectedClientId.equals(clientId) || !expectedClientSecret.equals(clientSecret)) {
                sendJson(exchange, 401, "{\"error\":\"invalid_client\"}");
                return;
            }
            tokenRequests.incrementAndGet();
            sendJson(exchange, 200, objectMapper.writeValueAsString(Map.of(
                    "access_token", expectedToken,
                    "token_type", "Bearer",
                    "expires_in", "3600"
            )));
            return;
        }

        String authHeader = exchange.getRequestHeaders().getFirst("Authorization");
        if (!("Bearer " + expectedToken).equals(authHeader)) {
            sendJson(exchange, 401, "{\"error\":\"unauthorized\"}");
            return;
        }

        if ("POST".equals(method) && "/v1/charges".equals(path)) {
            JsonNode req = objectMapper.readTree(new String(requestBytes, StandardCharsets.UTF_8));
            createdChargePayloads.add(req);
            String txId = "xg_tx_" + chargeSeq.incrementAndGet();
            chargeStatuses.put(txId, "PENDING");
            String pixCode = "00020101021226830014br.gov.bcb.pix0136" + txId + "5204000053039865802BR";
            sendJson(exchange, 201, objectMapper.writeValueAsString(Map.of(
                    "txId", txId,
                    "qrCodeImage", "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=",
                    "qrCodeText", pixCode,
                    "pixCopiaECola", pixCode
            )));
            return;
        }

        if ("GET".equals(method) && path.startsWith("/v1/charges/")) {
            String txId = path.substring("/v1/charges/".length());
            String status = chargeStatuses.get(txId);
            if (status == null) {
                sendJson(exchange, 404, "{\"error\":\"not_found\"}");
                return;
            }
            sendJson(exchange, 200, objectMapper.writeValueAsString(Map.of(
                    "txId", txId,
                    "status", status
            )));
            return;
        }

        if ("PATCH".equals(method) && path.startsWith("/v1/charges/")) {
            String txId = path.substring("/v1/charges/".length());
            canceledTxIds.add(txId);
            chargeStatuses.put(txId, "CANCELLED");
            sendJson(exchange, 200, objectMapper.writeValueAsString(Map.of(
                    "txId", txId,
                    "status", "CANCELLED"
            )));
            return;
        }

        sendJson(exchange, 404, "{\"error\":\"not_found\"}");
    }

    private static void sendJson(HttpExchange exchange, int status, String json) throws IOException {
        byte[] bytes = json.getBytes(StandardCharsets.UTF_8);
        exchange.getResponseHeaders().set("Content-Type", "application/json");
        exchange.sendResponseHeaders(status, bytes.length);
        try (OutputStream os = exchange.getResponseBody()) {
            os.write(bytes);
        }
    }

    private static String extractFormParam(String rawForm, String key) {
        if (rawForm == null || rawForm.isBlank()) {
            return null;
        }
        for (String pair : rawForm.split("&")) {
            int idx = pair.indexOf('=');
            if (idx > 0 && pair.substring(0, idx).equals(key)) {
                return URLDecoder.decode(pair.substring(idx + 1), StandardCharsets.UTF_8);
            }
        }
        return null;
    }

    private JsonNode listContractInvoices(String token, String contractId, String q) throws Exception {
        var req = get("/api/billing/invoices").header("Authorization", "Bearer " + token);
        if (contractId != null) {
            req = req.param("contractId", contractId);
        }
        if (q != null) {
            req = req.param("q", q);
        }
        MvcResult res = mockMvc.perform(req)
                .andExpect(status().isOk())
                .andReturn();
        return objectMapper.readTree(res.getResponse().getContentAsString());
    }

    private JsonNode findInvoiceById(String token, String contractId, String invoiceId) throws Exception {
        JsonNode invoices = listContractInvoices(token, contractId, null);
        for (JsonNode inv : invoices) {
            if (invoiceId.equals(inv.get("id").asText())) {
                return inv;
            }
        }
        throw new AssertionError("Fatura não encontrada: " + invoiceId);
    }

    private String login(String email, String password) throws Exception {
        MvcResult res = mockMvc.perform(post("/api/auth/login")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content(objectMapper.writeValueAsString(Map.of(
                                "email", email,
                                "password", password
                        ))))
                .andExpect(status().isOk())
                .andReturn();
        return objectMapper.readTree(res.getResponse().getContentAsString()).get("accessToken").asText();
    }
}
