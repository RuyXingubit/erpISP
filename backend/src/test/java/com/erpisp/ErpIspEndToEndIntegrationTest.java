package com.erpisp;

import com.fasterxml.jackson.databind.JsonNode;
import com.fasterxml.jackson.databind.ObjectMapper;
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

import java.net.DatagramPacket;
import java.net.DatagramSocket;
import java.time.Duration;
import java.time.LocalDate;
import java.util.Map;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import static org.assertj.core.api.Assertions.assertThat;
import static org.awaitility.Awaitility.await;
import static org.springframework.test.web.servlet.request.MockMvcRequestBuilders.*;
import static org.springframework.test.web.servlet.result.MockMvcResultMatchers.status;

@SpringBootTest(properties = "erp.security.setup-token=test-one-time-install-token-2026")
@AutoConfigureMockMvc
@Testcontainers
class ErpIspEndToEndIntegrationTest {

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
    void fullIspLifecycleFromOnboardingToRadiusBlockAndPaymentUnblock() throws Exception {
        // 1. Validar Modo First-Run Setup (banco sem administrador)
        MvcResult statusBefore = mockMvc.perform(get("/api/auth/setup-status"))
                .andExpect(status().isOk())
                .andReturn();
        assertThat(objectMapper.readTree(statusBefore.getResponse().getContentAsString())
                .get("setupRequired").asBoolean()).isTrue();

        // Token errado deve ser rejeitado com 401
        mockMvc.perform(post("/api/auth/setup")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "setupToken": "wrong-token",
                                  "providerName": "Invasor Net",
                                  "fullName": "Invasor",
                                  "email": "invasor@teste.com",
                                  "password": "StrongPassword123!"
                                }
                                """))
                .andExpect(status().isUnauthorized());

        String validTinyPngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=";

        // Concluir Setup Inicial com marca + logos claro/escuro + token único válido -> já retorna JWT do ADMIN
        MvcResult setupRes = mockMvc.perform(post("/api/auth/setup")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "setupToken": "test-one-time-install-token-2026",
                                  "providerName": "Fibra Norte",
                                  "logoOnlyHeader": false,
                                  "lightLogoBase64": "%s",
                                  "darkLogoBase64": "%s",
                                  "fullName": "Administrador Provedor",
                                  "email": "admin@provedor.com.br",
                                  "password": "Admin@StrongPassword2026!"
                                }
                                """.formatted(validTinyPngBase64, validTinyPngBase64)))
                .andExpect(status().isCreated())
                .andReturn();
        String adminToken = objectMapper.readTree(setupRes.getResponse().getContentAsString())
                .get("accessToken").asText();

        // Validar leitura pública da marca e download binário dos logotipos claro e escuro
        MvcResult brandingRes = mockMvc.perform(get("/api/branding"))
                .andExpect(status().isOk())
                .andReturn();
        JsonNode brandingJson = objectMapper.readTree(brandingRes.getResponse().getContentAsString());
        assertThat(brandingJson.get("providerName").asText()).isEqualTo("Fibra Norte");
        assertThat(brandingJson.get("hasLightLogo").asBoolean()).isTrue();
        assertThat(brandingJson.get("hasDarkLogo").asBoolean()).isTrue();

        mockMvc.perform(get("/api/branding/logo/light")).andExpect(status().isOk());
        mockMvc.perform(get("/api/branding/logo/dark")).andExpect(status().isOk());

        // Validar rejeição de formato não permitido (ex: SVG/HTML disfarçado)
        mockMvc.perform(put("/api/settings/provider")
                        .header("Authorization", "Bearer " + adminToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "providerName": "Fibra Norte",
                                  "logoOnlyHeader": false,
                                  "lightLogoBase64": "PHN2Zz48c2NyaXB0PmFsZXJ0KDEpPC9zY3JpcHQ+PC9zdmc+"
                                }
                                """))
                .andExpect(status().isUnprocessableEntity());

        // Garantir que o setup travou permanentemente após criar o primeiro ADMIN
        MvcResult statusAfter = mockMvc.perform(get("/api/auth/setup-status"))
                .andExpect(status().isOk())
                .andReturn();
        assertThat(objectMapper.readTree(statusAfter.getResponse().getContentAsString())
                .get("setupRequired").asBoolean()).isFalse();

        mockMvc.perform(post("/api/auth/setup")
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "setupToken": "test-one-time-install-token-2026",
                                  "providerName": "Outro ISP",
                                  "fullName": "Outro Admin",
                                  "email": "outro@provedor.com.br",
                                  "password": "Admin@StrongPassword2026!"
                                }
                                """))
                .andExpect(status().isUnprocessableEntity());

        // 2. Criar operador de SUPORTE e validar restrições RBAC
        mockMvc.perform(post("/api/users")
                        .header("Authorization", "Bearer " + adminToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "email": "suporte@provedor.local",
                                  "password": "Suporte@Password123",
                                  "fullName": "Atendente Suporte",
                                  "role": "SUPORTE"
                                }
                                """))
                .andExpect(status().isCreated());

        String supportToken = login("suporte@provedor.local", "Suporte@Password123");

        // SUPORTE não pode acessar logs globais de auditoria nem cadastrar planos
        mockMvc.perform(get("/api/audit-logs")
                        .header("Authorization", "Bearer " + supportToken))
                .andExpect(status().isForbidden());

        // 3. Cadastrar cliente PF com endereço e coordenadas GPS (latitude / longitude)
        MvcResult customerRes = mockMvc.perform(post("/api/customers")
                        .header("Authorization", "Bearer " + supportToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "personType": "PF",
                                  "document": "123.456.789-01",
                                  "name": "João da Fibra",
                                  "phone": "11999990000",
                                  "email": "joao@cliente.com",
                                  "initialAddress": {
                                    "label": "Casa Principal",
                                    "street": "Rua das Palmeiras",
                                    "number": "450",
                                    "neighborhood": "Centro",
                                    "city": "São Paulo",
                                    "state": "SP",
                                    "zipCode": "01001-000",
                                    "reference": "Portão azul próximo à CTO-04",
                                    "latitude": -23.5505199,
                                    "longitude": -46.6333094
                                  }
                                }
                                """))
                .andExpect(status().isCreated())
                .andReturn();

        JsonNode customerJson = objectMapper.readTree(customerRes.getResponse().getContentAsString());
        String customerId = customerJson.get("id").asText();
        String addressId = customerJson.get("addresses").get(0).get("id").asText();
        assertThat(customerJson.get("addresses").get(0).get("latitude").decimalValue())
                .isEqualByComparingTo("-23.5505199");

        // 4. Criar Plano 600 Mega com atributo RADIUS e validar sincronização no schema radius
        MvcResult planRes = mockMvc.perform(post("/api/plans")
                        .header("Authorization", "Bearer " + adminToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "code": "FIBRA_600M",
                                  "name": "Fibra Residencial 600 Mega",
                                  "downloadKbps": 614400,
                                  "uploadKbps": 307200,
                                  "monthlyPrice": 119.90,
                                  "radiusAttributes": [
                                    {"attribute": "Mikrotik-Rate-Limit", "op": ":=", "value": "600M/300M"}
                                  ]
                                }
                                """))
                .andExpect(status().isCreated())
                .andReturn();

        String planId = objectMapper.readTree(planRes.getResponse().getContentAsString()).get("id").asText();

        await().atMost(Duration.ofSeconds(5)).untilAsserted(() -> {
            Integer count = jdbcTemplate.queryForObject(
                    "SELECT COUNT(*) FROM radius.radgroupreply WHERE groupname = 'FIBRA_600M' AND value = '600M/300M'",
                    Integer.class
            );
            assertThat(count).isEqualTo(1);
        });

        // 5. Criar Contrato Ativo + Credencial PPPoE com IP fixo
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
                                  "activateImmediately": true
                                }
                                """.formatted(customerId, addressId, planId)))
                .andExpect(status().isCreated())
                .andReturn();

        String contractId = objectMapper.readTree(contractRes.getResponse().getContentAsString()).get("id").asText();

        mockMvc.perform(put("/api/network/contracts/" + contractId + "/credential")
                        .header("Authorization", "Bearer " + supportToken)
                        .contentType(MediaType.APPLICATION_JSON)
                        .content("""
                                {
                                  "authMode": "PPPOE",
                                  "username": "joao.fibra",
                                  "password": "PppoeSecret123",
                                  "staticIpv4": "100.64.10.55",
                                  "enabled": true
                                }
                                """))
                .andExpect(status().isOk());

        // Verificar tabelas do FreeRADIUS para contrato ativo
        String groupBeforeBlock = jdbcTemplate.queryForObject(
                "SELECT groupname FROM radius.radusergroup WHERE username = 'joao.fibra'",
                String.class
        );
        assertThat(groupBeforeBlock).isEqualTo("FIBRA_600M");

        String staticIpBeforeBlock = jdbcTemplate.queryForObject(
                "SELECT value FROM radius.radreply WHERE username = 'joao.fibra' AND attribute = 'Framed-IP-Address'",
                String.class
        );
        assertThat(staticIpBeforeBlock).isEqualTo("100.64.10.55");

        // 6. Simular concentrador BNG/NAS escutando pacotes UDP CoA/Disconnect (RFC 5176) em 127.0.0.1
        AtomicInteger receivedDisconnectPackets = new AtomicInteger(0);
        try (DatagramSocket mockNasSocket = new DatagramSocket(0)) {
            int mockCoaPort = mockNasSocket.getLocalPort();

            // Cadastrar NAS apontando para o socket local e simular sessão aberta no radacct
            mockMvc.perform(post("/api/network/nas")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {
                                      "name": "BNG-Local-Test",
                                      "ipAddress": "127.0.0.1",
                                      "secret": "bng_shared_secret",
                                      "coaPort": %d,
                                      "nasType": "mikrotik",
                                      "description": "Concentrador simulado de teste"
                                    }
                                    """.formatted(mockCoaPort)))
                    .andExpect(status().isCreated());

            jdbcTemplate.update("""
                    INSERT INTO radius.radacct (acctsessionid, acctuniqueid, username, nasipaddress, acctstarttime, framedipaddress, callingstationid)
                    VALUES ('sess-001', 'uniq-001', 'joao.fibra', CAST('127.0.0.1' AS inet), NOW(), CAST('100.64.10.55' AS inet), 'AA:BB:CC:11:22:33')
                    """);

            CompletableFuture<Integer> udpListener = CompletableFuture.supplyAsync(() -> {
                try {
                    byte[] buf = new byte[512];
                    DatagramPacket pkt = new DatagramPacket(buf, buf.length);
                    mockNasSocket.receive(pkt);
                    int code = Byte.toUnsignedInt(buf[0]);
                    receivedDisconnectPackets.incrementAndGet();
                    // Responder Disconnect-ACK (Code 41)
                    byte[] ack = new byte[20];
                    ack[0] = 41;
                    ack[1] = buf[1];
                    ack[3] = 20;
                    mockNasSocket.send(new DatagramPacket(ack, ack.length, pkt.getAddress(), pkt.getPort()));
                    return code;
                } catch (Exception e) {
                    throw new RuntimeException(e);
                }
            });

            // 7. Emitir fatura vencida há 6 dias (>= 5 dias de tolerância) e rodar régua de inadimplência
            LocalDate pastDue = LocalDate.now().minusDays(6);
            MvcResult invRes = mockMvc.perform(post("/api/billing/invoices")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content(objectMapper.writeValueAsString(Map.of(
                                    "contractId", contractId,
                                    "dueDate", pastDue.toString()
                            ))))
                    .andExpect(status().isCreated())
                    .andReturn();

            String invoiceId = objectMapper.readTree(invRes.getResponse().getContentAsString()).get("id").asText();

            mockMvc.perform(post("/api/billing/run-overdue-check")
                            .header("Authorization", "Bearer " + adminToken))
                    .andExpect(status().isOk());

            // Validar que o pacote UDP Disconnect-Request (Code 40) chegou ao NAS e o grupo mudou para BLOQUEADO
            assertThat(udpListener.get(5, TimeUnit.SECONDS)).isEqualTo(40);
            assertThat(receivedDisconnectPackets.get()).isGreaterThanOrEqualTo(1);

            await().atMost(Duration.ofSeconds(5)).untilAsserted(() -> {
                String blockedGroup = jdbcTemplate.queryForObject(
                        "SELECT groupname FROM radius.radusergroup WHERE username = 'joao.fibra'",
                        String.class
                );
                assertThat(blockedGroup).isEqualTo("BLOQUEADO");

                Integer staticIpCountWhileBlocked = jdbcTemplate.queryForObject(
                        "SELECT COUNT(*) FROM radius.radreply WHERE username = 'joao.fibra'",
                        Integer.class
                );
                assertThat(staticIpCountWhileBlocked).isZero();
            });

            // 8. Registrar baixa manual da fatura e validar desbloqueio automático no FreeRADIUS + Audit Log
            CompletableFuture<Integer> udpUnblockListener = CompletableFuture.supplyAsync(() -> {
                try {
                    byte[] buf = new byte[512];
                    DatagramPacket pkt = new DatagramPacket(buf, buf.length);
                    mockNasSocket.receive(pkt);
                    int code = Byte.toUnsignedInt(buf[0]);
                    byte[] ack = new byte[20];
                    ack[0] = 41;
                    ack[1] = buf[1];
                    ack[3] = 20;
                    mockNasSocket.send(new DatagramPacket(ack, ack.length, pkt.getAddress(), pkt.getPort()));
                    return code;
                } catch (Exception e) {
                    throw new RuntimeException(e);
                }
            });

            mockMvc.perform(post("/api/billing/invoices/" + invoiceId + "/settle-manual")
                            .header("Authorization", "Bearer " + adminToken)
                            .contentType(MediaType.APPLICATION_JSON)
                            .content("""
                                    {
                                      "paymentMethod": "PIX",
                                      "note": "Pix comprovante #ABC9988"
                                    }
                                    """))
                    .andExpect(status().isOk());

            assertThat(udpUnblockListener.get(5, TimeUnit.SECONDS)).isEqualTo(40);

            await().atMost(Duration.ofSeconds(5)).untilAsserted(() -> {
                String restoredGroup = jdbcTemplate.queryForObject(
                        "SELECT groupname FROM radius.radusergroup WHERE username = 'joao.fibra'",
                        String.class
                );
                assertThat(restoredGroup).isEqualTo("FIBRA_600M");

                String restoredIp = jdbcTemplate.queryForObject(
                        "SELECT value FROM radius.radreply WHERE username = 'joao.fibra' AND attribute = 'Framed-IP-Address'",
                        String.class
                );
                assertThat(restoredIp).isEqualTo("100.64.10.55");
            });
        }

        // 9. Verificar trilha de auditoria
        MvcResult auditRes = mockMvc.perform(get("/api/audit-logs")
                        .header("Authorization", "Bearer " + adminToken))
                .andExpect(status().isOk())
                .andReturn();
        String auditBody = auditRes.getResponse().getContentAsString();
        assertThat(auditBody).contains("INVOICE_MANUAL_PAY", "CONTRACT_OVERDUE_AUTO_BLOCK", "CONTRACT_PAYMENT_AUTO_UNBLOCK");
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
